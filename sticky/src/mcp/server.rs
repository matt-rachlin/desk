//! `sticky --mcp`: the stdio MCP bridge.
//!
//! This process holds no state. It translates MCP calls into IPC requests to
//! the running graphical instance, which is the single authority for the note.
//! That is what lets a client start as many bridges as it likes without ever
//! creating a second, divergent note.

use std::io::{BufRead, Write};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

use serde_json::{json, Value};

use crate::ipc::{self, ClientError, Request, Response};
use crate::mcp::protocol::{self, Incoming, Outgoing};
use crate::mcp::tools;

/// How the bridge reaches the authoritative state.
pub trait Backend {
    fn call(&self, req: Request) -> Result<Response, String>;
}

/// The real backend: a Unix socket, with optional auto-start of the window.
pub struct SocketBackend {
    socket: PathBuf,
    auto_start_gui: bool,
}

impl SocketBackend {
    pub fn new(socket: PathBuf, auto_start_gui: bool) -> Self {
        Self {
            socket,
            auto_start_gui,
        }
    }

    /// Launch the graphical instance and wait for it to claim the socket.
    fn start_gui(&self) -> Result<(), String> {
        let exe = std::env::current_exe()
            .map_err(|e| format!("cannot locate the sticky executable: {e}"))?;
        log::info!("starting the sticky window: {}", exe.display());

        // Detached from our stdio: stdout here is the JSON-RPC channel and
        // must carry nothing but protocol messages.
        Command::new(exe)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|e| format!("cannot start the sticky window: {e}"))?;

        let deadline = Instant::now() + Duration::from_secs(10);
        while Instant::now() < deadline {
            if ipc::is_running(&self.socket) {
                return Ok(());
            }
            thread::sleep(Duration::from_millis(100));
        }
        Err("the sticky window did not start in time".into())
    }
}

impl Backend for SocketBackend {
    fn call(&self, req: Request) -> Result<Response, String> {
        match ipc::request(&self.socket, &req) {
            Ok(r) => Ok(r),
            Err(ClientError::NotRunning) if self.auto_start_gui => {
                self.start_gui()?;
                ipc::request(&self.socket, &req).map_err(|e| e.to_string())
            }
            Err(ClientError::NotRunning) => Ok(Response::error(
                "sticky_not_running",
                "the sticky window is not running",
            )),
            Err(e) => Err(e.to_string()),
        }
    }
}

/// The MCP server. Generic over its backend so the protocol layer is testable
/// without a window or a socket.
pub struct Bridge<B: Backend> {
    backend: B,
}

impl<B: Backend> Bridge<B> {
    pub fn new(backend: B) -> Self {
        Self { backend }
    }

    /// Read newline-delimited JSON-RPC from `input`, write replies to `output`.
    pub fn serve(&self, input: impl BufRead, mut output: impl Write) -> std::io::Result<()> {
        for line in input.lines() {
            let line = line?;
            if line.trim().is_empty() {
                continue;
            }
            if let Some(reply) = self.handle_line(&line) {
                output.write_all(reply.as_bytes())?;
                output.write_all(b"\n")?;
                output.flush()?;
            }
        }
        Ok(())
    }

    /// Handle one message. Returns `None` for notifications, which must not be
    /// answered.
    pub fn handle_line(&self, line: &str) -> Option<String> {
        let incoming: Incoming = match serde_json::from_str(line) {
            Ok(m) => m,
            Err(e) => {
                let out = protocol::error(
                    Value::Null,
                    protocol::PARSE_ERROR,
                    format!("invalid JSON: {e}"),
                );
                return Some(encode(&out));
            }
        };

        if incoming.is_notification() {
            log::info!("mcp notification {}", incoming.method);
            return None;
        }
        let id = incoming.id.clone().unwrap_or(Value::Null);
        log::info!("mcp request {}", incoming.method);

        let out = match incoming.method.as_str() {
            "initialize" => protocol::result(id, protocol::initialize_result(&incoming.params)),
            "ping" => protocol::result(id, json!({})),
            "tools/list" => protocol::result(id, json!({ "tools": tools::definitions() })),
            "resources/list" => protocol::result(id, json!({ "resources": tools::resources() })),
            "resources/templates/list" => protocol::result(id, json!({ "resourceTemplates": [] })),
            "prompts/list" => protocol::result(id, json!({ "prompts": [] })),
            "resources/read" => self.read_resource(id, &incoming.params),
            "tools/call" => self.call_tool(id, &incoming.params),
            other => protocol::error(
                id,
                protocol::METHOD_NOT_FOUND,
                format!("unsupported method: {other}"),
            ),
        };
        Some(encode(&out))
    }

    fn call_tool(&self, id: Value, params: &Value) -> Outgoing {
        let Some(name) = params.get("name").and_then(Value::as_str) else {
            return protocol::error(
                id,
                protocol::INVALID_PARAMS,
                "tools/call requires a \"name\"",
            );
        };
        let args = params
            .get("arguments")
            .cloned()
            .unwrap_or_else(|| json!({}));

        let request = match tools::to_request(name, &args) {
            Ok(r) => r,
            Err(e) => return protocol::error(id, protocol::INVALID_PARAMS, e),
        };

        match self.backend.call(request) {
            // A refusal by the note (too large, not running) is a tool-level
            // error the model should see and can act on — not a transport
            // failure.
            Ok(response) => {
                let is_error = !response.ok;
                let body = serde_json::to_string_pretty(&response)
                    .unwrap_or_else(|e| format!("{{\"ok\":false,\"error\":\"{e}\"}}"));
                protocol::result(
                    id,
                    json!({
                        "content": [{ "type": "text", "text": body }],
                        "isError": is_error
                    }),
                )
            }
            Err(e) => protocol::error(id, protocol::INTERNAL_ERROR, e),
        }
    }

    fn read_resource(&self, id: Value, params: &Value) -> Outgoing {
        let uri = params
            .get("uri")
            .and_then(Value::as_str)
            .unwrap_or_default();
        if uri != tools::RESOURCE_URI {
            return protocol::error(
                id,
                protocol::INVALID_PARAMS,
                format!("unknown resource: {uri}"),
            );
        }
        match self.backend.call(Request::Get) {
            Ok(response) if response.ok => protocol::result(
                id,
                json!({
                    "contents": [{
                        "uri": tools::RESOURCE_URI,
                        "mimeType": "text/plain",
                        "text": response.content.unwrap_or_default()
                    }]
                }),
            ),
            Ok(response) => protocol::error(
                id,
                protocol::INTERNAL_ERROR,
                response
                    .message
                    .unwrap_or_else(|| "cannot read the note".into()),
            ),
            Err(e) => protocol::error(id, protocol::INTERNAL_ERROR, e),
        }
    }
}

fn encode(out: &Outgoing) -> String {
    serde_json::to_string(out).unwrap_or_else(|e| {
        format!(
            r#"{{"jsonrpc":"2.0","id":null,"error":{{"code":{},"message":"{e}"}}}}"#,
            protocol::INTERNAL_ERROR
        )
    })
}

/// Entry point for `sticky --mcp`.
pub fn run(socket: PathBuf, auto_start_gui: bool) -> i32 {
    let bridge = Bridge::new(SocketBackend::new(socket, auto_start_gui));
    let stdin = std::io::stdin();
    let stdout = std::io::stdout();
    match bridge.serve(stdin.lock(), stdout.lock()) {
        Ok(()) => 0,
        Err(e) => {
            log::error!("mcp transport failed: {e}");
            1
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::RefCell;

    /// Records the requests it receives and replays canned responses.
    struct FakeBackend {
        seen: RefCell<Vec<Request>>,
        response: Response,
    }

    impl FakeBackend {
        fn ok() -> Self {
            let mut r = Response::default();
            r.ok = true;
            r.attention = Some("idle".into());
            r.content = Some("the note".into());
            r.content_length = Some(8);
            Self {
                seen: RefCell::new(Vec::new()),
                response: r,
            }
        }

        fn with(response: Response) -> Self {
            Self {
                seen: RefCell::new(Vec::new()),
                response,
            }
        }
    }

    impl Backend for FakeBackend {
        fn call(&self, req: Request) -> Result<Response, String> {
            self.seen.borrow_mut().push(req);
            Ok(self.response.clone())
        }
    }

    fn call(bridge: &Bridge<FakeBackend>, line: &str) -> Value {
        serde_json::from_str(&bridge.handle_line(line).expect("a reply")).unwrap()
    }

    #[test]
    fn initialize_returns_capabilities_and_server_info() {
        let b = Bridge::new(FakeBackend::ok());
        let v = call(
            &b,
            r#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#,
        );
        assert_eq!(v["id"], 1);
        assert_eq!(v["result"]["serverInfo"]["name"], "sticky");
        assert_eq!(v["result"]["protocolVersion"], "2025-06-18");
    }

    #[test]
    fn notifications_get_no_reply() {
        let b = Bridge::new(FakeBackend::ok());
        assert!(b
            .handle_line(r#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
            .is_none());
    }

    #[test]
    fn tools_list_advertises_the_whole_surface() {
        let b = Bridge::new(FakeBackend::ok());
        let v = call(&b, r#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#);
        let names: Vec<String> = v["result"]["tools"]
            .as_array()
            .unwrap()
            .iter()
            .map(|t| t["name"].as_str().unwrap().to_string())
            .collect();
        for expected in [
            "sticky_get",
            "sticky_append",
            "sticky_append_alert",
            "sticky_set",
            "sticky_clear",
            "sticky_alert",
            "sticky_stop_alert",
            "sticky_status",
        ] {
            assert!(
                names.iter().any(|n| n == expected),
                "missing {expected} in {names:?}"
            );
        }
    }

    #[test]
    fn append_alert_reaches_the_backend_as_one_request() {
        let b = Bridge::new(FakeBackend::ok());
        let v = call(
            &b,
            r#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"sticky_append_alert","arguments":{"text":"decide"}}}"#,
        );
        assert_eq!(v["result"]["isError"], false);
        assert_eq!(
            b.backend.seen.borrow().as_slice(),
            &[Request::Append {
                text: "decide".into(),
                alert: true
            }]
        );
    }

    #[test]
    fn a_refusal_comes_back_as_a_tool_error_not_a_transport_error() {
        let refusal = Response::too_large("note_too_large", "too big", 1048576);
        let b = Bridge::new(FakeBackend::with(refusal));
        let v = call(
            &b,
            r#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"sticky_append","arguments":{"text":"x"}}}"#,
        );
        assert!(v.get("error").is_none(), "should not be a JSON-RPC error");
        assert_eq!(v["result"]["isError"], true);
        let text = v["result"]["content"][0]["text"].as_str().unwrap();
        assert!(text.contains("note_too_large"), "{text}");
        assert!(text.contains("1048576"), "{text}");
    }

    #[test]
    fn the_note_is_readable_as_a_resource() {
        let b = Bridge::new(FakeBackend::ok());
        let v = call(&b, r#"{"jsonrpc":"2.0","id":5,"method":"resources/list"}"#);
        assert_eq!(v["result"]["resources"][0]["uri"], "sticky://current");

        let v = call(
            &b,
            r#"{"jsonrpc":"2.0","id":6,"method":"resources/read","params":{"uri":"sticky://current"}}"#,
        );
        assert_eq!(v["result"]["contents"][0]["text"], "the note");
        assert_eq!(v["result"]["contents"][0]["mimeType"], "text/plain");
        assert_eq!(b.backend.seen.borrow().as_slice(), &[Request::Get]);
    }

    #[test]
    fn an_unknown_resource_is_rejected() {
        let b = Bridge::new(FakeBackend::ok());
        let v = call(
            &b,
            r#"{"jsonrpc":"2.0","id":7,"method":"resources/read","params":{"uri":"file:///etc/passwd"}}"#,
        );
        assert_eq!(v["error"]["code"], protocol::INVALID_PARAMS);
        assert!(
            b.backend.seen.borrow().is_empty(),
            "must not have touched the backend"
        );
    }

    #[test]
    fn unknown_methods_and_tools_are_rejected() {
        let b = Bridge::new(FakeBackend::ok());
        let v = call(
            &b,
            r#"{"jsonrpc":"2.0","id":8,"method":"sampling/createMessage"}"#,
        );
        assert_eq!(v["error"]["code"], protocol::METHOD_NOT_FOUND);

        let v = call(
            &b,
            r#"{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"read_file","arguments":{}}}"#,
        );
        assert_eq!(v["error"]["code"], protocol::INVALID_PARAMS);
    }

    #[test]
    fn malformed_json_gets_a_parse_error_rather_than_a_crash() {
        let b = Bridge::new(FakeBackend::ok());
        let v = call(&b, "{not json");
        assert_eq!(v["error"]["code"], protocol::PARSE_ERROR);
    }

    #[test]
    fn serving_a_stream_answers_requests_and_skips_notifications() {
        let b = Bridge::new(FakeBackend::ok());
        let input = concat!(
            r#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}"#,
            "\n",
            r#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#,
            "\n",
            "\n",
            r#"{"jsonrpc":"2.0","id":2,"method":"ping"}"#,
            "\n"
        );
        let mut out = Vec::new();
        b.serve(std::io::BufReader::new(input.as_bytes()), &mut out)
            .unwrap();

        let lines: Vec<&str> = std::str::from_utf8(&out).unwrap().lines().collect();
        assert_eq!(lines.len(), 2, "{lines:?}");
        assert_eq!(serde_json::from_str::<Value>(lines[0]).unwrap()["id"], 1);
        assert_eq!(serde_json::from_str::<Value>(lines[1]).unwrap()["id"], 2);
    }
}

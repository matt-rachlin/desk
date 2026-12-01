//! End-to-end through the real `sticky --mcp` binary.
//!
//! The MCP client here is the test: it speaks real JSON-RPC over the process's
//! stdin/stdout. On the other side, a stand-in for the graphical instance
//! listens on a real Unix socket and keeps the note's state using the same
//! `state`/`ipc` code the window uses. Everything between the two — argument
//! handling, config loading, the MCP protocol layer, the socket protocol — is
//! the shipping implementation, not a substitute.

mod support;

use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixListener;
use std::process::{Child, ChildStdin, ChildStdout, Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;

use serde_json::{json, Value};
use sticky::ipc::{Request, Response};
use sticky::state::Meta;
use support::Sandbox;

/// The note, as the graphical instance would hold it.
#[derive(Default)]
struct NoteState {
    content: String,
    meta: Meta,
}

/// A stand-in for the window: same socket, same protocol, same state rules.
struct FakeWindow {
    state: Arc<Mutex<NoteState>>,
    _thread: thread::JoinHandle<()>,
}

impl FakeWindow {
    fn start(socket: &std::path::Path) -> Self {
        let listener = UnixListener::bind(socket).expect("bind test socket");
        let state = Arc::new(Mutex::new(NoteState::default()));
        let shared = Arc::clone(&state);

        let handle = thread::spawn(move || {
            for stream in listener.incoming() {
                let Ok(stream) = stream else { break };
                let mut writer = stream.try_clone().unwrap();
                let mut reader = BufReader::new(stream);
                let mut line = String::new();
                if reader.read_line(&mut line).unwrap_or(0) == 0 {
                    continue;
                }
                let req: Request = serde_json::from_str(line.trim_end()).unwrap();
                let resp = {
                    let mut s = shared.lock().unwrap();
                    apply(&mut s, req)
                };
                let mut out = serde_json::to_string(&resp).unwrap();
                out.push('\n');
                let _ = writer.write_all(out.as_bytes());
                let _ = writer.flush();
            }
        });

        Self {
            state,
            _thread: handle,
        }
    }

    fn content(&self) -> String {
        self.state.lock().unwrap().content.clone()
    }

    fn attention(&self) -> String {
        self.state
            .lock()
            .unwrap()
            .meta
            .attention
            .as_str()
            .to_string()
    }

    /// Simulate the human clicking the note.
    fn acknowledge(&self) {
        self.state.lock().unwrap().meta.stop_attention(true);
    }
}

/// The same command handling the window performs, minus the widgets.
fn apply(s: &mut NoteState, req: Request) -> Response {
    match req {
        Request::Get => {
            let len = s.content.len();
            Response::snapshot(&s.meta, Some(&s.content), len)
        }
        Request::Status => Response::snapshot(&s.meta, None, s.content.len()),
        Request::Append { text, alert } => {
            if text.len() > 64 * 1024 {
                return Response::too_large("append_too_large", "too big", 64 * 1024);
            }
            s.content = sticky::state::append(&s.content, &text);
            let id = s.meta.record_message(alert);
            if alert {
                s.meta.request_attention();
            }
            let len = s.content.len();
            Response::snapshot(&s.meta, None, len).with_message_id(id)
        }
        Request::Set { text } => {
            s.content = text;
            s.meta.touch();
            let len = s.content.len();
            Response::snapshot(&s.meta, None, len)
        }
        Request::Clear => {
            s.content.clear();
            s.meta.clear();
            Response::snapshot(&s.meta, None, 0)
        }
        Request::Alert => {
            s.meta.request_attention();
            Response::snapshot(&s.meta, None, s.content.len())
        }
        Request::StopAlert => {
            s.meta.stop_attention(false);
            Response::snapshot(&s.meta, None, s.content.len())
        }
    }
}

/// A live `sticky --mcp` process with a JSON-RPC conversation on its stdio.
struct McpClient {
    child: Child,
    stdin: ChildStdin,
    stdout: BufReader<ChildStdout>,
    next_id: i64,
}

impl McpClient {
    fn spawn(sandbox: &Sandbox) -> Self {
        let mut child = Command::new(env!("CARGO_BIN_EXE_sticky"))
            .arg("--mcp")
            .env("XDG_CONFIG_HOME", sandbox.config_home())
            .env("XDG_STATE_HOME", sandbox.state_home())
            .env("XDG_RUNTIME_DIR", sandbox.runtime_dir())
            .env("RUST_LOG", "off")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .expect("spawn sticky --mcp");

        let stdin = child.stdin.take().unwrap();
        let stdout = BufReader::new(child.stdout.take().unwrap());
        Self {
            child,
            stdin,
            stdout,
            next_id: 0,
        }
    }

    fn call(&mut self, method: &str, params: Value) -> Value {
        self.next_id += 1;
        let id = self.next_id;
        let msg = json!({"jsonrpc": "2.0", "id": id, "method": method, "params": params});
        writeln!(self.stdin, "{msg}").unwrap();
        self.stdin.flush().unwrap();

        let mut line = String::new();
        let n = self.stdout.read_line(&mut line).expect("read a reply");
        assert!(
            n > 0,
            "the bridge closed stdout without replying to {method}"
        );
        let v: Value = serde_json::from_str(line.trim_end())
            .unwrap_or_else(|e| panic!("unparseable reply to {method}: {e}: {line}"));
        assert_eq!(v["id"], id, "reply id mismatch for {method}");
        v
    }

    fn notify(&mut self, method: &str) {
        let msg = json!({"jsonrpc": "2.0", "method": method});
        writeln!(self.stdin, "{msg}").unwrap();
        self.stdin.flush().unwrap();
    }

    /// Call a tool and return the parsed `sticky` response object.
    fn tool(&mut self, name: &str, args: Value) -> (Value, bool) {
        let v = self.call("tools/call", json!({"name": name, "arguments": args}));
        assert!(v.get("error").is_none(), "unexpected JSON-RPC error: {v}");
        let is_error = v["result"]["isError"].as_bool().unwrap_or(false);
        let text = v["result"]["content"][0]["text"]
            .as_str()
            .expect("text content");
        let body: Value = serde_json::from_str(text).expect("tool result is JSON");
        (body, is_error)
    }

    fn handshake(&mut self) {
        let v = self.call("initialize", json!({"protocolVersion": "2025-06-18"}));
        assert_eq!(v["result"]["serverInfo"]["name"], "sticky");
        self.notify("notifications/initialized");
    }
}

impl Drop for McpClient {
    fn drop(&mut self) {
        // Closing stdin ends the bridge's read loop.
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

fn sandbox_with_window(tag: &str) -> (Sandbox, FakeWindow) {
    let sandbox = Sandbox::new(tag);
    // auto_start_gui = false: the window stand-in is already listening, and a
    // test must never launch a real window.
    sandbox.write_config("[mcp]\nauto_start_gui = false\n");
    let window = FakeWindow::start(&sandbox.socket());
    (sandbox, window)
}

// ---------------------------------------------------------------------------

#[test]
fn a_client_can_handshake_and_list_the_tools() {
    let (sandbox, _window) = sandbox_with_window("handshake");
    let mut mcp = McpClient::spawn(&sandbox);
    mcp.handshake();

    let v = mcp.call("tools/list", json!({}));
    let names: Vec<&str> = v["result"]["tools"]
        .as_array()
        .unwrap()
        .iter()
        .map(|t| t["name"].as_str().unwrap())
        .collect();
    assert_eq!(names.len(), 8, "{names:?}");
    assert!(names.contains(&"sticky_append_alert"));
}

#[test]
fn appending_through_mcp_reaches_the_note_with_the_blank_line_separator() {
    let (sandbox, window) = sandbox_with_window("append");
    let mut mcp = McpClient::spawn(&sandbox);
    mcp.handshake();

    let (body, is_error) = mcp.tool("sticky_append", json!({"text": "Review the doc."}));
    assert!(!is_error, "{body}");
    assert_eq!(body["ok"], true);
    assert_eq!(window.content(), "Review the doc.");

    let (body, _) = mcp.tool("sticky_append", json!({"text": "Tests are done."}));
    assert_eq!(body["ok"], true);
    assert_eq!(window.content(), "Review the doc.\n\nTests are done.");
}

#[test]
fn append_and_alert_is_atomic_and_reports_a_message_id() {
    let (sandbox, window) = sandbox_with_window("append-alert");
    let mut mcp = McpClient::spawn(&sandbox);
    mcp.handshake();

    let (body, _) = mcp.tool(
        "sticky_append_alert",
        json!({"text": "I need your decision."}),
    );

    // Content and attention changed together — the note is never left saying
    // something urgent without flashing.
    assert_eq!(window.content(), "I need your decision.");
    assert_eq!(window.attention(), "awaiting_ack");
    assert_eq!(body["attention"], "awaiting_ack");
    let message_id = body["message_id"]
        .as_str()
        .expect("a message id")
        .to_string();
    assert!(!message_id.is_empty());

    // Claude polls: not acknowledged yet.
    let (status, _) = mcp.tool("sticky_status", json!({}));
    assert_eq!(status["latest_message"]["id"], message_id);
    assert_eq!(status["latest_message"]["requires_ack"], true);
    assert_eq!(status["latest_message"]["acknowledged"], false);

    // The human clicks the note.
    window.acknowledge();

    let (status, _) = mcp.tool("sticky_status", json!({}));
    assert_eq!(status["attention"], "idle");
    assert_eq!(status["latest_message"]["id"], message_id);
    assert_eq!(status["latest_message"]["acknowledged"], true);
    assert!(status["latest_message"]["acknowledged_at"].is_string());
}

#[test]
fn status_is_cheap_and_get_returns_the_body() {
    let (sandbox, _window) = sandbox_with_window("status-get");
    let mut mcp = McpClient::spawn(&sandbox);
    mcp.handshake();
    mcp.tool("sticky_append", json!({"text": "hello"}));

    let (status, _) = mcp.tool("sticky_status", json!({}));
    assert!(
        status.get("content").is_none(),
        "status must not carry the note body"
    );
    assert_eq!(status["content_length"], 5);

    let (got, _) = mcp.tool("sticky_get", json!({}));
    assert_eq!(got["content"], "hello");
}

#[test]
fn set_replaces_and_clear_empties() {
    let (sandbox, window) = sandbox_with_window("set-clear");
    let mut mcp = McpClient::spawn(&sandbox);
    mcp.handshake();

    mcp.tool("sticky_append", json!({"text": "first"}));
    mcp.tool(
        "sticky_set",
        json!({"text": "Current priority:\nFinish deployment."}),
    );
    assert_eq!(window.content(), "Current priority:\nFinish deployment.");

    mcp.tool("sticky_clear", json!({}));
    assert_eq!(window.content(), "");
    assert_eq!(window.attention(), "idle");
}

#[test]
fn alert_and_stop_alert_move_attention_without_touching_content() {
    let (sandbox, window) = sandbox_with_window("alert");
    let mut mcp = McpClient::spawn(&sandbox);
    mcp.handshake();

    mcp.tool("sticky_append", json!({"text": "written earlier"}));
    assert_eq!(window.attention(), "idle");

    mcp.tool("sticky_alert", json!({}));
    assert_eq!(window.attention(), "awaiting_ack");
    assert_eq!(window.content(), "written earlier");

    let (body, _) = mcp.tool("sticky_stop_alert", json!({}));
    assert_eq!(body["attention"], "idle");
    // Stopping programmatically is not the human having seen it.
    assert_eq!(body["latest_message"]["acknowledged"], false);
}

#[test]
fn the_note_is_readable_as_an_mcp_resource() {
    let (sandbox, _window) = sandbox_with_window("resource");
    let mut mcp = McpClient::spawn(&sandbox);
    mcp.handshake();
    mcp.tool("sticky_append", json!({"text": "resource body"}));

    let v = mcp.call("resources/list", json!({}));
    assert_eq!(v["result"]["resources"][0]["uri"], "sticky://current");

    let v = mcp.call("resources/read", json!({"uri": "sticky://current"}));
    assert_eq!(v["result"]["contents"][0]["text"], "resource body");
    assert_eq!(v["result"]["contents"][0]["mimeType"], "text/plain");
}

#[test]
fn an_oversized_append_is_refused_with_a_structured_error() {
    let (sandbox, window) = sandbox_with_window("too-large");
    let mut mcp = McpClient::spawn(&sandbox);
    mcp.handshake();

    let huge = "x".repeat(70 * 1024);
    let (body, is_error) = mcp.tool("sticky_append", json!({"text": huge}));
    assert!(
        is_error,
        "an over-limit append should be a tool error: {body}"
    );
    assert_eq!(body["ok"], false);
    assert_eq!(body["error"], "append_too_large");
    assert_eq!(body["maximum_bytes"], 65536);
    assert_eq!(
        window.content(),
        "",
        "a refused append must not alter the note"
    );
}

#[test]
fn the_bridge_refuses_to_touch_anything_but_the_note() {
    let (sandbox, _window) = sandbox_with_window("boundary");
    let mut mcp = McpClient::spawn(&sandbox);
    mcp.handshake();

    // No filesystem escape through the resource surface.
    let v = mcp.call("resources/read", json!({"uri": "file:///etc/passwd"}));
    assert!(v["error"].is_object(), "{v}");

    // No tools outside the note's own surface.
    let v = mcp.call(
        "tools/call",
        json!({"name": "bash", "arguments": {"cmd": "id"}}),
    );
    assert!(v["error"].is_object(), "{v}");
}

#[test]
fn a_bad_tool_argument_is_reported_without_killing_the_session() {
    let (sandbox, _window) = sandbox_with_window("bad-arg");
    let mut mcp = McpClient::spawn(&sandbox);
    mcp.handshake();

    let v = mcp.call(
        "tools/call",
        json!({"name": "sticky_append", "arguments": {}}),
    );
    assert!(v["error"].is_object(), "{v}");

    // The session is still usable afterwards.
    let (body, is_error) = mcp.tool("sticky_append", json!({"text": "still working"}));
    assert!(!is_error);
    assert_eq!(body["ok"], true);
}

#[test]
fn when_the_window_is_not_running_the_bridge_says_so_rather_than_starting_one() {
    let sandbox = Sandbox::new("not-running");
    sandbox.write_config("[mcp]\nauto_start_gui = false\n");
    // Deliberately no window listening.

    let mut mcp = McpClient::spawn(&sandbox);
    mcp.handshake();

    let (body, is_error) = mcp.tool("sticky_status", json!({}));
    assert!(is_error, "{body}");
    assert_eq!(body["error"], "sticky_not_running");
}

#[test]
fn many_sequential_appends_stay_ordered_and_well_formed() {
    let (sandbox, window) = sandbox_with_window("many");
    let mut mcp = McpClient::spawn(&sandbox);
    mcp.handshake();

    for i in 0..20 {
        let (body, is_error) = mcp.tool("sticky_append", json!({"text": format!("msg {i}")}));
        assert!(!is_error, "{body}");
    }
    let content = window.content();
    let blocks: Vec<&str> = content.split("\n\n").collect();
    assert_eq!(blocks.len(), 20);
    assert_eq!(blocks[0], "msg 0");
    assert_eq!(blocks[19], "msg 19");
}

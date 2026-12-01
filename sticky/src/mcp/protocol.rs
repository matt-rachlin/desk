//! JSON-RPC 2.0 framing for the MCP stdio transport.
//!
//! MCP over stdio is newline-delimited JSON — one message per line, no
//! Content-Length headers.

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

/// The protocol revision this server implements when the client does not name
/// one it prefers.
pub const DEFAULT_PROTOCOL_VERSION: &str = "2025-06-18";

pub const SERVER_NAME: &str = "sticky";
pub const SERVER_VERSION: &str = env!("CARGO_PKG_VERSION");

// Standard JSON-RPC error codes.
pub const PARSE_ERROR: i64 = -32700;
pub const INVALID_REQUEST: i64 = -32600;
pub const METHOD_NOT_FOUND: i64 = -32601;
pub const INVALID_PARAMS: i64 = -32602;
pub const INTERNAL_ERROR: i64 = -32603;

/// An incoming JSON-RPC message. A message with no `id` is a notification and
/// must not be answered.
#[derive(Debug, Clone, Deserialize)]
pub struct Incoming {
    #[serde(default)]
    pub jsonrpc: String,
    #[serde(default)]
    pub id: Option<Value>,
    #[serde(default)]
    pub method: String,
    #[serde(default)]
    pub params: Value,
}

impl Incoming {
    pub fn is_notification(&self) -> bool {
        self.id.is_none()
    }
}

#[derive(Debug, Clone, Serialize)]
pub struct Outgoing {
    pub jsonrpc: &'static str,
    pub id: Value,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub result: Option<Value>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<RpcError>,
}

#[derive(Debug, Clone, Serialize)]
pub struct RpcError {
    pub code: i64,
    pub message: String,
}

pub fn result(id: Value, result: Value) -> Outgoing {
    Outgoing {
        jsonrpc: "2.0",
        id,
        result: Some(result),
        error: None,
    }
}

pub fn error(id: Value, code: i64, message: impl Into<String>) -> Outgoing {
    Outgoing {
        jsonrpc: "2.0",
        id,
        result: None,
        error: Some(RpcError {
            code,
            message: message.into(),
        }),
    }
}

/// The `initialize` result. The client's requested protocol version is echoed
/// back when it sends one, which keeps the handshake working across revisions.
pub fn initialize_result(params: &Value) -> Value {
    let version = params
        .get("protocolVersion")
        .and_then(Value::as_str)
        .unwrap_or(DEFAULT_PROTOCOL_VERSION);

    json!({
        "protocolVersion": version,
        "capabilities": {
            "tools": { "listChanged": false },
            "resources": { "subscribe": false, "listChanged": false }
        },
        "serverInfo": { "name": SERVER_NAME, "version": SERVER_VERSION },
        "instructions": "A sticky note on the user's desktop that both of you can \
    read and write. Append short notes; use sticky_append_alert when you need the \
    user to look at it and acknowledge."
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_message_without_an_id_is_a_notification() {
        let n: Incoming =
            serde_json::from_str(r#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
                .unwrap();
        assert!(n.is_notification());

        let r: Incoming =
            serde_json::from_str(r#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#).unwrap();
        assert!(!r.is_notification());
    }

    #[test]
    fn initialize_echoes_the_clients_protocol_version() {
        let params = json!({"protocolVersion": "2099-01-01"});
        assert_eq!(initialize_result(&params)["protocolVersion"], "2099-01-01");
    }

    #[test]
    fn initialize_falls_back_when_the_client_names_no_version() {
        let r = initialize_result(&json!({}));
        assert_eq!(r["protocolVersion"], DEFAULT_PROTOCOL_VERSION);
        assert_eq!(r["serverInfo"]["name"], "sticky");
        assert!(r["capabilities"]["tools"].is_object());
        assert!(r["capabilities"]["resources"].is_object());
    }

    #[test]
    fn responses_carry_either_a_result_or_an_error_but_not_both() {
        let ok = serde_json::to_value(result(json!(1), json!({"a": 1}))).unwrap();
        assert!(ok.get("result").is_some());
        assert!(ok.get("error").is_none());

        let err = serde_json::to_value(error(json!(1), METHOD_NOT_FOUND, "nope")).unwrap();
        assert!(err.get("result").is_none());
        assert_eq!(err["error"]["code"], METHOD_NOT_FOUND);
    }
}

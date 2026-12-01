//! The wire protocol between the graphical instance and `sticky --mcp`.
//!
//! Newline-delimited JSON over a Unix domain socket: one request line, one
//! response line, connection closed. There is no network listener.

use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::path::Path;
use std::time::Duration;

use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::state::Meta;

/// A mutation or query addressed to the authoritative state owner.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "op", rename_all = "snake_case")]
pub enum Request {
    /// Current content and state.
    Get,
    /// State without the note body, for cheap polling.
    Status,
    /// Append using the blank-line separator, optionally raising attention.
    Append {
        text: String,
        #[serde(default)]
        alert: bool,
    },
    /// Replace the entire note.
    Set { text: String },
    /// Empty the note and return to idle.
    Clear,
    /// Begin flashing without touching the content.
    Alert,
    /// Stop flashing programmatically (records no acknowledgement).
    StopAlert,
}

/// The acknowledgement status of the most recent Claude-authored message.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LatestMessage {
    pub id: Uuid,
    pub requires_ack: bool,
    pub acknowledged: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub acknowledged_at: Option<DateTime<Utc>>,
}

/// One response line. Every field is optional so the same struct carries both
/// success snapshots and structured errors without a nested envelope.
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct Response {
    pub ok: bool,

    // --- error shape -------------------------------------------------------
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub error: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub message: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub maximum_bytes: Option<usize>,

    // --- success shape -----------------------------------------------------
    /// Present only for `Get`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub content: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub attention: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub content_length: Option<usize>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_updated_at: Option<DateTime<Utc>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_acknowledged_at: Option<DateTime<Utc>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_message_id: Option<Uuid>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub latest_message: Option<LatestMessage>,
    /// The id minted by *this* call, when it created a message.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub message_id: Option<Uuid>,
    /// False when the in-memory change could not be written to disk.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub persisted: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub warning: Option<String>,
}

impl Response {
    /// A success response describing the resulting state.
    pub fn snapshot(meta: &Meta, content: Option<&str>, content_len: usize) -> Self {
        let latest_message = meta.last_message.as_ref().map(|m| {
            let acknowledged = meta.latest_acknowledged();
            LatestMessage {
                id: m.id,
                requires_ack: m.requires_ack,
                acknowledged,
                acknowledged_at: if acknowledged {
                    meta.last_acknowledged_at
                } else {
                    None
                },
            }
        });

        Self {
            ok: true,
            content: content.map(str::to_owned),
            attention: Some(meta.attention.as_str().to_owned()),
            content_length: Some(content_len),
            last_updated_at: Some(meta.last_updated_at),
            last_acknowledged_at: meta.last_acknowledged_at,
            last_message_id: meta.last_message.as_ref().map(|m| m.id),
            latest_message,
            ..Default::default()
        }
    }

    pub fn with_message_id(mut self, id: Uuid) -> Self {
        self.message_id = Some(id);
        self
    }

    /// Record whether the change reached disk (spec §41: degraded persistence
    /// is reported, not fatal).
    pub fn with_persistence(mut self, result: Result<(), String>) -> Self {
        match result {
            Ok(()) => self.persisted = Some(true),
            Err(e) => {
                log::error!("state persistence failed: {e}");
                self.persisted = Some(false);
                self.warning = Some("state_write_failed".into());
            }
        }
        self
    }

    pub fn error(code: &str, message: impl Into<String>) -> Self {
        Self {
            ok: false,
            error: Some(code.to_owned()),
            message: Some(message.into()),
            ..Default::default()
        }
    }

    pub fn too_large(code: &str, message: impl Into<String>, maximum_bytes: usize) -> Self {
        let mut r = Self::error(code, message);
        r.maximum_bytes = Some(maximum_bytes);
        r
    }
}

// ---------------------------------------------------------------------------
// Client half — used by the MCP bridge.
// ---------------------------------------------------------------------------

/// Send one request to the running graphical instance and read the reply.
pub fn request(socket: &Path, req: &Request) -> Result<Response, ClientError> {
    let stream = UnixStream::connect(socket).map_err(|e| match e.kind() {
        std::io::ErrorKind::NotFound | std::io::ErrorKind::ConnectionRefused => {
            ClientError::NotRunning
        }
        _ => ClientError::Io(e.to_string()),
    })?;
    // A wedged GUI must not hang the MCP client indefinitely.
    let timeout = Some(Duration::from_secs(10));
    let _ = stream.set_read_timeout(timeout);
    let _ = stream.set_write_timeout(timeout);

    let mut writer = stream
        .try_clone()
        .map_err(|e| ClientError::Io(e.to_string()))?;
    let line = serde_json::to_string(req).map_err(|e| ClientError::Io(e.to_string()))?;
    writer
        .write_all(line.as_bytes())
        .and_then(|()| writer.write_all(b"\n"))
        .and_then(|()| writer.flush())
        .map_err(|e| ClientError::Io(e.to_string()))?;

    let mut reader = BufReader::new(stream);
    let mut buf = String::new();
    let n = reader
        .read_line(&mut buf)
        .map_err(|e| ClientError::Io(e.to_string()))?;
    if n == 0 {
        return Err(ClientError::Io(
            "connection closed without a response".into(),
        ));
    }
    serde_json::from_str(buf.trim_end()).map_err(|e| ClientError::Io(format!("bad response: {e}")))
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ClientError {
    /// Nothing is listening on the socket.
    NotRunning,
    Io(String),
}

impl std::fmt::Display for ClientError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::NotRunning => write!(f, "the sticky window is not running"),
            Self::Io(m) => write!(f, "{m}"),
        }
    }
}

/// Whether a graphical instance is currently listening.
pub fn is_running(socket: &Path) -> bool {
    UnixStream::connect(socket).is_ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn requests_round_trip_through_json() {
        let cases = [
            Request::Get,
            Request::Status,
            Request::Append {
                text: "hi".into(),
                alert: true,
            },
            Request::Set { text: "x".into() },
            Request::Clear,
            Request::Alert,
            Request::StopAlert,
        ];
        for c in cases {
            let s = serde_json::to_string(&c).unwrap();
            assert_eq!(serde_json::from_str::<Request>(&s).unwrap(), c);
        }
    }

    #[test]
    fn append_defaults_to_no_alert() {
        let r: Request = serde_json::from_str(r#"{"op":"append","text":"hi"}"#).unwrap();
        assert_eq!(
            r,
            Request::Append {
                text: "hi".into(),
                alert: false
            }
        );
    }

    #[test]
    fn error_responses_carry_a_code_and_limit() {
        let r = Response::too_large("note_too_large", "too big", 1048576);
        let v: serde_json::Value =
            serde_json::from_str(&serde_json::to_string(&r).unwrap()).unwrap();
        assert_eq!(v["ok"], false);
        assert_eq!(v["error"], "note_too_large");
        assert_eq!(v["maximum_bytes"], 1048576);
        assert!(v.get("content").is_none());
    }

    #[test]
    fn snapshot_omits_content_unless_requested() {
        let meta = Meta::default();
        let r = Response::snapshot(&meta, None, 12);
        assert!(r.content.is_none());
        assert_eq!(r.content_length, Some(12));
        assert_eq!(r.attention.as_deref(), Some("idle"));

        let r = Response::snapshot(&meta, Some("hello"), 5);
        assert_eq!(r.content.as_deref(), Some("hello"));
    }

    #[test]
    fn snapshot_reports_acknowledgement_of_the_latest_message() {
        let mut meta = Meta::default();
        let id = meta.record_message(true);
        meta.request_attention();

        let r = Response::snapshot(&meta, None, 0);
        let latest = r.latest_message.clone().unwrap();
        assert_eq!(latest.id, id);
        assert!(latest.requires_ack);
        assert!(!latest.acknowledged);
        assert!(latest.acknowledged_at.is_none());

        meta.stop_attention(true);
        let r = Response::snapshot(&meta, None, 0);
        let latest = r.latest_message.unwrap();
        assert!(latest.acknowledged);
        assert!(latest.acknowledged_at.is_some());
    }

    #[test]
    fn persistence_failure_is_reported_without_failing_the_call() {
        let meta = Meta::default();
        let r = Response::snapshot(&meta, None, 0).with_persistence(Err("disk full".into()));
        assert!(r.ok);
        assert_eq!(r.persisted, Some(false));
        assert_eq!(r.warning.as_deref(), Some("state_write_failed"));
    }
}

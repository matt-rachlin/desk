//! The MCP tool surface.
//!
//! The boundary is deliberately narrow: these tools control the sticky note
//! and nothing else. There is no file access, no shell, no process control and
//! no environment inspection here — Claude gets the note, not the machine.

use serde_json::{json, Value};

use crate::ipc::Request;

pub const STICKY_GET: &str = "sticky_get";
pub const STICKY_APPEND: &str = "sticky_append";
pub const STICKY_APPEND_ALERT: &str = "sticky_append_alert";
pub const STICKY_SET: &str = "sticky_set";
pub const STICKY_CLEAR: &str = "sticky_clear";
pub const STICKY_ALERT: &str = "sticky_alert";
pub const STICKY_STOP_ALERT: &str = "sticky_stop_alert";
pub const STICKY_STATUS: &str = "sticky_status";

pub const RESOURCE_URI: &str = "sticky://current";

fn text_arg(description: &str) -> Value {
    json!({
        "type": "object",
        "properties": { "text": { "type": "string", "description": description } },
        "required": ["text"],
        "additionalProperties": false
    })
}

fn no_args() -> Value {
    json!({ "type": "object", "properties": {}, "additionalProperties": false })
}

/// The `tools/list` payload.
pub fn definitions() -> Value {
    json!([
        {
            "name": STICKY_GET,
            "description": "Read the sticky note: its current visible text plus \
    attention and acknowledgement state.",
            "inputSchema": no_args()
        },
        {
            "name": STICKY_APPEND,
            "description": "Add a message to the end of the sticky note, separated \
    from what is already there by one blank line. Does not ask the user to \
    acknowledge — use this for information they do not need to act on right now.",
            "inputSchema": text_arg("The message to append.")
        },
        {
            "name": STICKY_APPEND_ALERT,
            "description": "Add a message to the sticky note and make it flash until \
    the user clicks it. Use this when you need the user's attention or a decision \
    before you can continue. Appending and alerting happen together, so the note \
    can never be left saying something urgent without flashing.",
            "inputSchema": text_arg("The message to append. Say plainly what you need from the user.")
        },
        {
            "name": STICKY_SET,
            "description": "Replace the entire contents of the sticky note. This \
    discards whatever is currently written, including anything the user typed \
    themselves — prefer sticky_append unless you mean to overwrite.",
            "inputSchema": text_arg("The new contents of the note.")
        },
        {
            "name": STICKY_CLEAR,
            "description": "Empty the sticky note and return it to idle.",
            "inputSchema": no_args()
        },
        {
            "name": STICKY_ALERT,
            "description": "Make the note flash without changing its text — for when \
    something already written is still unanswered.",
            "inputSchema": no_args()
        },
        {
            "name": STICKY_STOP_ALERT,
            "description": "Stop the note flashing. This does not count as the user \
    having seen it; only their click records an acknowledgement.",
            "inputSchema": no_args()
        },
        {
            "name": STICKY_STATUS,
            "description": "Attention and acknowledgement state without the note's \
    text — the cheap call for checking whether the user has acknowledged your \
    message yet.",
            "inputSchema": no_args()
        }
    ])
}

/// The `resources/list` payload.
pub fn resources() -> Value {
    json!([
        {
            "uri": RESOURCE_URI,
            "name": "Sticky note",
            "description": "The current contents of the sticky note.",
            "mimeType": "text/plain"
        }
    ])
}

/// Translate a tool call into an IPC request.
pub fn to_request(name: &str, args: &Value) -> Result<Request, String> {
    let text = |args: &Value| -> Result<String, String> {
        match args.get("text") {
            Some(Value::String(s)) => Ok(s.clone()),
            Some(_) => Err("\"text\" must be a string".into()),
            None => Err("missing required argument \"text\"".into()),
        }
    };

    match name {
        STICKY_GET => Ok(Request::Get),
        STICKY_STATUS => Ok(Request::Status),
        STICKY_APPEND => Ok(Request::Append {
            text: text(args)?,
            alert: false,
        }),
        STICKY_APPEND_ALERT => Ok(Request::Append {
            text: text(args)?,
            alert: true,
        }),
        STICKY_SET => Ok(Request::Set { text: text(args)? }),
        STICKY_CLEAR => Ok(Request::Clear),
        STICKY_ALERT => Ok(Request::Alert),
        STICKY_STOP_ALERT => Ok(Request::StopAlert),
        other => Err(format!("unknown tool: {other}")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_advertised_tool_maps_to_a_request() {
        let defs = definitions();
        let names: Vec<&str> = defs
            .as_array()
            .unwrap()
            .iter()
            .map(|t| t["name"].as_str().unwrap())
            .collect();
        assert_eq!(names.len(), 8, "{names:?}");

        for name in names {
            let args = json!({"text": "x"});
            to_request(name, &args)
                .unwrap_or_else(|e| panic!("advertised tool {name} is not dispatchable: {e}"));
        }
    }

    #[test]
    fn append_alert_is_a_single_atomic_request() {
        assert_eq!(
            to_request(STICKY_APPEND_ALERT, &json!({"text": "decide please"})).unwrap(),
            Request::Append {
                text: "decide please".into(),
                alert: true
            }
        );
        assert_eq!(
            to_request(STICKY_APPEND, &json!({"text": "fyi"})).unwrap(),
            Request::Append {
                text: "fyi".into(),
                alert: false
            }
        );
    }

    #[test]
    fn missing_or_mistyped_text_is_rejected() {
        assert!(to_request(STICKY_APPEND, &json!({})).is_err());
        assert!(to_request(STICKY_SET, &json!({"text": 12})).is_err());
    }

    #[test]
    fn unknown_tools_are_rejected() {
        assert!(to_request("read_file", &json!({})).is_err());
    }

    #[test]
    fn the_surface_exposes_nothing_beyond_the_note() {
        let defs = serde_json::to_string(&definitions()).unwrap();
        for forbidden in ["file", "shell", "exec", "process", "env", "path"] {
            assert!(
                !defs.contains(&format!("\"name\":\"{forbidden}")),
                "unexpected tool family: {forbidden}"
            );
        }
    }

    #[test]
    fn schemas_are_closed() {
        for tool in definitions().as_array().unwrap() {
            assert_eq!(
                tool["inputSchema"]["additionalProperties"],
                json!(false),
                "{} accepts arbitrary arguments",
                tool["name"]
            );
        }
    }
}

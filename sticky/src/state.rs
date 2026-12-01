//! The note's metadata model and the pure text rules that go with it.
//!
//! The visible text itself lives in the GTK text buffer (see [`crate::app`]),
//! which owns the cursor, selection and undo history. This module owns
//! everything *around* that text: attention state, timestamps and message
//! identity — plus the append rule, kept pure so it can be tested without a
//! display.

use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AttentionState {
    Idle,
    #[serde(rename = "awaiting_ack")]
    AwaitingAcknowledgement,
}

impl AttentionState {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Idle => "idle",
            Self::AwaitingAcknowledgement => "awaiting_ack",
        }
    }
}

/// Which colours are currently painted. Transient — never persisted.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FlashPhase {
    Normal,
    Inverted,
}

impl FlashPhase {
    pub fn toggled(self) -> Self {
        match self {
            Self::Normal => Self::Inverted,
            Self::Inverted => Self::Normal,
        }
    }
}

/// A message Claude appended. The UI renders none of this; it exists so MCP
/// clients can tell what has been acknowledged.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MessageMeta {
    pub id: Uuid,
    pub created_at: DateTime<Utc>,
    pub requires_ack: bool,
}

/// Everything about the note except its text.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Meta {
    pub attention: AttentionState,
    pub last_updated_at: DateTime<Utc>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_acknowledged_at: Option<DateTime<Utc>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_message: Option<MessageMeta>,
    /// The most recent message id the human has acknowledged. Version 1 uses
    /// cumulative acknowledgement: one click acknowledges everything visible.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub acknowledged_through: Option<Uuid>,
}

impl Default for Meta {
    fn default() -> Self {
        Self {
            attention: AttentionState::Idle,
            last_updated_at: Utc::now(),
            last_acknowledged_at: None,
            last_message: None,
            acknowledged_through: None,
        }
    }
}

impl Meta {
    pub fn touch(&mut self) {
        self.last_updated_at = Utc::now();
    }

    /// Record a Claude-authored message and return its id.
    pub fn record_message(&mut self, requires_ack: bool) -> Uuid {
        let id = Uuid::new_v4();
        self.last_message = Some(MessageMeta {
            id,
            created_at: Utc::now(),
            requires_ack,
        });
        self.touch();
        id
    }

    pub fn request_attention(&mut self) {
        self.attention = AttentionState::AwaitingAcknowledgement;
    }

    /// Stop flashing. `by_human` distinguishes a click (which records an
    /// acknowledgement) from `sticky_stop_alert` (which just stops the timer).
    pub fn stop_attention(&mut self, by_human: bool) {
        self.attention = AttentionState::Idle;
        if by_human {
            self.last_acknowledged_at = Some(Utc::now());
            if let Some(m) = &self.last_message {
                self.acknowledged_through = Some(m.id);
            }
        }
    }

    /// Whether the most recent message has been acknowledged.
    pub fn latest_acknowledged(&self) -> bool {
        match (&self.last_message, self.acknowledged_through) {
            (Some(m), Some(ack)) => m.id == ack,
            _ => false,
        }
    }

    pub fn clear(&mut self) {
        self.attention = AttentionState::Idle;
        self.last_message = None;
        self.acknowledged_through = None;
        self.touch();
    }
}

/// The newlines to insert between `existing` and an appended message.
///
/// The spec's invariant is that consecutive messages are separated by exactly
/// one blank line. Concatenating a literal `"\n\n"` only achieves that when
/// the note does not already end in a newline — which it usually does, since
/// people press Enter. So this returns however many newlines are still needed
/// to reach exactly two. It only ever adds; existing text is never rewritten.
///
/// An empty or whitespace-only note gets no separator at all, so a note never
/// opens with blank lines.
pub fn append_separator(existing: &str) -> &'static str {
    if existing.trim().is_empty() {
        return "";
    }
    if existing.ends_with("\n\n") {
        ""
    } else if existing.ends_with('\n') {
        "\n"
    } else {
        "\n\n"
    }
}

/// Whether appending should replace the note rather than extend it.
///
/// A note holding nothing but whitespace is treated as empty: extending it
/// would leave the message sitting behind a stray indent or blank line, which
/// is exactly what the "no leading blank lines" rule exists to prevent. Only
/// whitespace is ever discarded this way.
pub fn append_replaces(existing: &str) -> bool {
    !existing.is_empty() && existing.trim().is_empty()
}

/// The full note text after appending `addition` to `existing`.
pub fn append(existing: &str, addition: &str) -> String {
    if append_replaces(existing) {
        return addition.to_owned();
    }
    let mut out = String::with_capacity(existing.len() + addition.len() + 2);
    out.push_str(existing);
    out.push_str(append_separator(existing));
    out.push_str(addition);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn append_to_empty_note_has_no_leading_blank_lines() {
        assert_eq!(append("", "Build completed."), "Build completed.");
        assert_eq!(append("   \n ", "Build completed."), "Build completed.");
    }

    #[test]
    fn append_separates_with_exactly_one_blank_line() {
        assert_eq!(
            append("Review the doc.", "Tests done."),
            "Review the doc.\n\nTests done."
        );
        // The common case: the note already ends with a newline.
        assert_eq!(
            append("Review the doc.\n", "Tests done."),
            "Review the doc.\n\nTests done."
        );
        assert_eq!(
            append("Review the doc.\n\n", "Tests done."),
            "Review the doc.\n\nTests done."
        );
    }

    #[test]
    fn repeated_appends_stay_consistent() {
        let note = append(&append("A", "B"), "C");
        assert_eq!(note, "A\n\nB\n\nC");
    }

    #[test]
    fn acknowledgement_tracks_the_latest_message() {
        let mut meta = Meta::default();
        assert!(!meta.latest_acknowledged());

        let a = meta.record_message(true);
        meta.request_attention();
        assert_eq!(meta.attention, AttentionState::AwaitingAcknowledgement);
        assert!(!meta.latest_acknowledged());

        meta.stop_attention(true);
        assert_eq!(meta.attention, AttentionState::Idle);
        assert!(meta.latest_acknowledged());
        assert_eq!(meta.acknowledged_through, Some(a));
        assert!(meta.last_acknowledged_at.is_some());

        // A newer message is unacknowledged again.
        let b = meta.record_message(true);
        assert_ne!(a, b);
        assert!(!meta.latest_acknowledged());
    }

    #[test]
    fn cumulative_acknowledgement_covers_every_pending_message() {
        let mut meta = Meta::default();
        meta.record_message(true);
        meta.request_attention();
        let second = meta.record_message(true);
        meta.request_attention();

        meta.stop_attention(true);
        assert_eq!(meta.acknowledged_through, Some(second));
        assert!(meta.latest_acknowledged());
    }

    #[test]
    fn programmatic_stop_does_not_record_an_acknowledgement() {
        let mut meta = Meta::default();
        meta.record_message(true);
        meta.request_attention();
        meta.stop_attention(false);
        assert_eq!(meta.attention, AttentionState::Idle);
        assert!(!meta.latest_acknowledged());
        assert!(meta.last_acknowledged_at.is_none());
    }
}

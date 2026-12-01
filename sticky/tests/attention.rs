//! Attention and acknowledgement over a full lifecycle, including a restart.

mod support;

use sticky::state::{AttentionState, Meta};
use sticky::storage::Storage;
use support::Sandbox;

#[test]
fn the_workflow_from_claude_asking_to_the_user_clicking() {
    let mut meta = Meta::default();

    // Claude appends something it needs an answer to.
    let id = meta.record_message(true);
    meta.request_attention();
    assert_eq!(meta.attention, AttentionState::AwaitingAcknowledgement);

    // Claude polls: not acknowledged yet.
    assert!(!meta.latest_acknowledged());
    assert!(meta.last_acknowledged_at.is_none());

    // The user clicks the note.
    meta.stop_attention(true);

    // Claude can now tell that this specific message was seen.
    assert_eq!(meta.attention, AttentionState::Idle);
    assert!(meta.latest_acknowledged());
    assert_eq!(meta.acknowledged_through, Some(id));
    assert!(meta.last_acknowledged_at.is_some());
}

#[test]
fn a_restart_does_not_silently_acknowledge_an_open_question() {
    let sandbox = Sandbox::new("resume");
    let storage = Storage::new(sandbox.state_dir());

    let mut meta = Meta::default();
    let id = meta.record_message(true);
    meta.request_attention();
    storage
        .save("Need your decision before continuing.", &meta)
        .unwrap();

    // ... the application exits and starts again.
    let reloaded = storage.load();
    assert_eq!(reloaded.content, "Need your decision before continuing.");
    assert_eq!(
        reloaded.meta.attention,
        AttentionState::AwaitingAcknowledgement,
        "an unacknowledged message must keep asking after a restart"
    );
    assert_eq!(reloaded.meta.last_message.as_ref().unwrap().id, id);
    assert!(!reloaded.meta.latest_acknowledged());
}

#[test]
fn an_acknowledged_note_comes_back_idle() {
    let sandbox = Sandbox::new("resume-idle");
    let storage = Storage::new(sandbox.state_dir());

    let mut meta = Meta::default();
    meta.record_message(true);
    meta.request_attention();
    meta.stop_attention(true);
    storage.save("all done", &meta).unwrap();

    let reloaded = storage.load();
    assert_eq!(reloaded.meta.attention, AttentionState::Idle);
    assert!(reloaded.meta.latest_acknowledged());
}

#[test]
fn several_pending_alerts_are_acknowledged_together() {
    let mut meta = Meta::default();
    meta.record_message(true);
    meta.request_attention();
    meta.record_message(true);
    meta.request_attention();
    let last = meta.record_message(true);
    meta.request_attention();

    // One click covers everything currently visible.
    meta.stop_attention(true);
    assert_eq!(meta.acknowledged_through, Some(last));
    assert!(meta.latest_acknowledged());
}

#[test]
fn content_and_attention_are_independent() {
    let mut meta = Meta::default();

    // A message that needs no answer leaves the note idle.
    meta.record_message(false);
    assert_eq!(meta.attention, AttentionState::Idle);

    // Attention can then be raised without touching content.
    meta.request_attention();
    assert_eq!(meta.attention, AttentionState::AwaitingAcknowledgement);
}

#[test]
fn clearing_the_note_resets_attention_and_message_identity() {
    let mut meta = Meta::default();
    meta.record_message(true);
    meta.request_attention();

    meta.clear();
    assert_eq!(meta.attention, AttentionState::Idle);
    assert!(meta.last_message.is_none());
    assert!(!meta.latest_acknowledged());
}

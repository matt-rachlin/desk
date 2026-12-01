//! Persistence: surviving restarts, and not destroying the note when a write
//! goes wrong.

mod support;

use std::fs;

use sticky::state::{AttentionState, Meta};
use sticky::storage::Storage;
use support::Sandbox;

#[test]
fn content_survives_a_restart() {
    let sandbox = Sandbox::new("survives");
    let content = "Call Mike about the fixture issue.\n\nClaude: build completed.";

    {
        let storage = Storage::new(sandbox.state_dir());
        storage.save(content, &Meta::default()).unwrap();
    }
    // A whole new Storage, as after a reboot.
    let storage = Storage::new(sandbox.state_dir());
    assert_eq!(storage.load().content, content);
}

#[test]
fn the_state_directory_is_created_on_demand() {
    let sandbox = Sandbox::new("mkdir");
    let dir = sandbox.state_dir().join("nested").join("deeper");
    let storage = Storage::new(dir.clone());
    assert!(!dir.exists());
    storage.save("hello", &Meta::default()).unwrap();
    assert!(dir.join("note.txt").exists());
    assert!(dir.join("state.toml").exists());
}

#[test]
fn a_leftover_temporary_file_does_not_shadow_the_real_note() {
    let sandbox = Sandbox::new("leftover");
    let storage = Storage::new(sandbox.state_dir());
    storage.save("the real note", &Meta::default()).unwrap();

    // Simulate a crash between writing the temp file and renaming it.
    fs::write(
        sandbox.state_dir().join(".note.txt.99999.tmp"),
        "half-written gar",
    )
    .unwrap();

    assert_eq!(
        storage.load().content,
        "the real note",
        "an interrupted write must not replace the previous valid note"
    );
}

#[test]
fn the_note_is_plain_text_on_disk_and_readable_by_anything() {
    let sandbox = Sandbox::new("plaintext");
    let storage = Storage::new(sandbox.state_dir());
    storage
        .save("exactly what is visible", &Meta::default())
        .unwrap();

    let on_disk = fs::read_to_string(sandbox.state_dir().join("note.txt")).unwrap();
    assert_eq!(on_disk, "exactly what is visible");
}

#[test]
fn metadata_is_stored_separately_from_the_note_text() {
    let sandbox = Sandbox::new("split");
    let storage = Storage::new(sandbox.state_dir());

    let mut meta = Meta::default();
    meta.record_message(true);
    meta.request_attention();
    storage.save("body text", &meta).unwrap();

    let state_toml = fs::read_to_string(sandbox.state_dir().join("state.toml")).unwrap();
    assert!(state_toml.contains("awaiting_ack"), "{state_toml}");
    assert!(
        !state_toml.contains("body text"),
        "the note body must not be duplicated into the metadata file"
    );
}

#[test]
fn repeated_saves_converge_on_the_latest_value() {
    let sandbox = Sandbox::new("repeat");
    let storage = Storage::new(sandbox.state_dir());
    for i in 0..50 {
        storage
            .save(&format!("revision {i}"), &Meta::default())
            .unwrap();
    }
    assert_eq!(storage.load().content, "revision 49");

    let leftovers: Vec<String> = fs::read_dir(sandbox.state_dir())
        .unwrap()
        .map(|e| e.unwrap().file_name().to_string_lossy().into_owned())
        .filter(|n| n.ends_with(".tmp"))
        .collect();
    assert!(
        leftovers.is_empty(),
        "temporary files were left behind: {leftovers:?}"
    );
}

#[test]
fn an_empty_note_persists_as_empty_rather_than_missing() {
    let sandbox = Sandbox::new("empty");
    let storage = Storage::new(sandbox.state_dir());
    storage.save("something", &Meta::default()).unwrap();

    let mut meta = Meta::default();
    meta.clear();
    storage.save("", &meta).unwrap();

    let loaded = storage.load();
    assert_eq!(loaded.content, "");
    assert_eq!(loaded.meta.attention, AttentionState::Idle);
}

#[test]
fn a_large_note_round_trips_intact() {
    let sandbox = Sandbox::new("large");
    let storage = Storage::new(sandbox.state_dir());
    let big: String = (0..20_000)
        .map(|i| char::from(b'a' + (i % 26) as u8))
        .collect();
    storage.save(&big, &Meta::default()).unwrap();
    assert_eq!(storage.load().content, big);
}

#[test]
fn unicode_content_round_trips() {
    let sandbox = Sandbox::new("unicode");
    let storage = Storage::new(sandbox.state_dir());
    let text = "決定が必要です\n\nCafé — naïve — 🟡";
    storage.save(text, &Meta::default()).unwrap();
    assert_eq!(storage.load().content, text);
}

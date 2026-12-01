//! Append semantics: the rule the whole human/agent interaction rests on.

use sticky::state::{append, append_separator};

#[test]
fn the_documented_example_produces_the_documented_result() {
    let note = "Review the new architecture document.";
    let result = append(
        note,
        "The tests are finished. Three failures need your attention.",
    );
    assert_eq!(
        result,
        "Review the new architecture document.\n\n\
         The tests are finished. Three failures need your attention."
    );
}

#[test]
fn appending_never_removes_what_was_already_there() {
    let existing = "user's own note\nwith two lines";
    let result = append(existing, "from Claude");
    assert!(
        result.starts_with(existing),
        "existing text was modified: {result:?}"
    );
    assert!(result.ends_with("from Claude"));
}

#[test]
fn messages_are_separated_by_exactly_one_blank_line_in_every_case() {
    // The invariant holds whether or not the note already ends in newlines.
    for existing in ["a", "a\n", "a\n\n"] {
        let result = append(existing, "b");
        assert_eq!(result, "a\n\nb", "for existing {existing:?}");

        let blank_lines = result.lines().filter(|l| l.trim().is_empty()).count();
        assert_eq!(blank_lines, 1, "for existing {existing:?}: {result:?}");
    }
}

#[test]
fn a_note_never_begins_with_blank_lines() {
    for existing in ["", "\n", "\n\n", "   ", " \n \n "] {
        let result = append(existing, "first message");
        assert_eq!(result, "first message", "for existing {existing:?}");
    }
}

#[test]
fn a_long_conversation_stays_well_formed() {
    let mut note = String::new();
    for i in 0..25 {
        note = append(&note, &format!("message {i}"));
    }
    let blocks: Vec<&str> = note.split("\n\n").collect();
    assert_eq!(blocks.len(), 25);
    assert_eq!(blocks[0], "message 0");
    assert_eq!(blocks[24], "message 24");
    assert!(!note.starts_with('\n'));
    assert!(!note.contains("\n\n\n"));
}

#[test]
fn multi_line_messages_keep_their_internal_shape() {
    let result = append("head", "line one\nline two\n\nline four");
    assert_eq!(result, "head\n\nline one\nline two\n\nline four");
}

#[test]
fn the_separator_only_ever_adds_newlines() {
    for existing in ["x", "x\n", "x\n\n", ""] {
        let sep = append_separator(existing);
        assert!(sep.chars().all(|c| c == '\n'), "separator was {sep:?}");
        assert!(sep.len() <= 2);
    }
}

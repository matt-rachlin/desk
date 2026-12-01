//! The text surface: a plain multiline editor filling the whole window.
//!
//! Editing behaviour — cursor movement, selection, clipboard, undo/redo, input
//! methods — is GTK's. This module only configures it.

use gtk4::prelude::*;
use gtk4::{TextBuffer, TextView, WrapMode};

use crate::config::Config;
use crate::ui::theme;

/// Build the note's text view and its buffer.
pub fn build(config: &Config) -> (TextView, TextBuffer) {
    let buffer = TextBuffer::new(None);
    // Ctrl+Z / Ctrl+Shift+Z / Ctrl+Y are wired by GtkTextView once this is on.
    buffer.set_enable_undo(true);
    buffer.set_max_undo_levels(200);

    let view = TextView::with_buffer(&buffer);
    view.add_css_class("sticky-note");
    view.set_wrap_mode(WrapMode::WordChar);
    view.set_accepts_tab(false);
    view.set_monospace(false);
    view.set_hexpand(true);
    view.set_vexpand(true);

    let pad = config.appearance.padding as i32;
    view.set_top_margin(pad);
    view.set_bottom_margin(pad);
    view.set_left_margin(pad);
    view.set_right_margin(pad);
    view.set_pixels_below_lines(theme::line_spacing_pixels(config));

    (view, buffer)
}

/// The buffer's full text.
pub fn text(buffer: &TextBuffer) -> String {
    let (start, end) = buffer.bounds();
    buffer.text(&start, &end, false).to_string()
}

/// Byte length of the buffer's text, without copying it.
pub fn text_len(buffer: &TextBuffer) -> usize {
    text(buffer).len()
}

/// Append `addition` using the blank-line separator.
///
/// The insertion happens against the buffer's *current* end, so it composes
/// correctly with whatever the human has typed in the meantime. Grouping it as
/// one user action keeps a single Ctrl+Z from splitting the message in half.
pub fn append(buffer: &TextBuffer, addition: &str) {
    let existing = text(buffer);
    if crate::state::append_replaces(&existing) {
        set_text(buffer, addition);
        return;
    }
    let separator = crate::state::append_separator(&existing);

    buffer.begin_user_action();
    let mut end = buffer.end_iter();
    if !separator.is_empty() {
        buffer.insert(&mut end, separator);
    }
    let mut end = buffer.end_iter();
    buffer.insert(&mut end, addition);
    buffer.end_user_action();
}

/// Replace the entire note.
///
/// GTK treats a wholesale replacement as an irreversible action and clears the
/// undo history itself, so this must not be wrapped in a user action — doing so
/// nests the two and GTK refuses the inner one.
pub fn set_text(buffer: &TextBuffer, content: &str) {
    buffer.set_text(content);
}

//! The graphical instance: window, authoritative state, and the command loop.
//!
//! Every mutation — whether it came from the keyboard or from an MCP client —
//! is applied here, on the GTK main thread. That is what makes appends
//! atomic against concurrent human editing: the IPC threads only hand work
//! over, they never touch the buffer.

use std::cell::RefCell;
use std::rc::Rc;
use std::time::Duration;

use gtk4::gdk;
use gtk4::gio;
use gtk4::prelude::*;
use gtk4::{
    Application, ApplicationWindow, CssProvider, EventControllerKey, GestureClick,
    PropagationPhase, ScrolledWindow, TextBuffer, TextView,
};

use crate::attention::Flasher;
use crate::config::Config;
use crate::ipc::{Request, Response};
use crate::server::Job;
use crate::state::{AttentionState, FlashPhase, Meta};
use crate::storage::Storage;
use crate::ui::{editor, theme};

pub const APP_ID: &str = "dev.local.Sticky";

struct App {
    config: Config,
    storage: Storage,
    buffer: TextBuffer,
    provider: CssProvider,
    meta: RefCell<Meta>,
    flasher: RefCell<Flasher>,
    save_source: RefCell<Option<glib::SourceId>>,
}

/// Run the graphical instance until the window is closed.
///
/// `jobs` carries IPC requests from the listener threads.
pub fn run(config: Config, storage: Storage, jobs: async_channel::Receiver<Job>) -> i32 {
    let app = Application::builder()
        .application_id(APP_ID)
        // Single-instance coordination is the IPC socket's job, not GApplication's.
        .flags(gio::ApplicationFlags::NON_UNIQUE)
        .build();

    app.connect_activate(move |gtk_app| {
        activate(gtk_app, config.clone(), storage.clone(), jobs.clone());
    });

    app.run_with_args::<&str>(&[]).into()
}

fn activate(
    gtk_app: &Application,
    config: Config,
    storage: Storage,
    jobs: async_channel::Receiver<Job>,
) {
    let loaded = storage.load();
    log::info!(
        "loaded state bytes={} attention={}",
        loaded.content.len(),
        loaded.meta.attention.as_str()
    );

    let (view, buffer) = editor::build(&config);
    // Loading the persisted note is not something the human should be able to
    // undo back past; set_text is irreversible, so the history starts clean.
    editor::set_text(&buffer, &loaded.content);

    let provider = CssProvider::new();
    provider.load_from_string(&theme::stylesheet(&config, FlashPhase::Normal));
    if let Some(display) = gdk::Display::default() {
        gtk4::style_context_add_provider_for_display(
            &display,
            &provider,
            gtk4::STYLE_PROVIDER_PRIORITY_APPLICATION,
        );
    } else {
        log::error!("no display: the note will render with default colours");
    }

    let app = Rc::new(App {
        flasher: RefCell::new(Flasher::new(config.attention.flash_interval_ms)),
        meta: RefCell::new(loaded.meta),
        save_source: RefCell::new(None),
        buffer: buffer.clone(),
        provider,
        storage,
        config: config.clone(),
    });

    // The note is the entire surface: no title bar, toolbar, menu or buttons.
    let scroller = ScrolledWindow::builder()
        .hscrollbar_policy(gtk4::PolicyType::Never)
        .vscrollbar_policy(gtk4::PolicyType::Automatic)
        .child(&view)
        .build();

    let window = ApplicationWindow::builder()
        .application(gtk_app)
        .default_width(config.window.width)
        .default_height(config.window.height)
        .decorated(false)
        .resizable(true)
        .child(&scroller)
        .build();
    window.add_css_class("sticky");
    window.set_title(Some("Sticky"));

    if config.window.always_on_top {
        // Wayland has no client-side stacking control; this is compositor
        // policy (e.g. a Hyprland windowrule on the "sticky" app id).
        log::info!(
            "window.always_on_top is set: under Wayland this must be a compositor rule for app id {APP_ID}"
        );
    }

    wire_autosave(&app);
    wire_acknowledgement(&app, &window);
    wire_shortcuts(&app, &window, &view);
    wire_close(&app, &window);
    spawn_command_loop(&app, &jobs);

    // A message left unacknowledged when the app last exited must keep asking.
    if app.meta.borrow().attention == AttentionState::AwaitingAcknowledgement {
        if config.attention.enabled {
            log::info!("resuming attention state from the previous session");
            start_flashing(&app);
        } else {
            log::info!("attention is disabled in configuration; not resuming flashing");
        }
    }

    window.present();
    view.grab_focus();
}

// ---------------------------------------------------------------------------
// Wiring
// ---------------------------------------------------------------------------

/// Persist shortly after editing stops, so there is no Save button.
fn wire_autosave(app: &Rc<App>) {
    let weak = Rc::downgrade(app);
    app.buffer.connect_changed(move |_| {
        let Some(app) = weak.upgrade() else { return };
        schedule_save(&app);
    });
}

fn schedule_save(app: &Rc<App>) {
    if let Some(id) = app.save_source.borrow_mut().take() {
        id.remove();
    }
    let delay = Duration::from_millis(app.config.storage.autosave_delay_ms as u64);
    let weak = Rc::downgrade(app);
    let id = glib::timeout_add_local_once(delay, move || {
        let Some(app) = weak.upgrade() else { return };
        *app.save_source.borrow_mut() = None;
        let _ = save_now(&app);
    });
    *app.save_source.borrow_mut() = Some(id);
}

fn save_now(app: &Rc<App>) -> Result<(), String> {
    let content = editor::text(&app.buffer);
    let meta = app.meta.borrow();
    let result = app.storage.save(&content, &meta);
    if let Err(e) = &result {
        // Degraded persistence: keep running, but say so.
        log::error!("{e}");
    }
    result
}

/// A primary click anywhere in the window acknowledges the note, and still does
/// its ordinary editor job — the gesture is on the window in the capture phase
/// and never claims the event, so it runs before the text view sees it and the
/// cursor is still placed where the human clicked.
///
/// Note that if the window is unfocused, most compositors consume the first
/// click to focus it and never deliver it to the application; the click that
/// acknowledges is then the next one. That is compositor policy, not something
/// the application can see.
fn wire_acknowledgement(app: &Rc<App>, window: &ApplicationWindow) {
    if !app.config.attention.acknowledge_on_primary_click {
        return;
    }
    let gesture = GestureClick::new();
    gesture.set_button(gdk::BUTTON_PRIMARY);
    gesture.set_propagation_phase(PropagationPhase::Capture);

    let weak = Rc::downgrade(app);
    gesture.connect_pressed(move |_, _, _, _| {
        let Some(app) = weak.upgrade() else { return };
        acknowledge(&app);
    });
    window.add_controller(gesture);
}

/// Application shortcuts. These are additions to normal text editing, chosen
/// so they do not shadow it: Ctrl+Z/C/X/V/A and friends stay GTK's.
fn wire_shortcuts(app: &Rc<App>, window: &ApplicationWindow, view: &TextView) {
    let keys = EventControllerKey::new();
    keys.set_propagation_phase(PropagationPhase::Capture);

    let weak = Rc::downgrade(app);
    keys.connect_key_pressed(move |_, key, _code, modifiers| {
        let Some(app) = weak.upgrade() else {
            return glib::Propagation::Proceed;
        };
        let ctrl_shift = modifiers.contains(gdk::ModifierType::CONTROL_MASK)
            && modifiers.contains(gdk::ModifierType::SHIFT_MASK);

        match key {
            gdk::Key::Escape => {
                if app.meta.borrow().attention == AttentionState::AwaitingAcknowledgement {
                    acknowledge(&app);
                    return glib::Propagation::Stop;
                }
                glib::Propagation::Proceed
            }
            gdk::Key::C | gdk::Key::c if ctrl_shift => {
                apply_clear(&app);
                glib::Propagation::Stop
            }
            gdk::Key::F | gdk::Key::f if ctrl_shift => {
                if app.meta.borrow().attention == AttentionState::AwaitingAcknowledgement {
                    stop_attention(&app, false);
                } else {
                    request_attention(&app);
                }
                glib::Propagation::Stop
            }
            _ => glib::Propagation::Proceed,
        }
    });
    // On the view so it sees keys before the text widget consumes them.
    view.add_controller(keys);
    let _ = window;
}

/// Closing persists content and acknowledgement state, then exits cleanly.
fn wire_close(app: &Rc<App>, window: &ApplicationWindow) {
    let weak = Rc::downgrade(app);
    window.connect_close_request(move |_| {
        if let Some(app) = weak.upgrade() {
            if let Some(id) = app.save_source.borrow_mut().take() {
                id.remove();
            }
            let _ = save_now(&app);
            app.flasher.borrow_mut().stop();
        }
        glib::Propagation::Proceed
    });
}

/// Drain IPC requests on the main context, where the state lives.
fn spawn_command_loop(app: &Rc<App>, jobs: &async_channel::Receiver<Job>) {
    let app = Rc::clone(app);
    let jobs = jobs.clone();
    glib::spawn_future_local(async move {
        while let Ok((req, reply)) = jobs.recv().await {
            let response = handle(&app, req);
            // A disconnected client is normal; nothing to do about it.
            let _ = reply.send(response);
        }
        log::info!("command loop finished");
    });
}

// ---------------------------------------------------------------------------
// Command handling — the single state owner
// ---------------------------------------------------------------------------

fn handle(app: &Rc<App>, req: Request) -> Response {
    match req {
        Request::Get => snapshot(app, true),
        Request::Status => snapshot(app, false),
        Request::Append { text, alert } => apply_append(app, &text, alert),
        Request::Set { text } => apply_set(app, &text),
        Request::Clear => {
            apply_clear(app);
            snapshot(app, false).with_persistence(save_now(app))
        }
        Request::Alert => {
            if !app.config.attention.enabled {
                let mut r = snapshot(app, false);
                r.warning = Some("attention_disabled".into());
                return r;
            }
            request_attention(app);
            snapshot(app, false).with_persistence(save_now(app))
        }
        Request::StopAlert => {
            stop_attention(app, false);
            snapshot(app, false).with_persistence(save_now(app))
        }
    }
}

fn snapshot(app: &Rc<App>, include_content: bool) -> Response {
    let content = editor::text(&app.buffer);
    let meta = app.meta.borrow();
    let len = content.len();
    if include_content {
        Response::snapshot(&meta, Some(&content), len)
    } else {
        Response::snapshot(&meta, None, len)
    }
}

fn apply_append(app: &Rc<App>, text: &str, alert: bool) -> Response {
    let limits = &app.config.limits;
    if text.len() > limits.max_append_bytes {
        return Response::too_large(
            "append_too_large",
            format!("append of {} bytes exceeds the limit", text.len()),
            limits.max_append_bytes,
        );
    }
    let existing = editor::text(&app.buffer);
    let projected = crate::state::append(&existing, text).len();
    if projected > limits.max_note_bytes {
        return Response::too_large(
            "note_too_large",
            format!("the note would grow to {projected} bytes"),
            limits.max_note_bytes,
        );
    }

    // Applied against the buffer's current end, not a stale copy.
    editor::append(&app.buffer, text);

    let alerting = alert && app.config.attention.enabled;
    let id = app.meta.borrow_mut().record_message(alerting);
    if alerting {
        request_attention(app);
    }

    let mut response = snapshot(app, false)
        .with_message_id(id)
        .with_persistence(save_now(app));
    if alert && !app.config.attention.enabled {
        response.warning = Some("attention_disabled".into());
    }
    response
}

fn apply_set(app: &Rc<App>, text: &str) -> Response {
    let limits = &app.config.limits;
    if text.len() > limits.max_note_bytes {
        return Response::too_large(
            "note_too_large",
            format!("replacement of {} bytes exceeds the limit", text.len()),
            limits.max_note_bytes,
        );
    }
    editor::set_text(&app.buffer, text);
    app.meta.borrow_mut().touch();
    snapshot(app, false).with_persistence(save_now(app))
}

fn apply_clear(app: &Rc<App>) {
    editor::set_text(&app.buffer, "");
    app.meta.borrow_mut().clear();
    app.flasher.borrow_mut().stop();
    repaint(app, FlashPhase::Normal);
}

// ---------------------------------------------------------------------------
// Attention
// ---------------------------------------------------------------------------

fn request_attention(app: &Rc<App>) {
    if !app.config.attention.enabled {
        return;
    }
    app.meta.borrow_mut().request_attention();
    start_flashing(app);
}

fn start_flashing(app: &Rc<App>) {
    let weak = Rc::downgrade(app);
    app.flasher.borrow_mut().start(move |phase| {
        if let Some(app) = weak.upgrade() {
            repaint(&app, phase);
        }
    });
}

/// Stop flashing. `by_human` records an acknowledgement; the programmatic
/// `sticky_stop_alert` does not.
fn stop_attention(app: &Rc<App>, by_human: bool) {
    app.flasher.borrow_mut().stop();
    repaint(app, FlashPhase::Normal);
    app.meta.borrow_mut().stop_attention(by_human);
}

fn acknowledge(app: &Rc<App>) {
    if app.meta.borrow().attention != AttentionState::AwaitingAcknowledgement {
        return;
    }
    log::info!("note acknowledged");
    stop_attention(app, true);
    let _ = save_now(app);
}

fn repaint(app: &Rc<App>, phase: FlashPhase) {
    app.provider
        .load_from_string(&theme::stylesheet(&app.config, phase));
}

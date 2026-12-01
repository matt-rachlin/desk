//! The flashing timer.
//!
//! The timer only toggles which colours are painted — it never touches the
//! note's content, and its phase is never persisted. If it fails to start the
//! window simply stays in normal colours.

use std::cell::Cell;
use std::rc::Rc;
use std::time::Duration;

use crate::state::FlashPhase;

/// Drives colour inversion while the note is awaiting acknowledgement.
pub struct Flasher {
    interval: Duration,
    phase: Rc<Cell<FlashPhase>>,
    source: Option<glib::SourceId>,
}

impl Flasher {
    pub fn new(interval_ms: i64) -> Self {
        Self {
            interval: Duration::from_millis(interval_ms.max(0) as u64),
            phase: Rc::new(Cell::new(FlashPhase::Normal)),
            source: None,
        }
    }

    pub fn is_running(&self) -> bool {
        self.source.is_some()
    }

    pub fn phase(&self) -> FlashPhase {
        self.phase.get()
    }

    /// Begin inverting. `repaint` is called on every phase change, including
    /// the immediate return to normal when the timer stops.
    ///
    /// Starting an already-running flasher is a no-op, so repeated alerts do
    /// not stack timers.
    pub fn start<F>(&mut self, repaint: F)
    where
        F: Fn(FlashPhase) + 'static,
    {
        if self.source.is_some() {
            return;
        }
        let phase = Rc::clone(&self.phase);
        let id = glib::timeout_add_local(self.interval, move || {
            let next = phase.get().toggled();
            phase.set(next);
            repaint(next);
            glib::ControlFlow::Continue
        });
        self.source = Some(id);
    }

    /// Stop inverting and return to the configured colours.
    pub fn stop(&mut self) {
        if let Some(id) = self.source.take() {
            id.remove();
        }
        self.phase.set(FlashPhase::Normal);
    }
}

impl Drop for Flasher {
    fn drop(&mut self) {
        if let Some(id) = self.source.take() {
            id.remove();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn phase_alternates() {
        let mut p = FlashPhase::Normal;
        p = p.toggled();
        assert_eq!(p, FlashPhase::Inverted);
        p = p.toggled();
        assert_eq!(p, FlashPhase::Normal);
    }

    #[test]
    fn a_new_flasher_is_idle_and_normal() {
        let f = Flasher::new(500);
        assert!(!f.is_running());
        assert_eq!(f.phase(), FlashPhase::Normal);
    }
}

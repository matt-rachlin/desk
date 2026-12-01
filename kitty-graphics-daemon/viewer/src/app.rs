use std::path::PathBuf;
use std::process::Command;
use std::sync::mpsc;
use std::time::Instant;

use ratatui::widgets::ListState;

use crate::types::ImageEntry;
use crate::watcher::WatchEvent;

pub struct App {
    pub entries: Vec<ImageEntry>,
    pub list_state: ListState,
    pub should_quit: bool,
    pub watch_rx: mpsc::Receiver<WatchEvent>,
    pub zoom_level: f32,
    /// Pan offset in terminal cells from the default centered position.
    pub pan_offset: (f64, f64),
    pub hovered_sidebar: Option<usize>,
    pub status_msg: Option<(String, Instant)>,
}

impl App {
    pub fn new(image_dir: PathBuf, watch_rx: mpsc::Receiver<WatchEvent>) -> Self {
        let mut entries = Self::scan_existing(&image_dir);
        entries.sort_by_key(|e| e.timestamp_ms);

        let mut list_state = ListState::default();
        if !entries.is_empty() {
            list_state.select(Some(entries.len() - 1));
        }

        Self {
            entries,
            list_state,
            should_quit: false,
            watch_rx,
            zoom_level: 1.0,
            pan_offset: (0.0, 0.0),
            hovered_sidebar: None,
            status_msg: None,
        }
    }

    fn scan_existing(dir: &PathBuf) -> Vec<ImageEntry> {
        let Ok(read_dir) = std::fs::read_dir(dir) else {
            return Vec::new();
        };
        read_dir
            .filter_map(|e| e.ok())
            .filter(|e| {
                e.path()
                    .extension()
                    .is_some_and(|ext| ext == "png" || ext == "jpg" || ext == "jpeg")
            })
            .filter_map(|e| ImageEntry::from_path(e.path()))
            .collect()
    }

    pub fn poll_watch_events(&mut self) {
        while let Ok(event) = self.watch_rx.try_recv() {
            match event {
                WatchEvent::Created(path) => {
                    if let Some(entry) = ImageEntry::from_path(path) {
                        self.entries.push(entry);
                        self.entries.sort_by_key(|e| e.timestamp_ms);
                        self.list_state.select(Some(self.entries.len() - 1));
                    }
                }
                WatchEvent::Removed(path) => {
                    let was_selected = self.selected_index();
                    self.entries.retain(|e| e.path != path);
                    if self.entries.is_empty() {
                        self.list_state.select(None);
                    } else if let Some(idx) = was_selected {
                        let new_idx = idx.min(self.entries.len() - 1);
                        self.list_state.select(Some(new_idx));
                    }
                }
            }
        }
    }

    pub fn selected_index(&self) -> Option<usize> {
        self.list_state.selected()
    }

    pub fn selected_entry(&self) -> Option<&ImageEntry> {
        self.list_state.selected().and_then(|i| self.entries.get(i))
    }

    pub fn select_next(&mut self) {
        if self.entries.is_empty() {
            return;
        }
        let i = match self.list_state.selected() {
            Some(i) => (i + 1).min(self.entries.len() - 1),
            None => 0,
        };
        self.list_state.select(Some(i));
    }

    pub fn select_previous(&mut self) {
        if self.entries.is_empty() {
            return;
        }
        let i = match self.list_state.selected() {
            Some(i) => i.saturating_sub(1),
            None => 0,
        };
        self.list_state.select(Some(i));
    }

    pub fn select_newest(&mut self) {
        if !self.entries.is_empty() {
            self.list_state.select(Some(self.entries.len() - 1));
        }
    }

    pub fn select_oldest(&mut self) {
        if !self.entries.is_empty() {
            self.list_state.select(Some(0));
        }
    }

    pub fn zoom_in(&mut self) {
        self.zoom_level = (self.zoom_level * 1.2).min(10.0);
    }

    pub fn zoom_out(&mut self) {
        self.zoom_level = (self.zoom_level / 1.2).max(0.25);
    }

    pub fn reset_zoom(&mut self) {
        self.zoom_level = 1.0;
        self.pan_offset = (0.0, 0.0);
    }

    pub fn sidebar_index_at(&self, mouse_row: u16, sidebar_y: u16, sidebar_h: u16) -> Option<usize> {
        if mouse_row <= sidebar_y || mouse_row >= sidebar_y + sidebar_h - 1 {
            return None;
        }
        let row_in_list = (mouse_row - sidebar_y - 1) as usize;
        let index = self.list_state.offset() + row_in_list;
        if index < self.entries.len() {
            Some(index)
        } else {
            None
        }
    }

    pub fn copy_image_to_clipboard(&mut self) -> Result<(), String> {
        let entry = self.selected_entry().ok_or("No image selected")?;
        let status = Command::new("wl-copy")
            .arg("--type")
            .arg("image/png")
            .stdin(std::fs::File::open(&entry.path).map_err(|e| e.to_string())?)
            .status()
            .map_err(|e| e.to_string())?;
        if status.success() {
            self.status_msg = Some(("Copied.".to_string(), Instant::now()));
            Ok(())
        } else {
            Err(format!("wl-copy exited with {}", status))
        }
    }

    pub fn clear_expired_status(&mut self) {
        if let Some((_, when)) = &self.status_msg {
            if when.elapsed().as_secs() >= 2 {
                self.status_msg = None;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn make_rx() -> mpsc::Receiver<WatchEvent> {
        let (_tx, rx) = mpsc::channel();
        rx
    }

    #[test]
    fn test_empty_app() {
        let dir = PathBuf::from("/tmp/nonexistent-kgd-test");
        let app = App::new(dir, make_rx());
        assert!(app.entries.is_empty());
        assert!(app.selected_entry().is_none());
    }

    #[test]
    fn test_select_navigation() {
        let dir = PathBuf::from("/tmp/nonexistent-kgd-test");
        let mut app = App::new(dir, make_rx());

        app.entries.push(ImageEntry {
            path: PathBuf::from("/tmp/0000000000001-first.png"),
            label: "first".to_string(),
            timestamp_ms: 1,
            display_time: "00:00".to_string(),
        });
        app.entries.push(ImageEntry {
            path: PathBuf::from("/tmp/0000000000002-second.png"),
            label: "second".to_string(),
            timestamp_ms: 2,
            display_time: "00:00".to_string(),
        });
        app.list_state.select(Some(1));

        app.select_previous();
        assert_eq!(app.selected_index(), Some(0));

        app.select_previous();
        assert_eq!(app.selected_index(), Some(0));

        app.select_next();
        assert_eq!(app.selected_index(), Some(1));

        app.select_oldest();
        assert_eq!(app.selected_index(), Some(0));

        app.select_newest();
        assert_eq!(app.selected_index(), Some(1));
    }

    #[test]
    fn test_reset_zoom_clears_pan() {
        let dir = PathBuf::from("/tmp/nonexistent-kgd-test");
        let mut app = App::new(dir, make_rx());
        app.zoom_level = 2.0;
        app.pan_offset = (10.0, -5.0);
        app.reset_zoom();
        assert_eq!(app.zoom_level, 1.0);
        assert_eq!(app.pan_offset, (0.0, 0.0));
    }

    #[test]
    fn test_sidebar_index_at() {
        let dir = PathBuf::from("/tmp/nonexistent-kgd-test");
        let mut app = App::new(dir, make_rx());
        app.entries.push(ImageEntry {
            path: PathBuf::from("/tmp/0000000000001-first.png"),
            label: "first".to_string(),
            timestamp_ms: 1,
            display_time: "00:00".to_string(),
        });
        app.entries.push(ImageEntry {
            path: PathBuf::from("/tmp/0000000000002-second.png"),
            label: "second".to_string(),
            timestamp_ms: 2,
            display_time: "00:00".to_string(),
        });

        assert_eq!(app.sidebar_index_at(0, 0, 20), None);
        assert_eq!(app.sidebar_index_at(1, 0, 20), Some(0));
        assert_eq!(app.sidebar_index_at(2, 0, 20), Some(1));
        assert_eq!(app.sidebar_index_at(3, 0, 20), None);
        assert_eq!(app.sidebar_index_at(19, 0, 20), None);
    }
}

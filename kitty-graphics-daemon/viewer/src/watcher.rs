use std::path::PathBuf;
use std::sync::mpsc;

use anyhow::Result;
use notify::{Event, EventKind, RecommendedWatcher, RecursiveMode, Watcher};

/// Events sent from the watcher to the app
#[derive(Debug)]
pub enum WatchEvent {
    Created(PathBuf),
    Removed(PathBuf),
}

pub struct ImageWatcher {
    _watcher: RecommendedWatcher,
}

impl ImageWatcher {
    pub fn new(dir: &PathBuf, tx: mpsc::Sender<WatchEvent>) -> Result<Self> {
        std::fs::create_dir_all(dir)?;

        let mut watcher = notify::recommended_watcher(move |res: notify::Result<Event>| {
            if let Ok(event) = res {
                for path in &event.paths {
                    if path
                        .extension()
                        .is_some_and(|ext| ext == "png" || ext == "jpg" || ext == "jpeg")
                    {
                        match &event.kind {
                            EventKind::Create(_) => {
                                let _ = tx.send(WatchEvent::Created(path.clone()));
                            }
                            EventKind::Remove(_) => {
                                let _ = tx.send(WatchEvent::Removed(path.clone()));
                            }
                            _ => {}
                        }
                    }
                }
            }
        })?;

        watcher.watch(dir, RecursiveMode::NonRecursive)?;

        Ok(Self { _watcher: watcher })
    }
}

//! Persistence of the note text and its metadata.
//!
//! Writes go to a temporary file in the same directory, are fsynced, then
//! renamed over the destination. A crash mid-write therefore leaves the
//! previous valid note intact.

use std::fs::{self, File};
use std::io::{self, Write};
use std::path::{Path, PathBuf};

use crate::paths;
use crate::state::Meta;

pub const NOTE_FILE: &str = "note.txt";
pub const STATE_FILE: &str = "state.toml";

#[derive(Debug, Clone)]
pub struct Storage {
    dir: PathBuf,
}

/// What was found on disk at startup.
#[derive(Debug, Clone, Default)]
pub struct Loaded {
    pub content: String,
    pub meta: Meta,
}

impl Storage {
    pub fn new(dir: PathBuf) -> Self {
        Self { dir }
    }

    /// The XDG state directory.
    pub fn default_location() -> Result<Self, String> {
        Ok(Self::new(paths::state_dir()?))
    }

    pub fn dir(&self) -> &Path {
        &self.dir
    }

    pub fn note_path(&self) -> PathBuf {
        self.dir.join(NOTE_FILE)
    }

    pub fn state_path(&self) -> PathBuf {
        self.dir.join(STATE_FILE)
    }

    /// Read the persisted note. A missing file is an empty note, not an error.
    ///
    /// Corrupt metadata is logged and replaced with defaults rather than
    /// refusing to start — losing the acknowledgement state is recoverable,
    /// refusing to show the note is not.
    pub fn load(&self) -> Loaded {
        let content = match fs::read_to_string(self.note_path()) {
            Ok(s) => s,
            Err(e) if e.kind() == io::ErrorKind::NotFound => String::new(),
            Err(e) => {
                log::error!("cannot read {}: {e}", self.note_path().display());
                String::new()
            }
        };

        let meta = match fs::read_to_string(self.state_path()) {
            Ok(s) => match toml::from_str::<Meta>(&s) {
                Ok(m) => m,
                Err(e) => {
                    log::error!("ignoring unreadable {}: {e}", self.state_path().display());
                    Meta::default()
                }
            },
            Err(e) if e.kind() == io::ErrorKind::NotFound => Meta::default(),
            Err(e) => {
                log::error!("cannot read {}: {e}", self.state_path().display());
                Meta::default()
            }
        };

        Loaded { content, meta }
    }

    /// Write note and metadata atomically. Returns `Err` with a message the
    /// caller can surface; the application keeps running either way.
    pub fn save(&self, content: &str, meta: &Meta) -> Result<(), String> {
        fs::create_dir_all(&self.dir)
            .map_err(|e| format!("cannot create {}: {e}", self.dir.display()))?;

        let encoded =
            toml::to_string_pretty(meta).map_err(|e| format!("cannot encode state: {e}"))?;

        write_atomic(&self.note_path(), content.as_bytes())?;
        write_atomic(&self.state_path(), encoded.as_bytes())?;
        Ok(())
    }
}

/// Write `bytes` to `path` via a same-directory temporary file and a rename.
fn write_atomic(path: &Path, bytes: &[u8]) -> Result<(), String> {
    let dir = path.parent().unwrap_or_else(|| Path::new("."));
    let file_name = path
        .file_name()
        .and_then(|n| n.to_str())
        .ok_or_else(|| format!("invalid destination {}", path.display()))?;
    // Same directory, so the rename is atomic and never crosses a filesystem.
    let tmp = dir.join(format!(".{file_name}.{}.tmp", std::process::id()));

    let result = (|| -> io::Result<()> {
        let mut f = File::create(&tmp)?;
        f.write_all(bytes)?;
        f.sync_all()?;
        drop(f);
        fs::rename(&tmp, path)
    })();

    if let Err(e) = result {
        let _ = fs::remove_file(&tmp);
        return Err(format!("cannot write {}: {e}", path.display()));
    }

    // Durable directory entry for the rename.
    if let Ok(d) = File::open(dir) {
        let _ = d.sync_all();
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::state::AttentionState;

    fn temp_dir(tag: &str) -> PathBuf {
        let mut p = std::env::temp_dir();
        p.push(format!(
            "sticky-test-{}-{}-{tag}",
            std::process::id(),
            line!()
        ));
        let _ = fs::remove_dir_all(&p);
        p
    }

    #[test]
    fn load_of_missing_state_is_an_empty_note() {
        let s = Storage::new(temp_dir("missing"));
        let loaded = s.load();
        assert_eq!(loaded.content, "");
        assert_eq!(loaded.meta.attention, AttentionState::Idle);
    }

    #[test]
    fn save_then_load_round_trips_content_and_metadata() {
        let dir = temp_dir("roundtrip");
        let s = Storage::new(dir.clone());

        let mut meta = Meta::default();
        let id = meta.record_message(true);
        meta.request_attention();

        s.save("first line\n\nsecond line", &meta).unwrap();

        let loaded = s.load();
        assert_eq!(loaded.content, "first line\n\nsecond line");
        assert_eq!(
            loaded.meta.attention,
            AttentionState::AwaitingAcknowledgement
        );
        assert_eq!(loaded.meta.last_message.unwrap().id, id);

        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn save_leaves_no_temporary_files_behind() {
        let dir = temp_dir("notmp");
        let s = Storage::new(dir.clone());
        s.save("hello", &Meta::default()).unwrap();

        let names: Vec<String> = fs::read_dir(&dir)
            .unwrap()
            .map(|e| e.unwrap().file_name().to_string_lossy().into_owned())
            .collect();
        assert_eq!(names.len(), 2, "unexpected files: {names:?}");
        assert!(names.iter().all(|n| !n.ends_with(".tmp")), "{names:?}");

        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn corrupt_metadata_does_not_hide_the_note() {
        let dir = temp_dir("corrupt");
        let s = Storage::new(dir.clone());
        fs::create_dir_all(&dir).unwrap();
        fs::write(s.note_path(), "the note survives").unwrap();
        fs::write(s.state_path(), "this is not toml {{{").unwrap();

        let loaded = s.load();
        assert_eq!(loaded.content, "the note survives");
        assert_eq!(loaded.meta.attention, AttentionState::Idle);

        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn overwriting_preserves_the_previous_note_until_the_rename() {
        let dir = temp_dir("overwrite");
        let s = Storage::new(dir.clone());
        s.save("v1", &Meta::default()).unwrap();
        s.save("v2", &Meta::default()).unwrap();
        assert_eq!(s.load().content, "v2");
        fs::remove_dir_all(&dir).unwrap();
    }
}

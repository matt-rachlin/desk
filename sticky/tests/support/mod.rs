//! Shared helpers: isolated XDG directories so tests never touch the real note.

#![allow(dead_code)]

use std::path::PathBuf;

pub struct Sandbox {
    pub root: PathBuf,
}

impl Sandbox {
    pub fn new(tag: &str) -> Self {
        let mut root = std::env::temp_dir();
        root.push(format!(
            "sticky-it-{}-{}-{tag}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(root.join("config")).unwrap();
        std::fs::create_dir_all(root.join("state")).unwrap();
        std::fs::create_dir_all(root.join("run")).unwrap();
        Self { root }
    }

    pub fn config_home(&self) -> PathBuf {
        self.root.join("config")
    }

    pub fn state_home(&self) -> PathBuf {
        self.root.join("state")
    }

    pub fn runtime_dir(&self) -> PathBuf {
        self.root.join("run")
    }

    pub fn config_file(&self) -> PathBuf {
        self.config_home().join("sticky").join("config.toml")
    }

    pub fn state_dir(&self) -> PathBuf {
        self.state_home().join("sticky")
    }

    pub fn socket(&self) -> PathBuf {
        self.runtime_dir().join("sticky.sock")
    }

    /// Write a config file for this sandbox.
    pub fn write_config(&self, body: &str) {
        let dir = self.config_home().join("sticky");
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("config.toml"), body).unwrap();
    }
}

impl Drop for Sandbox {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.root);
    }
}

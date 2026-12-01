//! XDG base-directory resolution.
//!
//! Deliberately dependency-free: the rules are short and the crates that
//! implement them pull in more than this application needs.

use std::env;
use std::path::PathBuf;

fn home() -> Result<PathBuf, String> {
    env::var_os("HOME")
        .filter(|h| !h.is_empty())
        .map(PathBuf::from)
        .ok_or_else(|| "HOME is not set".to_string())
}

/// `$XDG_<VAR>` if it is set to an absolute path, else `$HOME/<fallback>`.
fn xdg_dir(var: &str, fallback: &str) -> Result<PathBuf, String> {
    if let Some(v) = env::var_os(var) {
        let p = PathBuf::from(&v);
        if p.is_absolute() {
            return Ok(p);
        }
    }
    Ok(home()?.join(fallback))
}

/// `$XDG_CONFIG_HOME/sticky` (fallback `~/.config/sticky`).
pub fn config_dir() -> Result<PathBuf, String> {
    Ok(xdg_dir("XDG_CONFIG_HOME", ".config")?.join("sticky"))
}

/// `$XDG_CONFIG_HOME/sticky/config.toml`.
pub fn config_file() -> Result<PathBuf, String> {
    Ok(config_dir()?.join("config.toml"))
}

/// `$XDG_STATE_HOME/sticky` (fallback `~/.local/state/sticky`).
pub fn state_dir() -> Result<PathBuf, String> {
    Ok(xdg_dir("XDG_STATE_HOME", ".local/state")?.join("sticky"))
}

/// The IPC socket the GUI listens on and the MCP bridge connects to.
///
/// `$XDG_RUNTIME_DIR/sticky.sock` when the runtime dir exists, else a path
/// under the state directory so the application still works on systems
/// without a per-user runtime directory.
pub fn socket_path() -> Result<PathBuf, String> {
    if let Some(v) = env::var_os("XDG_RUNTIME_DIR") {
        let p = PathBuf::from(&v);
        if p.is_absolute() {
            return Ok(p.join("sticky.sock"));
        }
    }
    Ok(state_dir()?.join("sticky.sock"))
}

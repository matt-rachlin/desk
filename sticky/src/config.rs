//! Configuration loading and validation.
//!
//! Absent values fall back to defaults. Values that are present but invalid
//! are a hard startup error — the application never silently substitutes a
//! default for something the user explicitly wrote.

use std::fmt;
use std::fs;
use std::path::Path;

use serde::{Deserialize, Serialize};

use crate::paths;

pub const DEFAULT_CONFIG: &str = include_str!("../config/default.toml");

#[derive(Debug)]
pub enum ConfigError {
    Read {
        path: String,
        source: std::io::Error,
    },
    Write {
        path: String,
        source: std::io::Error,
    },
    Parse {
        path: String,
        message: String,
    },
    Invalid {
        field: &'static str,
        message: String,
    },
    Path(String),
}

impl fmt::Display for ConfigError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Read { path, source } => write!(f, "cannot read {path}: {source}"),
            Self::Write { path, source } => write!(f, "cannot write {path}: {source}"),
            Self::Parse { path, message } => write!(f, "invalid configuration\n{path}: {message}"),
            Self::Invalid { field, message } => {
                write!(f, "invalid configuration\n{field} {message}")
            }
            Self::Path(m) => write!(f, "{m}"),
        }
    }
}

impl std::error::Error for ConfigError {}

// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Config {
    #[serde(default)]
    pub window: Window,
    #[serde(default)]
    pub appearance: Appearance,
    #[serde(default)]
    pub attention: Attention,
    #[serde(default)]
    pub storage: Storage,
    #[serde(default)]
    pub mcp: Mcp,
    #[serde(default)]
    pub limits: Limits,
}

impl Default for Config {
    fn default() -> Self {
        Self {
            window: Window::default(),
            appearance: Appearance::default(),
            attention: Attention::default(),
            storage: Storage::default(),
            mcp: Mcp::default(),
            limits: Limits::default(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Window {
    #[serde(default = "d_width")]
    pub width: i32,
    #[serde(default = "d_height")]
    pub height: i32,
    #[serde(default)]
    pub always_on_top: bool,
}

fn d_width() -> i32 {
    420
}
fn d_height() -> i32 {
    300
}

impl Default for Window {
    fn default() -> Self {
        Self {
            width: d_width(),
            height: d_height(),
            always_on_top: false,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Appearance {
    #[serde(default = "d_background")]
    pub background: String,
    #[serde(default = "d_foreground")]
    pub foreground: String,
    #[serde(default = "d_font_family")]
    pub font_family: String,
    #[serde(default = "d_font_size")]
    pub font_size: u32,
    #[serde(default = "d_padding")]
    pub padding: u32,
    #[serde(default = "d_line_spacing")]
    pub line_spacing: f32,
}

fn d_background() -> String {
    "#D4B013".into()
}
fn d_foreground() -> String {
    "#000000".into()
}
fn d_font_family() -> String {
    "system".into()
}
fn d_font_size() -> u32 {
    16
}
fn d_padding() -> u32 {
    18
}
fn d_line_spacing() -> f32 {
    1.15
}

impl Default for Appearance {
    fn default() -> Self {
        Self {
            background: d_background(),
            foreground: d_foreground(),
            font_family: d_font_family(),
            font_size: d_font_size(),
            padding: d_padding(),
            line_spacing: d_line_spacing(),
        }
    }
}

// f32 has no Eq; compare the bit pattern so the struct can derive Eq for tests.
impl Eq for Appearance {}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Attention {
    #[serde(default = "d_true")]
    pub enabled: bool,
    #[serde(default = "d_flash_interval")]
    pub flash_interval_ms: i64,
    #[serde(default = "d_true")]
    pub acknowledge_on_primary_click: bool,
}

fn d_true() -> bool {
    true
}
fn d_flash_interval() -> i64 {
    500
}

impl Default for Attention {
    fn default() -> Self {
        Self {
            enabled: true,
            flash_interval_ms: d_flash_interval(),
            acknowledge_on_primary_click: true,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Storage {
    #[serde(default = "d_autosave")]
    pub autosave_delay_ms: i64,
}

fn d_autosave() -> i64 {
    300
}

impl Default for Storage {
    fn default() -> Self {
        Self {
            autosave_delay_ms: d_autosave(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Mcp {
    #[serde(default = "d_true")]
    pub enabled: bool,
    #[serde(default = "d_transport")]
    pub transport: String,
    #[serde(default = "d_true")]
    pub auto_start_gui: bool,
}

fn d_transport() -> String {
    "stdio".into()
}

impl Default for Mcp {
    fn default() -> Self {
        Self {
            enabled: true,
            transport: d_transport(),
            auto_start_gui: true,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Limits {
    #[serde(default = "d_max_append")]
    pub max_append_bytes: usize,
    #[serde(default = "d_max_note")]
    pub max_note_bytes: usize,
}

fn d_max_append() -> usize {
    64 * 1024
}
fn d_max_note() -> usize {
    1024 * 1024
}

impl Default for Limits {
    fn default() -> Self {
        Self {
            max_append_bytes: d_max_append(),
            max_note_bytes: d_max_note(),
        }
    }
}

// ---------------------------------------------------------------------------

/// An `#RGB` or `#RRGGBB` colour, kept in normalised `#rrggbb` form.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Rgb {
    pub r: u8,
    pub g: u8,
    pub b: u8,
}

impl Rgb {
    pub fn parse(s: &str) -> Result<Self, String> {
        let hex = s.strip_prefix('#').ok_or_else(|| {
            format!("must be a hexadecimal RGB value such as \"#D4B013\" (got {s:?})")
        })?;
        let bytes = match hex.len() {
            3 => {
                let mut out = [0u8; 3];
                for (i, c) in hex.chars().enumerate() {
                    let v = c
                        .to_digit(16)
                        .ok_or_else(|| format!("contains a non-hexadecimal digit (got {s:?})"))?
                        as u8;
                    out[i] = v * 17; // 0xF -> 0xFF
                }
                out
            }
            6 => {
                let mut out = [0u8; 3];
                for i in 0..3 {
                    out[i] = u8::from_str_radix(&hex[i * 2..i * 2 + 2], 16)
                        .map_err(|_| format!("contains a non-hexadecimal digit (got {s:?})"))?;
                }
                out
            }
            _ => {
                return Err(format!(
                    "must be 3 or 6 hexadecimal digits such as \"#D4B013\" (got {s:?})"
                ))
            }
        };
        Ok(Self {
            r: bytes[0],
            g: bytes[1],
            b: bytes[2],
        })
    }

    pub fn to_css(self) -> String {
        format!("#{:02x}{:02x}{:02x}", self.r, self.g, self.b)
    }
}

/// Config values that have been parsed past their textual form.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Colors {
    pub background: Rgb,
    pub foreground: Rgb,
}

impl Config {
    /// Load from `path`, creating it from the bundled default when absent.
    pub fn load_or_create(path: &Path) -> Result<Self, ConfigError> {
        match fs::read_to_string(path) {
            Ok(text) => Self::parse(&text, &path.display().to_string()),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
                if let Some(parent) = path.parent() {
                    fs::create_dir_all(parent).map_err(|source| ConfigError::Write {
                        path: parent.display().to_string(),
                        source,
                    })?;
                }
                fs::write(path, DEFAULT_CONFIG).map_err(|source| ConfigError::Write {
                    path: path.display().to_string(),
                    source,
                })?;
                log::info!("wrote default configuration to {}", path.display());
                Self::parse(DEFAULT_CONFIG, &path.display().to_string())
            }
            Err(source) => Err(ConfigError::Read {
                path: path.display().to_string(),
                source,
            }),
        }
    }

    /// Load from the XDG location.
    pub fn load_default() -> Result<Self, ConfigError> {
        let path = paths::config_file().map_err(ConfigError::Path)?;
        Self::load_or_create(&path)
    }

    pub fn parse(text: &str, origin: &str) -> Result<Self, ConfigError> {
        let cfg: Self = toml::from_str(text).map_err(|e| ConfigError::Parse {
            path: origin.to_string(),
            message: e.message().to_string(),
        })?;
        cfg.validate()?;
        Ok(cfg)
    }

    pub fn validate(&self) -> Result<(), ConfigError> {
        let inv = |field, message: String| ConfigError::Invalid { field, message };

        if self.window.width < 80 {
            return Err(inv("window.width", "must be >= 80".into()));
        }
        if self.window.height < 60 {
            return Err(inv("window.height", "must be >= 60".into()));
        }
        Rgb::parse(&self.appearance.background).map_err(|m| inv("appearance.background", m))?;
        Rgb::parse(&self.appearance.foreground).map_err(|m| inv("appearance.foreground", m))?;
        if self.appearance.font_size < 6 || self.appearance.font_size > 96 {
            return Err(inv(
                "appearance.font_size",
                "must be between 6 and 96".into(),
            ));
        }
        if self.appearance.padding > 200 {
            return Err(inv("appearance.padding", "must be <= 200".into()));
        }
        if !(0.5..=4.0).contains(&self.appearance.line_spacing) {
            return Err(inv(
                "appearance.line_spacing",
                "must be between 0.5 and 4.0".into(),
            ));
        }
        if self.attention.flash_interval_ms < 100 {
            return Err(inv("attention.flash_interval_ms", "must be >= 100".into()));
        }
        if self.storage.autosave_delay_ms < 0 || self.storage.autosave_delay_ms > 60_000 {
            return Err(inv(
                "storage.autosave_delay_ms",
                "must be between 0 and 60000".into(),
            ));
        }
        if self.mcp.transport != "stdio" {
            return Err(inv(
                "mcp.transport",
                format!("must be \"stdio\" (got {:?})", self.mcp.transport),
            ));
        }
        if self.limits.max_append_bytes == 0 {
            return Err(inv("limits.max_append_bytes", "must be > 0".into()));
        }
        if self.limits.max_note_bytes < self.limits.max_append_bytes {
            return Err(inv(
                "limits.max_note_bytes",
                "must be >= limits.max_append_bytes".into(),
            ));
        }
        Ok(())
    }

    pub fn colors(&self) -> Colors {
        // validate() has already proven both parse.
        Colors {
            background: Rgb::parse(&self.appearance.background).expect("validated"),
            foreground: Rgb::parse(&self.appearance.foreground).expect("validated"),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bundled_default_is_valid_and_matches_struct_defaults() {
        let cfg = Config::parse(DEFAULT_CONFIG, "default.toml").expect("default config parses");
        assert_eq!(cfg, Config::default());
    }

    #[test]
    fn absent_sections_fall_back_to_defaults() {
        let cfg = Config::parse("", "empty").unwrap();
        assert_eq!(cfg, Config::default());
    }

    #[test]
    fn negative_flash_interval_is_rejected() {
        let err = Config::parse("[attention]\nflash_interval_ms = -20\n", "t").unwrap_err();
        let msg = err.to_string();
        assert!(msg.contains("attention.flash_interval_ms"), "{msg}");
        assert!(msg.contains("must be >= 100"), "{msg}");
    }

    #[test]
    fn malformed_color_is_rejected_not_defaulted() {
        let err = Config::parse("[appearance]\nbackground = \"not-a-color\"\n", "t").unwrap_err();
        assert!(err.to_string().contains("appearance.background"));
    }

    #[test]
    fn unknown_key_is_rejected() {
        let err = Config::parse("[window]\nwidht = 10\n", "t").unwrap_err();
        assert!(matches!(err, ConfigError::Parse { .. }));
    }

    #[test]
    fn rgb_parses_both_forms() {
        assert_eq!(
            Rgb::parse("#D4B013").unwrap(),
            Rgb {
                r: 0xD4,
                g: 0xB0,
                b: 0x13
            }
        );
        assert_eq!(
            Rgb::parse("#fff").unwrap(),
            Rgb {
                r: 255,
                g: 255,
                b: 255
            }
        );
        assert_eq!(Rgb::parse("#000000").unwrap().to_css(), "#000000");
        assert!(Rgb::parse("D4B013").is_err());
        assert!(Rgb::parse("#12345").is_err());
        assert!(Rgb::parse("#gggggg").is_err());
    }
}

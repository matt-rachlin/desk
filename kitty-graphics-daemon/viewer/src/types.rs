use std::path::PathBuf;

/// An image entry displayed in the sidebar
#[derive(Debug, Clone)]
pub struct ImageEntry {
    pub path: PathBuf,
    pub label: String,
    pub timestamp_ms: u64,
    pub display_time: String,
}

impl ImageEntry {
    pub fn from_path(path: PathBuf) -> Option<Self> {
        let ext = path.extension()?.to_str()?;
        match ext {
            "png" | "jpg" | "jpeg" => {}
            _ => return None,
        }

        let stem = path.file_stem()?.to_str()?.to_string();
        let (ts_str, label) = stem.split_once('-')?;
        let timestamp_ms: u64 = ts_str.parse().ok()?;

        let secs = timestamp_ms / 1000;
        let local_offset = chrono_offset_secs();
        let local_secs = secs as i64 + local_offset;
        let local_hours = ((local_secs % 86400) / 3600) as u64;
        let local_minutes = ((local_secs % 3600) / 60) as u64;

        let display_time = format!("{:02}:{:02}", local_hours, local_minutes);

        Some(Self {
            path,
            label: label.replace('-', " "),
            timestamp_ms,
            display_time,
        })
    }
}

fn chrono_offset_secs() -> i64 {
    unsafe {
        let mut now: libc::time_t = 0;
        libc::time(&mut now);
        let mut tm: libc::tm = std::mem::zeroed();
        libc::localtime_r(&now, &mut tm);
        tm.tm_gmtoff
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parse_image_entry() {
        let path = PathBuf::from("/tmp/1709000000000-auth-flow.png");
        let entry = ImageEntry::from_path(path).unwrap();
        assert_eq!(entry.label, "auth flow");
        assert_eq!(entry.timestamp_ms, 1709000000000);
    }

    #[test]
    fn test_parse_bad_filename() {
        let path = PathBuf::from("/tmp/bad-name.png");
        assert!(ImageEntry::from_path(path).is_none());
    }

    #[test]
    fn test_parse_unknown_extension() {
        let path = PathBuf::from("/tmp/1709000000000-test.txt");
        assert!(ImageEntry::from_path(path).is_none());
    }

    #[test]
    fn test_parse_md_rejected() {
        let path = PathBuf::from("/tmp/1709000000000-design-doc.md");
        assert!(ImageEntry::from_path(path).is_none());
    }
}

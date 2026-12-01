use std::path::PathBuf;

pub fn image_dir() -> PathBuf {
    let uid = unsafe { libc::getuid() };
    PathBuf::from(format!("/run/user/{uid}/kgd/images"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_image_dir() {
        let dir = image_dir();
        assert!(dir.to_str().unwrap().contains("kgd/images"));
    }
}

use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

pub const RUNTIME_LAUNCHER: &str = "bin/niri-tonantzintla";
const DROP_IN: &str = include_str!("../../compositors/niri/60-tonantzintla.conf");

pub fn launcher_path(home: &Path) -> PathBuf {
    home.join(".local/bin/niri-tonantzintla")
}

pub fn drop_in_path(config_home: &Path) -> PathBuf {
    config_home.join("systemd/user/niri.service.d/60-tonantzintla.conf")
}

pub fn owns_drop_in(path: &Path) -> bool {
    fs::symlink_metadata(path).is_ok_and(|metadata| metadata.is_file())
        && fs::read_to_string(path).is_ok_and(|text| text == DROP_IN)
}

pub fn reload(systemctl: &Path) {
    match Command::new(systemctl)
        .args(["--user", "daemon-reload"])
        .stdin(Stdio::null())
        .status()
    {
        Ok(status) if status.success() => (),
        _ => eprintln!(
            "The user service manager did not reload. The login change will be read the next time it starts."
        ),
    }
}

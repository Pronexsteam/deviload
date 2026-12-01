//! The desktop crate items that the shared modules name as `crate::...`, with the same signatures as on the
//! desktop and in the Tauri phone build (`mobile/src-tauri/src/shims.rs`). The phone has no proxy setting, no
//! bundled tools and cannot start processes, so the tool helpers fail at run time; the small pure helpers copy
//! the desktop behaviour.
use std::{path::{Path, PathBuf}, process::Command};

/// Cookie names that mark a saved YouTube sign-in: the desktop's LOGIN_INFO (desktop `lib.rs`), and the SAPISID
/// pair the account's requests are signed with (a phone sign-in may land on m.youtube.com before LOGIN_INFO is set).
pub(crate) const YOUTUBE_SIGNED_IN: &[&str] = &["LOGIN_INFO", "SAPISID", "__Secure-3PAPISID"];

/// The phone has no proxy setting: every request goes direct.
pub(crate) fn stored_proxy(_dir: &Path) -> String { String::new() }

/// iOS apps cannot bundle or start yt-dlp, Deno or FFmpeg.
pub(crate) fn binary(name: &str) -> Result<PathBuf, String> {
    Err(format!("{name} is not available on this device"))
}

/// Desktop `command`: a process for a bundled tool; only reached after `binary` has already failed.
pub(crate) fn command(program: &Path) -> Command { Command::new(program) }

// Same arguments as the desktop; only reached after `binary` has already failed.
pub(crate) fn ytdlp_command_with(exe: &Path, proxy: &str) -> Command {
    let mut command = Command::new(exe);
    command.args(["--encoding", "utf-8"]);
    if !proxy.is_empty() { command.args(["--proxy", proxy]); }
    command
}

pub(crate) mod engine_update {
    use std::{process::{Command, Output}, time::Duration};
    /// Desktop runs a tool with bounded output; the phone cannot start processes.
    pub fn json_output_cancellable(_command: &mut Command, _timeout: Duration, _cancelled: &dyn Fn() -> bool) -> Result<Output, String> {
        Err("Could not open this track".into())
    }
}

pub(crate) mod cinema {
    /// Copied from desktop `cinema.rs`: the relay's video failures in words.
    pub(crate) fn source_failure(error: crate::music_audio::SourceError) -> &'static str {
        use crate::music_audio::SourceError;
        match error {
            SourceError::Denied => "YouTube refused this video stream (HTTP 403/401). Choose another video or try again later.",
            SourceError::Limited => "YouTube is temporarily limiting playback. Try again later.",
            SourceError::Network => "The video connection timed out or was interrupted. Check your connection and retry.",
            SourceError::Invalid => "The video source returned an invalid response. Choose another video."
        }
    }
}

//! The desktop crate items that the shared modules name as `crate::...`, with the same signatures. The phone has
//! no proxy setting, no bundled tools and cannot start processes, so the tool helpers fail at run time; the small
//! pure helpers copy the desktop behaviour.
use std::{path::{Path, PathBuf}, process::Command, sync::OnceLock};

static APP: OnceLock<tauri::AppHandle> = OnceLock::new();
pub(crate) fn set_app(app: tauri::AppHandle) { let _ = APP.set(app); }

/// Cookie names that mark a saved YouTube sign-in (desktop `lib.rs`); `accounts` saves the sign-in.
pub(crate) const YOUTUBE_SIGNED_IN: &[&str] = &["LOGIN_INFO"];

/// The phone has no proxy setting: every request goes direct.
pub(crate) fn stored_proxy(_dir: &Path) -> String { String::new() }

/// iOS apps cannot bundle or start yt-dlp, Deno or FFmpeg.
pub(crate) fn binary(name: &str) -> Result<PathBuf, String> {
    Err(format!("{name} is not available on this device"))
}

// Same arguments as the desktop; only reached after `binary` has already failed.
pub(crate) fn ytdlp_command_with(exe: &Path, proxy: &str) -> Command {
    let mut command = Command::new(exe);
    command.args(["--encoding", "utf-8"]);
    if !proxy.is_empty() { command.args(["--proxy", proxy]); }
    command
}

/// Opens one of the app's own pages (Last.fm sign-in, ListenBrainz settings) in Safari.
pub(crate) fn open_in_browser(url: &str) -> std::io::Result<()> {
    use tauri_plugin_opener::OpenerExt;
    let app = APP.get().ok_or_else(|| std::io::Error::other("Devil Music is still starting"))?;
    app.opener().open_url(url, None::<&str>).map_err(std::io::Error::other)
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

pub(crate) mod music_profile {
    /// Copied from desktop `music_profile.rs` (whose export commands need the desktop file dialog).
    pub(crate) fn validate(text: &str) -> Result<(), String> {
        let value: serde_json::Value = serde_json::from_str(text).map_err(|_| "Invalid music profile.")?;
        if value["format"] != "devil-music-profile" || !value["saved"].is_object() || !value["taste"].is_object() {
            return Err("Invalid music profile.".into());
        }
        if value["version"] != 1 && value["version"] != 2 && value["version"] != 3 { return Err("This music profile version is not supported.".into()); }
        Ok(())
    }
}

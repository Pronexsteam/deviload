//! The phone's stand-in for desktop `music_engine.rs`. There is no Deno worker on iOS, so the worker calls do
//! nothing or fail; the diagnostics ring and the protection guard are the desktop files themselves, so a song
//! YouTube refused stays blocked from automatic recovery exactly as on the desktop.
#[path = "../../../src-tauri/src/music_engine_diagnostics.rs"]
#[allow(dead_code)]
pub(crate) mod diagnostics;
#[path = "../../../src-tauri/src/music_engine_protection.rs"]
#[allow(dead_code)]
mod protection;

use std::sync::{Mutex, OnceLock};

const NO_WORKER: &str = "Music engine is not available on this device";

// Copied from the desktop.
pub fn restricted_error(error: &str) -> bool {
    let lower = error.to_lowercase();
    error.starts_with("Playback restricted:") || lower.contains("temporarily limited") ||
        lower.contains("playback verification is pending") || lower.contains("attestation") ||
        lower.contains("stream protection") || ["http 401", "http 403", "http 429"].iter().any(|code| lower.contains(code))
}

static PROTECTION: OnceLock<Mutex<protection::ProtectionGuard>> = OnceLock::new();
fn protection_guard() -> &'static Mutex<protection::ProtectionGuard> { PROTECTION.get_or_init(Mutex::default) }
pub fn recovery_error(id: &str) -> Option<String> {
    protection_guard().lock().map_or_else(|_| Some("Playback verification unavailable".into()), |guard| guard.recovery_error(id))
}
pub fn note_reserve_denial(id: &str) { protection_guard().lock().unwrap().note(id, protection::Reason::Restricted); }
/// A fresh foreground request may try a refused song again; automatic recovery and preloads may not.
pub fn begin_play(id: &str, automatic: bool) -> Result<(), String> { protection_guard().lock().unwrap().begin_play(id, automatic) }

// Worker calls used only by the desktop stream code, which the phone compiles but does not register.
pub fn recovery_monitor_ready() -> bool { false }
pub fn confirm_recovery_monitor(_id: &str) -> bool { false }
pub fn prepare() {}
pub fn cancel(_generation: u64, _preserve: bool) {}
pub fn play(_id: &str, _refresh: bool, _preload: bool, _original: Option<&str>, _generation: u64, _cancelled: &dyn Fn() -> bool) -> Result<String, String> {
    Err(NO_WORKER.into())
}
pub fn completed_playback(_id: &str, _generation: u64, _cancelled: &dyn Fn() -> bool) -> Result<Option<String>, String> { Ok(None) }

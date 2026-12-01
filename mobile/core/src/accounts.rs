//! The listener's own YouTube and Spotify sign-ins, in the files the desktop and the Tauri phone build use
//! (`mobile/src-tauri/src/accounts.rs`): `youtube-cookies.txt` (Netscape cookies.txt, read by `music.rs` and
//! `youtube_library.rs`) and `spotify-session.json` (only the `sp_dc` cookie, read by `spotify_library.rs`).
//!
//! The native app signs in inside its own private WKWebView and hands the cookies over here; the phone build's file
//! format and checks are kept: only the account's hosts, only a cookie that proves a sign-in makes a session, the
//! file replaced in one step and readable by the app alone. Cookie values are never logged.
use serde_json::{json, Value};
use std::{collections::HashSet, fs, io::Write, path::{Path, PathBuf}};

const SPOTIFY_FILE: &str = "spotify-session.json";
/// The hosts whose cookies make up a YouTube sign-in (desktop `SITES[0]`).
pub(crate) const YOUTUBE_HOSTS: &[&str] = &["youtube.com", "youtu.be", "google.com"];

pub(crate) fn now_seconds() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)
}

pub(crate) fn youtube_session_file(dir: &Path) -> PathBuf { dir.join("youtube-cookies.txt") }

/// One cookie from the sign-in web view.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct WebCookie {
    pub name: String,
    pub value: String,
    pub domain: String,
    pub path: String,
    pub secure: bool,
    /// Unix seconds; None for a cookie that lasts the session.
    pub expires: Option<i64>,
}

/// Writes a sign-in file readable by the app alone, replacing the old one in one step (desktop `write_private`).
fn write_private(path: &Path, content: &str) -> Result<(), String> {
    let temporary = path.with_extension("tmp");
    let written = (|| {
        let mut file = fs::File::create(&temporary)?;
        file.write_all(content.as_bytes())?;
        file.sync_all()?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            fs::set_permissions(&temporary, fs::Permissions::from_mode(0o600))?;
        }
        fs::rename(&temporary, path)
    })();
    if written.is_err() { let _ = fs::remove_file(&temporary); }
    written.map_err(|error| format!("Could not save the sign-in: {error}"))
}

fn on_hosts(host: &str, hosts: &[&str]) -> bool {
    hosts.iter().any(|known| host == *known || host.ends_with(&format!(".{known}")))
}

/// The cookies of one site as a cookies.txt file, or nothing when none of them proves a sign-in (the phone build's
/// `cookie_file_content`, with the cookie fields as the web view gives them).
fn cookie_file_content(cookies: &[WebCookie], name: &str, hosts: &[&str], signed_in: &[&str], now: u64) -> Option<String> {
    let mut out = format!("# Netscape HTTP Cookie File\n# Deviload {name} session; keep this file private.\n\n");
    let mut seen = HashSet::new();
    let mut proven = false;
    for cookie in cookies {
        let host = cookie.domain.trim_start_matches('.').to_ascii_lowercase();
        if host.is_empty() || !on_hosts(&host, hosts) { continue; }
        let path = if cookie.path.is_empty() { "/" } else { cookie.path.as_str() };
        if [cookie.domain.as_str(), path, &cookie.name, &cookie.value].iter().any(|part| part.contains(['\t', '\r', '\n'])) { continue; }
        if cookie.name.is_empty() { continue; }
        let expiry = cookie.expires.unwrap_or(0).max(0);
        if expiry > 0 && expiry <= now as i64 { continue; }
        if !seen.insert((host.clone(), path.to_owned(), cookie.name.clone())) { continue; }
        // Only the account's own site proves the sign-in: Google sets some of the same names on google.com
        // before YouTube has its own (and the account requests need youtube.com's).
        proven |= on_hosts(&host, &hosts[..1]) && signed_in.contains(&cookie.name.as_str()) && !cookie.value.is_empty();
        let secure = if cookie.secure { "TRUE" } else { "FALSE" };
        out.push_str(&format!(".{host}\tTRUE\t{path}\t{secure}\t{expiry}\t{}\t{}\n", cookie.name, cookie.value));
    }
    proven.then_some(out)
}

/// Saves the YouTube sign-in from the web view's cookies. False when they do not hold one (yet).
pub(crate) fn save_youtube(dir: &Path, cookies: &[WebCookie]) -> Result<bool, String> {
    let Some(content) = cookie_file_content(cookies, "YouTube", YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, now_seconds()) else { return Ok(false) };
    write_private(&youtube_session_file(dir), &content)?;
    Ok(true)
}

pub(crate) fn youtube_signed_in(dir: &Path) -> bool {
    crate::cookies::has_saved_session_file(&youtube_session_file(dir), YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, now_seconds())
}

fn remove(path: &Path) -> Result<(), String> {
    match fs::remove_file(path) {
        Ok(()) => Ok(()),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(()),
        Err(error) => Err(format!("Could not remove the saved sign-in: {error}")),
    }
}

pub(crate) fn youtube_sign_out(dir: &Path) -> Result<(), String> { remove(&youtube_session_file(dir)) }

fn valid_spotify(value: &str) -> bool { (20..=2048).contains(&value.len()) && value.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-') }

/// The saved Spotify sign-in: only its `sp_dc` cookie (desktop `music_spotify_account::saved`).
pub(crate) fn saved_spotify(dir: &Path) -> Option<String> {
    let data: Value = serde_json::from_slice(&fs::read(dir.join(SPOTIFY_FILE)).ok()?).ok()?;
    data["sp_dc"].as_str().filter(|v| valid_spotify(v)).map(str::to_owned)
}

/// Saves the Spotify sign-in from the web view's cookies: the `sp_dc` cookie of spotify.com. False without one.
pub(crate) fn save_spotify(dir: &Path, cookies: &[WebCookie]) -> Result<bool, String> {
    let Some(value) = cookies.iter().find(|cookie| cookie.name == "sp_dc" && valid_spotify(&cookie.value)
        && on_hosts(&cookie.domain.trim_start_matches('.').to_ascii_lowercase(), &["spotify.com"])).map(|cookie| cookie.value.clone()) else { return Ok(false) };
    write_private(&dir.join(SPOTIFY_FILE), &json!({"sp_dc": value}).to_string())?;
    Ok(true)
}

pub(crate) fn spotify_sign_out(dir: &Path) -> Result<(), String> { remove(&dir.join(SPOTIFY_FILE)) }

#[cfg(test)]
mod tests {
    use super::*;

    fn cookie(name: &str, value: &str, domain: &str) -> WebCookie {
        WebCookie { name: name.into(), value: value.into(), domain: domain.into(), path: "/".into(), secure: true, expires: None }
    }

    #[test]
    fn the_session_file_keeps_youtube_and_google_cookies_only_and_needs_login_info() {
        let content = cookie_file_content(&[cookie("LOGIN_INFO", "secret", ".youtube.com"), cookie("SAPISID", "s", "youtube.com"),
            cookie("SID", "g", ".google.com"), cookie("sp_dc", "other", ".spotify.com")], "YouTube", YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, 100).unwrap();
        assert!(content.starts_with("# Netscape HTTP Cookie File\n"));
        assert!(content.contains(".youtube.com\tTRUE\t/\tTRUE\t0\tLOGIN_INFO\tsecret\n"), "{content}");
        assert!(content.contains("\tSAPISID\ts\n") && content.contains(".google.com\tTRUE\t/\tTRUE\t0\tSID\tg\n"));
        assert!(!content.contains("spotify"));
        assert!(cookie_file_content(&[cookie("SID", "g", ".google.com")], "YouTube", YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, 100).is_none());
        assert!(cookie_file_content(&[cookie("LOGIN_INFO", "", ".youtube.com")], "YouTube", YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, 100).is_none());
        // The SAPISID pair signs the account's requests, so it proves the sign-in too, but only on youtube.com.
        assert!(cookie_file_content(&[cookie("__Secure-3PAPISID", "s", ".youtube.com")], "YouTube", YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, 100).is_some());
        assert!(cookie_file_content(&[cookie("SAPISID", "s", ".google.com")], "YouTube", YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, 100).is_none());
        assert!(cookie_file_content(&[cookie("LOGIN_INFO", "x", ".youtube.com.evil.test")], "YouTube", YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, 100).is_none());
        let mut expired = cookie("LOGIN_INFO", "x", ".youtube.com");
        expired.expires = Some(50);
        assert!(cookie_file_content(&[expired], "YouTube", YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, 100).is_none());
    }

    #[test]
    fn a_saved_youtube_session_is_one_the_shared_check_accepts_and_sign_out_removes_it() {
        let dir = tempfile::tempdir().unwrap();
        assert!(!save_youtube(dir.path(), &[cookie("SID", "g", ".google.com")]).unwrap());
        assert!(save_youtube(dir.path(), &[cookie("LOGIN_INFO", "secret", ".youtube.com")]).unwrap());
        assert!(youtube_signed_in(dir.path()));
        youtube_sign_out(dir.path()).unwrap();
        assert!(!youtube_signed_in(dir.path()));
        youtube_sign_out(dir.path()).unwrap();
    }

    #[test]
    fn the_saved_spotify_sign_in_is_only_a_plausible_sp_dc_of_spotify() {
        let dir = tempfile::tempdir().unwrap();
        let value = "AQB_".to_string() + &"x".repeat(60);
        assert!(!save_spotify(dir.path(), &[cookie("sp_dc", "short", ".spotify.com")]).unwrap());
        assert!(!save_spotify(dir.path(), &[cookie("sp_dc", &value, ".spotify.com.evil.test")]).unwrap());
        assert!(save_spotify(dir.path(), &[cookie("sp_dc", &value, ".spotify.com")]).unwrap());
        assert_eq!(saved_spotify(dir.path()), Some(value));
        spotify_sign_out(dir.path()).unwrap();
        assert_eq!(saved_spotify(dir.path()), None);
    }
}

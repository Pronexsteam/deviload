//! The person's own YouTube and Spotify sign-ins on the phone, with the desktop's commands, files and events.
//!
//! Tauri 2 on iOS has no child webviews (`Window::add_child` is desktop-only), but a second webview window works on
//! an iPhone: tao 0.37 attaches it to the app's one scene and makes it key, so it covers the app while the music
//! keeps playing underneath, and releasing it on close takes it off the screen again. The sign-in page opens there.
//! It is a private (non-persistent) web view: its cookies are copied to the app's own session file the moment the
//! site shows it is signed in, and they vanish with the window, so the app's own storage never holds them and a
//! sign-out only has to delete that file. A full-screen window has no close button on the phone, so the page gets a
//! small close button that navigates to an address the window refuses and closes on instead.
use serde_json::{json, Value};
use std::{collections::HashSet, fs, io::Write, path::{Path, PathBuf}, sync::{atomic::{AtomicBool, Ordering}, Arc}, thread};
use tauri::{webview::{Cookie, PageLoadEvent}, AppHandle, Emitter, Manager, WebviewUrl, WebviewWindow, WebviewWindowBuilder};

// Names and addresses, not messages. The sign-in addresses and file names are the desktop's.
const YOUTUBE_SIGN_IN: &str = "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fwww.youtube.com%2F";
const YOUTUBE_HOME: &str = "https://www.youtube.com/";
const SPOTIFY_SIGN_IN: &str = "https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F";
const YOUTUBE_LABEL: &str = "youtube";
const SPOTIFY_LABEL: &str = "spotify-signin";
const SPOTIFY_FILE: &str = "spotify-session.json";
const NO_SPOTIFY: &str = "Sign in to Spotify first.";
/// The hosts whose cookies make up a YouTube sign-in (desktop `SITES[0]`).
pub(crate) const YOUTUBE_HOSTS: &[&str] = &["youtube.com", "youtu.be", "google.com"];
// The close button navigates here; `.invalid` can never resolve, and the window closes before it is requested.
const CLOSE_HOST: &str = "close.devil-music.invalid";
// Google refuses to sign in inside a web view whose agent does not name Safari, which WKWebView's own does not.
#[cfg(target_os = "ios")]
const SAFARI_AGENT: &str = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1";

pub(crate) fn now_seconds() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)
}

/// The saved YouTube sign-in, in Netscape cookies.txt format, where `music.rs` reads it (desktop name).
pub(crate) fn youtube_session_file(dir: &Path) -> PathBuf { dir.join("youtube-cookies.txt") }

/// Writes a sign-in file readable by the app alone, replacing the old one in one step (desktop `write_private`).
fn write_private(path: &Path, content: &str) -> Result<(), String> {
    let dir = path.parent().ok_or("No folder for the saved sign-in")?;
    let mut temp = tempfile::NamedTempFile::new_in(dir).map_err(|e| e.to_string())?;
    temp.write_all(content.as_bytes()).map_err(|e| e.to_string())?;
    temp.as_file().sync_all().map_err(|e| e.to_string())?;
    temp.persist(path).map_err(|e| e.to_string())?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(path, fs::Permissions::from_mode(0o600)).map_err(|e| e.to_string())?;
    }
    Ok(())
}

fn on_hosts(host: &str, hosts: &[&str]) -> bool {
    hosts.iter().any(|known| host == *known || host.ends_with(&format!(".{known}")))
}

/// The cookies of one site as a cookies.txt file, or nothing when none of them proves a sign-in (desktop
/// `cookie_file_content`, which takes the same cookies from the window).
fn cookie_file_content(cookies: &[Cookie<'static>], name: &str, hosts: &[&str], signed_in: &[&str], now: u64) -> Option<String> {
    let mut out = format!("# Netscape HTTP Cookie File\n# Deviload {name} session; keep this file private.\n\n");
    let mut seen = HashSet::new();
    let mut proven = false;
    for cookie in cookies {
        let Some(domain) = cookie.domain() else { continue };
        let host = domain.trim_start_matches('.').to_ascii_lowercase();
        if !on_hosts(&host, hosts) { continue; }
        let path = cookie.path().unwrap_or("/");
        let (cookie_name, value) = (cookie.name(), cookie.value());
        if [domain, path, cookie_name, value].iter().any(|part| part.contains(['\t', '\r', '\n'])) { continue; }
        let expiry = cookie.expires_datetime().map(|d| d.unix_timestamp().max(0)).unwrap_or(0);
        if expiry > 0 && expiry <= now as i64 { continue; }
        if !seen.insert((host.clone(), path.to_owned(), cookie_name.to_owned())) { continue; }
        proven |= signed_in.contains(&cookie_name) && !value.is_empty();
        let secure = if cookie.secure().unwrap_or(false) { "TRUE" } else { "FALSE" };
        out.push_str(&format!(".{host}\tTRUE\t{path}\t{secure}\t{expiry}\t{cookie_name}\t{value}\n"));
    }
    proven.then_some(out)
}

// The window's own cookie store: the whole store, filtered here. WKWebView's `cookies_for_url` keeps only cookies
// whose domain equals the address's host exactly, which drops every `.youtube.com` cookie.
fn save_youtube_session(window: &WebviewWindow, dir: &Path) -> Result<bool, String> {
    let cookies = window.cookies().map_err(|e| e.to_string())?;
    let Some(content) = cookie_file_content(&cookies, "YouTube", YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, now_seconds()) else { return Ok(false) };
    write_private(&youtube_session_file(dir), &content)?;
    Ok(true)
}

// A Google page other than the sign-in itself: the account or one of its checks, reached once signed in (desktop).
fn after_google_sign_in(host: &str) -> bool {
    (host == "google.com" || host.ends_with(".google.com")) && host != "accounts.google.com"
}

fn is_youtube(host: &str) -> bool { host == "youtube.com" || host.ends_with(".youtube.com") }

// The Cancel control: a round close mark, so it needs no words in any language (user-facing text lives in the JS
// locales). DOM calls only: Google's pages enforce Trusted Types.
const CANCEL_SCRIPT: &str = r##"(() => {
  if (window.top !== window) return;
  const add = () => {
    if (!document.body || document.getElementById("devil-music-cancel")) return;
    const button = document.createElement("button");
    button.id = "devil-music-cancel";
    button.type = "button";
    button.textContent = "✕";
    button.setAttribute("aria-label", "Cancel");
    const s = button.style;
    s.position = "fixed"; s.zIndex = "2147483647"; s.top = "calc(env(safe-area-inset-top, 0px) + 8px)"; s.right = "10px";
    s.width = "36px"; s.height = "36px"; s.margin = "0"; s.padding = "0"; s.border = "0"; s.borderRadius = "50%";
    s.font = "600 16px -apple-system, system-ui, sans-serif"; s.lineHeight = "36px"; s.textAlign = "center"; s.color = "#fff";
    s.background = "rgba(24, 24, 28, 0.82)"; s.boxShadow = "0 2px 10px rgba(0, 0, 0, 0.3)";
    button.addEventListener("click", event => {
      event.preventDefault();
      event.stopPropagation();
      location.href = "https://CLOSE_HOST/";
    }, true);
    document.body.appendChild(button);
  };
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", add); else add();
  setInterval(add, 1500);
})();"##;

/// Ends a sign-in window. On a computer the app window comes forward again; on the phone the app is the window under it.
fn finish(window: &WebviewWindow) {
    let app = window.app_handle().clone();
    let _ = window.close();
    #[cfg(desktop)]
    if let Some(main) = app.get_webview_window("main") { let _ = main.set_focus(); }
    #[cfg(not(desktop))]
    let _ = app;
}

/// Opens a private sign-in window over the app. `on_load` runs for every finished page load, off the UI thread.
fn open_sign_in<F>(app: &AppHandle, label: &'static str, title: &str, address: &str, on_load: F) -> Result<(), String>
where F: Fn(WebviewWindow, String) + Send + Sync + 'static {
    let url = address.parse().map_err(|_| "Invalid sign-in address".to_string())?;
    let closing = app.clone();
    let builder = WebviewWindowBuilder::new(app, label, WebviewUrl::External(url))
        .title(title)
        .incognito(true)
        .initialization_script(CANCEL_SCRIPT.replace("CLOSE_HOST", CLOSE_HOST))
        .on_navigation(move |url| {
            if url.host_str() != Some(CLOSE_HOST) { return true; }
            let app = closing.clone();
            // Never close from inside the web view's own navigation callback.
            thread::spawn(move || { if let Some(window) = app.get_webview_window(label) { finish(&window); } });
            false
        })
        .on_page_load(move |window, payload| {
            if payload.event() != PageLoadEvent::Finished { return; }
            on_load(window, payload.url().host_str().unwrap_or("").to_ascii_lowercase());
        });
    // The phone's window fills the screen: a size here would be taken literally by UIKit.
    #[cfg(desktop)]
    let builder = builder.inner_size(520.0, 760.0).min_inner_size(420.0, 560.0);
    #[cfg(target_os = "ios")]
    let builder = builder.user_agent(SAFARI_AGENT);
    builder.build().map(|_| ()).map_err(|e| format!("Could not open the sign-in window: {e}"))
}

fn main_only(window: &WebviewWindow) -> Result<(), String> {
    if window.label() == "main" { Ok(()) } else { Err("Unavailable window".into()) }
}

// ---- YouTube ------------------------------------------------------------------------------------------------

/// Desktop `open_youtube`: the Google sign-in for YouTube (or YouTube itself), saved and closed once YouTube shows
/// the account.
#[tauri::command]
pub async fn open_youtube(app: AppHandle, window: WebviewWindow, engine: tauri::State<'_, crate::Engine>, sign_in: bool) -> Result<(), String> {
    main_only(&window)?;
    if let Some(existing) = app.get_webview_window(YOUTUBE_LABEL) {
        if sign_in { existing.navigate(YOUTUBE_SIGN_IN.parse().unwrap()).map_err(|e| e.to_string())?; }
        // On the phone it is already the window in front; asking UIKit to focus it could open another scene on iPad.
        #[cfg(desktop)]
        existing.set_focus().map_err(|e| e.to_string())?;
        return Ok(());
    }
    let dir = engine.dir.clone();
    // Once per window, so a Google page that keeps returning cannot loop.
    let redirected = Arc::new(AtomicBool::new(false));
    open_sign_in(&app, YOUTUBE_LABEL, "YouTube · Devil Music", if sign_in { YOUTUBE_SIGN_IN } else { YOUTUBE_HOME }, move |window, host| {
        // After the password Google may show its own pages (a security checkup, recovery details) instead of
        // returning to YouTube. Those are past the sign-in: continue to YouTube, which saves it and closes.
        if sign_in && after_google_sign_in(&host) && !redirected.swap(true, Ordering::Relaxed) {
            let _ = window.navigate(YOUTUBE_SIGN_IN.parse().unwrap());
            return;
        }
        if !is_youtube(&host) { return; }
        let dir = dir.clone();
        // Reading cookies on the page-load thread deadlocks WebView2 (and waits on the UI thread in WKWebView).
        thread::spawn(move || {
            if let Ok(true) = save_youtube_session(&window, &dir) {
                let _ = window.app_handle().emit("youtube-session", true);
                if sign_in { finish(&window); }
            }
        });
    })
}

/// Desktop `youtube_login_status`: the session file's path while it holds a live YouTube sign-in.
#[tauri::command]
pub async fn youtube_login_status(engine: tauri::State<'_, crate::Engine>) -> Result<Option<String>, String> {
    let path = youtube_session_file(&engine.dir);
    tauri::async_runtime::spawn_blocking(move || {
        crate::cookies::has_saved_session_file(&path, YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, now_seconds())
            .then(|| path.to_string_lossy().into_owned())
    }).await.map_err(|e| e.to_string())
}

/// Desktop `youtube_sign_out`. The sign-in window kept nothing, so the saved file is all there is to remove.
#[tauri::command]
pub async fn youtube_sign_out(app: AppHandle, engine: tauri::State<'_, crate::Engine>) -> Result<(), String> {
    if let Some(open) = app.get_webview_window(YOUTUBE_LABEL) { let _ = open.destroy(); }
    let file = youtube_session_file(&engine.dir);
    if file.exists() { fs::remove_file(&file).map_err(|e| format!("Could not remove the saved sign-in: {e}"))?; }
    let _ = app.emit("youtube-session", false);
    Ok(())
}

// ---- Spotify ------------------------------------------------------------------------------------------------

fn valid_spotify(value: &str) -> bool { (20..=2048).contains(&value.len()) && value.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-') }

/// The saved Spotify sign-in: only its `sp_dc` cookie (desktop `music_spotify_account::saved`).
pub(crate) fn saved_spotify(dir: &Path) -> Option<String> {
    let data: Value = serde_json::from_slice(&fs::read(dir.join(SPOTIFY_FILE)).ok()?).ok()?;
    data["sp_dc"].as_str().filter(|v| valid_spotify(v)).map(str::to_owned)
}
fn save_spotify(dir: &Path, value: &str) -> Result<(), String> {
    if !valid_spotify(value) { return Err(NO_SPOTIFY.into()); }
    write_private(&dir.join(SPOTIFY_FILE), &json!({"sp_dc": value}).to_string())
}

#[tauri::command]
pub async fn spotify_account_status(engine: tauri::State<'_, crate::Engine>) -> Result<bool, String> {
    Ok(saved_spotify(&engine.dir).is_some())
}

/// Desktop `spotify_sign_in`: Spotify's own sign-in; the web player opening means it, challenges included, is done.
#[tauri::command]
pub async fn spotify_sign_in(app: AppHandle, window: WebviewWindow, engine: tauri::State<'_, crate::Engine>) -> Result<(), String> {
    main_only(&window)?;
    if let Some(existing) = app.get_webview_window(SPOTIFY_LABEL) {
        #[cfg(desktop)]
        existing.set_focus().map_err(|e| e.to_string())?;
        let _ = existing;
        return Ok(());
    }
    let dir = engine.dir.clone();
    open_sign_in(&app, SPOTIFY_LABEL, "Spotify · Devil Music", SPOTIFY_SIGN_IN, move |window, host| {
        if host != "open.spotify.com" { return; }
        let dir = dir.clone();
        thread::spawn(move || {
            let Ok(cookies) = window.cookies() else { return };
            let Some(value) = cookies.iter().find(|c| c.name() == "sp_dc" && valid_spotify(c.value())
                && c.domain().is_some_and(|d| on_hosts(&d.trim_start_matches('.').to_ascii_lowercase(), &["spotify.com"])))
                .map(|c| c.value().to_owned()) else { return };
            if save_spotify(&dir, &value).is_ok() {
                let _ = window.app_handle().emit("spotify-session", true);
                finish(&window);
            }
        });
    })
}

#[tauri::command]
pub async fn spotify_sign_out(app: AppHandle, window: WebviewWindow, engine: tauri::State<'_, crate::Engine>) -> Result<(), String> {
    main_only(&window)?;
    if let Some(open) = app.get_webview_window(SPOTIFY_LABEL) { let _ = open.destroy(); }
    let file = engine.dir.join(SPOTIFY_FILE);
    if file.exists() { fs::remove_file(&file).map_err(|e| format!("Could not remove the saved sign-in: {e}"))?; }
    let _ = app.emit("spotify-session", false);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn cookie(name: &'static str, value: &'static str, domain: &'static str) -> Cookie<'static> {
        Cookie::build((name, value)).domain(domain).path("/").secure(true).build()
    }

    #[test]
    fn the_session_file_keeps_youtube_and_google_cookies_only_and_needs_login_info() {
        let content = cookie_file_content(&[cookie("LOGIN_INFO", "secret", ".youtube.com"), cookie("SAPISID", "s", "youtube.com"),
            cookie("SID", "g", ".google.com"), cookie("sp_dc", "other", ".spotify.com")], "YouTube", YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, 100).unwrap();
        assert!(content.starts_with("# Netscape HTTP Cookie File\n"));
        assert!(content.contains(".youtube.com\tTRUE\t/\tTRUE\t0\tLOGIN_INFO\tsecret\n"), "{content}");
        assert!(content.contains("\tSAPISID\ts\n") && content.contains(".google.com\tTRUE\t/\tTRUE\t0\tSID\tg\n"));
        assert!(!content.contains("spotify"));
        // What a signed-out window still holds is not a session.
        assert!(cookie_file_content(&[cookie("SID", "g", ".google.com"), cookie("__Secure-3PSID", "t", ".youtube.com")], "YouTube", YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, 100).is_none());
        assert!(cookie_file_content(&[cookie("LOGIN_INFO", "", ".youtube.com")], "YouTube", YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, 100).is_none());
        assert!(cookie_file_content(&[cookie("LOGIN_INFO", "x", ".youtube.com.evil.test")], "YouTube", YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, 100).is_none());
    }

    #[test]
    fn the_written_file_is_one_the_shared_session_check_accepts() {
        let dir = tempfile::tempdir().unwrap();
        let content = cookie_file_content(&[cookie("LOGIN_INFO", "secret", ".youtube.com")], "YouTube", YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, 100).unwrap();
        write_private(&youtube_session_file(dir.path()), &content).unwrap();
        assert!(crate::cookies::has_saved_session_file(&youtube_session_file(dir.path()), YOUTUBE_HOSTS, crate::YOUTUBE_SIGNED_IN, 100));
    }

    #[test]
    fn google_pages_after_the_password_lead_back_to_youtube() {
        assert!(after_google_sign_in("myaccount.google.com"));
        assert!(!after_google_sign_in("accounts.google.com"));
        assert!(!after_google_sign_in("evilgoogle.com"));
        assert!(is_youtube("m.youtube.com") && is_youtube("www.youtube.com") && !is_youtube("youtube.com.evil.test"));
    }

    #[test]
    fn the_saved_spotify_sign_in_is_only_a_plausible_cookie() {
        let dir = tempfile::tempdir().unwrap();
        assert_eq!(saved_spotify(dir.path()), None);
        assert!(save_spotify(dir.path(), "short").is_err());
        assert!(save_spotify(dir.path(), "AQ\"; rm -rf /; x=aaaaaaaaaaaaaaaaaaaaaaaa").is_err());
        let value = "AQB_".to_string() + &"x".repeat(60);
        save_spotify(dir.path(), &value).unwrap();
        assert_eq!(saved_spotify(dir.path()), Some(value));
    }

    #[test]
    fn the_close_button_points_at_the_refused_address() {
        let script = CANCEL_SCRIPT.replace("CLOSE_HOST", CLOSE_HOST);
        assert!(script.contains("https://close.devil-music.invalid/"));
        assert!(!script.contains("innerHTML"));
    }
}

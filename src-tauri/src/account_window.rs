//! Signing in to YouTube and Spotify for the Qt player. The site's own page opens in a window of its own, in a
//! separate short-lived process with a separate WebView profile; the person types there, and only the session
//! cookies the site sets afterwards are kept, in a private file in the player's own folder. Deviload's saved
//! sign-ins are only ever read. Built only with the "music-core" feature.
use serde_json::{json, Value};
use std::{fs, path::{Path, PathBuf}, process::Child, sync::{atomic::{AtomicBool, Ordering}, Arc, Mutex}, thread, time::Duration};

const SPOTIFY: &str = "https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F";
const UNKNOWN: &str = "Unknown site";
const SIGNED_OUT: &str = "Sign in first.";
static OPEN: Mutex<Option<Child>> = Mutex::new(None);

fn known(service: &str) -> Result<&str, String> { if service == "spotify" || site(service).is_some() { Ok(service) } else { Err(UNKNOWN.into()) } }
fn site(service: &str) -> Option<&'static crate::Site> { crate::SITES.iter().find(|site| site.key == service) }
fn now() -> u64 { std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0) }
fn signed(dir: &Path, service: &str) -> bool {
    match service {
        "spotify" => crate::music_spotify_account::saved(dir).is_some(),
        _ => site(service).is_some_and(|site| crate::cookies::has_saved_session_file(&crate::site_cookie_file(dir, site), site.hosts, site.signed_in, now())),
    }
}
/// Whose sign-in serves: the player's own, else the one Deviload already keeps.
fn holder(own: &Path, deviload: Option<&Path>, service: &str) -> Option<(PathBuf, &'static str)> {
    if signed(own, service) { return Some((own.to_owned(), "own")); }
    deviload.filter(|dir| signed(dir, service)).map(|dir| (dir.to_owned(), "deviload"))
}
pub fn youtube_session(own: &Path, deviload: Option<&Path>) -> Option<PathBuf> { holder(own, deviload, "youtube").map(|(dir, _)| dir.join("youtube-cookies.txt")) }

fn status(own: &Path, deviload: Option<&Path>) -> Value {
    let one = |service| holder(own, deviload, service).map(|(_, who)| who).unwrap_or("");
    json!({"youtube": one("youtube"), "spotify": one("spotify"), "instagram": one("instagram"), "tiktok": one("tiktok"), "x": one("x")})
}
/// Closes a sign-in window left open, also when the player itself goes.
pub fn close() { if let Ok(mut open) = OPEN.lock() { if let Some(mut child) = open.take() { let _ = child.kill(); let _ = child.wait(); } } }

fn sign_in(own: &Path, service: &str, proxy: &str) -> Result<(), String> {
    const FAILED: &str = "Could not open the sign-in window.";
    fs::create_dir_all(own).map_err(|_| FAILED)?;
    close();
    let mut command = crate::command(&std::env::current_exe().map_err(|_| FAILED)?);
    command.args(["--sign-in", service]).arg(own).env("DEVILMUSIC_PROXY", proxy)
        .stdin(std::process::Stdio::null()).stdout(std::process::Stdio::null()).stderr(std::process::Stdio::null());
    let child = command.spawn().map_err(|_| FAILED)?;
    let id = child.id();
    *OPEN.lock().map_err(|_| FAILED)? = Some(child);
    loop {
        thread::sleep(Duration::from_millis(200));
        let mut open = OPEN.lock().map_err(|_| FAILED)?;
        // Another window took its place, or it was closed from the player.
        let Some(child) = open.as_mut().filter(|child| child.id() == id) else { return Ok(()) };
        match child.try_wait() { Ok(None) => {}, Ok(Some(code)) => { *open = None; return if code.code() == Some(3) { Err(FAILED.into()) } else { Ok(()) } } Err(_) => { *open = None; return Err(FAILED.into()) } }
    }
}
fn sign_out(own: &Path, service: &str) -> Result<(), String> {
    close();
    let file = own.join(if service == "spotify" { "spotify-session.json".to_owned() } else { format!("{service}-cookies.txt") });
    if file.exists() { fs::remove_file(&file).map_err(|_| "Could not remove the saved sign-in.")?; }
    // The window's own profile goes too, so the next sign-in can choose another account.
    let profile = own.join(format!("{service}-window"));
    for _ in 0..20 { if !profile.exists() || fs::remove_dir_all(&profile).is_ok() { return Ok(()); } thread::sleep(Duration::from_millis(250)); }
    Err("Could not remove the saved sign-in.".into())
}
/// The sign-in a download of this link needs, as a copy in the queue's own folder: yt-dlp writes the file back when it ends, and
/// neither the saved sign-in nor Deviload's files may change under it. Signed out means the copy goes too.
pub fn for_download(site: &crate::Site, dir: &Path) -> Option<PathBuf> {
    let copy = crate::site_cookie_file(dir, site);
    // A test never looks for the sign-ins of whoever runs it.
    if cfg!(test) { return Some(copy).filter(|file| file.is_file()); }
    match holder(&dir.with_file_name("accounts"), crate::music_core::deviload().as_deref(), site.key) {
        Some((from, _)) => fs::read_to_string(crate::site_cookie_file(&from, site)).ok().and_then(|text| crate::write_private(&copy, &text).ok()).map(|_| copy),
        None => { let _ = fs::remove_file(&copy); None }
    }
}
/// yt-dlp writes its cookie file back when it ends: it gets a copy, and the saved sign-in stays as it is.
pub fn with_copy<T>(session: &Path, work: impl FnOnce(&Path) -> Result<T, String>) -> Result<T, String> {
    let dir = tempfile::tempdir().map_err(|e| e.to_string())?;
    let copy = dir.path().join("session.txt");
    fs::copy(session, &copy).map_err(|_| SIGNED_OUT)?;
    work(&copy)
}
fn library(own: &Path, deviload: Option<&Path>, service: &str) -> Result<Value, String> {
    if !["youtube", "spotify"].contains(&service) { return Err(UNKNOWN.into()); }
    let (dir, _) = holder(own, deviload, service).ok_or(SIGNED_OUT)?;
    if service == "youtube" { with_copy(&dir.join("youtube-cookies.txt"), crate::music_account_import::library_from) } else { crate::music_spotify_account::library_from(&dir) }
}

pub fn call(name: &str, args: &Value, own: &Path, deviload: Option<&Path>, proxy: &str) -> Result<Value, String> {
    let service = args["service"].as_str().unwrap_or("");
    match name {
        "accountStatus" => {}
        "accountOpen" => sign_in(own, known(service)?, proxy)?,
        "accountClose" => close(),
        "accountLeave" => sign_out(own, known(service)?)?,
        "accountLibrary" => return library(own, deviload, known(service)?),
        _ => return Err("Unknown command".into()),
    }
    Ok(status(own, deviload))
}

/// The window itself: runs in its own process and ends with it. 0: done or closed, 3: it could not open.
pub fn window(service: &str, own: &Path) -> i32 {
    let Ok(service) = known(service).map(str::to_owned) else { return 3 };
    let dir = own.to_owned();
    let proxy = std::env::var("DEVILMUSIC_PROXY").unwrap_or_default();
    let app = tauri::Builder::default().setup(move |app| {
        let (youtube, other) = (service == "youtube", site(&service).filter(|site| site.key != "youtube"));
        let address = site(&service).map_or(SPOTIFY, |site| site.sign_in);
        let (saved_to, once) = (dir.clone(), Arc::new(AtomicBool::new(false)));
        let mut builder = tauri::WebviewWindowBuilder::new(app, "signin", tauri::WebviewUrl::External(address.parse()?))
            .title(format!("{} · Deviload", site(&service).map_or("Spotify", |site| site.name)))
            .inner_size(520.0, 760.0).min_inner_size(420.0, 560.0).center().focused(true)
            .data_directory(dir.join(format!("{service}-window")))
            .on_page_load(move |window, payload| {
                if payload.event() != tauri::webview::PageLoadEvent::Finished { return; }
                let host = payload.url().host_str().unwrap_or("").to_ascii_lowercase();
                if youtube {
                    // Google may show its own pages after the password; those are past the sign-in.
                    if crate::after_google_sign_in(&host) && !once.swap(true, Ordering::Relaxed) { let _ = window.navigate(crate::YOUTUBE_SIGN_IN.parse().unwrap()); return; }
                    if host != "youtube.com" && !host.ends_with(".youtube.com") { return; }
                } else if let Some(site) = other { if !site.matches(&host) { return; } }
                else if host != "open.spotify.com" { return; }
                let dir = saved_to.clone();
                // Reading cookies on the page-load thread deadlocks WebView2.
                thread::spawn(move || {
                    let done = if youtube { crate::save_session(&window, &dir).unwrap_or(false) } else if let Some(site) = other { crate::save_site_session(&window, &dir, site).unwrap_or(false) } else { crate::music_spotify_account::keep(&window, &dir) };
                    if done { use tauri::Manager; window.app_handle().exit(0); }
                });
            });
        if let Ok(url) = proxy.parse() { if !proxy.is_empty() { builder = builder.proxy_url(url); } }
        builder.build()?;
        Ok(())
    }).build(crate::context());
    match app { Ok(app) => { app.run(|_, _| {}); 0 } Err(_) => 3 }
}

#[cfg(test)]
mod tests {
    use super::*;
    const YT: &str = "# Netscape HTTP Cookie File\n.youtube.com\tTRUE\t/\tTRUE\t0\tLOGIN_INFO\tsecret\n";

    #[test]
    fn the_players_own_sign_in_comes_first_and_deviloads_is_never_touched() {
        let (own, other) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
        assert_eq!(status(own.path(), Some(other.path())), json!({"youtube": "", "spotify": "", "instagram": "", "tiktok": "", "x": ""}));
        fs::write(other.path().join("youtube-cookies.txt"), YT).unwrap();
        assert_eq!(status(own.path(), Some(other.path()))["youtube"], "deviload");
        assert_eq!(status(own.path(), None)["youtube"], "");
        fs::write(own.path().join("youtube-cookies.txt"), YT).unwrap();
        assert_eq!(status(own.path(), Some(other.path()))["youtube"], "own");
        fs::create_dir_all(own.path().join("youtube-window/EBWebView")).unwrap();
        call("accountLeave", &json!({"service": "youtube"}), own.path(), Some(other.path()), "").unwrap();
        assert!(!own.path().join("youtube-cookies.txt").exists() && !own.path().join("youtube-window").exists());
        assert_eq!(fs::read_to_string(other.path().join("youtube-cookies.txt")).unwrap(), YT);
    }
    #[test]
    fn a_reader_that_rewrites_its_file_does_not_change_the_saved_one() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("youtube-cookies.txt");
        fs::write(&file, YT).unwrap();
        with_copy(&file, |copy| fs::write(copy, "changed").map_err(|e| e.to_string())).unwrap();
        assert_eq!(fs::read_to_string(&file).unwrap(), YT);
    }
    #[test]
    fn only_the_two_sites_and_only_when_signed_in() {
        let own = tempfile::tempdir().unwrap();
        assert!(call("accountOpen", &json!({"service": "../evil"}), own.path(), None, "").is_err());
        for service in ["youtube", "spotify"] { assert_eq!(call("accountLibrary", &json!({"service": service}), own.path(), None, "").unwrap_err(), SIGNED_OUT); }
    }
}

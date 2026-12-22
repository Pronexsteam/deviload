//! The short looping video two music services publish for a song, tried before our own loop of the song's video:
//! Spotify Canvas (only for a person who signed in to Spotify in Deviload: Spotify shows a Canvas to nobody else)
//! and Apple Music's animated album artwork (public). A bounded script looks the song up and answers with
//! addresses; the file is downloaded here, from those two hosts only, into a cache of its own.
//! Each song is asked about once: what was found, or that nothing was, is remembered on disk.
use serde_json::{json, Map, Value};
use sha2::{Digest, Sha256};
use std::{fs, path::{Path, PathBuf}, sync::Mutex, time::{Duration, SystemTime, UNIX_EPOCH}};
use tauri::Manager;

const FOLDER: &str = "music-canvas-v1";
const INDEX: &str = "index.json";
const REMEMBERED: usize = 3000;
// "Nothing found" is asked again after a while: artists add a Canvas later.
const MISS_SECONDS: u64 = 14 * 24 * 3600;
// The web tokens the script keeps between songs: in memory only, gone when Deviload closes.
static STATE: Mutex<String> = Mutex::new(String::new());
// One song at a time: the song playing, then the one after it.
static LOOKUP: Mutex<()> = Mutex::new(());

fn now() -> u64 { SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0) }
fn song_key(title: &str, artist: &str) -> String {
    format!("{:x}", Sha256::digest(format!("{}\n{}", super::normalized(title), super::normalized(artist)).as_bytes()))
}
// Only a video file on the host each service serves these from.
fn source_url(kind: &str, raw: &str) -> bool {
    let host = match kind { "spotify" => "canvaz.scdn.co", "apple" => "mvod.itunes.apple.com", _ => return false };
    url::Url::parse(raw).is_ok_and(|u| u.scheme() == "https" && u.host_str() == Some(host) && u.port_or_known_default() == Some(443)
        && u.username().is_empty() && u.password().is_none() && u.path().ends_with(".mp4") && u.query().is_none() && raw.len() <= 700)
}
fn file_name(name: &str) -> bool { name.len() == 68 && name.ends_with(".mp4") && name[..64].bytes().all(|b| b.is_ascii_hexdigit()) }

enum Known { File(String, PathBuf), Nothing, Ask }
// What is already remembered about a song. A miss recorded while signed out of Spotify is asked again once the
// person has signed in, because a whole source was not tried.
fn known(entry: Option<&Value>, cache: &Path, signed: bool, now: u64) -> Known {
    let Some(entry) = entry else { return Known::Ask };
    if let (Some(kind), Some(name)) = (entry["kind"].as_str(), entry["file"].as_str()) {
        if matches!(kind, "spotify" | "apple") && file_name(name) {
            let file = cache.join(name);
            if fs::symlink_metadata(&file).is_ok_and(|m| m.is_file() && !m.file_type().is_symlink() && m.len() > 12) { return Known::File(kind.to_owned(), file); }
        }
        return Known::Ask;
    }
    let at = entry["at"].as_u64().unwrap_or(0);
    if entry["none"] == true && now.saturating_sub(at) < MISS_SECONDS && (entry["signed"] == true || !signed) { return Known::Nothing; }
    Known::Ask
}
fn read_index(cache: &Path) -> Map<String, Value> {
    fs::read(cache.join(INDEX)).ok().filter(|bytes| bytes.len() <= 4 * 1024 * 1024)
        .and_then(|bytes| serde_json::from_slice::<Value>(&bytes).ok()).and_then(|value| value.as_object().cloned()).unwrap_or_default()
}
fn write_index(cache: &Path, mut index: Map<String, Value>) {
    if index.len() > REMEMBERED {
        let mut ages: Vec<(u64, String)> = index.iter().map(|(key, value)| (value["at"].as_u64().unwrap_or(0), key.clone())).collect();
        ages.sort();
        for (_, key) in ages.into_iter().take(index.len() - REMEMBERED) { index.remove(&key); }
    }
    let temp = cache.join("index.part");
    if fs::write(&temp, Value::Object(index).to_string()).is_ok() && fs::rename(&temp, cache.join(INDEX)).is_err() { let _ = fs::remove_file(&temp); }
}

// Runs the lookup script in its own bounded Deno process: network to Spotify's and Apple's web-player hosts only,
// no files, and only the environment named here. The sign-in cookie travels in the environment, never on the
// command line, and only when the Spotify source applies.
fn ask(query: &Value, cookie: Option<&str>) -> Option<Value> {
    let root = dirs::cache_dir()?.join("com.deviload.desktop").join("canvas-sources");
    fs::create_dir_all(&root).ok()?;
    // Written again whenever they differ: a writable cache is never trusted as code.
    let scripts: [(&str, &[u8]); 2] = [("spotify-import.mjs", &include_bytes!("../spotify-import.mjs")[..]), ("canvas-sources.mjs", &include_bytes!("../canvas-sources.mjs")[..])];
    for (name, bytes) in scripts {
        let path = root.join(name);
        if fs::read(&path).ok().as_deref() != Some(bytes) { fs::write(&path, bytes).ok()?; }
    }
    let mut command = crate::command(&crate::binary("deno").ok()?);
    command.env_clear();
    for name in ["SystemRoot", "TEMP", "TMP"] { if let Some(value) = std::env::var_os(name) { command.env(name, value); } }
    let state = STATE.lock().ok()?.clone();
    command.env("DEVILOAD_CANVAS_QUERY", query.to_string()).env("DEVILOAD_CANVAS_STATE", state);
    // The script asks for the cookie by name even when there is none: without the permission that question alone ends it.
    let allowed = "DEVILOAD_CANVAS_QUERY,DEVILOAD_CANVAS_STATE,DEVILOAD_SPOTIFY_SESSION";
    if let Some(cookie) = cookie { command.env("DEVILOAD_SPOTIFY_SESSION", cookie); }
    command.current_dir(&root).args(["run", "--no-config", "--no-npm", "--no-remote", "--no-prompt",
        "--allow-net=open.spotify.com,open.spotifycdn.com,clienttoken.spotify.com,api-partner.spotify.com,code.thetadev.de,music.apple.com,amp-api.music.apple.com,mvod.itunes.apple.com"])
        .arg(format!("--allow-env={allowed}")).arg(root.join("canvas-sources.mjs"));
    let output = crate::engine_update::json_output_large(&mut command, Duration::from_secs(45)).ok()?;
    let data: Value = serde_json::from_slice(&output.stdout).ok()?;
    if let Some(state) = data["state"].as_str().filter(|state| state.len() <= 512 * 1024) { *STATE.lock().ok()? = state.to_owned(); }
    Some(data)
}

fn download(cache: &Path, kind: &str, address: &str, proxy: &str) -> Option<PathBuf> {
    if !source_url(kind, address) { return None; }
    let file = cache.join(format!("{:x}.mp4", Sha256::digest(address.as_bytes())));
    let stored = |file: &Path| fs::symlink_metadata(file).is_ok_and(|m| m.is_file() && !m.file_type().is_symlink() && m.len() > 12 && m.len() <= super::CLIP_LIMIT);
    if stored(&file) { return Some(file); }
    let _ = rustls::crypto::ring::default_provider().install_default();
    let mut builder = reqwest::blocking::Client::builder().timeout(Duration::from_secs(25)).connect_timeout(Duration::from_secs(4))
        .redirect(reqwest::redirect::Policy::none()).user_agent(concat!("Deviload/", env!("CARGO_PKG_VERSION")));
    if !proxy.is_empty() { builder = builder.proxy(reqwest::Proxy::all(proxy).ok()?); }
    let bytes = super::bounded(builder.build().ok()?.get(address).send().ok()?, super::CLIP_LIMIT)?;
    if bytes.len() < 12 || &bytes[4..8] != b"ftyp" { return None; }
    // The oldest clips make room; the index is not a clip and is never counted or removed.
    let mut files = super::cache_files(cache);
    files.sort_by_key(|f| f.2);
    let mut total: u64 = files.iter().map(|f| f.1).sum();
    for (path, len, _) in files {
        if total + bytes.len() as u64 <= super::CACHE_LIMIT { break; }
        if fs::remove_file(path).is_ok() { total = total.saturating_sub(len); }
    }
    if total + bytes.len() as u64 > super::CACHE_LIMIT { return None; }
    let temp = file.with_extension("part");
    let _ = fs::remove_file(&temp);
    use std::io::Write;
    let mut out = fs::OpenOptions::new().write(true).create_new(true).open(&temp).ok()?;
    let written = out.write_all(&bytes).and_then(|_| out.sync_all());
    drop(out);
    if written.is_err() || fs::rename(&temp, &file).is_err() { let _ = fs::remove_file(&temp); return None; }
    Some(file)
}

pub(crate) fn find(dir: &Path, title: &str, artist: &str, duration: f64, cookie: Option<&str>, proxy: &str) -> Option<(String, PathBuf)> {
    if title.len() > 1000 || artist.len() > 500 || title.trim().is_empty() || artist.trim().is_empty() { return None; }
    let _one = LOOKUP.lock().ok()?;
    let cache = dir.join(FOLDER);
    fs::create_dir_all(&cache).ok()?;
    if fs::symlink_metadata(&cache).ok()?.file_type().is_symlink() { return None; }
    let key = song_key(title, artist);
    let mut index = read_index(&cache);
    let signed = cookie.is_some();
    match known(index.get(&key), &cache, signed, now()) {
        Known::File(kind, file) => return Some((kind, file)),
        Known::Nothing => return None,
        Known::Ask => {}
    }
    let artists: Vec<&str> = artist.split(", ").map(str::trim).filter(|name| !name.is_empty()).take(10).collect();
    let seconds = if duration.is_finite() && duration > 0.0 { duration } else { 0.0 };
    let answer = ask(&json!({"title": title, "artists": artists, "duration": seconds}), cookie)?;
    // Spotify's first, then Apple's: the first that downloads is the song's video.
    let offered: Vec<&Value> = answer["found"].as_array().into_iter().flatten().take(2).collect();
    for found in &offered {
        let (Some(kind), Some(address)) = (found["kind"].as_str(), found["url"].as_str()) else { continue };
        if let Some(file) = download(&cache, kind, address, proxy) {
            let name = file.file_name()?.to_str()?.to_owned();
            index.insert(key.clone(), json!({"kind": kind, "file": name, "at": now()}));
            write_index(&cache, index);
            return Some((kind.to_owned(), file));
        }
    }
    // Addresses that would not download say nothing about the song: it is asked again another time.
    if !offered.is_empty() { return None; }
    // Nothing found is remembered only when both services really answered. A cookie that no longer signs in counts
    // as signed out, so the song is asked again after a new sign-in.
    if answer["failed"] != true && answer["found"].as_array().is_some_and(Vec::is_empty) {
        index.insert(key, json!({"none": true, "signed": signed && answer["signedOut"] != true, "at": now()}));
        write_index(&cache, index);
    }
    None
}

/// The song's Spotify Canvas or Apple Music animated artwork as a local file, or nothing. private_session: the
/// person's Spotify sign-in is left out, so nothing about what plays reaches their account.
#[tauri::command]
pub async fn music_canvas_source(title: String, artist: String, duration: Option<f64>, private_session: Option<bool>, engine: tauri::State<'_, crate::Engine>, app: tauri::AppHandle) -> Result<Option<Value>, String> {
    let dir = engine.dir.clone();
    let proxy = crate::stored_proxy(&dir);
    let cookie = if private_session.unwrap_or(false) { None } else { crate::music_spotify_account::saved(&dir) };
    let found = tauri::async_runtime::spawn_blocking(move || find(&dir, &title, &artist, duration.unwrap_or(0.0), cookie.as_deref(), &proxy)).await.ok().flatten();
    let Some((kind, file)) = found else { return Ok(None) };
    app.asset_protocol_scope().allow_file(&file).map_err(|e| e.to_string())?;
    Ok(Some(json!({"kind": kind, "path": file.to_string_lossy()})))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_video_files_on_the_two_services_hosts_are_downloaded() {
        assert!(source_url("spotify", "https://canvaz.scdn.co/upload/artist/abc/video/def-123.cnvs.mp4"));
        assert!(source_url("apple", "https://mvod.itunes.apple.com/itunes-assets/HLSMusic/v4/a/b/P1_video_486x486-.mp4"));
        for (kind, address) in [("spotify", "https://mvod.itunes.apple.com/a.mp4"), ("apple", "https://canvaz.scdn.co/a.mp4"), ("other", "https://canvaz.scdn.co/a.mp4"),
            ("spotify", "http://canvaz.scdn.co/a.mp4"), ("spotify", "https://canvaz.scdn.co/a.jpg"), ("spotify", "https://canvaz.scdn.co:444/a.mp4"),
            ("spotify", "https://user@canvaz.scdn.co/a.mp4"), ("spotify", "https://canvaz.scdn.co.evil.example/a.mp4"), ("apple", "https://mvod.itunes.apple.com/a.mp4?x=1"), ("apple", "file:///a.mp4")] {
            assert!(!source_url(kind, address), "{kind} {address}");
        }
    }

    #[test]
    fn a_song_is_asked_about_once_until_something_changes() {
        let dir = tempfile::tempdir().unwrap();
        let name = format!("{}.mp4", "a".repeat(64));
        fs::write(dir.path().join(&name), b"0000ftypisom-clip").unwrap();
        // Found before and still on disk: used as it is.
        assert!(matches!(known(Some(&json!({"kind":"apple","file":name,"at":1})), dir.path(), false, 100), Known::File(kind, _) if kind == "apple"));
        // The file is gone, or the entry names something that is not one of our clips: asked again.
        assert!(matches!(known(Some(&json!({"kind":"apple","file":format!("{}.mp4", "b".repeat(64)),"at":1})), dir.path(), false, 100), Known::Ask));
        assert!(matches!(known(Some(&json!({"kind":"apple","file":"../secret.mp4","at":1})), dir.path(), false, 100), Known::Ask));
        // Nothing found, recently: not asked again...
        assert!(matches!(known(Some(&json!({"none":true,"signed":false,"at":100})), dir.path(), false, 200), Known::Nothing));
        // ...until it is old, or the person has signed in to Spotify since (a source that was never tried).
        assert!(matches!(known(Some(&json!({"none":true,"signed":false,"at":100})), dir.path(), false, 100 + MISS_SECONDS), Known::Ask));
        assert!(matches!(known(Some(&json!({"none":true,"signed":false,"at":100})), dir.path(), true, 200), Known::Ask));
        assert!(matches!(known(Some(&json!({"none":true,"signed":true,"at":100})), dir.path(), true, 200), Known::Nothing));
        assert!(matches!(known(None, dir.path(), false, 100), Known::Ask));
    }

    #[test]
    fn what_is_remembered_survives_and_stays_bounded() {
        let dir = tempfile::tempdir().unwrap();
        assert!(read_index(dir.path()).is_empty());
        let mut index = Map::new();
        for n in 0..REMEMBERED + 5 { index.insert(format!("song{n}"), json!({"none":true,"signed":false,"at":n})); }
        write_index(dir.path(), index);
        let kept = read_index(dir.path());
        assert_eq!(kept.len(), REMEMBERED);
        assert!(!kept.contains_key("song0") && kept.contains_key(&format!("song{}", REMEMBERED + 4)));
        // The same song is the same key however it is spelled; another artist is another song.
        assert_eq!(song_key("Blinding Lights", "The Weeknd"), song_key("blinding  lights!", "the weeknd"));
        assert_ne!(song_key("Blinding Lights", "The Weeknd"), song_key("Blinding Lights", "Someone Else"));
    }
}

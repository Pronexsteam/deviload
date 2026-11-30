//! Offline music on the phone: a song is saved whole into `<app data>/offline/<id>.m4a` and its cover into
//! `<id>.jpg`, with what the library shows recorded in `offline/index.json`. The audio is found exactly as for
//! playback (`playback::resolve_download`: the VISIONOS client, itag 140, the shared cooldown and pace) and fetched
//! in the relay's pieces (the signed link's `range=` field), one song at a time from a queue.
//!
//! `music_downloaded` and `music_offline_source` keep the desktop names, arguments and answers
//! (`src-tauri/src/music_offline.rs`), so the shared page lists saved songs under Downloaded music and plays the
//! file instead of streaming whenever one is saved.
//!
//! Rate limits are respected, never worked around: a 429 starts the shared cooldown and stops the song, a 401/403
//! stops it, and only a network failure is tried again. Signed links are never logged.
//!
//! iCloud backup: iOS backs up Application Support unless a file carries NSURLIsExcludedFromBackupKey, which only
//! Foundation can set (`NSURL setResourceValue:forKey:error:`); plain Rust has no call for it, so the folder is
//! still backed up. Excluding it needs an iOS-only `objc2-foundation` call in `offline_folder`.
use crate::music_audio::{trusted_url, PlaybackLimit, SourceError};
use reqwest::{blocking::Client, header};
use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};
use sha2::{Digest, Sha256};
use std::{collections::VecDeque, fs, io::{Read, Write}, path::{Path, PathBuf}, sync::{Arc, Mutex, atomic::{AtomicBool, Ordering}}, time::{Duration, Instant, SystemTime, UNIX_EPOCH}};
use tauri::{Emitter, Manager};

const FOLDER: &str = "offline";
const INDEX: &str = "index.json";
const INDEX_LIMIT: u64 = 16 * 1024 * 1024;
const MAX_SONGS: usize = 5000;
const MAX_PENDING: usize = 2000;
/// The relay's piece size (`music_audio::CHUNK`).
const CHUNK: u64 = 512 * 1024;
const COVER_LIMIT: u64 = 2 * 1024 * 1024;
const PROGRESS: &str = "mobile-offline-progress";
const DONE: &str = "mobile-offline-done";
const CANCELLED: &str = "Cancelled";
const INVALID: &str = "Invalid music request";
const FAILED: &str = "Could not save this song";

/// Only YouTube video ids name a saved song, so an id can never become a path outside the folder.
pub(crate) fn video_id(id: &str) -> bool { id.len() == 11 && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-') }
fn now_seconds() -> u64 { SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0) }

fn offline_folder(dir: &Path) -> PathBuf { dir.join(FOLDER) }
fn audio_path(folder: &Path, id: &str) -> PathBuf { folder.join(format!("{id}.m4a")) }
fn part_path(folder: &Path, id: &str) -> PathBuf { folder.join(format!("{id}.m4a.part")) }
fn cover_path(folder: &Path, id: &str) -> PathBuf { folder.join(format!("{id}.jpg")) }

// Copied from desktop `music.rs` image_url: the picture hosts the app already trusts (and its img-src allows).
fn image_url(raw: &str) -> bool {
    raw.len() <= 2048 && url::Url::parse(raw).ok().is_some_and(|u| u.scheme() == "https" && u.username().is_empty() && u.password().is_none() && u.port().is_none() && u.host_str().is_some_and(|h|
        matches!(h, "i.ytimg.com" | "lh3.googleusercontent.com" | "yt3.googleusercontent.com" | "yt3.ggpht.com")
            || (h == "music.youtube.com" && u.path().starts_with("/image/"))
            || (h == "www.gstatic.com" && ["/youtube/", "/music/"].iter().any(|path| u.path().starts_with(path)))))
}

// ---------------------------------------------------------------------------------------------------------------
// index.json

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Song {
    id: String,
    title: String,
    #[serde(default)]
    artists: Vec<String>,
    #[serde(default)]
    album: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    duration: Option<u32>,
    /// The cover's original address, kept for the list; the saved picture is `<id>.jpg` when `cover` is set.
    #[serde(default)]
    artwork: String,
    size: u64,
    #[serde(default)]
    cover: bool,
    #[serde(default)]
    added: u64,
}

#[derive(Debug, Default, PartialEq, Serialize, Deserialize)]
struct Index { version: u32, songs: Vec<Song> }

/// Every read-modify-write of index.json and every removal of a saved song's files happens under this lock.
static INDEX_LOCK: Mutex<()> = Mutex::new(());

fn read_index(folder: &Path) -> Index {
    let path = folder.join(INDEX);
    let Ok(bytes) = fs::metadata(&path).and_then(|meta| if meta.len() > INDEX_LIMIT { Err(std::io::Error::other("too large")) } else { fs::read(&path) }) else { return Index::default() };
    let mut index: Index = serde_json::from_slice(&bytes).unwrap_or_default();
    let mut seen = std::collections::HashSet::new();
    index.songs.retain(|song| video_id(&song.id) && song.size > 0 && seen.insert(song.id.clone()));
    index.songs.truncate(MAX_SONGS);
    index
}

fn write_index(folder: &Path, index: &Index) -> Result<(), String> {
    let text = serde_json::to_vec(&Index { version: 1, songs: index.songs.clone() }).map_err(|_| FAILED)?;
    let temporary = folder.join(format!("{INDEX}.tmp"));
    let written = fs::write(&temporary, text).and_then(|_| fs::rename(&temporary, folder.join(INDEX)));
    if written.is_err() { let _ = fs::remove_file(&temporary); }
    written.map_err(|_| FAILED.into())
}

/// A song counts as saved only while its whole file is there.
fn stored(folder: &Path, song: &Song) -> bool { fs::metadata(audio_path(folder, &song.id)).is_ok_and(|meta| meta.is_file() && meta.len() == song.size) }

fn saved_song(folder: &Path, id: &str) -> Option<Song> {
    if !video_id(id) { return None; }
    read_index(folder).songs.into_iter().find(|song| song.id == id).filter(|song| stored(folder, song))
}

/// Saved songs, newest first.
fn saved_songs(folder: &Path) -> Vec<Song> {
    let mut songs: Vec<Song> = read_index(folder).songs.into_iter().filter(|song| stored(folder, song)).collect();
    songs.sort_by(|a, b| b.added.cmp(&a.added));
    songs
}

fn record(folder: &Path, song: Song) -> Result<(), String> {
    let mut index = read_index(folder);
    index.songs.retain(|old| old.id != song.id);
    index.songs.insert(0, song);
    index.songs.truncate(MAX_SONGS);
    write_index(folder, &index)
}

fn delete_files(folder: &Path, id: &str) {
    for path in [audio_path(folder, id), part_path(folder, id), cover_path(folder, id)] { let _ = fs::remove_file(path); }
}

/// The address the page loads a saved cover from: `music-art://localhost/<sha256 of the id>.jpg`, the form the
/// shared artwork code accepts for pictures kept on the device (`localArtworkUrl`).
fn cover_name(id: &str) -> String { format!("{:x}", Sha256::digest(id.as_bytes())) }
fn image(song: &Song) -> String {
    if song.cover { format!("music-art://localhost/{}.jpg", cover_name(&song.id)) } else { song.artwork.clone() }
}

// ---------------------------------------------------------------------------------------------------------------
// Saving a song

#[derive(Clone, Debug, PartialEq)]
struct Track { id: String, title: String, artists: Vec<String>, album: String, duration: Option<u32>, artwork: String }

fn clean(value: &str, limit: usize) -> String {
    value.chars().filter(|c| !c.is_control()).collect::<String>().trim().chars().take(limit).collect()
}

impl Track {
    fn new(id: String, title: String, artist: Option<String>, artists: Option<Vec<String>>, album: Option<String>, artwork: Option<String>, duration: Option<f64>) -> Result<Self, String> {
        let title = clean(&title, 1024);
        if !video_id(&id) || title.is_empty() { return Err(INVALID.into()); }
        let mut names: Vec<String> = artists.unwrap_or_default().iter().map(|name| clean(name, 256)).filter(|name| !name.is_empty()).take(16).collect();
        if names.is_empty() { names.extend(artist.map(|name| clean(&name, 256)).filter(|name| !name.is_empty())); }
        let artwork = artwork.filter(|raw| image_url(raw)).unwrap_or_default();
        let duration = duration.filter(|seconds| seconds.is_finite() && *seconds > 0.0 && *seconds < 86400.0).map(|seconds| seconds.round() as u32);
        Ok(Self { id, title, artists: names, album: clean(&album.unwrap_or_default(), 512), duration, artwork })
    }
}

#[derive(Default)]
struct Queue { pending: VecDeque<Track>, active: Option<Active>, running: bool }
struct Active { id: String, received: u64, total: u64, cancel: Arc<AtomicBool> }
static QUEUE: Mutex<Queue> = Mutex::new(Queue { pending: VecDeque::new(), active: None, running: false });

#[derive(Debug, PartialEq)]
enum Admission { Queued, Saved, Waiting }

/// Queues a song unless it is already saved, downloading or waiting.
fn admit(queue: &mut Queue, folder: &Path, track: Track) -> Result<Admission, String> {
    if saved_song(folder, &track.id).is_some() { return Ok(Admission::Saved); }
    if queue.active.as_ref().is_some_and(|active| active.id == track.id) || queue.pending.iter().any(|item| item.id == track.id) { return Ok(Admission::Waiting); }
    if queue.pending.len() >= MAX_PENDING { return Err("Too many songs are waiting to download.".into()); }
    queue.pending.push_back(track);
    Ok(Admission::Queued)
}

// Keep signed parameters byte-for-byte; only replace the byte-range field (desktop `music_audio::ranged_url`).
fn ranged_url(source: &url::Url, start: u64, end: u64) -> url::Url {
    let mut result = source.clone();
    let mut query = source.query().unwrap_or("").split('&').filter(|part| !part.is_empty() &&
        !url::form_urlencoded::parse(part.as_bytes()).any(|(key, _)| key == "range")).collect::<Vec<_>>().join("&");
    if !query.is_empty() { query.push('&'); }
    query.push_str(&format!("range={start}-{end}"));
    result.set_query(Some(&query));
    result
}

// The relay's transport: no decompression, redirects only to googlevideo, the VISIONOS agent.
fn audio_client() -> Result<Client, String> {
    let _ = rustls::crypto::ring::default_provider().install_default();
    Client::builder().no_gzip().no_brotli().connect_timeout(Duration::from_secs(6)).timeout(Duration::from_secs(40))
        .redirect(reqwest::redirect::Policy::custom(|attempt| {
            if attempt.previous().len() < 3 && trusted_url(attempt.url()) { attempt.follow() } else { attempt.stop() }
        }))
        .user_agent(crate::playback::VISIONOS_UA).build().map_err(|_| FAILED.into())
}

fn sleep_unless(duration: Duration, cancelled: &dyn Fn() -> bool) -> bool {
    let until = Instant::now() + duration;
    while Instant::now() < until {
        if cancelled() { return false; }
        std::thread::sleep(until.saturating_duration_since(Instant::now()).min(Duration::from_millis(50)));
    }
    true
}

/// One piece. A 429 notes the shared cooldown and a 401/403 stops at once; only network failures are retried.
fn fetch_piece(client: &Client, url: &url::Url, start: u64, end: u64, limit: &PlaybackLimit, cancelled: &dyn Fn() -> bool) -> Result<Vec<u8>, SourceError> {
    let length = end - start + 1;
    let mut last = SourceError::Network;
    for attempt in 0..3 {
        if attempt > 0 && !sleep_unless(Duration::from_secs(attempt), cancelled) { break; }
        if cancelled() { break; }
        if limit.active() { return Err(SourceError::Limited); }
        let fetched = (|| {
            // At least 32 KB/s, like the relay, never less than six seconds.
            let timeout = Duration::from_secs(6).max(Duration::from_millis(length / 32));
            let response = client.get(ranged_url(url, start, end)).timeout(timeout).send().map_err(|_| SourceError::Network)?;
            let status = response.status().as_u16();
            if !response.status().is_success() {
                #[cfg(debug_assertions)] eprintln!("Offline audio upstream status: {status}");
                if status == 429 {
                    limit.note(response.headers().get("Retry-After").and_then(|v| v.to_str().ok()).and_then(|v| crate::music_audio::retry_after_seconds(v, SystemTime::now())));
                }
                return Err(match status { 429 => SourceError::Limited, 401 | 403 => SourceError::Denied, 408 | 500..=599 => SourceError::Network, _ => SourceError::Invalid });
            }
            let mut bytes = Vec::with_capacity(length as usize);
            response.take(length + 1).read_to_end(&mut bytes).map_err(|_| SourceError::Network)?;
            if bytes.len() as u64 != length { return Err(SourceError::Network); }
            Ok(bytes)
        })();
        match fetched {
            Ok(bytes) => return Ok(bytes),
            Err(SourceError::Network) => last = SourceError::Network,
            Err(error) => return Err(error),
        }
    }
    Err(last)
}

/// The whole file into `part`, piece by piece, reporting the bytes received.
fn fetch_all(client: &Client, url: &url::Url, size: u64, part: &Path, limit: &PlaybackLimit, cancelled: &dyn Fn() -> bool, progress: &dyn Fn(u64, u64)) -> Result<(), String> {
    let mut file = fs::File::create(part).map_err(|_| FAILED)?;
    let mut start = 0;
    progress(0, size);
    while start < size {
        if cancelled() { return Err(CANCELLED.into()); }
        let end = (start + CHUNK - 1).min(size - 1);
        let bytes = fetch_piece(client, url, start, end, limit, cancelled).map_err(|error| if cancelled() { CANCELLED.to_owned() } else { error.to_string() })?;
        file.write_all(&bytes).map_err(|_| "Not enough space on this iPhone to save the song.")?;
        start = end + 1;
        progress(start, size);
    }
    file.sync_all().map_err(|_| FAILED.into())
}

/// The finished file replaces nothing until its size is exactly the format's `contentLength`.
fn finalize(part: &Path, target: &Path, size: u64) -> Result<(), String> {
    let length = fs::metadata(part).map(|meta| meta.len()).unwrap_or(0);
    if length != size {
        let _ = fs::remove_file(part);
        return Err("The downloaded song was incomplete. Try again.".into());
    }
    fs::rename(part, target).map_err(|_| { let _ = fs::remove_file(part); FAILED.into() })
}

/// A larger copy of the cover first (the page asks for the size it draws), then the address as given.
fn cover_candidates(raw: &str) -> Vec<String> {
    let mut candidates = Vec::new();
    if let Ok(url) = url::Url::parse(raw) {
        if url.host_str() == Some("i.ytimg.com") {
            if let Some((folder, name)) = url.path().rsplit_once('/') {
                if let Some((stem, extension)) = name.rsplit_once('.') {
                    if ["default", "mqdefault", "sddefault", "maxresdefault"].contains(&stem) {
                        let mut larger = url.clone();
                        larger.set_path(&format!("{folder}/hqdefault.{extension}"));
                        candidates.push(larger.to_string());
                    }
                }
            }
        } else if let Some(at) = raw.rfind('=') {
            // lh3/yt3 sizes: "=w120-h120-l90-rj" or "=s120".
            let (head, tail) = raw.split_at(at + 1);
            let digits = |text: &str| text.bytes().take_while(u8::is_ascii_digit).count();
            if let Some(rest) = tail.strip_prefix('w').filter(|rest| digits(rest) > 0) {
                let rest = &rest[digits(rest)..];
                if let Some(rest) = rest.strip_prefix("-h").filter(|rest| digits(rest) > 0) {
                    candidates.push(format!("{head}w544-h544{}", &rest[digits(rest)..]));
                }
            } else if let Some(rest) = tail.strip_prefix('s').filter(|rest| digits(rest) > 0) {
                candidates.push(format!("{head}s544{}", &rest[digits(rest)..]));
            }
        }
    }
    candidates.push(raw.to_owned());
    candidates.dedup();
    candidates.retain(|candidate| image_url(candidate));
    candidates
}

fn picture(bytes: &[u8]) -> Option<&'static str> {
    if bytes.starts_with(&[0xff, 0xd8, 0xff]) { Some("image/jpeg") }
    else if bytes.starts_with(b"\x89PNG\r\n\x1a\n") { Some("image/png") }
    else if bytes.len() > 12 && &bytes[..4] == b"RIFF" && &bytes[8..12] == b"WEBP" { Some("image/webp") }
    else { None }
}

/// Best effort: a song without its cover is still saved.
fn save_cover(raw: &str, target: &Path) -> bool {
    let _ = rustls::crypto::ring::default_provider().install_default();
    let Ok(client) = Client::builder().connect_timeout(Duration::from_secs(6)).timeout(Duration::from_secs(15))
        .redirect(reqwest::redirect::Policy::none()).build() else { return false };
    for candidate in cover_candidates(raw) {
        let Ok(response) = client.get(&candidate).header(header::ACCEPT, "image/jpeg,image/png;q=0.9,image/webp;q=0.8").send() else { continue };
        if !response.status().is_success() || response.content_length().is_some_and(|length| length > COVER_LIMIT) { continue; }
        let mut bytes = Vec::new();
        if response.take(COVER_LIMIT + 1).read_to_end(&mut bytes).is_err() || bytes.len() as u64 > COVER_LIMIT || picture(&bytes).is_none() { continue; }
        let temporary = target.with_extension("jpg.tmp");
        if fs::write(&temporary, &bytes).and_then(|_| fs::rename(&temporary, target)).is_ok() { return true; }
        let _ = fs::remove_file(&temporary);
    }
    false
}

fn download(dir: &Path, track: &Track, cancelled: &dyn Fn() -> bool, progress: &dyn Fn(u64, u64)) -> Result<(), String> {
    let folder = offline_folder(dir);
    fs::create_dir_all(&folder).map_err(|_| FAILED)?;
    if saved_song(&folder, &track.id).is_some() { return Ok(()); }
    let (url, size) = crate::playback::resolve_download(&track.id, dir, cancelled)?;
    if !trusted_url(&url) { return Err(FAILED.into()); }
    let limit = crate::playback::shared_limit();
    let (part, target) = (part_path(&folder, &track.id), audio_path(&folder, &track.id));
    let delivered = std::cell::Cell::new(0);
    let reporting = |received: u64, total: u64| { delivered.set(received); progress(received, total) };
    let fetched = audio_client().and_then(|client| fetch_all(&client, &url, size, &part, &limit, cancelled, &reporting));
    if let Err(error) = fetched {
        let _ = fs::remove_file(&part);
        // A refusal before any audio arrived refuses the song, as in the relay; a later one only ends the link.
        if error == SourceError::Denied.to_string() && delivered.get() == 0 { crate::music_engine::note_reserve_denial(&track.id); }
        return Err(error);
    }
    finalize(&part, &target, size)?;
    let cover = !track.artwork.is_empty() && !cancelled() && save_cover(&track.artwork, &cover_path(&folder, &track.id));
    let song = Song { id: track.id.clone(), title: track.title.clone(), artists: track.artists.clone(), album: track.album.clone(),
        duration: track.duration, artwork: track.artwork.clone(), size, cover, added: now_seconds() };
    // Removal takes the same lock after raising the cancel flag, so a removed song never reappears in the index.
    let _index = INDEX_LOCK.lock().unwrap();
    if cancelled() { delete_files(&folder, &track.id); return Err(CANCELLED.into()); }
    record(&folder, song).inspect_err(|_| delete_files(&folder, &track.id))
}

fn work(app: tauri::AppHandle, dir: PathBuf) {
    loop {
        let (track, cancel) = {
            let mut queue = QUEUE.lock().unwrap();
            let Some(track) = queue.pending.pop_front() else { queue.running = false; queue.active = None; return };
            let cancel = Arc::new(AtomicBool::new(false));
            queue.active = Some(Active { id: track.id.clone(), received: 0, total: 0, cancel: cancel.clone() });
            (track, cancel)
        };
        let cancelled = || cancel.load(Ordering::Relaxed);
        let progress = |received: u64, total: u64| {
            if let Some(active) = QUEUE.lock().unwrap().active.as_mut().filter(|active| active.id == track.id) { (active.received, active.total) = (received, total); }
            let _ = app.emit(PROGRESS, json!({"id": track.id, "received": received, "total": total}));
        };
        let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| download(&dir, &track, &cancelled, &progress)))
            .unwrap_or_else(|_| Err(FAILED.into()));
        QUEUE.lock().unwrap().active = None;
        let _ = app.emit(DONE, match result { Ok(()) => json!({"id": track.id}), Err(error) => json!({"id": track.id, "error": error}) });
    }
}

// ---------------------------------------------------------------------------------------------------------------
// Commands

/// Queues one song. Answers true when it was added, false when it is already saved, downloading or waiting.
#[tauri::command]
#[allow(clippy::too_many_arguments)]
pub async fn mobile_offline_save(id: String, title: String, artist: Option<String>, artists: Option<Vec<String>>, album: Option<String>, artwork: Option<String>, duration: Option<f64>, engine: tauri::State<'_, crate::Engine>, app: tauri::AppHandle) -> Result<bool, String> {
    let track = Track::new(id, title, artist, artists, album, artwork, duration)?;
    let dir = engine.dir.clone();
    tauri::async_runtime::spawn_blocking(move || {
        let mut queue = QUEUE.lock().unwrap();
        let admission = admit(&mut queue, &offline_folder(&dir), track)?;
        if admission == Admission::Queued && !queue.running {
            queue.running = true;
            if std::thread::Builder::new().name("offline-music".into()).spawn(move || work(app, dir)).is_err() {
                queue.running = false;
                queue.pending.clear();
                return Err(FAILED.to_owned());
            }
        }
        Ok(admission == Admission::Queued)
    }).await.map_err(|_| FAILED.to_owned())?
}

/// Stops a waiting or downloading song and deletes a saved one. Answers whether there was anything to remove.
#[tauri::command]
pub async fn mobile_offline_remove(id: String, engine: tauri::State<'_, crate::Engine>) -> Result<bool, String> {
    if !video_id(&id) { return Err(INVALID.into()); }
    let folder = offline_folder(&engine.dir);
    tauri::async_runtime::spawn_blocking(move || {
        let mut removed = {
            let mut queue = QUEUE.lock().unwrap();
            let waiting = queue.pending.len();
            queue.pending.retain(|track| track.id != id);
            let active = queue.active.as_ref().filter(|active| active.id == id).inspect(|active| active.cancel.store(true, Ordering::Relaxed)).is_some();
            active || queue.pending.len() != waiting
        };
        let _index = INDEX_LOCK.lock().unwrap();
        let mut index = read_index(&folder);
        let count = index.songs.len();
        index.songs.retain(|song| song.id != id);
        if index.songs.len() != count { write_index(&folder, &index)?; removed = true; }
        removed |= audio_path(&folder, &id).exists();
        delete_files(&folder, &id);
        Ok(removed)
    }).await.map_err(|_| FAILED.to_owned())?
}

/// Every saved song with what was recorded for it, newest first.
#[tauri::command]
pub async fn mobile_offline_list(engine: tauri::State<'_, crate::Engine>) -> Result<Vec<Value>, String> {
    let folder = offline_folder(&engine.dir);
    tauri::async_runtime::spawn_blocking(move || saved_songs(&folder).iter().map(|song| json!({
        "id": song.id, "title": song.title, "artists": song.artists, "album": song.album, "duration": song.duration,
        "artwork": song.artwork, "image": image(song), "size": song.size, "added": song.added,
    })).collect()).await.map_err(|_| FAILED.to_owned())
}

/// For each asked id that is saved, downloading or waiting: `{"<id>": {"state": "saved"|"downloading"|"queued",
/// "received": bytes, "total": bytes}}` (bytes only while downloading). Ids not listed are not saved.
#[tauri::command]
pub async fn mobile_offline_status(ids: Vec<String>, engine: tauri::State<'_, crate::Engine>) -> Result<Value, String> {
    if ids.len() > MAX_SONGS { return Err(INVALID.into()); }
    let folder = offline_folder(&engine.dir);
    tauri::async_runtime::spawn_blocking(move || {
        let saved: std::collections::HashSet<String> = saved_songs(&folder).into_iter().map(|song| song.id).collect();
        let queue = QUEUE.lock().unwrap();
        let mut states = Map::new();
        for id in ids.into_iter().filter(|id| video_id(id)) {
            let state = if saved.contains(&id) { json!({"state": "saved"}) }
                else if let Some(active) = queue.active.as_ref().filter(|active| active.id == id) { json!({"state": "downloading", "received": active.received, "total": active.total}) }
                else if queue.pending.iter().any(|track| track.id == id) { json!({"state": "queued"}) }
                else { continue };
            states.insert(id, state);
        }
        Value::Object(states)
    }).await.map_err(|_| FAILED.to_owned())
}

/// Desktop `music_downloaded`: the saved songs as catalog items for the library's Downloaded music section.
#[tauri::command]
pub async fn music_downloaded(engine: tauri::State<'_, crate::Engine>) -> Result<Vec<Value>, String> {
    let folder = offline_folder(&engine.dir);
    tauri::async_runtime::spawn_blocking(move || saved_songs(&folder).iter().take(1000).map(|song| {
        let mut item = json!({"id": song.id, "kind": "song", "title": song.title, "subtitle": song.artists.join(", "), "artists": song.artists, "image": image(song)});
        if let Some(duration) = song.duration { item["duration"] = json!(duration); }
        item
    }).collect()).await.map_err(|e| e.to_string())
}

/// Desktop `music_offline_source`: the saved file's path, allowed in the asset protocol scope, or None when the song
/// is not saved (the page then streams it). Local-library ids have no files on the phone.
#[tauri::command]
pub async fn music_offline_source(id: String, engine: tauri::State<'_, crate::Engine>, app: tauri::AppHandle) -> Result<Option<String>, String> {
    let folder = offline_folder(&engine.dir);
    let path = tauri::async_runtime::spawn_blocking(move || saved_song(&folder, &id).and_then(|song| audio_path(&folder, &song.id).canonicalize().ok()))
        .await.map_err(|e| e.to_string())?;
    if let Some(path) = path {
        app.asset_protocol_scope().allow_file(&path).map_err(|e| e.to_string())?;
        return Ok(Some(path.to_string_lossy().into_owned()));
    }
    Ok(None)
}

/// The `music-art` protocol: a saved cover by the sha256 of its song's id (`image`).
pub fn artwork(app: &tauri::AppHandle, request: tauri::http::Request<Vec<u8>>) -> tauri::http::Response<Vec<u8>> {
    let name = request.uri().path().trim_start_matches('/');
    let hash = name.strip_suffix(".jpg").filter(|hash| hash.len() == 64 && hash.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f')));
    let data = hash.and_then(|hash| {
        let folder = offline_folder(&app.try_state::<crate::Engine>()?.dir);
        let song = read_index(&folder).songs.into_iter().find(|song| song.cover && cover_name(&song.id) == hash)?;
        let path = cover_path(&folder, &song.id);
        if fs::metadata(&path).ok()?.len() > COVER_LIMIT { return None; }
        fs::read(path).ok()
    });
    let kind = data.as_deref().and_then(picture).unwrap_or("image/jpeg");
    tauri::http::Response::builder().status(if data.is_some() { 200 } else { 404 }).header("Content-Type", kind)
        .header("Access-Control-Allow-Origin", "*").header("Cache-Control", "private, max-age=86400").body(data.unwrap_or_default()).unwrap()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{io::BufRead, net::TcpListener, thread};

    fn song(id: &str, size: u64) -> Song {
        Song { id: id.into(), title: "Song".into(), artists: vec!["Artist".into()], album: "Album".into(), duration: Some(201),
            artwork: "https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg".into(), size, cover: true, added: 7 }
    }
    fn track(id: &str) -> Track { Track::new(id.into(), "Song".into(), Some("Artist".into()), None, None, None, None).unwrap() }

    #[test]
    fn index_round_trips_and_drops_unsafe_entries() {
        let dir = tempfile::tempdir().unwrap();
        let index = Index { version: 1, songs: vec![song("abcdefghijk", 10), song("zyxwvutsrq_", 20)] };
        write_index(dir.path(), &index).unwrap();
        assert_eq!(read_index(dir.path()), index);
        assert!(!dir.path().join("index.json.tmp").exists());
        // Unsafe or duplicate ids and empty files never come back from disk; a damaged index reads as empty.
        let mut bad = index.songs.clone();
        bad.push(song("../../etc/x", 5));
        bad.push(song("abcdefghijk", 30));
        bad.push(song("emptyfile01", 0));
        fs::write(dir.path().join(INDEX), serde_json::to_vec(&json!({"version": 1, "songs": bad})).unwrap()).unwrap();
        assert_eq!(read_index(dir.path()).songs, index.songs);
        fs::write(dir.path().join(INDEX), b"{not json").unwrap();
        assert_eq!(read_index(dir.path()), Index::default());
    }

    #[test]
    fn listed_songs_need_their_whole_file() {
        let dir = tempfile::tempdir().unwrap();
        record(dir.path(), song("abcdefghijk", 4)).unwrap();
        assert!(saved_song(dir.path(), "abcdefghijk").is_none());
        fs::write(audio_path(dir.path(), "abcdefghijk"), b"abc").unwrap();
        assert!(saved_songs(dir.path()).is_empty());
        fs::write(audio_path(dir.path(), "abcdefghijk"), b"abcd").unwrap();
        assert_eq!(saved_songs(dir.path()).len(), 1);
        assert_eq!(image(&saved_songs(dir.path())[0]), format!("music-art://localhost/{}.jpg", cover_name("abcdefghijk")));
    }

    #[test]
    fn size_mismatch_never_becomes_a_saved_file() {
        let dir = tempfile::tempdir().unwrap();
        let (part, target) = (part_path(dir.path(), "abcdefghijk"), audio_path(dir.path(), "abcdefghijk"));
        fs::write(&part, vec![0; 99]).unwrap();
        assert!(finalize(&part, &target, 100).is_err());
        assert!(!part.exists() && !target.exists());
        assert!(finalize(&part, &target, 100).is_err());
        fs::write(&part, vec![0; 100]).unwrap();
        finalize(&part, &target, 100).unwrap();
        assert!(!part.exists() && fs::metadata(&target).unwrap().len() == 100);
    }

    #[test]
    fn saving_a_saved_or_waiting_song_does_nothing() {
        let dir = tempfile::tempdir().unwrap();
        let mut queue = Queue::default();
        record(dir.path(), song("abcdefghijk", 3)).unwrap();
        fs::write(audio_path(dir.path(), "abcdefghijk"), b"abc").unwrap();
        assert_eq!(admit(&mut queue, dir.path(), track("abcdefghijk")).unwrap(), Admission::Saved);
        assert!(queue.pending.is_empty());
        assert_eq!(admit(&mut queue, dir.path(), track("zyxwvutsrq_")).unwrap(), Admission::Queued);
        assert_eq!(admit(&mut queue, dir.path(), track("zyxwvutsrq_")).unwrap(), Admission::Waiting);
        queue.active = Some(Active { id: "activeSong1".into(), received: 0, total: 0, cancel: Arc::default() });
        assert_eq!(admit(&mut queue, dir.path(), track("activeSong1")).unwrap(), Admission::Waiting);
        assert_eq!(queue.pending.len(), 1);
        // A saved song whose file went missing is downloaded again.
        fs::remove_file(audio_path(dir.path(), "abcdefghijk")).unwrap();
        assert_eq!(admit(&mut queue, dir.path(), track("abcdefghijk")).unwrap(), Admission::Queued);
    }

    #[test]
    fn only_youtube_video_ids_are_accepted() {
        for id in ["abcdefghijk", "A1_-b2C3d4E", "___________"] { assert!(video_id(id), "{id}"); }
        for id in ["", "abcdefghij", "abcdefghijkl", "../abcdefgh", "abc/defghij", "abcdefghij.", "local:abcde", "abcdéfghij"] { assert!(!video_id(id), "{id}"); }
        assert!(Track::new("../../x.m4a".into(), "Song".into(), None, None, None, None, None).is_err());
        assert!(Track::new("abcdefghijk".into(), " \n ".into(), None, None, None, None, None).is_err());
        assert!(saved_song(Path::new("."), "../../../a").is_none());
    }

    #[test]
    fn track_fields_are_cleaned_and_covers_must_come_from_trusted_hosts() {
        let track = Track::new("abcdefghijk".into(), " Song\u{0}\n".into(), Some("Fallback".into()), Some(vec!["".into(), " A ".into()]), Some("Album".into()),
            Some("https://evil.example/cover.jpg".into()), Some(200.6)).unwrap();
        assert_eq!((track.title.as_str(), track.artists.clone(), track.artwork.as_str(), track.duration), ("Song", vec!["A".to_owned()], "", Some(201)));
        let track = Track::new("abcdefghijk".into(), "Song".into(), Some("Fallback".into()), None, None, Some("https://lh3.googleusercontent.com/x=w60-h60-l90-rj".into()), Some(f64::NAN)).unwrap();
        assert_eq!((track.artists, track.duration), (vec!["Fallback".to_owned()], None));
        assert_eq!(cover_candidates("https://lh3.googleusercontent.com/x=w60-h60-l90-rj"), vec!["https://lh3.googleusercontent.com/x=w544-h544-l90-rj", "https://lh3.googleusercontent.com/x=w60-h60-l90-rj"]);
        assert_eq!(cover_candidates("https://yt3.ggpht.com/a=s88"), vec!["https://yt3.ggpht.com/a=s544", "https://yt3.ggpht.com/a=s88"]);
        assert_eq!(cover_candidates("https://i.ytimg.com/vi/abcdefghijk/default.jpg"), vec!["https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg", "https://i.ytimg.com/vi/abcdefghijk/default.jpg"]);
        assert!(cover_candidates("https://evil.example/a=s88").is_empty());
    }

    #[test]
    fn signed_query_is_preserved_when_replacing_range() {
        let source = url::Url::parse("https://rr1.googlevideo.com/a?sig=x%2fy~z&range=0-1&n=a%20b").unwrap();
        assert_eq!(ranged_url(&source, 4, 8).as_str(), "https://rr1.googlevideo.com/a?sig=x%2fy~z&n=a%20b&range=4-8");
    }

    // A server that answers `range=a-b` with those bytes of `body`, or with `short` bytes fewer.
    fn server(body: Vec<u8>, short: usize, status: u16) -> (url::Url, thread::JoinHandle<usize>) {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let address = format!("http://{}/videoplayback?sig=abc", listener.local_addr().unwrap());
        let handle = thread::spawn(move || {
            let mut requests = 0;
            listener.set_nonblocking(false).unwrap();
            while let Ok((mut stream, _)) = listener.accept() {
                let mut line = String::new();
                let mut reader = std::io::BufReader::new(stream.try_clone().unwrap());
                if reader.read_line(&mut line).is_err() || line.is_empty() { break; }
                loop { let mut header = String::new(); if reader.read_line(&mut header).is_err() || header.trim().is_empty() { break; } }
                if line.contains("/stop") { break; }
                requests += 1;
                let range = line.split("range=").nth(1).and_then(|rest| rest.split([' ', '&']).next()).unwrap();
                let (start, end) = range.split_once('-').map(|(a, b)| (a.parse::<usize>().unwrap(), b.parse::<usize>().unwrap())).unwrap();
                let piece = &body[start..=end][..(end - start + 1).saturating_sub(short)];
                let _ = write!(stream, "HTTP/1.1 {status} X\r\nContent-Length: {}\r\nConnection: close\r\n\r\n", piece.len());
                let _ = stream.write_all(piece);
            }
            requests
        });
        (url::Url::parse(&address).unwrap(), handle)
    }
    fn stop(url: &url::Url) { let _ = reqwest::blocking::get(url.join("/stop").unwrap()); }

    #[test]
    fn whole_song_arrives_in_relay_sized_pieces() {
        let dir = tempfile::tempdir().unwrap();
        let body: Vec<u8> = (0..(CHUNK * 2 + 1234)).map(|n| (n % 251) as u8).collect();
        let (url, handle) = server(body.clone(), 0, 200);
        let client = Client::builder().no_gzip().no_brotli().build().unwrap();
        let part = dir.path().join("song.part");
        let seen = Mutex::new(Vec::new());
        fetch_all(&client, &url, body.len() as u64, &part, &PlaybackLimit::default(), &|| false, &|received, _| seen.lock().unwrap().push(received)).unwrap();
        stop(&url);
        assert_eq!(handle.join().unwrap(), 3);
        assert_eq!(fs::read(&part).unwrap(), body);
        assert_eq!(seen.into_inner().unwrap(), vec![0, CHUNK, CHUNK * 2, body.len() as u64]);
    }

    #[test]
    fn refusals_and_rate_limits_are_never_retried() {
        let dir = tempfile::tempdir().unwrap();
        let client = Client::builder().no_gzip().no_brotli().build().unwrap();
        for (status, expected) in [(403, SourceError::Denied), (429, SourceError::Limited)] {
            let (url, handle) = server(vec![0; 100], 0, status);
            let limit = PlaybackLimit::default();
            let error = fetch_all(&client, &url, 100, &dir.path().join("x.part"), &limit, &|| false, &|_, _| {}).unwrap_err();
            stop(&url);
            assert_eq!(error, expected.to_string());
            assert_eq!(handle.join().unwrap(), 1);
            assert_eq!(limit.active(), status == 429);
        }
    }

    #[test]
    fn short_pieces_fail_after_bounded_retries() {
        let dir = tempfile::tempdir().unwrap();
        let client = Client::builder().no_gzip().no_brotli().build().unwrap();
        let (url, handle) = server(vec![0; 100], 1, 200);
        let error = fetch_all(&client, &url, 100, &dir.path().join("x.part"), &PlaybackLimit::default(), &|| false, &|_, _| {}).unwrap_err();
        stop(&url);
        assert_eq!(error, SourceError::Network.to_string());
        assert_eq!(handle.join().unwrap(), 3);
    }
}

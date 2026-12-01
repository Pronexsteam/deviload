//! Reads the person's own YouTube Music library (liked songs and their playlists) through their saved sign-in.
//! The desktop asks yt-dlp; the phone cannot start it, so the same lists come from YouTube Music's own web API
//! (InnerTube, client WEB_REMIX), sent as the signed-in listener the way music.youtube.com itself sends it: the
//! saved cookies and a SAPISIDHASH made from one of them. They go to music.youtube.com alone and are never logged.
//! The commands return exactly what the desktop's `music_account_import` returns. Nothing is written to the account.
use reqwest::blocking::Client;
use serde_json::{json, Value};
use std::{collections::{HashMap, HashSet}, io::Read, path::Path, sync::{atomic::{AtomicBool, AtomicUsize, Ordering}, Mutex}, time::{Duration, Instant}};

const ORIGIN: &str = "https://music.youtube.com";
// The desktop catalog's agent (music.rs): the WEB_REMIX client is the desktop web site.
const AGENT: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36";
// Used only when the page that names the current version cannot be read.
const FALLBACK_VERSION: &str = "1.20251117.03.00";
const NO_SIGN_IN: &str = "Sign in to YouTube in Music settings first.";
const UNAVAILABLE: &str = "Could not read your YouTube Music library. Try again later.";
const PARTIAL: &str = "Some of your playlists could not be read.";
const BUSY: &str = "Your library is already being read. Please wait.";
const LIMITED: &str = "Music catalog is temporarily rate-limited. Try again later.";
const EMPTY: &str = "No importable music was found.";
const MAX_PLAYLISTS: usize = 60;
const MAX_SONGS: usize = 5000;
const MAX_PAGE: u64 = 6 * 1024 * 1024;
// A page holds about a hundred songs; this is well past MAX_SONGS.
const MAX_PAGES: usize = 80;
// Lists the account owns but that are not playlists of songs (Episodes for later too, which the library lists).
const SKIPPED: [&str; 4] = ["LL", "WL", "LM", "SE"];
// Lists read at the same time; three keep the account well inside YouTube's limits (desktop).
const PARALLEL: usize = 3;

// ---- SHA-1, SAPISIDHASH ---------------------------------------------------------------------------------------

pub(crate) fn sha1(data: &[u8]) -> [u8; 20] {
    let mut state: [u32; 5] = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0];
    let mut message = data.to_vec();
    message.push(0x80);
    while message.len() % 64 != 56 { message.push(0); }
    message.extend_from_slice(&((data.len() as u64) * 8).to_be_bytes());
    for block in message.chunks(64) {
        let mut w = [0u32; 80];
        for (i, word) in block.chunks(4).enumerate() { w[i] = u32::from_be_bytes([word[0], word[1], word[2], word[3]]); }
        for i in 16..80 { w[i] = (w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16]).rotate_left(1); }
        let [mut a, mut b, mut c, mut d, mut e] = state;
        for (i, word) in w.iter().enumerate() {
            let (f, k) = match i / 20 { 0 => ((b & c) | (!b & d), 0x5A827999u32), 1 => (b ^ c ^ d, 0x6ED9EBA1), 2 => ((b & c) | (b & d) | (c & d), 0x8F1BBCDC), _ => (b ^ c ^ d, 0xCA62C1D6) };
            let next = a.rotate_left(5).wrapping_add(f).wrapping_add(e).wrapping_add(k).wrapping_add(*word);
            e = d; d = c; c = b.rotate_left(30); b = a; a = next;
        }
        for (slot, value) in state.iter_mut().zip([a, b, c, d, e]) { *slot = slot.wrapping_add(value); }
    }
    let mut out = [0u8; 20];
    for (chunk, word) in out.chunks_mut(4).zip(state) { chunk.copy_from_slice(&word.to_be_bytes()); }
    out
}

fn hex(bytes: &[u8]) -> String { bytes.iter().map(|b| format!("{b:02x}")).collect() }

/// The Authorization header YouTube's web clients send for a signed-in user (youtubei.js `generateSidAuth`).
fn sapisid_hash(now: u64, secret: &str, origin: &str) -> String {
    format!("SAPISIDHASH {now}_{}", hex(&sha1(format!("{now} {secret} {origin}").as_bytes())))
}

/// The saved sign-in as request headers: the cookies for music.youtube.com and the SAPISID they are signed with.
struct Account { cookie: String, secret: String }

fn account_from(text: &str, now: u64) -> Option<Account> {
    let plain = |value: &str| value.bytes().all(|b| (0x21..=0x7e).contains(&b) && b != b';' && b != b',');
    let mut cookies: Vec<(&str, &str)> = Vec::new();
    for line in text.lines() {
        let line = line.strip_prefix("#HttpOnly_").unwrap_or(line);
        if line.starts_with('#') { continue; }
        let fields: Vec<&str> = line.split('\t').collect();
        if fields.len() != 7 { continue; }
        let host = fields[0].trim_start_matches('.').to_ascii_lowercase();
        if host != "youtube.com" && host != "music.youtube.com" { continue; }
        if fields[2] != "/" || !fields[4].parse::<u64>().is_ok_and(|expiry| expiry == 0 || expiry > now) { continue; }
        let (name, value) = (fields[5], fields[6].trim());
        if name.is_empty() || value.is_empty() || !plain(name) || name.contains('=') || !plain(value) { continue; }
        cookies.retain(|(known, _)| *known != name);
        cookies.push((name, value));
    }
    let secret = ["SAPISID", "__Secure-3PAPISID"].iter().find_map(|name| cookies.iter().find(|(known, _)| known == name).map(|(_, value)| *value))?;
    Some(Account { cookie: cookies.iter().map(|(name, value)| format!("{name}={value}")).collect::<Vec<_>>().join("; "), secret: secret.to_owned() })
}

// ---- Requests -------------------------------------------------------------------------------------------------

/// How the next page of a list is asked for: the older shelves name a `ctoken`, the newer a continuation command.
#[derive(Debug, Clone, PartialEq)]
enum Next { Query(String), Body(String) }

struct Reader { client: Client, account: Account, version: String }

fn client_version(client: &Client) -> String {
    static CACHE: Mutex<Option<(Instant, String)>> = Mutex::new(None);
    if let Some((at, version)) = CACHE.lock().unwrap().as_ref() { if at.elapsed() < Duration::from_secs(3600) { return version.clone(); } }
    let read = || -> Option<String> {
        let response = client.get(ORIGIN).timeout(Duration::from_secs(10)).send().ok()?;
        if !response.status().is_success() { return None; }
        let mut bytes = Vec::new();
        response.take(MAX_PAGE).read_to_end(&mut bytes).ok()?;
        let text = String::from_utf8_lossy(&bytes);
        text.split("\"INNERTUBE_CLIENT_VERSION\":\"").nth(1)?.split('"').next()
            .filter(|v| !v.is_empty() && v.len() < 60 && v.bytes().all(|b| b.is_ascii_digit() || b == b'.')).map(str::to_owned)
    };
    match read() {
        Some(version) => { *CACHE.lock().unwrap() = Some((Instant::now(), version.clone())); version }
        None => FALLBACK_VERSION.to_owned(),
    }
}

impl Reader {
    fn new(session: &Path) -> Result<Self, String> {
        if std::fs::metadata(session).map_err(|_| NO_SIGN_IN)?.len() > 5 * 1024 * 1024 { return Err(NO_SIGN_IN.into()); }
        let text = std::fs::read_to_string(session).map_err(|_| NO_SIGN_IN)?;
        let account = account_from(&text, crate::accounts::now_seconds()).ok_or(NO_SIGN_IN)?;
        let _ = rustls::crypto::ring::default_provider().install_default();
        // No redirects: a signed-out request is sent to the Google sign-in page.
        let client = Client::builder().user_agent(AGENT).connect_timeout(Duration::from_secs(8)).timeout(Duration::from_secs(25))
            .redirect(reqwest::redirect::Policy::none()).build().map_err(|_| UNAVAILABLE)?;
        let version = client_version(&client);
        Ok(Self { client, account, version })
    }

    fn browse(&self, browse_id: &str, next: Option<&Next>) -> Result<Value, String> {
        let mut body = json!({"context": {"client": {"clientName": "WEB_REMIX", "clientVersion": self.version, "hl": "en"}}});
        let mut address = url::Url::parse(&format!("{ORIGIN}/youtubei/v1/browse?prettyPrint=false")).map_err(|_| UNAVAILABLE)?;
        match next {
            None => body["browseId"] = json!(browse_id),
            Some(Next::Body(token)) => body["continuation"] = json!(token),
            Some(Next::Query(token)) => { address.query_pairs_mut().append_pair("ctoken", token).append_pair("continuation", token).append_pair("type", "next"); }
        }
        let now = crate::accounts::now_seconds();
        let response = self.client.post(address)
            .header("Cookie", &self.account.cookie)
            .header("Authorization", sapisid_hash(now, &self.account.secret, ORIGIN))
            .header("X-Goog-AuthUser", "0")
            .header("X-Origin", ORIGIN)
            .header("Origin", ORIGIN)
            .header("Referer", format!("{ORIGIN}/"))
            .header("X-Youtube-Client-Name", "67")
            .header("X-Youtube-Client-Version", &self.version)
            .json(&body).send().map_err(|_| UNAVAILABLE)?;
        match response.status().as_u16() {
            200..=299 => {}
            429 => return Err(LIMITED.into()),
            401 | 403 | 300..=399 => return Err(NO_SIGN_IN.into()),
            _ => return Err(UNAVAILABLE.into()),
        }
        if response.content_length().is_some_and(|length| length > MAX_PAGE) { return Err(UNAVAILABLE.into()); }
        let mut bytes = Vec::new();
        response.take(MAX_PAGE + 1).read_to_end(&mut bytes).map_err(|_| UNAVAILABLE)?;
        if bytes.len() as u64 > MAX_PAGE { return Err(UNAVAILABLE.into()); }
        let value: Value = serde_json::from_slice(&bytes).map_err(|_| UNAVAILABLE)?;
        if value.get("error").is_some() { return Err(UNAVAILABLE.into()); }
        Ok(value)
    }
}

// ---- Parsing --------------------------------------------------------------------------------------------------

fn clean(text: &str, limit: usize) -> String {
    text.chars().filter(|c| !c.is_control()).take(limit).collect::<String>().trim().to_owned()
}
fn runs(value: &Value) -> String {
    value["simpleText"].as_str().map(str::to_owned).unwrap_or_else(||
        value["runs"].as_array().map(|runs| runs.iter().filter_map(|r| r["text"].as_str()).collect()).unwrap_or_default())
}
fn video_id(value: &Value) -> Option<String> {
    let id = value.as_str()?;
    (id.len() == 11 && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')).then(|| id.to_owned())
}
fn playlist_id(id: &str) -> Option<String> {
    (id.len() >= 2 && id.len() <= 64 && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-') && !SKIPPED.contains(&id)).then(|| id.to_owned())
}
// The first object under `key`, searched depth first.
fn find<'a>(value: &'a Value, key: &str) -> Option<&'a Value> {
    match value {
        Value::Object(map) => map.get(key).or_else(|| map.values().find_map(|v| find(v, key))),
        Value::Array(values) => values.iter().find_map(|v| find(v, key)),
        _ => None,
    }
}
// The same picture hosts the desktop import keeps.
fn image(renderer: &Value) -> Option<String> {
    renderer["thumbnail"]["musicThumbnailRenderer"]["thumbnail"]["thumbnails"].as_array()?.iter().rev().filter_map(|t| t["url"].as_str()).find(|url| {
        url.len() <= 2048 && url::Url::parse(url).is_ok_and(|u| u.scheme() == "https" && matches!(u.host_str(), Some("i.ytimg.com" | "lh3.googleusercontent.com")))
    }).map(str::to_owned)
}
fn flex_column(renderer: &Value, index: usize) -> &Value {
    &renderer["flexColumns"][index]["musicResponsiveListItemFlexColumnRenderer"]["text"]
}
// The artists of a song row: the names that link to an artist or channel, else the line's first part.
// "Artist - Topic" channels carry the artist's name (desktop).
fn artists(renderer: &Value) -> Vec<String> {
    let line = flex_column(renderer, 1);
    let parts = line["runs"].as_array().cloned().unwrap_or_default();
    let mut names: Vec<String> = parts.iter().filter(|run| {
        matches!(run.pointer("/navigationEndpoint/browseEndpoint/browseEndpointContextSupportedConfigs/browseEndpointContextMusicConfig/pageType").and_then(Value::as_str),
            Some("MUSIC_PAGE_TYPE_ARTIST" | "MUSIC_PAGE_TYPE_USER_CHANNEL"))
    }).filter_map(|run| run["text"].as_str()).map(|name| clean(name, 200)).collect();
    if names.is_empty() {
        let text = runs(line);
        names.push(clean(text.split(" • ").next().unwrap_or(""), 200));
    }
    let mut seen = HashSet::new();
    names.into_iter().map(|name| name.strip_suffix(" - Topic").unwrap_or(&name).trim().to_owned())
        .filter(|name| !name.is_empty() && seen.insert(name.clone())).take(10).collect()
}

/// One song row as the desktop import makes it from yt-dlp's entry.
fn song(renderer: &Value) -> Option<Value> {
    let id = video_id(&renderer["playlistItemData"]["videoId"])
        .or_else(|| find(&renderer["overlay"], "watchEndpoint").and_then(|endpoint| video_id(&endpoint["videoId"])))
        .or_else(|| find(flex_column(renderer, 0), "watchEndpoint").and_then(|endpoint| video_id(&endpoint["videoId"])))?;
    let title = clean(&runs(flex_column(renderer, 0)), 300);
    if title.is_empty() { return None; }
    Some(json!({"key": format!("youtube:{id}"), "videoId": id, "title": title, "artists": artists(renderer), "image": image(renderer), "liked": false, "plays": 0}))
}

/// One playlist of the library page: id and name.
fn playlist(renderer: &Value) -> Option<(String, String)> {
    let browse = renderer["navigationEndpoint"]["browseEndpoint"]["browseId"].as_str()
        .or_else(|| renderer.pointer("/title/runs/0/navigationEndpoint/browseEndpoint/browseId").and_then(Value::as_str))?;
    let id = playlist_id(browse.strip_prefix("VL")?)?;
    let name = clean(&runs(&renderer["title"]), 120);
    Some((id, if name.is_empty() { "YouTube playlist".into() } else { name }))
}

struct Page<'a> { items: Vec<&'a Value>, next: Option<Next> }

fn continuation_token(item: &Value) -> Option<Next> {
    item.pointer("/continuationItemRenderer/continuationEndpoint/continuationCommand/token").and_then(Value::as_str)
        .filter(|token| !token.is_empty() && token.len() <= 8192).map(|token| Next::Body(token.to_owned()))
}
fn next_continuation(container: &Value) -> Option<Next> {
    container.pointer("/continuations/0/nextContinuationData/continuation").and_then(Value::as_str)
        .filter(|token| !token.is_empty() && token.len() <= 8192).map(|token| Next::Query(token.to_owned()))
}

/// The rows of one page of a list (`renderer` names the kind of row) and how to ask for the next page. The first
/// page holds the list's shelf; later pages hold either the shelf's continuation or appended items.
fn page<'a>(response: &'a Value, renderer: &str) -> Page<'a> {
    let mut rows: Vec<&Value> = Vec::new();
    let mut next = None;
    let container = response.get("continuationContents").and_then(|contents| contents.as_object()).and_then(|map| map.values().next())
        .or_else(|| ["musicPlaylistShelfRenderer", "musicShelfRenderer", "gridRenderer"].iter().find_map(|key| find(&response["contents"], key)));
    if let Some(container) = container {
        next = next_continuation(container);
        for key in ["contents", "items"] { if let Some(list) = container[key].as_array() { rows.extend(list); } }
    }
    for action in response["onResponseReceivedActions"].as_array().into_iter().flatten() {
        if let Some(list) = action["appendContinuationItemsAction"]["continuationItems"].as_array() { rows.extend(list); }
    }
    let mut items = Vec::new();
    for row in rows {
        if let Some(item) = row.get(renderer) { items.push(item); }
        else if let Some(token) = continuation_token(row) { next = Some(token); }
    }
    Page { items, next }
}

/// Whether YouTube answered as the signed-in listener (music.rs `signed_in`).
fn signed_in(value: &Value) -> bool {
    value["responseContext"]["serviceTrackingParams"].as_array().is_some_and(|services| services.iter().any(|service|
        service["params"].as_array().is_some_and(|params| params.iter().any(|param| param["key"] == "logged_in" && param["value"] == "1"))))
}

/// The songs of one list, in order, without repeats, up to `limit`.
fn read_songs(reader: &Reader, browse_id: &str, limit: usize) -> Result<Vec<Value>, String> {
    let first = reader.browse(browse_id, None)?;
    if !signed_in(&first) { return Err(NO_SIGN_IN.into()); }
    let mut songs = Vec::new();
    let mut seen = HashSet::new();
    let mut response = first;
    for pages in 1.. {
        let current = page(&response, "musicResponsiveListItemRenderer");
        for row in current.items.iter().filter_map(|item| song(item)) {
            if songs.len() >= limit { break; }
            if seen.insert(row["key"].as_str().unwrap_or("").to_owned()) { songs.push(row); }
        }
        let (Some(next), true) = (current.next, songs.len() < limit && pages < MAX_PAGES && !current.items.is_empty()) else { break };
        std::thread::sleep(Duration::from_millis(120));
        response = reader.browse(browse_id, Some(&next))?;
    }
    Ok(songs)
}

/// The songs of one list read as the signed-in listener: for the native app's pages of the listener's own
/// playlists and mixes (a Recap, a private playlist), which YouTube Music shows a guest without their songs.
#[allow(dead_code)]
pub(crate) fn account_list_songs(session: &Path, browse_id: &str, limit: usize) -> Result<Vec<Value>, String> {
    let reader = Reader::new(session)?;
    read_songs(&reader, browse_id, limit.clamp(1, MAX_SONGS))
}

/// Liked music: the library's liked-songs page, or the Liked music playlist when that page cannot be read.
fn read_liked(reader: &Reader, limit: usize) -> Result<Vec<Value>, String> {
    match read_songs(reader, "FEmusic_liked_videos", limit) {
        Ok(songs) if !songs.is_empty() => Ok(songs),
        Err(error) if error == LIMITED || error == NO_SIGN_IN => Err(error),
        _ => read_songs(reader, "VLLM", limit),
    }
}

/// The person's playlists from their library page, without repeats.
fn read_playlists(reader: &Reader) -> Result<Vec<(String, String)>, String> {
    let first = reader.browse("FEmusic_liked_playlists", None)?;
    if !signed_in(&first) { return Err(NO_SIGN_IN.into()); }
    let mut found = Vec::new();
    let mut seen = HashSet::new();
    let mut response = first;
    for pages in 1.. {
        let current = page(&response, "musicTwoRowItemRenderer");
        for (id, name) in current.items.iter().filter_map(|item| playlist(item)) {
            if found.len() < MAX_PLAYLISTS && seen.insert(id.clone()) { found.push((id, name)); }
        }
        let (Some(next), true) = (current.next, found.len() < MAX_PLAYLISTS && pages < 10 && !current.items.is_empty()) else { break };
        std::thread::sleep(Duration::from_millis(120));
        response = reader.browse("FEmusic_liked_playlists", Some(&next))?;
    }
    Ok(found)
}

/// Joins liked songs and the playlists into one import: a song in several lists appears once, and a liked song
/// stays liked wherever else it appears (desktop `library`, same JSON).
fn library(liked: Vec<Value>, lists: Vec<(String, Vec<Value>)>, failed: usize) -> Value {
    let mut entries: Vec<Value> = Vec::new();
    let mut index: HashMap<String, usize> = HashMap::new();
    let mut groups = Vec::new();
    let mut add = |rows: Vec<Value>, liked: bool| -> Vec<Value> {
        rows.into_iter().map(|mut row| {
            let key = row["key"].as_str().unwrap_or("").to_owned();
            match index.get(&key) {
                Some(&at) => { if liked { entries[at]["liked"] = json!(true); } }
                None => { row["liked"] = json!(liked); index.insert(key.clone(), entries.len()); entries.push(row); }
            }
            json!(key)
        }).collect()
    };
    let liked_keys = add(liked, true);
    if !liked_keys.is_empty() { groups.push(json!({"name": "Liked music", "keys": liked_keys})); }
    for (name, list) in lists {
        let keys = add(list, false);
        if !keys.is_empty() { groups.push(json!({"name": name, "keys": keys})); }
    }
    let warnings: Vec<&str> = if failed > 0 { vec![PARTIAL] } else { vec![] };
    json!({"source": "youtube", "name": "My YouTube Music library", "origin": "account", "entries": entries, "playlists": groups, "warnings": warnings,
        "completeness": if failed > 0 { "unknown" } else { "complete" }})
}

// One reading of the account at a time, whole library or only the likes.
static ACTIVE: Mutex<()> = Mutex::new(());

fn read_library(session: &Path) -> Result<Value, String> {
    let _guard = ACTIVE.try_lock().map_err(|_| BUSY)?;
    let reader = Reader::new(session)?;
    // Liked songs and the list of playlists are fetched together.
    let (liked, found) = std::thread::scope(|scope| {
        let liked = scope.spawn(|| read_liked(&reader, MAX_SONGS));
        let found = read_playlists(&reader);
        (liked.join().unwrap_or_else(|_| Err(UNAVAILABLE.into())), found)
    });
    let liked = liked?;
    let mut failed = usize::from(found.is_err());
    let found = found.unwrap_or_default();
    let results: Vec<Mutex<Option<Result<Vec<Value>, String>>>> = found.iter().map(|_| Mutex::new(None)).collect();
    let next = AtomicUsize::new(0);
    let limited = AtomicBool::new(false);
    std::thread::scope(|scope| {
        for _ in 0..PARALLEL.min(found.len()) {
            scope.spawn(|| loop {
                if limited.load(Ordering::Relaxed) { break; }
                let index = next.fetch_add(1, Ordering::Relaxed);
                if index >= found.len() { break; }
                // A Mix never ends; like a Mix imported by link, it keeps its first hundred songs (desktop).
                let id = &found[index].0;
                let limit = if id.starts_with("RD") { 100 } else { MAX_SONGS };
                let result = read_songs(&reader, &format!("VL{id}"), limit);
                if result.as_ref().is_err_and(|e| e == LIMITED) { limited.store(true, Ordering::Relaxed); }
                *results[index].lock().unwrap() = Some(result);
                // A short pause between lists of one reader keeps the account clear of request limits.
                std::thread::sleep(Duration::from_millis(250));
            });
        }
    });
    // In the order of the library page, whatever order they finished in.
    let mut lists = Vec::new();
    for ((_, name), slot) in found.into_iter().zip(results) {
        match slot.into_inner().unwrap() {
            Some(Ok(songs)) => lists.push((name, songs)),
            _ => failed += 1,
        }
    }
    let result = library(liked, lists, failed);
    if result["entries"].as_array().is_none_or(|e| e.is_empty()) { return Err(EMPTY.into()); }
    Ok(result)
}

/// The newest liked songs only, marked liked (desktop `liked_songs`).
fn liked_songs(rows: Vec<Value>) -> Value {
    json!({"entries": rows.into_iter().map(|mut row| { row["liked"] = json!(true); row }).collect::<Vec<_>>()})
}

#[tauri::command]
pub async fn music_import_youtube_account(window: tauri::WebviewWindow) -> Result<Value, String> {
    if window.label() != "main" { return Err("Music import is only available in the main window.".into()); }
    let session = crate::music::account_session().ok_or(NO_SIGN_IN)?;
    tauri::async_runtime::spawn_blocking(move || read_library(&session)).await.map_err(|_| UNAVAILABLE.to_owned())?
}

/// For keeping Liked songs in step with YouTube Music: the account lists the latest likes first, so a short read
/// finds everything liked since the last time.
#[tauri::command]
pub async fn music_youtube_liked(window: tauri::WebviewWindow, limit: Option<usize>) -> Result<Value, String> {
    if window.label() != "main" { return Err("Music import is only available in the main window.".into()); }
    let session = crate::music::account_session().ok_or(NO_SIGN_IN)?;
    let limit = limit.unwrap_or(200).clamp(1, MAX_SONGS);
    tauri::async_runtime::spawn_blocking(move || {
        let _guard = ACTIVE.try_lock().map_err(|_| BUSY)?;
        let reader = Reader::new(&session)?;
        read_liked(&reader, limit).map(liked_songs)
    }).await.map_err(|_| UNAVAILABLE.to_owned())?
}

#[cfg(test)]
mod tests {
    use super::*;

    fn artist_run(name: &str, page: &str) -> Value {
        json!({"text": name, "navigationEndpoint": {"browseEndpoint": {"browseId": "UCx", "browseEndpointContextSupportedConfigs": {"browseEndpointContextMusicConfig": {"pageType": page}}}}})
    }
    fn row(id: &str, title: &str, artist_runs: Value) -> Value {
        json!({"musicResponsiveListItemRenderer": {
            "thumbnail": {"musicThumbnailRenderer": {"thumbnail": {"thumbnails": [{"url": format!("https://i.ytimg.com/vi/{id}/sddefault.jpg")}, {"url": "http://evil.example/x.jpg"}]}}},
            "flexColumns": [
                {"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [{"text": title, "navigationEndpoint": {"watchEndpoint": {"videoId": id}}}]}}},
                {"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": artist_runs}}}
            ],
            "playlistItemData": {"videoId": id}
        }})
    }
    fn logged_in() -> Value { json!({"serviceTrackingParams": [{"service": "GFEEDBACK", "params": [{"key": "logged_in", "value": "1"}]}]}) }

    #[test]
    fn sha1_and_the_sapisid_hash_match_the_reference() {
        assert_eq!(hex(&sha1(b"")), "da39a3ee5e6b4b0d3255bfef95601890afd80709");
        assert_eq!(hex(&sha1(b"abc")), "a9993e364706816aba3e25717850c26c9cd0d89d");
        assert_eq!(hex(&sha1(&[b'a'; 1000])), "291e9a6c66994949b57ba5e650361e98fc36b1ba");
        // sha1("1700000000 TestSapisid/abc https://music.youtube.com"), computed with Node's crypto.
        assert_eq!(sapisid_hash(1700000000, "TestSapisid/abc", ORIGIN), "SAPISIDHASH 1700000000_a038ba1a8c839a6412f70b4bf1fa883f4e8cc3a3");
    }

    #[test]
    fn the_account_headers_use_youtube_cookies_only_and_need_sapisid() {
        let text = "# Netscape HTTP Cookie File\n.youtube.com\tTRUE\t/\tTRUE\t0\tSAPISID\tsecret/1\n#HttpOnly_.youtube.com\tTRUE\t/\tTRUE\t0\tLOGIN_INFO\tlogin\n\
            .google.com\tTRUE\t/\tTRUE\t0\tSID\tgoogle\n.youtube.com\tTRUE\t/\tTRUE\t100\tOLD\texpired\n.youtube.com\tTRUE\t/\tTRUE\t0\tBAD\tsemi;colon\n";
        let account = account_from(text, 200).unwrap();
        assert_eq!(account.cookie, "SAPISID=secret/1; LOGIN_INFO=login");
        assert_eq!(account.secret, "secret/1");
        assert!(account_from("# Netscape HTTP Cookie File\n.youtube.com\tTRUE\t/\tTRUE\t0\tLOGIN_INFO\tlogin\n", 200).is_none());
        let third = account_from(".music.youtube.com\tTRUE\t/\tTRUE\t0\t__Secure-3PAPISID\tthird\n", 200).unwrap();
        assert_eq!(third.secret, "third");
    }

    #[test]
    fn a_playlist_page_gives_songs_in_order_with_artists_and_the_next_page() {
        let response = json!({"responseContext": logged_in(), "contents": {"twoColumnBrowseResultsRenderer": {"secondaryContents": {"sectionListRenderer": {"contents": [{"musicPlaylistShelfRenderer": {"contents": [
            row("dQw4w9WgXcQ", "Never Gonna Give You Up", json!([artist_run("Rick Astley", "MUSIC_PAGE_TYPE_ARTIST")])),
            row("kJQP7kiw5Fk", "Despacito", json!([artist_run("Luis Fonsi", "MUSIC_PAGE_TYPE_ARTIST"), {"text": " & "}, artist_run("Daddy Yankee", "MUSIC_PAGE_TYPE_ARTIST")])),
            row("9bZkp7q19f0", "Gangnam Style", json!([{"text": "officialpsy - Topic • 5B views"}])),
            row("bad", "Not a video", json!([])),
            {"continuationItemRenderer": {"continuationEndpoint": {"continuationCommand": {"token": "NEXT_PAGE"}}}}
        ]}}]}}}}});
        assert!(signed_in(&response));
        let current = page(&response, "musicResponsiveListItemRenderer");
        assert_eq!(current.next, Some(Next::Body("NEXT_PAGE".into())));
        let songs: Vec<Value> = current.items.iter().filter_map(|item| song(item)).collect();
        assert_eq!(songs.len(), 3);
        assert_eq!(songs[0], json!({"key": "youtube:dQw4w9WgXcQ", "videoId": "dQw4w9WgXcQ", "title": "Never Gonna Give You Up", "artists": ["Rick Astley"],
            "image": "https://i.ytimg.com/vi/dQw4w9WgXcQ/sddefault.jpg", "liked": false, "plays": 0}));
        assert_eq!(songs[1]["artists"], json!(["Luis Fonsi", "Daddy Yankee"]));
        assert_eq!(songs[2]["artists"], json!(["officialpsy"]));
    }

    #[test]
    fn older_shelves_and_appended_pages_are_read_too() {
        let liked = json!({"contents": {"singleColumnBrowseResultsRenderer": {"tabs": [{"tabRenderer": {"content": {"sectionListRenderer": {"contents": [{"musicShelfRenderer": {
            "contents": [row("dQw4w9WgXcQ", "Song A", json!([{"text": "A"}]))],
            "continuations": [{"nextContinuationData": {"continuation": "CTOKEN"}}]}}]}}}}]}}});
        let current = page(&liked, "musicResponsiveListItemRenderer");
        assert_eq!((current.items.len(), current.next), (1, Some(Next::Query("CTOKEN".into()))));
        let old_next = json!({"continuationContents": {"musicShelfContinuation": {"contents": [row("kJQP7kiw5Fk", "Song B", json!([{"text": "B"}]))]}}});
        let current = page(&old_next, "musicResponsiveListItemRenderer");
        assert_eq!((current.items.len(), current.next), (1, None));
        let appended = json!({"onResponseReceivedActions": [{"appendContinuationItemsAction": {"continuationItems": [row("kJQP7kiw5Fk", "Song B", json!([{"text": "B"}]))]}}]});
        assert_eq!(page(&appended, "musicResponsiveListItemRenderer").items.len(), 1);
        assert!(!signed_in(&appended));
    }

    #[test]
    fn the_library_page_lists_playlists_without_system_lists() {
        let two_row = |browse: Option<&str>, title: &str| {
            let mut item = json!({"title": {"runs": [{"text": title}]}});
            if let Some(id) = browse { item["navigationEndpoint"] = json!({"browseEndpoint": {"browseId": id}}); }
            json!({"musicTwoRowItemRenderer": item})
        };
        let response = json!({"contents": {"singleColumnBrowseResultsRenderer": {"tabs": [{"tabRenderer": {"content": {"sectionListRenderer": {"contents": [{"gridRenderer": {"items": [
            two_row(None, "New playlist"), two_row(Some("VLLM"), "Liked music"), two_row(Some("VLSE"), "Episodes for later"),
            two_row(Some("VLPLabc_DEF-123"), "Road trip"), two_row(Some("VLPLxyz"), ""), two_row(Some("MPREb_album"), "An album"), two_row(Some("VL../etc"), "Bad")
        ]}}]}}}}]}}});
        let found: Vec<_> = page(&response, "musicTwoRowItemRenderer").items.iter().filter_map(|item| playlist(item)).collect();
        assert_eq!(found, vec![("PLabc_DEF-123".to_string(), "Road trip".to_string()), ("PLxyz".to_string(), "YouTube playlist".to_string())]);
    }

    #[test]
    fn a_liked_song_stays_liked_in_every_playlist_and_appears_once() {
        let song = |id: &str| json!({"key": format!("youtube:{id}"), "videoId": id, "title": id, "artists": [], "image": null, "liked": false, "plays": 0});
        let result = library(vec![song("dQw4w9WgXcQ")], vec![("Road trip".into(), vec![song("kJQP7kiw5Fk"), song("dQw4w9WgXcQ")]), ("Empty".into(), vec![])], 0);
        let entries = result["entries"].as_array().unwrap();
        assert_eq!(entries.len(), 2);
        assert_eq!((entries[0]["liked"].clone(), entries[1]["liked"].clone()), (json!(true), json!(false)));
        assert_eq!(result["playlists"], json!([{"name": "Liked music", "keys": ["youtube:dQw4w9WgXcQ"]}, {"name": "Road trip", "keys": ["youtube:kJQP7kiw5Fk", "youtube:dQw4w9WgXcQ"]}]));
        assert_eq!((result["source"].clone(), result["origin"].clone(), result["completeness"].clone()), (json!("youtube"), json!("account"), json!("complete")));
        let partial = library(vec![], vec![], 2);
        assert_eq!((partial["warnings"][0].clone(), partial["completeness"].clone()), (json!(PARTIAL), json!("unknown")));
        assert_eq!(liked_songs(vec![song("dQw4w9WgXcQ")])["entries"][0]["liked"], true);
    }

    #[test]
    #[ignore = "reads the signed-in YouTube library"]
    fn live_youtube_account_library() {
        let Some(path) = std::env::var_os("DEVILOAD_LIVE_YOUTUBE_SESSION") else { return };
        let result = read_library(Path::new(&path)).unwrap();
        println!("entries={} playlists={} warnings={}", result["entries"].as_array().unwrap().len(), result["playlists"].as_array().unwrap().len(), result["warnings"]);
    }
}

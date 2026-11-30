//! Spotify song lists: a public playlist or album by link, and the person's own library when they signed in to
//! Spotify in Devil Music. The desktop runs `src-tauri/spotify-import.mjs` in Deno; iOS cannot, so this is that
//! script in Rust: the same requests to the same hosts, the same limits and the same JSON. Reads song lists only:
//! no audio, no Spotify JavaScript is ever run, nothing is written to the account.
//! Web-player protocol research: SpotAPI/spotDL; independent implementation.
use base64::Engine as _;
use reqwest::{blocking::Client, header::HeaderMap, Method};
use serde_json::{json, Value};
use std::{collections::{HashMap, HashSet}, io::Read, sync::{atomic::{AtomicBool, AtomicUsize, Ordering}, Mutex}, time::{Duration, Instant}};

// The script's messages. An error that is none of them reads as LIBRARY (library) or UNAVAILABLE (link).
const UNAVAILABLE: &str = "Could not read this public Spotify playlist or album. Try again later.";
const LIMITED: &str = "Music catalog is temporarily rate-limited. Try again later.";
const CHANGED: &str = "The Spotify playlist changed during import. Read the link again.";
const SIGNED_OUT: &str = "Sign in to Spotify again to read your library.";
const LIBRARY: &str = "Could not read your Spotify library. Try again later.";
const PARTIAL: &str = "Some of your Spotify playlists could not be read.";
const EMPTY: &str = "No importable music was found.";
const TOO_LARGE: &str = "This Spotify playlist is too large to import in one session.";
const REPEATED: &str = "Spotify repeated a playlist page. Read the link again.";
const NO_METADATA: &str = "Some Spotify entries have no usable song metadata. They were kept in the import report.";
/// Any other failure (a page that is not JSON, the time limit): the caller's general message.
const OTHER: &str = "";
// The desktop commands' own messages (music_playlist_import.rs, music_spotify_account.rs).
const INVALID: &str = "Enter a public Spotify playlist or album link.";
const LINK_UNAVAILABLE: &str = "Could not read this public Spotify playlist or album. Try a music export instead.";
const ALBUM_PARTIAL: &str = "Spotify's public preview may omit songs. Use a music export for a complete transfer.";
const NO_SIGN_IN: &str = "Sign in to Spotify first.";
const BUSY: &str = "Your library is already being read. Please wait.";
const AGENT: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120.0.0.0 Safari/537.36";
const SECRETS: &str = "https://code.thetadev.de/ThetaDev/spotify-secrets/raw/branch/main/secrets/secretDict.json";
const HOSTS: [&str; 5] = ["open.spotify.com", "open.spotifycdn.com", "clienttoken.spotify.com", "api-partner.spotify.com", "code.thetadev.de"];
const MAX_HTML: usize = 4 * 1024 * 1024;

type Fail = &'static str;

/// The script's `text`: control characters as spaces, trimmed, at most `limit` characters.
fn text(value: &Value, limit: usize) -> String {
    value.as_str().map(|v| v.chars().map(|c| if (c as u32) < 0x20 || c as u32 == 0x7f { ' ' } else { c }).collect::<String>().trim().chars().take(limit).collect()).unwrap_or_default()
}
fn valid_id(id: &str) -> bool { id.len() == 22 && id.bytes().all(|b| b.is_ascii_alphanumeric()) }
fn duration(value: &Value) -> Option<Value> {
    value.as_f64().filter(|ms| ms.is_finite() && *ms > 0.0 && *ms <= 86_400_000.0).map(|_| value.clone())
}

// ---- HMAC-SHA1 and the web player's TOTP ----------------------------------------------------------------------

fn hmac_sha1(key: &[u8], message: &[u8]) -> [u8; 20] {
    use crate::youtube_library::sha1;
    let mut block = [0u8; 64];
    if key.len() > 64 { block[..20].copy_from_slice(&sha1(key)); } else { block[..key.len()].copy_from_slice(key); }
    let inner: Vec<u8> = block.iter().map(|b| b ^ 0x36).chain(message.iter().copied()).collect();
    let outer: Vec<u8> = block.iter().map(|b| b ^ 0x5c).chain(sha1(&inner)).collect();
    sha1(&outer)
}

/// The script's `totp`: the web player's code for `seconds`, from one version of its shared secret.
fn totp(bytes: &Value, seconds: f64) -> Result<String, Fail> {
    let bytes = bytes.as_array().filter(|list| (8..=256).contains(&list.len())).ok_or(UNAVAILABLE)?;
    let mut key = String::new();
    for (index, value) in bytes.iter().enumerate() {
        let n = value.as_u64().filter(|n| *n <= 255).ok_or(UNAVAILABLE)?;
        key.push_str(&(n ^ ((index as u64 % 33) + 9)).to_string());
    }
    let counter = ((seconds / 30.0).floor() as u64).to_be_bytes();
    let digest = hmac_sha1(key.as_bytes(), &counter);
    let offset = (digest[19] & 15) as usize;
    let code = u32::from_be_bytes([digest[offset], digest[offset + 1], digest[offset + 2], digest[offset + 3]]) & 0x7fff_ffff;
    Ok(format!("{:06}", code % 1_000_000))
}

// ---- The web player's script files ----------------------------------------------------------------------------

// One `{12:"name",34:"name"}` table at `at` (the script's regex), and where it ends.
fn table_at(js: &[u8], at: usize) -> Option<(Vec<(String, String)>, usize)> {
    let mut i = at + 1;
    let mut pairs = Vec::new();
    loop {
        let start = i;
        while i < js.len() && js[i].is_ascii_digit() { i += 1; }
        if i == start || js.get(i) != Some(&b':') || js.get(i + 1) != Some(&b'"') { i = start; break; }
        let id = &js[start..i];
        let value_start = i + 2;
        let mut j = value_start;
        while j < js.len() && (js[j].is_ascii_alphanumeric() || matches!(js[j], b'_' | b'.' | b'-')) { j += 1; }
        if j == value_start || js.get(j) != Some(&b'"') { i = start; break; }
        pairs.push((String::from_utf8_lossy(id).into_owned(), String::from_utf8_lossy(&js[value_start..j]).into_owned()));
        i = j + 1;
        if js.get(i) == Some(&b',') { i += 1; }
    }
    (pairs.len() >= 2 && js.get(i) == Some(&b'}')).then_some((pairs, i + 1))
}

/// The script's `scriptCandidates`: chunk file names built from the literal name and hash tables of the main
/// script, the playlist route first. Spotify's JavaScript is read as text, never run.
fn script_candidates(js: &str) -> Vec<String> {
    let bytes = js.as_bytes();
    let mut tables: Vec<HashMap<String, String>> = Vec::new();
    let mut orders: Vec<Vec<(String, String)>> = Vec::new();
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'{' {
            if let Some((pairs, end)) = table_at(bytes, i) {
                tables.push(pairs.iter().cloned().collect());
                orders.push(pairs);
                i = end;
                continue;
            }
        }
        i += 1;
    }
    let name_ok = |name: &str| (3..=101).contains(&name.len()) && name.as_bytes()[0].is_ascii_lowercase() && name.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-');
    let hash_ok = |hash: &str| (8..=64).contains(&hash.len()) && hash.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b));
    let mut names = Vec::new();
    let mut seen = HashSet::new();
    for (a, pairs) in orders.iter().enumerate() {
        for (b, other) in tables.iter().enumerate() {
            if a == b { continue; }
            for (id, name) in pairs {
                if let Some(hash) = other.get(id) {
                    if name_ok(name) && hash_ok(hash) && seen.insert(format!("{name}.{hash}.js")) { names.push(format!("{name}.{hash}.js")); }
                }
            }
        }
    }
    names.sort_by_key(|name| !name.contains("routes-playlist."));
    names.truncate(120);
    names
}

// ---- One web-player session -----------------------------------------------------------------------------------

/// Requests to Spotify's web-player hosts only, each bounded, all counted against the session's limits.
struct Http { client: Client, cookie: String, requests: AtomicUsize, bytes: AtomicUsize, max_requests: usize, max_bytes: usize, deadline: Instant }

impl Http {
    fn new(cookie: &str, max_requests: usize, max_bytes: usize, time: Duration) -> Result<Self, Fail> {
        let _ = rustls::crypto::ring::default_provider().install_default();
        let client = Client::builder().user_agent(AGENT).connect_timeout(Duration::from_secs(8)).redirect(reqwest::redirect::Policy::none()).build().map_err(|_| UNAVAILABLE)?;
        Ok(Self { client, cookie: cookie.to_owned(), requests: AtomicUsize::new(0), bytes: AtomicUsize::new(0), max_requests, max_bytes, deadline: Instant::now() + time })
    }

    fn send(&self, method: Method, address: &str, headers: &[(&str, &str)], body: Option<String>, limit: usize, wait: Duration) -> Result<(String, HeaderMap), Fail> {
        let url = url::Url::parse(address).map_err(|_| UNAVAILABLE)?;
        if url.scheme() != "https" || !url.host_str().is_some_and(|host| HOSTS.contains(&host)) || !url.username().is_empty() || url.password().is_some() || url.port().is_some()
            || self.requests.fetch_add(1, Ordering::Relaxed) + 1 > self.max_requests { return Err(UNAVAILABLE); }
        let left = self.deadline.checked_duration_since(Instant::now()).ok_or(OTHER)?;
        let mut request = self.client.request(method, url.clone()).timeout(wait.min(left));
        // The sign-in cookie goes to open.spotify.com only, the host that issued it.
        if !self.cookie.is_empty() && url.host_str() == Some("open.spotify.com") { request = request.header("cookie", format!("sp_dc={}", self.cookie)); }
        for (name, value) in headers { request = request.header(*name, *value); }
        if let Some(body) = body { request = request.body(body); }
        let response = request.send().map_err(|_| UNAVAILABLE)?;
        if response.status().as_u16() == 429 { return Err(LIMITED); }
        if !response.status().is_success() { return Err(UNAVAILABLE); }
        let headers = response.headers().clone();
        let mut data = Vec::new();
        response.take(limit as u64 + 1).read_to_end(&mut data).map_err(|_| UNAVAILABLE)?;
        let total = self.bytes.fetch_add(data.len(), Ordering::Relaxed) + data.len();
        if data.len() > limit || total > self.max_bytes { return Err(UNAVAILABLE); }
        Ok((String::from_utf8_lossy(&data).into_owned(), headers))
    }
    fn get(&self, address: &str, limit: usize, wait: Duration) -> Result<(String, HeaderMap), Fail> {
        self.send(Method::GET, address, &[], None, limit, wait)
    }
}

fn parse(text: &str) -> Result<Value, Fail> { serde_json::from_str(text).map_err(|_| OTHER) }

/// The base64 JSON of `<script id="appServerConfig">` in the web player's page.
fn app_server_config(html: &str) -> Option<Value> {
    let at = html.find("id=\"appServerConfig\"")?;
    let open = html[..at].rfind("<script")?;
    if html[open..at].contains('>') { return None; }
    let rest = &html[at..];
    let body = &rest[rest.find('>')? + 1..];
    let encoded = &body[..body.find('<')?];
    let decoded = base64::engine::general_purpose::STANDARD.decode(encoded.trim())
        .or_else(|_| base64::engine::general_purpose::STANDARD_NO_PAD.decode(encoded.trim().trim_end_matches('='))).ok()?;
    serde_json::from_slice(&decoded).ok()
}

/// The web player's main script, named in the page.
fn main_script(html: &str) -> Option<String> {
    html.match_indices("<script").filter_map(|(at, _)| {
        let tag = &html[at..at + html[at..].find('>')?];
        let src = tag.split("src=\"").nth(1)?.split('"').next()?;
        let name = src.strip_prefix("https://open.spotifycdn.com/cdn/build/web-player/web-player.")?.strip_suffix(".js")?;
        (!name.is_empty() && name.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))).then(|| src.to_owned())
    }).next()
}

/// The newest version of the shared secrets and its bytes.
fn newest_secret(secrets: &str) -> Result<(u64, Value), Fail> {
    let versions = parse(secrets)?;
    let map = versions.as_object().ok_or(UNAVAILABLE)?;
    let version = map.keys().filter(|key| (1..=6).contains(&key.len()) && key.bytes().all(|b| b.is_ascii_digit())).filter_map(|key| key.parse::<u64>().ok()).max().ok_or(UNAVAILABLE)?;
    Ok((version, map[&version.to_string()].clone()))
}

/// The shared secrets, fetched by the app as the desktop does and kept for an hour.
fn secrets(http: &Http) -> Result<String, Fail> {
    static CACHE: Mutex<Option<(Instant, String)>> = Mutex::new(None);
    if let Some((at, text)) = CACHE.lock().unwrap().as_ref() { if at.elapsed() < Duration::from_secs(3600) { return Ok(text.clone()); } }
    let (text, _) = http.get(SECRETS, 1024 * 1024, Duration::from_secs(45))?;
    newest_secret(&text)?;
    *CACHE.lock().unwrap() = Some((Instant::now(), text.clone()));
    Ok(text)
}

/// The script's `webSession`: an access token (the person's own when their sp_dc cookie is given), a client token
/// and the query hashes the web player itself uses.
struct Session { http: Http, access: String, client_token: String, version: String, main: String, files: Vec<String>, hashes: Mutex<HashMap<String, String>>, chunks: Mutex<(Vec<String>, usize)> }

impl Session {
    fn open(cookie: &str, max_requests: usize, max_bytes: usize, time: Duration) -> Result<Self, Fail> {
        let http = Http::new(cookie, max_requests, max_bytes, time)?;
        let (home, headers) = http.get("https://open.spotify.com/", 8 * 1024 * 1024, Duration::from_secs(15))?;
        let config = app_server_config(&home).ok_or(UNAVAILABLE)?;
        let script = main_script(&home).ok_or(UNAVAILABLE)?;
        let version = config["clientVersion"].as_str().ok_or(UNAVAILABLE)?.to_owned();
        let (secrets, main) = std::thread::scope(|scope| {
            let secrets = scope.spawn(|| secrets(&http));
            let main = http.get(&script, 8 * 1024 * 1024, Duration::from_secs(15));
            (secrets.join().unwrap_or(Err(OTHER)), main)
        });
        let (secret_version, bytes) = newest_secret(&secrets?)?;
        let main = main?.0;
        let seconds = headers.get("date").and_then(|v| v.to_str().ok()).and_then(|v| httpdate::parse_http_date(v).ok())
            .unwrap_or_else(std::time::SystemTime::now).duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs_f64()).unwrap_or(0.0);
        let code = totp(&bytes, seconds)?;
        let mut address = url::Url::parse("https://open.spotify.com/api/token").map_err(|_| UNAVAILABLE)?;
        address.query_pairs_mut().append_pair("reason", "init").append_pair("productType", "web-player").append_pair("totp", &code)
            .append_pair("totpVer", &secret_version.to_string()).append_pair("totpServer", &code);
        let auth = parse(&http.get(address.as_str(), 1024 * 1024, Duration::from_secs(15))?.0)?;
        let (Some(access), Some(client_id)) = (auth["accessToken"].as_str(), auth["clientId"].as_str()) else { return Err(UNAVAILABLE) };
        if !cookie.is_empty() && auth["isAnonymous"] != false { return Err(SIGNED_OUT); }
        let device: [u8; 16] = rand::random();
        let device = format!("{}-{}-{}-{}-{}", hex(&device[..4]), hex(&device[4..6]), hex(&device[6..8]), hex(&device[8..10]), hex(&device[10..]));
        let body = json!({"client_data": {"client_version": version, "client_id": client_id, "js_sdk_data": {"device_brand": "unknown", "device_model": "unknown", "os": "windows", "os_version": "NT 10.0", "device_id": device, "device_type": "computer"}}});
        let token = parse(&http.send(Method::POST, "https://clienttoken.spotify.com/v1/clienttoken", &[("content-type", "application/json"), ("accept", "application/json")], Some(body.to_string()), 1024 * 1024, Duration::from_secs(15))?.0)?;
        let Some(client_token) = token["granted_token"]["token"].as_str().filter(|_| token["response_type"] == "RESPONSE_GRANTED_TOKEN_RESPONSE") else { return Err(UNAVAILABLE) };
        let files = script_candidates(&main);
        Ok(Self { access: access.to_owned(), client_token: client_token.to_owned(), version, main, files, hashes: Mutex::default(), chunks: Mutex::default(), http })
    }

    /// The query hash of `operation`. The web player's chunks are fetched five at a time and kept: each operation
    /// searches what is already here before fetching more, one search at a time.
    fn hash(&self, operation: &str) -> Result<String, Fail> {
        let mut hashes = self.hashes.lock().unwrap();
        if let Some(found) = hashes.get(operation) { return Ok(found.clone()); }
        let marker = format!("\"{operation}\",\"query\",\"");
        let search = |text: &str| text.match_indices(&marker).find_map(|(at, _)| {
            let hash = text.get(at + marker.len()..at + marker.len() + 64)?;
            (hash.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b)) && text.as_bytes().get(at + marker.len() + 64) == Some(&b'"')).then(|| hash.to_owned())
        });
        let mut chunks = self.chunks.lock().unwrap();
        let mut found = search(&self.main).or_else(|| chunks.0.iter().find_map(|text| search(text)));
        while found.is_none() && chunks.1 < self.files.len() {
            let batch = &self.files[chunks.1..(chunks.1 + 5).min(self.files.len())];
            chunks.1 += batch.len();
            let texts: Vec<String> = std::thread::scope(|scope| {
                let readers: Vec<_> = batch.iter().map(|file| scope.spawn(move || self.http.get(&format!("https://open.spotifycdn.com/cdn/build/web-player/{file}"), 8 * 1024 * 1024, Duration::from_secs(15)).map(|r| r.0).unwrap_or_default())).collect();
                readers.into_iter().map(|reader| reader.join().unwrap_or_default()).collect()
            });
            found = texts.iter().find_map(|text| search(text));
            chunks.0.extend(texts);
        }
        let found = found.ok_or(UNAVAILABLE)?;
        hashes.insert(operation.to_owned(), found.clone());
        Ok(found)
    }

    fn query(&self, operation: &str, variables: Value) -> Result<Value, Fail> {
        let hash = self.hash(operation)?;
        let mut address = url::Url::parse("https://api-partner.spotify.com/pathfinder/v1/query").map_err(|_| UNAVAILABLE)?;
        address.query_pairs_mut().append_pair("operationName", operation).append_pair("variables", &variables.to_string())
            .append_pair("extensions", &json!({"persistedQuery": {"version": 1, "sha256Hash": hash}}).to_string());
        let authorization = format!("Bearer {}", self.access);
        let headers = [("authorization", authorization.as_str()), ("client-token", self.client_token.as_str()), ("spotify-app-version", self.version.as_str()), ("content-type", "application/json")];
        parse(&self.http.send(Method::POST, address.as_str(), &headers, None, 4 * 1024 * 1024, Duration::from_secs(15))?.0)
    }

    fn playlist_page(&self, id: &str, offset: usize, limit: usize) -> Result<Value, Fail> {
        self.query("fetchPlaylist", json!({"uri": format!("spotify:playlist:{id}"), "offset": offset, "limit": limit, "enableWatchFeedEntrypoint": false}))
    }
}

fn hex(bytes: &[u8]) -> String { bytes.iter().map(|b| format!("{b:02x}")).collect() }

// ---- Lists ----------------------------------------------------------------------------------------------------

/// The script's `collectPlaylist`: every page of one playlist, checked against the total Spotify reports.
fn collect_playlist(id: &str, page: impl Fn(usize, usize) -> Result<Value, Fail>) -> Result<Value, Fail> {
    if !valid_id(id) { return Err(UNAVAILABLE); }
    let (mut entries, mut unidentified, mut seen) = (Vec::new(), Vec::new(), HashSet::new());
    let (mut total, mut offset, mut name, mut bytes): (Option<u64>, usize, String, usize) = (None, 0, String::new(), 0);
    loop {
        let value = page(offset, 343)?;
        let playlist = &value["data"]["playlistV2"];
        let content = &playlist["content"];
        let (Some(items), Some(count)) = (content["items"].as_array(), content["totalCount"].as_u64().filter(|n| *n <= 9_007_199_254_740_991)) else { return Err(UNAVAILABLE) };
        if items.len() > 343 { return Err(UNAVAILABLE); }
        if total.is_some_and(|known| known != count) { return Err(CHANGED); }
        total = Some(count);
        if offset == 0 { name = Some(text(&playlist["name"], 300)).filter(|n| !n.is_empty()).unwrap_or_else(|| "Imported Spotify playlist".into()); }
        if (items.is_empty() && (offset as u64) < count) || (offset + items.len()) as u64 > count { return Err(UNAVAILABLE); }
        let mut fresh = 0;
        for row in items {
            let data = &row["itemV2"]["data"];
            let uri = data["uri"].as_str().unwrap_or("");
            let track = uri.strip_prefix("spotify:track:").unwrap_or(uri);
            if !uri.starts_with("spotify:track:") || !valid_id(track) { unidentified.push(json!({"position": offset + fresh, "reason": "unsupported"})); continue; }
            if !seen.insert(uri.to_owned()) { continue; }
            fresh += 1;
            let title = text(&data["name"], 300);
            let artists: Vec<String> = data["artists"]["items"].as_array().into_iter().flatten().map(|a| text(&a["profile"]["name"], 150)).filter(|a| !a.is_empty()).take(10).collect();
            if title.is_empty() || artists.is_empty() { unidentified.push(json!({"uri": uri, "reason": "metadata-unavailable"})); continue; }
            let mut entry = json!({"key": uri, "spotifyId": track, "title": title, "artists": artists, "album": text(&data["albumOfTrack"]["name"], 300), "liked": false, "plays": 0});
            if let Some(ms) = duration(&data["trackDuration"]["totalMilliseconds"]) { entry["durationMs"] = ms; }
            bytes += entry.to_string().len() * 3;
            if bytes > 7 * 1024 * 1024 { return Err(TOO_LARGE); }
            entries.push(entry);
        }
        if offset > 0 && !items.is_empty() && fresh == 0 && ((offset + items.len()) as u64) < count { return Err(REPEATED); }
        offset += items.len();
        if offset as u64 >= count { break; }
    }
    let keys: Vec<Value> = entries.iter().map(|e| e["key"].clone()).collect();
    let warnings: Vec<&str> = if unidentified.is_empty() { vec![] } else { vec![NO_METADATA] };
    Ok(json!({"source": "spotify", "name": name, "entries": entries, "unavailableCount": unidentified.len(), "unidentified": unidentified, "reportedTotal": total,
        "receivedCount": offset, "playlists": [{"name": name, "keys": keys}], "warnings": warnings, "completeness": "complete", "origin": "link"}))
}

/// The script's `likedEntry`: a liked song from the library page, in the shape playlists use.
fn liked_entry(row: &Value) -> Option<Value> {
    let (track, data) = (&row["track"], &row["track"]["data"]);
    let uri = track["_uri"].as_str()?;
    let id = uri.strip_prefix("spotify:track:")?;
    if data["__typename"] != "Track" || !valid_id(id) { return None; }
    let title = text(&data["name"], 300);
    let artists: Vec<String> = data["artists"]["items"].as_array().into_iter().flatten().map(|a| text(&a["profile"]["name"], 150)).filter(|a| !a.is_empty()).take(10).collect();
    if title.is_empty() || artists.is_empty() { return None; }
    let mut entry = json!({"key": uri, "spotifyId": id, "title": title, "artists": artists, "album": text(&data["albumOfTrack"]["name"], 300), "liked": true, "plays": 0});
    if let Some(ms) = duration(&data["duration"]["totalMilliseconds"]) { entry["durationMs"] = ms; }
    Some(entry)
}

/// The script's `libraryPlaylists`: the person's playlists from their library page, folders flattened.
fn library_playlists(page: &Value) -> Result<Vec<(String, String)>, Fail> {
    let items = page["data"]["me"]["libraryV3"]["items"].as_array().ok_or(LIBRARY)?;
    Ok(items.iter().map(|row| &row["item"]).filter_map(|item| {
        let uri = item["_uri"].as_str()?;
        let id = uri.strip_prefix("spotify:playlist:").filter(|id| valid_id(id))?;
        (item["__typename"] == "PlaylistResponseWrapper").then(|| (id.to_owned(), Some(text(&item["data"]["name"], 120)).filter(|n| !n.is_empty()).unwrap_or_else(|| "Spotify playlist".into())))
    }).collect())
}

/// The script's `joinLibrary`: a song appears once, and a liked song stays liked wherever else it appears.
fn join_library(liked: Vec<Value>, lists: Vec<(String, Vec<Value>)>, failed: usize) -> Value {
    let mut entries: Vec<Value> = Vec::new();
    let mut known = HashSet::new();
    let mut playlists = Vec::new();
    for entry in &liked { if known.insert(entry["key"].as_str().unwrap_or("").to_owned()) { entries.push(entry.clone()); } }
    if !liked.is_empty() {
        let mut keys = HashSet::new();
        playlists.push(json!({"name": "Liked Songs", "keys": liked.iter().filter(|e| keys.insert(e["key"].clone().to_string())).map(|e| e["key"].clone()).collect::<Vec<_>>()}));
    }
    for (name, list) in lists {
        for entry in &list {
            if known.insert(entry["key"].as_str().unwrap_or("").to_owned()) { let mut entry = entry.clone(); entry["liked"] = json!(false); entries.push(entry); }
        }
        if !list.is_empty() { playlists.push(json!({"name": name, "keys": list.iter().map(|e| e["key"].clone()).collect::<Vec<_>>()})); }
    }
    json!({"source": "spotify", "name": "My Spotify library", "origin": "account", "entries": entries, "playlists": playlists,
        "warnings": if failed > 0 { vec![PARTIAL] } else { vec![] }, "completeness": if failed > 0 { "unknown" } else { "complete" }})
}

/// The script's `readLibrary`: liked songs, then the playlists of the library page, three readers at a time.
fn read_library(cookie: &str) -> Result<Value, Fail> {
    const PAUSE: Duration = Duration::from_millis(150);
    const PARALLEL: usize = 3;
    if !valid_cookie(cookie) { return Err(SIGNED_OUT); }
    let session = Session::open(cookie, 2500, 160 * 1024 * 1024, Duration::from_secs(600))?;
    // Liked songs: the first page tells the total, the rest come three pages at a time, kept in their order.
    let liked_page = |offset: usize| -> Result<Vec<Value>, Fail> {
        let page = session.query("fetchLibraryTracks", json!({"offset": offset, "limit": 50}))?;
        let tracks = &page["data"]["me"]["library"]["tracks"];
        let (Some(items), Some(_)) = (tracks["items"].as_array(), tracks["totalCount"].as_u64()) else { return Err(LIBRARY) };
        Ok(items.clone())
    };
    let first = session.query("fetchLibraryTracks", json!({"offset": 0, "limit": 50}))?;
    let tracks = &first["data"]["me"]["library"]["tracks"];
    let (Some(first_items), Some(total)) = (tracks["items"].as_array(), tracks["totalCount"].as_u64()) else { return Err(LIBRARY) };
    let offsets: Vec<usize> = (50..(total as usize).min(10_000)).step_by(50).collect();
    let pages: Vec<Mutex<Option<Vec<Value>>>> = offsets.iter().map(|_| Mutex::new(None)).collect();
    let (take, failure) = (AtomicUsize::new(0), Mutex::new(None::<Fail>));
    std::thread::scope(|scope| {
        for _ in 0..PARALLEL.min(offsets.len()) {
            scope.spawn(|| loop {
                if failure.lock().unwrap().is_some() { break; }
                let index = take.fetch_add(1, Ordering::Relaxed);
                if index >= offsets.len() { break; }
                match liked_page(offsets[index]) {
                    Ok(items) => *pages[index].lock().unwrap() = Some(items),
                    Err(error) => { failure.lock().unwrap().get_or_insert(error); break; }
                }
                std::thread::sleep(PAUSE);
            });
        }
    });
    if let Some(error) = failure.into_inner().unwrap() { return Err(error); }
    let liked: Vec<Value> = first_items.iter().chain(pages.into_iter().flat_map(|page| page.into_inner().unwrap().unwrap_or_default()).collect::<Vec<_>>().iter())
        .filter_map(liked_entry).collect();
    let (mut offset, mut total, mut found) = (0u64, u64::MAX, Vec::new());
    while offset < total && found.len() < 200 {
        let page = session.query("libraryV3", json!({"filters": ["Playlists"], "order": null, "textFilter": "", "features": ["LIKED_SONGS", "YOUR_EPISODES_V2", "PRERELEASES", "PRERELEASES_V2", "EVENTS"],
            "limit": 50, "offset": offset, "flatten": true, "expandedFolders": [], "folderUri": null, "includeFoldersWhenFlattening": true}))?;
        let library = &page["data"]["me"]["libraryV3"];
        let items = library["items"].as_array().ok_or(LIBRARY)?;
        total = library["totalCount"].as_u64().unwrap_or(0);
        found.extend(library_playlists(&page)?);
        if items.is_empty() { break; }
        offset += items.len() as u64;
        std::thread::sleep(PAUSE);
    }
    // Playlists are read three at a time, kept in library order; a rate limit stops new reads.
    let mut seen = HashSet::new();
    let unique: Vec<(String, String)> = found.into_iter().take(200).filter(|(id, _)| seen.insert(id.clone())).collect();
    let slots: Vec<Mutex<Option<Vec<Value>>>> = unique.iter().map(|_| Mutex::new(None)).collect();
    let (next, failed, limited) = (AtomicUsize::new(0), AtomicUsize::new(0), AtomicBool::new(false));
    std::thread::scope(|scope| {
        for _ in 0..PARALLEL.min(unique.len()) {
            scope.spawn(|| loop {
                if limited.load(Ordering::Relaxed) { break; }
                let index = next.fetch_add(1, Ordering::Relaxed);
                if index >= unique.len() { break; }
                let id = &unique[index].0;
                match collect_playlist(id, |offset, limit| session.playlist_page(id, offset, limit)) {
                    Ok(list) => *slots[index].lock().unwrap() = Some(list["entries"].as_array().cloned().unwrap_or_default()),
                    Err(error) => { failed.fetch_add(1, Ordering::Relaxed); if error == LIMITED { limited.store(true, Ordering::Relaxed); } }
                }
                std::thread::sleep(PAUSE);
            });
        }
    });
    let started = next.into_inner().min(unique.len());
    let mut failed = failed.into_inner();
    let mut lists = Vec::new();
    for (index, ((_, name), slot)) in unique.into_iter().zip(slots).enumerate() {
        match slot.into_inner().unwrap() {
            Some(entries) => lists.push((name, entries)),
            None if index >= started => failed += 1,
            None => {}
        }
    }
    if liked.is_empty() && !lists.iter().any(|(_, entries)| !entries.is_empty()) { return Err(EMPTY); }
    Ok(join_library(liked, lists, failed))
}

fn valid_cookie(value: &str) -> bool { (20..=2048).contains(&value.len()) && value.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-') }

// The messages the script lets through; anything else becomes the caller's general message.
fn known(error: Fail, fallback: &'static str) -> String {
    [UNAVAILABLE, LIMITED, CHANGED, SIGNED_OUT, LIBRARY, PARTIAL, EMPTY, TOO_LARGE, REPEATED, NO_METADATA]
        .contains(&error).then_some(error).unwrap_or(fallback).to_owned()
}

// ---- Links (desktop music_playlist_import.rs) -----------------------------------------------------------------

fn collection_id(link: &str) -> Result<(String, String), String> {
    let url = url::Url::parse(link.trim()).map_err(|_| INVALID)?;
    if url.scheme() != "https" || url.host_str() != Some("open.spotify.com") || !url.username().is_empty() || url.password().is_some() || url.port().is_some() || url.fragment().is_some() { return Err(INVALID.into()); }
    let parts: Vec<_> = url.path().trim_matches('/').split('/').collect();
    let (kind, id) = match parts.as_slice() {
        [kind @ ("playlist" | "album"), id] => (*kind, *id),
        [locale, kind @ ("playlist" | "album"), id] if locale.starts_with("intl-") && locale.len() <= 12 => (*kind, *id),
        _ => return Err(INVALID.into()),
    };
    if !valid_id(id) { return Err(INVALID.into()); }
    Ok((kind.into(), id.into()))
}

/// An album's songs from its public embed page: JSON only, never the page's code (desktop `parse_page`).
fn parse_embed(html: &str, kind: &str, id: &str) -> Result<Value, String> {
    if html.len() > MAX_HTML { return Err(LINK_UNAVAILABLE.into()); }
    let rest = html.split_once("<script id=\"__NEXT_DATA__\"").ok_or(LINK_UNAVAILABLE)?.1;
    let body = rest.split_once('>').ok_or(LINK_UNAVAILABLE)?.1.split_once("</script>").ok_or(LINK_UNAVAILABLE)?.0;
    let data: Value = serde_json::from_str(body).map_err(|_| LINK_UNAVAILABLE)?;
    let entity = &data["props"]["pageProps"]["state"]["data"]["entity"];
    if entity["type"] != kind || entity["id"] != id { return Err(LINK_UNAVAILABLE.into()); }
    let clean = |value: &Value| value.as_str().unwrap_or("").chars().filter(|c| !c.is_control()).take(300).collect::<String>().trim().to_owned();
    let name = clean(&entity["name"]);
    let mut entries = Vec::new();
    let mut seen = HashSet::new();
    for track in entity["trackList"].as_array().ok_or(LINK_UNAVAILABLE)? {
        let uri = track["uri"].as_str().unwrap_or("");
        let Some(track_id) = uri.strip_prefix("spotify:track:") else { continue };
        let (title, artist) = (clean(&track["title"]), clean(&track["subtitle"]));
        if !valid_id(track_id) || title.is_empty() || artist.is_empty() || !seen.insert(uri) { continue; }
        entries.push(json!({"key": uri, "title": title, "artists": [artist], "liked": false, "plays": 0}));
    }
    if entries.is_empty() { return Err(LINK_UNAVAILABLE.into()); }
    let keys: Vec<_> = entries.iter().map(|row| row["key"].clone()).collect();
    let name = if !name.is_empty() { name } else if kind == "album" { "Imported Spotify album".into() } else { "Imported Spotify playlist".into() };
    Ok(json!({"source": "spotify", "name": name, "entries": entries, "playlists": [{"name": name, "keys": keys}], "warnings": [ALBUM_PARTIAL], "completeness": "unknown", "origin": "link"}))
}

fn read_album(id: &str) -> Result<Value, String> {
    let _ = rustls::crypto::ring::default_provider().install_default();
    let client = Client::builder().user_agent("Deviload/2.6 public playlist import").connect_timeout(Duration::from_secs(8)).timeout(Duration::from_secs(20)).redirect(reqwest::redirect::Policy::none()).build().map_err(|_| LINK_UNAVAILABLE)?;
    let response = client.get(format!("https://open.spotify.com/embed/album/{id}")).send().map_err(|_| LINK_UNAVAILABLE)?;
    if response.status().as_u16() == 429 { return Err(LIMITED.into()); }
    if !response.status().is_success() || response.content_length().is_some_and(|n| n > MAX_HTML as u64) { return Err(LINK_UNAVAILABLE.into()); }
    let mut bytes = Vec::new();
    response.take(MAX_HTML as u64 + 1).read_to_end(&mut bytes).map_err(|_| LINK_UNAVAILABLE)?;
    parse_embed(std::str::from_utf8(&bytes).map_err(|_| LINK_UNAVAILABLE)?, "album", id)
}

/// A whole public playlist through an anonymous web-player session (the script's `readPublicPlaylist`).
fn read_full_playlist(id: &str) -> Result<Value, String> {
    static ACTIVE: Mutex<()> = Mutex::new(());
    let _guard = ACTIVE.try_lock().map_err(|_| "A Spotify import is already running. Please wait.")?;
    let data = Session::open("", 150, 40 * 1024 * 1024, Duration::from_secs(150))
        .and_then(|session| collect_playlist(id, |offset, limit| session.playlist_page(id, offset, limit)))
        .map_err(|error| known(error, UNAVAILABLE))?;
    if data["source"] != "spotify" || data["completeness"] != "complete" || data["receivedCount"] != data["reportedTotal"] || !data["entries"].is_array() { return Err(LINK_UNAVAILABLE.into()); }
    Ok(data)
}

fn read_public(link: &str) -> Result<Value, String> {
    let (kind, id) = collection_id(link)?;
    if kind == "playlist" { read_full_playlist(&id) } else { read_album(&id) }
}

#[tauri::command]
pub async fn music_import_spotify_playlist(window: tauri::WebviewWindow, link: String) -> Result<Value, String> {
    if window.label() != "main" { return Err("Music import is only available in the main window.".into()); }
    tauri::async_runtime::spawn_blocking(move || read_public(&link)).await.map_err(|_| LINK_UNAVAILABLE.to_owned())?
}

#[tauri::command]
pub async fn music_import_spotify_account(window: tauri::WebviewWindow, engine: tauri::State<'_, crate::Engine>) -> Result<Value, String> {
    if window.label() != "main" { return Err("Music import is only available in the main window.".into()); }
    let cookie = crate::accounts::saved_spotify(&engine.dir).ok_or(NO_SIGN_IN)?;
    tauri::async_runtime::spawn_blocking(move || {
        static ACTIVE: Mutex<()> = Mutex::new(());
        let _guard = ACTIVE.try_lock().map_err(|_| BUSY)?;
        let data = read_library(&cookie).map_err(|error| known(error, LIBRARY))?;
        // Desktop `checked`.
        if data["source"] != "spotify" || data["origin"] != "account" || !data["entries"].is_array() || !data["playlists"].is_array() { return Err(LIBRARY.to_owned()); }
        Ok(data)
    }).await.map_err(|_| LIBRARY.to_owned())?
}

#[cfg(test)]
mod tests {
    use super::*;

    fn track(id: &str, title: &str, artist: &str, ms: Value) -> Value {
        json!({"itemV2": {"data": {"uri": format!("spotify:track:{id}"), "name": title, "artists": {"items": [{"profile": {"name": artist}}]},
            "albumOfTrack": {"name": "Album"}, "trackDuration": {"totalMilliseconds": ms}}}})
    }
    fn page(name: &str, total: u64, items: Vec<Value>) -> Value {
        json!({"data": {"playlistV2": {"name": name, "content": {"totalCount": total, "items": items}}}})
    }
    const A: &str = "4Mcivvdi3voJG7aYosxtnT";
    const B: &str = "7lBwQzYymGLZz9ybb4isD0";
    const C: &str = "0VjIjW4GlUZAMYd2vXMi3b";

    #[test]
    fn hmac_and_totp_match_the_reference() {
        // RFC 2202 test case 2, and a key longer than one block (test case 6).
        assert_eq!(hex(&hmac_sha1(b"Jefe", b"what do ya want for nothing?")), "effcdf6ae5eb2fa2d27416d5f184df9c259a7c79");
        assert_eq!(hex(&hmac_sha1(&[0xaa; 80], b"Test Using Larger Than Block-Size Key - Hash Key First")), "aa4ae5e15272d00e95705637ce8a3b55ed402112");
        // The script's own totp() on the same input, run with Node.
        let bytes = json!([12, 56, 76, 33, 88, 44, 88, 33, 78, 78, 11, 66, 22, 22, 55, 69, 54]);
        assert_eq!(totp(&bytes, 1_750_000_000.0).unwrap(), "018812");
        assert!(totp(&json!([1, 2, 3]), 0.0).is_err());
        assert!(totp(&json!([1, 2, 3, 4, 5, 6, 7, 256]), 0.0).is_err());
    }

    #[test]
    fn chunk_names_come_from_the_literal_tables_with_the_playlist_route_first() {
        let js = r#"x={12:"vendor",34:"routes-playlist",56:"Bad_Name"};y={12:"0123abcd",34:"deadbeef99",56:"cafebabe"};z={1:"x"}"#;
        assert_eq!(script_candidates(js), vec!["routes-playlist.deadbeef99.js", "vendor.0123abcd.js"]);
        assert!(script_candidates("no tables here {1:2}").is_empty());
    }

    #[test]
    fn the_web_player_page_names_its_config_and_main_script() {
        let config = base64::engine::general_purpose::STANDARD.encode(r#"{"clientVersion":"1.2.3.456.g789"}"#);
        let html = format!(r#"<html><script id="appServerConfig" type="text/plain">{config}</script><script src="https://other.example/web-player.abc.js"></script><script defer src="https://open.spotifycdn.com/cdn/build/web-player/web-player.0a1b2c3d.js"></script>"#);
        assert_eq!(app_server_config(&html).unwrap()["clientVersion"], "1.2.3.456.g789");
        assert_eq!(main_script(&html).unwrap(), "https://open.spotifycdn.com/cdn/build/web-player/web-player.0a1b2c3d.js");
        assert!(app_server_config("<html></html>").is_none());
        assert_eq!(newest_secret(r#"{"59":[1,2],"61":[3,4],"x":[5],"1234567":[6]}"#).unwrap(), (61, json!([3, 4])));
    }

    #[test]
    fn a_playlist_is_read_page_by_page_against_its_total() {
        let pages = [page("Road trip", 5, vec![track(A, "First", "Artist", json!(200000)), track(A, "Again", "Artist", json!(1)), json!({"itemV2": {"data": {"uri": "spotify:episode:x"}}})]),
            page("ignored", 5, vec![track(B, "Second", "Other", json!(-5)), track(C, "", "Nobody", json!(1))])];
        let result = collect_playlist("37i9dQZF1DZ06evO3eIivx", |offset, limit| {
            assert_eq!(limit, 343);
            Ok(pages[if offset == 0 { 0 } else { 1 }].clone())
        }).unwrap();
        assert_eq!(result, json!({"source": "spotify", "name": "Road trip", "origin": "link", "completeness": "complete", "reportedTotal": 5, "receivedCount": 5,
            "entries": [
                {"key": format!("spotify:track:{A}"), "spotifyId": A, "title": "First", "artists": ["Artist"], "album": "Album", "liked": false, "plays": 0, "durationMs": 200000},
                {"key": format!("spotify:track:{B}"), "spotifyId": B, "title": "Second", "artists": ["Other"], "album": "Album", "liked": false, "plays": 0}],
            "unidentified": [{"position": 1, "reason": "unsupported"}, {"uri": format!("spotify:track:{C}"), "reason": "metadata-unavailable"}],
            "unavailableCount": 2, "playlists": [{"name": "Road trip", "keys": [format!("spotify:track:{A}"), format!("spotify:track:{B}")]}], "warnings": [NO_METADATA]}));
    }

    #[test]
    fn a_playlist_that_changes_or_repeats_is_refused() {
        let changed = [page("x", 2, vec![track(A, "A", "a", json!(1))]), page("x", 3, vec![track(B, "B", "b", json!(1))])];
        assert_eq!(collect_playlist("37i9dQZF1DZ06evO3eIivx", |offset, _| Ok(changed[(offset > 0) as usize].clone())).unwrap_err(), CHANGED);
        let repeated = [page("x", 3, vec![track(A, "A", "a", json!(1))]), page("x", 3, vec![track(A, "A", "a", json!(1))])];
        assert_eq!(collect_playlist("37i9dQZF1DZ06evO3eIivx", |offset, _| Ok(repeated[(offset > 0) as usize].clone())).unwrap_err(), REPEATED);
        assert_eq!(collect_playlist("37i9dQZF1DZ06evO3eIivx", |_, _| Ok(json!({"data": {}}))).unwrap_err(), UNAVAILABLE);
        assert_eq!(collect_playlist("short", |_, _| unreachable!()).unwrap_err(), UNAVAILABLE);
    }

    #[test]
    fn the_library_joins_liked_songs_and_playlists() {
        let liked_row = |id: &str, kind: &str| json!({"track": {"_uri": format!("spotify:track:{id}"), "data": {"__typename": kind, "name": "Song", "artists": {"items": [{"profile": {"name": "Artist"}}]},
            "albumOfTrack": {"name": "LP"}, "duration": {"totalMilliseconds": 1000}}}});
        let liked: Vec<Value> = [liked_row(A, "Track"), liked_row(B, "Episode"), json!({"track": {"_uri": "spotify:local:x"}})].iter().filter_map(liked_entry).collect();
        assert_eq!(liked, vec![json!({"key": format!("spotify:track:{A}"), "spotifyId": A, "title": "Song", "artists": ["Artist"], "album": "LP", "liked": true, "plays": 0, "durationMs": 1000})]);
        let library = json!({"data": {"me": {"libraryV3": {"totalCount": 3, "items": [
            {"item": {"__typename": "PlaylistResponseWrapper", "_uri": format!("spotify:playlist:{B}"), "data": {"name": "Mine"}}},
            {"item": {"__typename": "FolderResponseWrapper", "_uri": "spotify:user:x:folder:y"}},
            {"item": {"__typename": "PlaylistResponseWrapper", "_uri": format!("spotify:playlist:{C}"), "data": {"name": ""}}}]}}}});
        assert_eq!(library_playlists(&library).unwrap(), vec![(B.to_string(), "Mine".to_string()), (C.to_string(), "Spotify playlist".to_string())]);
        assert_eq!(library_playlists(&json!({})).unwrap_err(), LIBRARY);
        let mut other = liked[0].clone();
        other["liked"] = json!(false);
        let fresh = json!({"key": format!("spotify:track:{C}"), "liked": false});
        let result = join_library(liked.clone(), vec![("Mine".into(), vec![other, fresh]), ("Empty".into(), vec![])], 0);
        assert_eq!(result["entries"].as_array().unwrap().len(), 2);
        assert_eq!(result["entries"][0]["liked"], true);
        assert_eq!(result["playlists"], json!([{"name": "Liked Songs", "keys": [format!("spotify:track:{A}")]}, {"name": "Mine", "keys": [format!("spotify:track:{A}"), format!("spotify:track:{C}")]}]));
        assert_eq!((result["origin"].clone(), result["completeness"].clone(), result["warnings"].clone()), (json!("account"), json!("complete"), json!([])));
        let partial = join_library(liked, vec![], 1);
        assert_eq!((partial["completeness"].clone(), partial["warnings"].clone()), (json!("unknown"), json!([PARTIAL])));
    }

    #[test]
    fn links_are_checked_before_any_request_and_albums_read_from_json_only() {
        const ID: &str = "37i9dQZF1DZ06evO3eIivx";
        assert_eq!(collection_id(&format!("https://open.spotify.com/intl-de/playlist/{ID}?si=tracking")).unwrap(), ("playlist".into(), ID.into()));
        for url in ["http://open.spotify.com/playlist/37i9dQZF1DZ06evO3eIivx", "https://open.spotify.com.evil.test/playlist/37i9dQZF1DZ06evO3eIivx", "https://open.spotify.com/collection/tracks", "file:///secret"] {
            assert!(collection_id(url).is_err());
        }
        let entity = json!({"type": "album", "id": ID, "name": "Album", "trackList": [{"uri": format!("spotify:track:{A}"), "title": "First", "subtitle": "Artist", "audioPreview": {"url": "private-unused"}}]});
        let html = format!("<script id=\"__NEXT_DATA__\" type=\"application/json\">{}</script>", json!({"props": {"pageProps": {"state": {"data": {"entity": entity}}}}}));
        let result = parse_embed(&html, "album", ID).unwrap();
        assert_eq!(result["entries"][0]["title"], "First");
        assert!(!result.to_string().contains("private-unused"));
        assert!(parse_embed(&html, "playlist", ID).is_err());
        assert_eq!(known(OTHER, LIBRARY), LIBRARY);
        assert_eq!(known(LIMITED, LIBRARY), LIMITED);
    }

    #[test]
    #[ignore = "live public Spotify playlist import"]
    fn live_spotify_full_playlist_import() {
        if std::env::var_os("DEVILOAD_LIVE_IMPORT_TEST").is_none() { return; }
        let result = read_public("https://open.spotify.com/playlist/2WkXJXAOqb1MQWhPrlGdlL").unwrap();
        assert_eq!(result["receivedCount"], result["reportedTotal"]);
        println!("received={} usable={}", result["receivedCount"], result["entries"].as_array().unwrap().len());
    }
}

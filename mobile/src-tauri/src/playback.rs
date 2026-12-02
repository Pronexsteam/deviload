//! Playback on the phone. iOS cannot run yt-dlp or the desktop's Deno worker, so a song's audio is found through
//! YouTube's VISIONOS InnerTube client (it serves plain AAC links without a token) and handed to the desktop's
//! local range relay (`music_audio`), which the page plays from http://127.0.0.1. Commands keep the desktop names,
//! arguments and answers (`music.rs`, `music_engine.rs`) so the shared page works unchanged.
//!
//! Rate limits are respected, never worked around: a 429 or a bot check stops playback for the relay's cooldown,
//! and only a bot check may replace the visitor session, at most once every ten minutes. Visitor data and signed
//! links are never logged.
use crate::music_audio::{PlaybackLimit, Source};
use crate::music_engine::diagnostics::{self, Code, Stage};
use base64::Engine as _;
use reqwest::{blocking::Client, header};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::{collections::HashMap, io::Read, path::{Path, PathBuf}, sync::{Arc, Mutex, OnceLock, atomic::{AtomicBool, AtomicU64, Ordering}}, time::{Duration, Instant, SystemTime, UNIX_EPOCH}};

/// The VISIONOS client presents itself as Safari on a Mac; the audio links are fetched with the same agent.
pub(crate) const VISIONOS_UA: &str = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15";
const ORIGIN: &str = "https://www.youtube.com";
const SESSION_FILE: &str = "visionos-session.json";
const SESSION_LIFETIME: u64 = 12 * 3600;
const BOT_RESET_INTERVAL: Duration = Duration::from_secs(600);
/// The relay's own bound for one track (`music_audio::Source::new`).
const TRACK_LIMIT: u64 = 2 * 1024 * 1024 * 1024;
const AUDIO_ITAG: u64 = 140;
/// AAC at 256 kbps: YouTube offers it to YouTube Music Premium sign-ins only, never to the guest requests made here
/// today, so "best quality" takes it when an answer has it and otherwise keeps itag 140.
const HIGH_AUDIO_ITAG: u64 = 141;
static PREFER_HIGH: AtomicBool = AtomicBool::new(false);

/// The native app's "best quality" setting: itag 141 before 140 when the player answer offers it.
#[allow(dead_code)]
pub(crate) fn set_prefer_high(on: bool) { PREFER_HIGH.store(on, Ordering::Relaxed); }

// The desktop's words (`music.rs` stream_error), so the page shows and classifies the same messages.
const LIMITED: &str = "YouTube is temporarily limiting playback. Try again later.";
const GUEST: &str = "This track is unavailable for guest playback. Try another track.";
const RESTRICTED: &str = "Playback restricted: YouTube denied access to the audio. Try another track.";
const UNSUPPORTED: &str = "Unsupported audio format";
const NETWORK: &str = "Audio network request failed";
const UNAVAILABLE: &str = "Could not open this track";
const INVALID: &str = "Invalid music request";

fn video_id(id: &str) -> bool { id.len() == 11 && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-') }
fn now_seconds() -> u64 { SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0) }

#[derive(Debug, PartialEq)]
struct Failure { message: &'static str, retry: bool }
impl Failure {
    fn new(message: &'static str) -> Self { Self { message, retry: false } }
    fn retry(message: &'static str) -> Self { Self { message, retry: true } }
}

// ---------------------------------------------------------------------------------------------------------------
// Visitor session (sw.js_data)

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Session { visitor_data: String, remote_host: String, created: u64 }
impl Session {
    fn fresh(&self, now: u64) -> bool { self.created <= now && now - self.created < SESSION_LIFETIME && valid_visitor(&self.visitor_data) && valid_host(&self.remote_host) }
}
fn valid_visitor(value: &str) -> bool {
    (8..=512).contains(&value.len()) && value.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'%' | b'='))
}
fn valid_host(value: &str) -> bool {
    value.len() <= 64 && value.bytes().all(|b| b.is_ascii_hexdigit() || b == b'.' || b == b':')
}

/// The body of https://www.youtube.com/sw.js_data: `)]}'`, a newline, then JSON whose `[0][2]` is the ytcfg list.
fn parse_session(body: &str, now: u64) -> Option<Session> {
    let data: Value = serde_json::from_str(body.strip_prefix(")]}'")?.trim_start()).ok()?;
    let device = &data[0][2][0][0];
    let visitor = device[13].as_str()?;
    let host = device[3].as_str().unwrap_or("");
    (valid_visitor(visitor) && valid_host(host)).then(|| Session { visitor_data: visitor.to_owned(), remote_host: host.to_owned(), created: now })
}

/// A random VISITOR_INFO1_LIVE value: eleven characters of the URL-safe alphabet, like YouTube's own.
fn random_visitor_cookie() -> String {
    use rand::Rng;
    const ALPHABET: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-";
    let mut rng = rand::rng();
    (0..11).map(|_| ALPHABET[rng.random_range(0..ALPHABET.len())] as char).collect()
}

fn client() -> Result<Client, Failure> {
    static CLIENT: Mutex<Option<Client>> = Mutex::new(None);
    let mut cached = CLIENT.lock().unwrap();
    if let Some(client) = cached.as_ref() { return Ok(client.clone()); }
    let _ = rustls::crypto::ring::default_provider().install_default();
    let client = Client::builder().connect_timeout(Duration::from_secs(8)).timeout(Duration::from_secs(20))
        .redirect(reqwest::redirect::Policy::none()).build().map_err(|_| Failure::new(UNAVAILABLE))?;
    *cached = Some(client.clone());
    Ok(client)
}

fn read_limited(response: reqwest::blocking::Response, limit: u64) -> Result<Vec<u8>, Failure> {
    if response.content_length().is_some_and(|length| length > limit) { return Err(Failure::new(UNAVAILABLE)); }
    let mut bytes = Vec::new();
    response.take(limit + 1).read_to_end(&mut bytes).map_err(|_| Failure::retry(NETWORK))?;
    if bytes.len() as u64 > limit { return Err(Failure::new(UNAVAILABLE)); }
    Ok(bytes)
}

// A refusal of the request itself; a 429 starts the shared cooldown with YouTube's Retry-After.
fn http_failure(response: &reqwest::blocking::Response, limit: &PlaybackLimit) -> Failure {
    let status = response.status().as_u16();
    #[cfg(debug_assertions)] eprintln!("VISIONOS request status: {status}");
    match status {
        429 => {
            limit.note(response.headers().get("Retry-After").and_then(|v| v.to_str().ok()).and_then(|v| crate::music_audio::retry_after_seconds(v, SystemTime::now())));
            Failure::new(LIMITED)
        }
        401 | 403 => Failure::new(RESTRICTED),
        408 | 500..=599 => Failure::retry(NETWORK),
        _ => Failure::new(UNAVAILABLE),
    }
}

fn fetch_session(limit: &PlaybackLimit, timeout: Duration) -> Result<Session, Failure> {
    let response = client()?.get(format!("{ORIGIN}/sw.js_data"))
        .header(header::ACCEPT, "*/*").header(header::ACCEPT_LANGUAGE, "en-US")
        .header(header::REFERER, "https://www.youtube.com/sw.js").header(header::USER_AGENT, VISIONOS_UA)
        .header(header::COOKIE, format!("PREF=tz=UTC;VISITOR_INFO1_LIVE={};", random_visitor_cookie()))
        .timeout(timeout.min(Duration::from_secs(10))).send().map_err(|_| Failure::retry(NETWORK))?;
    if !response.status().is_success() { return Err(http_failure(&response, limit)); }
    let bytes = read_limited(response, 1024 * 1024)?;
    parse_session(&String::from_utf8_lossy(&bytes), now_seconds()).ok_or(Failure::new(UNAVAILABLE))
}

static SESSION: Mutex<Option<Session>> = Mutex::new(None);
static LAST_RESET: Mutex<Option<Instant>> = Mutex::new(None);

fn load_session(dir: &Path) -> Option<Session> {
    let bytes = std::fs::read(dir.join(SESSION_FILE)).ok()?;
    if bytes.len() > 8192 { return None; }
    serde_json::from_slice::<Session>(&bytes).ok().filter(|session| session.fresh(now_seconds()))
}
fn save_session(dir: &Path, session: &Session) {
    let Ok(text) = serde_json::to_vec(session) else { return };
    let temporary = dir.join(format!("{SESSION_FILE}.tmp"));
    if std::fs::write(&temporary, text).is_ok() && std::fs::rename(&temporary, dir.join(SESSION_FILE)).is_err() {
        let _ = std::fs::remove_file(&temporary);
    }
}

/// The cached visitor session, or a new one. Held under one lock, so only one sw.js_data request runs at a time.
fn session(dir: &Path, limit: &PlaybackLimit, timeout: Duration) -> Result<Session, Failure> {
    let mut slot = SESSION.lock().unwrap();
    if let Some(session) = slot.as_ref().filter(|session| session.fresh(now_seconds())) { return Ok(session.clone()); }
    if let Some(session) = load_session(dir) { *slot = Some(session.clone()); return Ok(session); }
    if limit.active() { return Err(Failure::new(LIMITED)); }
    let session = fetch_session(limit, timeout)?;
    save_session(dir, &session);
    *slot = Some(session.clone());
    Ok(session)
}

/// After a bot check, forget the visitor once; a second bot check within ten minutes is treated as a limit.
fn reset_session_after_bot_check(dir: &Path) -> bool {
    let mut last = LAST_RESET.lock().unwrap();
    if last.is_some_and(|at| at.elapsed() < BOT_RESET_INTERVAL) { return false; }
    *last = Some(Instant::now());
    *SESSION.lock().unwrap() = None;
    let _ = std::fs::remove_file(dir.join(SESSION_FILE));
    true
}

// ---------------------------------------------------------------------------------------------------------------
// Player request

fn player_body(id: &str, session: &Session) -> Value {
    json!({
        "videoId": id, "contentCheckOk": true, "racyCheckOk": true,
        "playbackContext": {"contentPlaybackContext": {"vis": 0, "splay": false, "lactMilliseconds": "-1"}},
        "context": {"client": {
            "hl": "en", "gl": "US", "remoteHost": session.remote_host, "visitorData": session.visitor_data,
            "clientName": "VISIONOS", "clientVersion": "1.02", "deviceMake": "Apple", "deviceModel": "RealityDevice17,1",
            "osName": "visionOS", "osVersion": "26.5.23O471", "platform": "MOBILE", "userAgent": VISIONOS_UA,
            "clientFormFactor": "UNKNOWN_FORM_FACTOR", "timeZone": "UTC", "utcOffsetMinutes": 0
        }}
    })
}

fn player(id: &str, session: &Session, limit: &PlaybackLimit, timeout: Duration) -> Result<Value, Failure> {
    let response = client()?.post(format!("{ORIGIN}/youtubei/v1/player?prettyPrint=false"))
        .header(header::CONTENT_TYPE, "application/json").header(header::ACCEPT, "*/*").header(header::USER_AGENT, VISIONOS_UA)
        .header("X-Goog-Visitor-Id", session.visitor_data.as_str()).header("X-Youtube-Client-Name", "101")
        .header("X-Youtube-Client-Version", "1.02").header(header::ORIGIN, ORIGIN)
        .body(player_body(id, session).to_string()).timeout(timeout.min(Duration::from_secs(15))).send().map_err(|_| Failure::retry(NETWORK))?;
    if !response.status().is_success() { return Err(http_failure(&response, limit)); }
    let bytes = read_limited(response, 4 * 1024 * 1024)?;
    serde_json::from_slice(&bytes).map_err(|_| Failure::new(UNAVAILABLE))
}

#[derive(Debug, PartialEq)]
enum Playability { Ok, BotCheck, Unavailable, Invalid }
fn playability(value: &Value) -> Playability {
    let status = &value["playabilityStatus"];
    match status["status"].as_str() {
        Some("OK") => Playability::Ok,
        Some("LOGIN_REQUIRED") if status["reason"].as_str().unwrap_or("").to_ascii_lowercase().contains("bot") => Playability::BotCheck,
        Some(_) => Playability::Unavailable,
        None => Playability::Invalid,
    }
}

#[derive(Debug)]
struct Audio { url: url::Url, size: u64, loudness: Option<f64>, duration_ms: Option<u64> }

// Dynamic range compression copies carry "drc" in their xtags (URL-safe base64 of a short protobuf).
fn is_drc(format: &Value) -> bool {
    if format["isDrc"].as_bool() == Some(true) { return true; }
    let Some(tags) = format["xtags"].as_str() else { return false };
    let trimmed = tags.trim_end_matches('=');
    match base64::engine::general_purpose::URL_SAFE_NO_PAD.decode(trimmed).or_else(|_| base64::engine::general_purpose::STANDARD_NO_PAD.decode(trimmed)) {
        Ok(bytes) => String::from_utf8_lossy(&bytes).contains("drc"),
        Err(_) => tags.contains("drc"),
    }
}

fn loudness(value: &Value) -> Option<f64> { value.as_f64().filter(|db| db.is_finite() && db.abs() <= 60.0) }

/// The plain AAC format (itag 140, not the DRC copy; 141 first with "best quality" when offered) with a direct
/// googlevideo link of a bounded size.
fn pick_audio(response: &Value) -> Result<Audio, Failure> {
    let high = PREFER_HIGH.load(Ordering::Relaxed);
    let itags: &[u64] = if high { &[HIGH_AUDIO_ITAG, AUDIO_ITAG] } else { &[AUDIO_ITAG] };
    itags.iter().find_map(|itag| pick_audio_itag(response, *itag).ok()).ok_or(Failure::retry(UNSUPPORTED))
}

fn pick_audio_itag(response: &Value, itag: u64) -> Result<Audio, Failure> {
    let formats = response["streamingData"]["adaptiveFormats"].as_array().ok_or(Failure::retry(UNSUPPORTED))?;
    let fallback_loudness = loudness(&response["playerConfig"]["audioConfig"]["loudnessDb"]);
    formats.iter()
        .filter(|format| format["itag"].as_u64() == Some(itag) && !is_drc(format))
        .filter(|format| format.get("signatureCipher").is_none() && format.get("cipher").is_none())
        .find_map(|format| {
            let url = url::Url::parse(format["url"].as_str()?).ok().filter(crate::music_audio::trusted_url)?;
            let size = format["contentLength"].as_str().and_then(|v| v.parse::<u64>().ok()).or_else(|| format["contentLength"].as_u64())
                .or_else(|| url.query_pairs().find(|(key, _)| key == "clen").and_then(|(_, v)| v.parse().ok()))
                .filter(|size| *size > 0 && *size <= TRACK_LIMIT)?;
            // The format's own length: players misread the length of these fragmented files (the native app's
            // AVPlayer doubles it), so the app takes it from here.
            let duration_ms = format["approxDurationMs"].as_str().and_then(|v| v.parse::<u64>().ok()).or_else(|| format["approxDurationMs"].as_u64())
                .or_else(|| response["videoDetails"]["lengthSeconds"].as_str().and_then(|v| v.parse::<u64>().ok()).map(|seconds| seconds * 1000))
                .filter(|ms| *ms > 0 && *ms < 86_400_000);
            Some(Audio { url, size, loudness: loudness(&format["loudnessDb"]).or(fallback_loudness), duration_ms })
        })
        .ok_or(Failure::retry(UNSUPPORTED))
}

/// One song through the VISIONOS client: a visitor session, the player request, the AAC format, a relay source.
fn resolve(id: &str, dir: &Path, limit: &Arc<PlaybackLimit>, timeout: Duration, cancelled: &dyn Fn() -> bool) -> Result<(Source, Option<f64>), Failure> {
    let audio = resolve_audio(id, dir, limit, timeout, cancelled)?;
    if let Some(ms) = audio.duration_ms { note_duration(id, ms); }
    let source = Source::new(audio.url, audio.size, "audio/mp4", VISIONOS_UA, "", limit.clone()).map_err(|_| Failure::new(UNAVAILABLE))?;
    Ok((source.with_music_id(id), audio.loudness))
}

/// The real lengths of songs resolved in this session, in milliseconds (`approxDurationMs` of the played format).
static DURATIONS: Mutex<Option<HashMap<String, u64>>> = Mutex::new(None);
fn note_duration(id: &str, ms: u64) {
    let mut durations = DURATIONS.lock().unwrap();
    let map = durations.get_or_insert_with(HashMap::new);
    if map.len() >= 512 && !map.contains_key(id) { map.clear(); }
    map.insert(id.to_owned(), ms);
}
/// A song's real length in milliseconds, when it was resolved in this session.
#[allow(dead_code)]
pub(crate) fn stream_duration_ms(id: &str) -> Option<u64> { DURATIONS.lock().unwrap().as_ref()?.get(id).copied() }

/// A visitor session, the player request and the AAC format: what playback and saving a song share.
fn resolve_audio(id: &str, dir: &Path, limit: &PlaybackLimit, timeout: Duration, cancelled: &dyn Fn() -> bool) -> Result<Audio, Failure> {
    pick_audio(&player_response(id, dir, limit, timeout, cancelled, true)?)
}

/// The player answer for a playable video, through a visitor session (renewed once after a bot check).
/// `note_denial`: an unplayable song is kept from automatic recovery (not for a music video, which is not the song).
fn player_response(id: &str, dir: &Path, limit: &PlaybackLimit, timeout: Duration, cancelled: &dyn Fn() -> bool, note_denial: bool) -> Result<Value, Failure> {
    let started = Instant::now();
    let mut reset = false;
    loop {
        let remaining = timeout.saturating_sub(started.elapsed());
        if remaining < Duration::from_secs(2) { return Err(Failure::new(UNAVAILABLE)); }
        let session = session(dir, limit, remaining)?;
        if cancelled() { return Err(Failure::new(UNAVAILABLE)); }
        if limit.active() { return Err(Failure::new(LIMITED)); }
        let response = player(id, &session, limit, timeout.saturating_sub(started.elapsed()))?;
        match playability(&response) {
            Playability::Ok => return Ok(response),
            Playability::BotCheck if !reset && !cancelled() && reset_session_after_bot_check(dir) => reset = true,
            Playability::BotCheck => { limit.note(None); return Err(Failure::new(LIMITED)); }
            Playability::Unavailable => { if note_denial { crate::music_engine::note_reserve_denial(id); } return Err(Failure::new(GUEST)); }
            Playability::Invalid => return Err(Failure::new(UNAVAILABLE)),
        }
    }
}

const NO_CLIP: &str = "This song has no video that can be played here.";
/// The relay's bound for one music video (desktop `engines/music/clip.ts` CLIP_LIMIT).
const CLIP_LIMIT: u64 = 160 * 1024 * 1024;

/// A music video's picture for the native app's clips: H.264 in MP4 without sound, the tallest not above `height`,
/// else the smallest there is (desktop `engines/music/clip.ts` clipFormat). Returns link, size, width, height.
fn pick_clip(response: &Value, height: u64) -> Option<(url::Url, u64, u64, u64)> {
    let formats = response["streamingData"]["adaptiveFormats"].as_array()?;
    let mut usable: Vec<(url::Url, u64, u64, u64)> = formats.iter().filter_map(|format| {
        let mime = format["mimeType"].as_str()?;
        if !mime.starts_with("video/mp4") || !mime.contains("avc1") || format.get("signatureCipher").is_some() || format.get("cipher").is_some() { return None; }
        let size = format["contentLength"].as_str().and_then(|v| v.parse::<u64>().ok()).or_else(|| format["contentLength"].as_u64()).filter(|size| *size > 0 && *size <= CLIP_LIMIT)?;
        let (width, tall) = (format["width"].as_u64().unwrap_or(0), format["height"].as_u64().filter(|h| *h > 0)?);
        let url = url::Url::parse(format["url"].as_str()?).ok().filter(crate::music_audio::trusted_url)?;
        Some((url, size, width, tall))
    }).collect();
    usable.sort_by_key(|format| std::cmp::Reverse(format.3));
    let fit = usable.iter().position(|format| format.3 <= height);
    match fit { Some(at) => Some(usable.swap_remove(at)), None => usable.pop() }
}

/// A progressive MP4 with picture and sound (the classic itag 18, 360 lines): an ordinary MP4 with its index at
/// the start, which AVPlayer reads without the fragmented-file quirks. Returns link, size (0 when not given),
/// width, height.
fn pick_muxed(response: &Value) -> Option<(url::Url, u64, u64, u64)> {
    let formats = response["streamingData"]["formats"].as_array()?;
    formats.iter().filter_map(|format| {
        let mime = format["mimeType"].as_str()?;
        if !mime.starts_with("video/mp4") || !mime.contains("avc1") || format.get("signatureCipher").is_some() || format.get("cipher").is_some() { return None; }
        let url = url::Url::parse(format["url"].as_str()?).ok().filter(crate::music_audio::trusted_url)?;
        let size = format["contentLength"].as_str().and_then(|v| v.parse::<u64>().ok()).or_else(|| format["contentLength"].as_u64())
            .or_else(|| url.query_pairs().find(|(key, _)| key == "clen").and_then(|(_, v)| v.parse().ok())).unwrap_or(0);
        if size > CLIP_LIMIT { return None; }
        Some((url, size, format["width"].as_u64().unwrap_or(0), format["height"].as_u64().unwrap_or(0)))
    }).max_by_key(|format| format.3)
}

/// The HLS master playlist of the player answer (`streamingData.hlsManifestUrl`, given to Apple clients), which
/// AVPlayer plays natively with correct timing; only a googlevideo address is taken.
fn pick_hls(response: &Value) -> Option<url::Url> {
    url::Url::parse(response["streamingData"]["hlsManifestUrl"].as_str()?).ok().filter(crate::music_audio::trusted_url)
}

/// What a music video can be shown from, best first: the HLS playlist, the progressive MP4 with sound (muted by
/// the app), the picture-only adaptive MP4 (link, size, width, height).
#[derive(Debug, Default)]
pub(crate) struct ClipSources {
    pub(crate) hls: Option<url::Url>,
    pub(crate) muxed: Option<(url::Url, u64, u64, u64)>,
    pub(crate) adaptive: Option<(url::Url, u64, u64, u64)>,
}

fn clip_sources(response: &Value, height: u64) -> Option<ClipSources> {
    let sources = ClipSources { hls: pick_hls(response), muxed: pick_muxed(response), adaptive: pick_clip(response, height) };
    (sources.hls.is_some() || sources.muxed.is_some() || sources.adaptive.is_some()).then_some(sources)
}

/// A music video's sources (see `clip_sources`) under playback's rules: nothing during YouTube's cooldown, one
/// resolution at a time, a deliberate tap waits at most a second for the pace.
#[allow(dead_code)]
pub(crate) fn resolve_clip(id: &str, dir: &Path, height: u64, cancelled: &dyn Fn() -> bool) -> Result<ClipSources, String> {
    let response = resolve_media(id, dir, cancelled)?;
    clip_sources(&response, height).ok_or_else(|| NO_CLIP.to_owned())
}

/// A video's player answer under the same rules, for a music video or for the native app's downloads by link
/// (`mobile/core/src/media.rs`): nothing during YouTube's cooldown, one resolution at a time, a deliberate tap waits
/// at most a second for the pace, and a refused video is not held against automatic song recovery.
#[allow(dead_code)]
pub(crate) fn resolve_media(id: &str, dir: &Path, cancelled: &dyn Fn() -> bool) -> Result<Value, String> {
    if !video_id(id) { return Err(INVALID.into()); }
    let limit = playback_limit();
    if limit.active() { return Err(LIMITED.into()); }
    let deadline = Instant::now() + Duration::from_secs(20);
    let _resolution = loop {
        if cancelled() || Instant::now() >= deadline { return Err(UNAVAILABLE.into()); }
        if let Ok(lock) = RESOLUTION.try_lock() { break lock; }
        std::thread::sleep(Duration::from_millis(20));
    };
    if let Some(next) = streams().lock().unwrap().next_request.map(|next| next - Duration::from_secs(4)) {
        while Instant::now() < next {
            if cancelled() { return Err(UNAVAILABLE.into()); }
            std::thread::sleep(Duration::from_millis(50));
        }
    }
    streams().lock().unwrap().next_request = Some(Instant::now() + Duration::from_secs(5));
    player_response(id, dir, &limit, Duration::from_secs(20), cancelled, false).map_err(|failure| failure.message.to_owned())
}

/// A song's plain AAC link for saving it on the phone (`offline`), under playback's own rules: nothing while the
/// cooldown runs, one resolution at a time, at most one request every five seconds (the background pace, never
/// shortened), one retry only for a network failure, and a song YouTube refused stays refused (as for automatic
/// recovery: a queued download is not a fresh tap). Returns the signed link and its size in bytes.
pub(crate) fn resolve_download(id: &str, dir: &Path, cancelled: &dyn Fn() -> bool) -> Result<(url::Url, u64), String> {
    if !video_id(id) { return Err(INVALID.into()); }
    crate::music_engine::begin_play(id, true)?;
    let limit = playback_limit();
    let deadline = Instant::now() + Duration::from_secs(120);
    for attempt in 0..2 {
        // Wait for the pace without the lock, so a tap to play is never queued behind a sleeping download.
        let _resolution = loop {
            if limit.active() { return Err(LIMITED.into()); }
            if cancelled() || Instant::now() >= deadline { return Err(UNAVAILABLE.into()); }
            let paced = streams().lock().unwrap().next_request.is_none_or(|next| Instant::now() >= next);
            if paced {
                if let Ok(lock) = RESOLUTION.try_lock() {
                    let mut streams = streams().lock().unwrap();
                    if streams.next_request.is_none_or(|next| Instant::now() >= next) {
                        streams.next_request = Some(Instant::now() + Duration::from_secs(5));
                        break lock;
                    }
                }
            }
            std::thread::sleep(Duration::from_millis(50));
        };
        if cancelled() { return Err(UNAVAILABLE.into()); }
        match resolve_audio(id, dir, &limit, Duration::from_secs(25), cancelled) {
            Ok(audio) => {
                if let Some(ms) = audio.duration_ms { note_duration(id, ms); }
                return Ok((audio.url, audio.size));
            }
            Err(failure) if failure.retry && attempt == 0 && !cancelled() => continue,
            Err(failure) => return Err(failure.message.into()),
        }
    }
    Err(UNAVAILABLE.into())
}

/// The cooldown playback shares with saved songs: a 429 on either stops both.
pub(crate) fn shared_limit() -> Arc<PlaybackLimit> { playback_limit() }

// ---------------------------------------------------------------------------------------------------------------
// Selection, cache and commands (the desktop `music.rs` rules, without the worker or a proxy)

#[derive(Default)]
struct Selection { generation: u64, invalid_before: u64, key: Option<String>, automatic_origin: Option<String>, recovery_exhausted: bool }
impl Selection {
    fn select(&mut self, key: Option<String>) -> u64 {
        self.generation = self.generation.wrapping_add(1);
        self.key = key;
        self.automatic_origin = None;
        self.recovery_exhausted = false;
        self.generation
    }
    fn select_play(&mut self, key: String, origin: Option<&str>, refresh: bool, retry_alternate: bool) -> u64 {
        let generation = self.select(Some(key));
        self.automatic_origin = origin.map(str::to_owned);
        self.recovery_exhausted = retry_alternate;
        if refresh { self.invalid_before = generation; }
        generation
    }
    fn permits_recovery(&self, origin: &str, id: &str, retry_alternate: bool) -> bool {
        if self.recovery_exhausted { return false; }
        let selected = self.key.as_deref();
        if retry_alternate {
            id != origin && selected == Some(id) && self.automatic_origin.as_deref() == Some(origin)
        } else {
            selected == Some(origin) && self.automatic_origin.as_deref().is_none_or(|owner| owner == origin)
        }
    }
    fn cancelled(&self, generation: u64, key: &str) -> bool {
        generation < self.invalid_before || (self.generation != generation && self.key.as_deref() != Some(key))
    }
}
static SELECTION: OnceLock<Mutex<Selection>> = OnceLock::new();
fn selection() -> &'static Mutex<Selection> { SELECTION.get_or_init(Mutex::default) }

struct Cached { at: Instant, source: Arc<Source> }
#[derive(Default)]
struct Streams { entries: HashMap<String, Cached>, loudness: HashMap<String, f64>, limit: Arc<PlaybackLimit>, next_request: Option<Instant> }
static STREAMS: OnceLock<Mutex<Streams>> = OnceLock::new();
fn streams() -> &'static Mutex<Streams> { STREAMS.get_or_init(Mutex::default) }
fn playback_limit() -> Arc<PlaybackLimit> { streams().lock().unwrap().limit.clone() }
static RESOLUTION: Mutex<()> = Mutex::new(());
const CACHE_ENTRIES: usize = 12;

fn automatic_guard(origin: &str, id: &str) -> Result<(), String> {
    if playback_limit().active() { return Err(LIMITED.into()); }
    if let Some(reason) = crate::music_engine::recovery_error(origin).or_else(|| crate::music_engine::recovery_error(id)) { return Err(reason); }
    Ok(())
}
fn recovery_generation(origin: &str, id: &str, retry_alternate: bool) -> Result<u64, String> {
    if !video_id(id) || !video_id(origin) { return Err(INVALID.into()); }
    let generation = {
        let state = selection().lock().unwrap();
        if !state.permits_recovery(origin, id, retry_alternate) { return Err("Cancelled".into()); }
        state.generation
    };
    automatic_guard(origin, id)?;
    if selection().lock().unwrap().generation != generation { return Err("Cancelled".into()); }
    Ok(generation)
}
fn reserve(id: &str, preload: bool, refresh: bool, original: Option<&str>, retry_alternate: bool) -> Result<u64, String> {
    if retry_alternate && (original.is_none() || preload || !refresh) { return Err(INVALID.into()); }
    let checked = original.map(|origin| recovery_generation(origin, id, retry_alternate)).transpose()?;
    let mut state = selection().lock().unwrap();
    if let Some(origin) = original {
        if Some(state.generation) != checked { return Err("Cancelled".into()); }
        automatic_guard(origin, id)?;
    }
    if preload { Ok(state.generation) } else { Ok(state.select_play(id.into(), original, refresh, retry_alternate)) }
}

#[derive(Serialize)]
pub struct Stream { url: String }

#[allow(clippy::too_many_arguments)]
fn stream_reserved(id: &str, dir: &Path, refresh: bool, preload: bool, generation: u64, original: Option<&str>, recover_from_cache: bool, retry_alternate: bool) -> Result<Stream, String> {
    let guard = || if let Some(origin) = original { automatic_guard(origin, id) } else { Ok(()) };
    guard()?;
    let superseded = || { let state = selection().lock().unwrap(); state.cancelled(generation, id) || (original.is_some() && state.generation != generation) };
    let cancelled = || superseded() || guard().is_err();
    if refresh { if let Some(error) = crate::music_engine::recovery_error(id) { return Err(error); } }
    // A song kept whole in memory may replay after a failure without another request to YouTube.
    let try_completed = recover_from_cache && refresh && !preload && (original == Some(id) || (retry_alternate && original.is_some()));
    let cached = |whole: bool| {
        let mut streams = streams().lock().unwrap();
        streams.entries.retain(|_, entry| entry.source.reusable(entry.at.elapsed()));
        streams.entries.get(id).filter(|entry| !whole || entry.source.fully_buffered()).map(|entry| entry.source.clone())
    };
    if (!refresh || try_completed) && !cancelled() && crate::music_engine::recovery_error(id).is_none() {
        if let Some(source) = cached(try_completed) { return crate::music_audio::register(source).map(|url| Stream { url }); }
    }
    let stage = if preload { Stage::Preload } else { Stage::Resolve };
    diagnostics::record(stage, Code::Requested, None);
    let started = Instant::now();
    let result = (|| {
        if cancelled() { return Err(UNAVAILABLE.to_owned()); }
        // A new selection of a refused song may try it again; recovery and preloads may not.
        if !refresh { crate::music_engine::begin_play(id, preload || original.is_some())?; }
        let deadline = Instant::now() + Duration::from_secs(35);
        let _resolution = loop {
            if let Ok(lock) = RESOLUTION.try_lock() { break lock; }
            if preload || cancelled() || Instant::now() >= deadline { return Err(UNAVAILABLE.to_owned()); }
            std::thread::sleep(Duration::from_millis(20));
        };
        if cancelled() { return Err(UNAVAILABLE.to_owned()); }
        if !refresh { if let Some(source) = cached(false) { return crate::music_audio::register(source).map(|url| Stream { url }); } }
        let limit = playback_limit();
        for attempt in 0..2 {
            if limit.active() { return Err(LIMITED.into()); }
            // At most one request every five seconds in the background; a deliberate tap waits at most one.
            let next_request = streams().lock().unwrap().next_request;
            if let Some(next) = next_request {
                let next = if preload { next } else { next - Duration::from_secs(4) };
                while Instant::now() < next {
                    if cancelled() { return Err(UNAVAILABLE.to_owned()); }
                    std::thread::sleep(next.saturating_duration_since(Instant::now()).min(Duration::from_millis(50)));
                }
            }
            if cancelled() { return Err(UNAVAILABLE.to_owned()); }
            let remaining = deadline.saturating_duration_since(Instant::now());
            if remaining < Duration::from_secs(5) { break; }
            streams().lock().unwrap().next_request = Some(Instant::now() + Duration::from_secs(5));
            let (source, loudness) = match resolve(id, dir, &limit, remaining.min(Duration::from_secs(25)), &cancelled) {
                Ok(found) => found,
                Err(failure) => {
                    if failure.retry && attempt == 0 && !cancelled() { continue; }
                    return Err(failure.message.into());
                }
            };
            if cancelled() { return Err(UNAVAILABLE.to_owned()); }
            let source = Arc::new(source);
            crate::music::verify_reserve_source(&source, deadline.min(Instant::now() + Duration::from_secs(12)), &cancelled)?;
            if cancelled() { return Err(UNAVAILABLE.to_owned()); }
            let url = crate::music_audio::register(source.clone())?;
            let mut streams = streams().lock().unwrap();
            if streams.entries.len() >= CACHE_ENTRIES {
                if let Some(oldest) = streams.entries.iter().max_by_key(|(_, entry)| entry.at.elapsed()).map(|(key, _)| key.clone()) { streams.entries.remove(&oldest); }
            }
            streams.entries.insert(id.to_owned(), Cached { at: Instant::now(), source });
            match loudness {
                Some(value) => {
                    if streams.loudness.len() >= 256 && !streams.loudness.contains_key(id) { streams.loudness.clear(); }
                    streams.loudness.insert(id.to_owned(), value);
                }
                None => { streams.loudness.remove(id); }
            }
            return Ok(Stream { url });
        }
        Err(UNAVAILABLE.to_owned())
    })();
    let result = if superseded() { Err("Cancelled".into()) } else { guard().and(result) };
    diagnostics::result(stage, &result, Some(started.elapsed().as_millis() as u64));
    result
}

#[tauri::command(rename = "music_stream")]
#[allow(clippy::too_many_arguments)]
pub async fn mobile_music_stream(id: String, refresh: Option<bool>, preload: Option<bool>, automatic: Option<bool>, original_id: Option<String>, recover_from_cache: Option<bool>, retry_alternate: Option<bool>, engine: tauri::State<'_, crate::Engine>) -> Result<Stream, String> {
    if !video_id(&id) { return Err(INVALID.into()); }
    let (refresh, preload, retry_alternate) = (refresh.unwrap_or(false), preload.unwrap_or(false), retry_alternate.unwrap_or(false));
    let original = automatic.unwrap_or(false).then(|| original_id.unwrap_or_else(|| id.clone()));
    // Reserve the selection before the thread pool, whose start order need not follow the player's commands.
    let generation = reserve(&id, preload, refresh, original.as_deref(), retry_alternate)?;
    let dir: PathBuf = engine.dir.clone();
    tauri::async_runtime::spawn_blocking(move || stream_reserved(&id, &dir, refresh, preload, generation, original.as_deref(), recover_from_cache.unwrap_or(false), retry_alternate))
        .await.map_err(|_| UNAVAILABLE.to_owned())?
}

/// Opening the music page warms the visitor session, so the first song needs only the player request.
#[tauri::command(rename = "music_prepare")]
pub async fn mobile_music_prepare(engine: tauri::State<'_, crate::Engine>) -> Result<(), String> {
    let dir = engine.dir.clone();
    let _ = tauri::async_runtime::spawn_blocking(move || {
        let limit = playback_limit();
        if !limit.active() { let _ = session(&dir, &limit, Duration::from_secs(10)); }
    }).await;
    Ok(())
}

#[tauri::command(rename = "music_cancel_stream")]
pub fn mobile_music_cancel_stream(preserve: Option<bool>) {
    let preserve = preserve.unwrap_or(false);
    let mut state = selection().lock().unwrap();
    let key = if preserve { state.key.clone() } else { None };
    let origin = if preserve { state.automatic_origin.take() } else { None };
    let generation = state.select(key);
    state.automatic_origin = origin;
    state.recovery_exhausted = true;
    if !preserve { state.invalid_before = generation; }
}

#[tauri::command(rename = "music_recovery_allowed", async)]
pub async fn mobile_music_recovery_allowed(id: String, original_id: Option<String>) -> bool {
    tauri::async_runtime::spawn_blocking(move || {
        let origin = original_id.as_deref().unwrap_or(&id);
        recovery_generation(origin, &id, id != origin).is_ok()
    }).await.unwrap_or(false)
}

/// The song's loudness against YouTube's reference, in dB, from the format that played; None when unknown.
#[tauri::command]
pub async fn music_loudness(id: String) -> Result<Option<f64>, String> {
    if !video_id(&id) { return Err(INVALID.into()); }
    Ok(streams().lock().unwrap().loudness.get(&id).copied())
}

/// The relay keeps songs in memory only while they play, so nothing is stored: zero bytes, the chosen limit.
#[tauri::command]
pub async fn music_cache(clear: Option<bool>, limit: Option<u64>) -> Result<Value, String> {
    static LIMIT: AtomicU64 = AtomicU64::new(209_715_200);
    if limit.is_some_and(|value| ![209_715_200, 1_073_741_824, 5_368_709_120].contains(&value)) { return Err("Invalid audio cache limit".into()); }
    if let Some(value) = limit { LIMIT.store(value, Ordering::Relaxed); }
    // Playing songs keep their relay entry; only the reuse cache is dropped.
    if clear.unwrap_or(false) { streams().lock().unwrap().entries.clear(); }
    Ok(json!({"bytes": 0, "limit": LIMIT.load(Ordering::Relaxed)}))
}

#[tauri::command]
pub async fn music_diagnostics() -> Result<Value, String> {
    // The desktop reports its worker here; the phone's resolver is part of the app and always available.
    Ok(json!({"engine": {"running": true, "bundledVersion": 1, "activeVersion": 1}, "events": diagnostics::snapshot()}))
}

/// Desktop `music_catalog`, except that a recovery search (with `original_id`) is checked against the phone's
/// selection, which the desktop module cannot see. Its refusals feed the same guard and cooldown as on the desktop.
#[tauri::command(rename = "music_catalog")]
#[allow(clippy::too_many_arguments)]
pub async fn mobile_music_catalog(kind: String, value: String, language: String, filter: Option<String>, continuation: Option<String>, params: Option<String>, original_id: Option<String>, account: Option<bool>, engine: tauri::State<'_, crate::Engine>) -> Result<crate::music::Catalog, String> {
    if let Some(id) = original_id.as_deref() {
        let checked = id.to_owned();
        tauri::async_runtime::spawn_blocking(move || recovery_generation(&checked, &checked, false)).await.map_err(|_| "Cancelled".to_owned())??;
    }
    let result = crate::music::music_catalog(kind, value, language, filter, continuation, params, None, account, engine).await;
    if let (Some(id), Err(error)) = (original_id.as_deref(), &result) {
        if error == "YouTube declined this catalog request." { crate::music_engine::note_reserve_denial(id); }
        if error == "YouTube is temporarily limiting catalog requests." { playback_limit().note(None); }
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    const SW_JS_DATA: &str = ")]}'\n[[\"yt\",null,[[[\"x\",null,null,\"203.0.113.7\",null,null,null,null,null,null,null,null,null,\"CgtWaXNpdG9yRGF0YSiA2Kq9Bg%3D%3D\"]]]]]";

    #[test]
    fn visitor_session_comes_from_sw_js_data() {
        let session = parse_session(SW_JS_DATA, 100).unwrap();
        assert_eq!(session.visitor_data, "CgtWaXNpdG9yRGF0YSiA2Kq9Bg%3D%3D");
        assert_eq!(session.remote_host, "203.0.113.7");
        assert!(session.fresh(100) && session.fresh(100 + SESSION_LIFETIME - 1) && !session.fresh(100 + SESSION_LIFETIME));
        // Without the guard prefix, with a missing or unsafe visitor value, nothing is accepted.
        assert!(parse_session(&SW_JS_DATA[5..], 100).is_none());
        assert!(parse_session(")]}'\n[[\"yt\",null,[[[\"x\"]]]]]", 100).is_none());
        assert!(parse_session(&SW_JS_DATA.replace("CgtWaXNpdG9yRGF0YSiA2Kq9Bg%3D%3D", "bad value\r\nX: y"), 100).is_none());
        assert!(parse_session(&SW_JS_DATA.replace("203.0.113.7", "evil host"), 100).is_none());
        assert!(parse_session(")]}'\nnot json", 100).is_none());
    }

    #[test]
    fn visitor_cookie_is_eleven_url_safe_characters() {
        for _ in 0..50 {
            let value = random_visitor_cookie();
            assert_eq!(value.len(), 11);
            assert!(value.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-'));
        }
    }

    #[test]
    fn player_request_names_the_visionos_client() {
        let session = Session { visitor_data: "CgtWaXNpdG9y".into(), remote_host: "203.0.113.7".into(), created: 0 };
        let body = player_body("abcdefghijk", &session);
        assert_eq!(body["videoId"], "abcdefghijk");
        assert_eq!(body["context"]["client"]["clientName"], "VISIONOS");
        assert_eq!(body["context"]["client"]["visitorData"], "CgtWaXNpdG9y");
        assert_eq!(body["context"]["client"]["userAgent"], VISIONOS_UA);
        assert_eq!(body["playbackContext"]["contentPlaybackContext"]["lactMilliseconds"], "-1");
    }

    #[test]
    fn playability_separates_bot_checks_from_unavailable_songs() {
        assert_eq!(playability(&json!({"playabilityStatus":{"status":"OK"}})), Playability::Ok);
        assert_eq!(playability(&json!({"playabilityStatus":{"status":"LOGIN_REQUIRED","reason":"Sign in to confirm you're not a bot"}})), Playability::BotCheck);
        assert_eq!(playability(&json!({"playabilityStatus":{"status":"LOGIN_REQUIRED","reason":"Sign in to confirm your age"}})), Playability::Unavailable);
        assert_eq!(playability(&json!({"playabilityStatus":{"status":"UNPLAYABLE"}})), Playability::Unavailable);
        assert_eq!(playability(&json!({})), Playability::Invalid);
    }

    fn format(itag: u64, url: &str, extra: Value) -> Value {
        let mut value = json!({"itag": itag, "url": url, "mimeType": "audio/mp4; codecs=\"mp4a.40.2\"", "contentLength": "3456789", "loudnessDb": -3.25});
        for (key, field) in extra.as_object().unwrap() { value[key] = field.clone(); }
        value
    }

    #[test]
    fn audio_is_plain_itag_140_on_googlevideo() {
        let good = "https://rr3---sn-abc.googlevideo.com/videoplayback?expire=1&itag=140";
        let drc = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(b"\n\x08\n\x03drc\x12\x011");
        let response = json!({"playabilityStatus":{"status":"OK"},"streamingData":{"adaptiveFormats":[
            format(251, good, json!({})),
            format(140, good, json!({"xtags": drc})),
            format(140, good, json!({"isDrc": true})),
            format(140, "https://evil.example/videoplayback", json!({})),
            format(140, good, json!({"contentLength": "0"})),
            format(140, good, json!({"contentLength": "3000000", "loudnessDb": -7.5})),
        ]}});
        let audio = pick_audio(&response).unwrap();
        assert_eq!(audio.size, 3_000_000);
        assert_eq!(audio.loudness, Some(-7.5));
        assert_eq!(audio.url.as_str(), good);
    }

    #[test]
    fn ciphered_drc_only_or_missing_formats_are_unsupported() {
        let good = "https://rr3---sn-abc.googlevideo.com/videoplayback";
        let ciphered = json!({"streamingData":{"adaptiveFormats":[{"itag":140,"signatureCipher":"s=x&url=y","contentLength":"10"}]}});
        assert_eq!(pick_audio(&ciphered).unwrap_err(), Failure::retry(UNSUPPORTED));
        let drc_only = json!({"streamingData":{"adaptiveFormats":[format(140, good, json!({"isDrc": true}))]}});
        assert!(pick_audio(&drc_only).is_err());
        let too_large = json!({"streamingData":{"adaptiveFormats":[format(140, good, json!({"contentLength": (TRACK_LIMIT + 1).to_string()}))]}});
        assert!(pick_audio(&too_large).is_err());
        assert!(pick_audio(&json!({"playabilityStatus":{"status":"OK"}})).is_err());
        // A size missing from the format may come from the signed clen field; loudness from the player config.
        let clen = json!({"playerConfig":{"audioConfig":{"loudnessDb":-1.5}},"streamingData":{"adaptiveFormats":[{"itag":140,"url":format!("{good}?clen=4096")}]}});
        let audio = pick_audio(&clen).unwrap();
        assert_eq!((audio.size, audio.loudness), (4096, Some(-1.5)));
    }

    #[test]
    fn best_quality_takes_itag_141_only_when_offered() {
        let good = "https://rr3---sn-abc.googlevideo.com/videoplayback";
        let both = json!({"streamingData":{"adaptiveFormats":[format(140, good, json!({"contentLength": "1000"})), format(141, good, json!({"contentLength": "2000"}))]}});
        assert_eq!(pick_audio_itag(&both, HIGH_AUDIO_ITAG).unwrap().size, 2000);
        assert_eq!(pick_audio_itag(&both, AUDIO_ITAG).unwrap().size, 1000);
        let guest = json!({"streamingData":{"adaptiveFormats":[format(140, good, json!({"contentLength": "1000"}))]}});
        assert!(pick_audio_itag(&guest, HIGH_AUDIO_ITAG).is_err());
    }

    #[test]
    fn the_format_length_comes_with_the_audio() {
        let good = "https://rr3---sn-abc.googlevideo.com/videoplayback";
        let exact = json!({"streamingData":{"adaptiveFormats":[format(140, good, json!({"approxDurationMs": "123456"}))]}});
        assert_eq!(pick_audio(&exact).unwrap().duration_ms, Some(123_456));
        let from_details = json!({"videoDetails":{"lengthSeconds":"203"},"streamingData":{"adaptiveFormats":[format(140, good, json!({}))]}});
        assert_eq!(pick_audio(&from_details).unwrap().duration_ms, Some(203_000));
        let unknown = json!({"streamingData":{"adaptiveFormats":[format(140, good, json!({"approxDurationMs": "0"}))]}});
        assert_eq!(pick_audio(&unknown).unwrap().duration_ms, None);
    }

    #[test]
    fn clips_are_h264_without_sound_at_the_tallest_fitting_height() {
        let good = "https://rr3---sn-abc.googlevideo.com/videoplayback";
        let video = |itag: u64, mime: &str, height: u64, extra: Value| { let mut v = json!({"itag": itag, "url": good, "mimeType": mime, "contentLength": "1000", "width": height * 16 / 9, "height": height}); for (k, f) in extra.as_object().unwrap() { v[k] = f.clone(); } v };
        let response = json!({"streamingData":{"adaptiveFormats":[
            video(137, "video/mp4; codecs=\"avc1.640028\"", 1080, json!({})),
            video(136, "video/mp4; codecs=\"avc1.4d401f\"", 720, json!({})),
            video(247, "video/webm; codecs=\"vp9\"", 720, json!({})),
            video(398, "video/mp4; codecs=\"av01.0.05M.08\"", 720, json!({})),
            video(135, "video/mp4; codecs=\"avc1.4d401e\"", 480, json!({"signatureCipher": "s=x"})),
            video(134, "video/mp4; codecs=\"avc1.4d4015\"", 360, json!({})),
            format(140, good, json!({})),
        ]}});
        assert_eq!(pick_clip(&response, 720).unwrap().3, 720);
        assert_eq!(pick_clip(&response, 2160).unwrap().3, 1080);
        assert_eq!(pick_clip(&response, 240).unwrap().3, 360, "nothing fits: the smallest");
        assert!(pick_clip(&json!({"streamingData":{"adaptiveFormats":[format(140, good, json!({}))]}}), 720).is_none());
    }

    #[test]
    fn clip_sources_prefer_hls_then_the_muxed_mp4() {
        let good = "https://rr3---sn-abc.googlevideo.com/videoplayback";
        let response = json!({"streamingData":{
            "hlsManifestUrl": "https://manifest.googlevideo.com/api/manifest/hls_variant/expire/1/file/index.m3u8",
            "formats": [{"itag": 18, "url": good, "mimeType": "video/mp4; codecs=\"avc1.42001E, mp4a.40.2\"", "width": 640, "height": 360}],
            "adaptiveFormats": [{"itag": 136, "url": good, "mimeType": "video/mp4; codecs=\"avc1.4d401f\"", "contentLength": "1000", "width": 1280, "height": 720}]
        }});
        let sources = clip_sources(&response, 720).unwrap();
        assert_eq!(sources.hls.unwrap().host_str(), Some("manifest.googlevideo.com"));
        assert_eq!(sources.muxed.unwrap().1, 0, "a missing size is probed later");
        assert_eq!(sources.adaptive.unwrap().3, 720);
        let foreign = json!({"streamingData":{"hlsManifestUrl": "https://evil.example/index.m3u8", "formats": [{"url": "https://evil.example/v", "mimeType": "video/mp4; codecs=\"avc1\""}]}});
        assert!(clip_sources(&foreign, 720).is_none());
    }

    #[test]
    fn plain_xtags_without_drc_keep_the_format() {
        let tags = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(b"\n\x15\n\x08acont\x12\x08original");
        assert!(!is_drc(&json!({"xtags": tags})));
        assert!(!is_drc(&json!({})));
    }

    #[test]
    fn recovery_follows_the_current_selection() {
        let mut state = Selection::default();
        let generation = state.select_play("abcdefghijk".into(), None, false, false);
        assert!(state.permits_recovery("abcdefghijk", "abcdefghijk", false));
        assert!(!state.permits_recovery("otherSong01", "otherSong01", false));
        assert!(!state.cancelled(generation, "abcdefghijk"));
        state.select(None);
        assert!(state.cancelled(generation, "abcdefghijk"));
    }
}

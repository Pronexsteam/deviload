//! Downloads by link for the native app's Downloads tab (Deviload on the phone). A YouTube or YouTube Music link
//! is resolved here, with the same VISIONOS player answer playback uses (`playback::resolve_media`: its cooldown,
//! pace and refusal rules), and its files are fetched in pieces of the signed link (`range=`), as saved songs are:
//! an H.264 MP4 picture at the asked height and the AAC sound beside it, which the app joins with AVFoundation, or
//! the AAC sound alone. Every other site goes to yt-dlp inside the app; `route` decides which.
//!
//! Rate limits are respected, never worked around: a 429 starts the shared cooldown and stops the download, a
//! 401/403 stops it, and only a network failure is tried again (twice, with a pause). Signed links are never logged.
use serde_json::Value;
use std::{
    collections::HashSet,
    fs,
    io::{Read, Write},
    path::{Path, PathBuf},
    sync::Mutex,
    time::{Duration, Instant, SystemTime},
};

use base64::Engine as _;
use reqwest::blocking::Client;

use crate::music_audio::trusted_url;

const PIECE: u64 = 1024 * 1024;
/// The largest file taken from one link.
const FILE_LIMIT: u64 = 4 * 1024 * 1024 * 1024;
/// How long a player answer (and its signed links, valid for hours) is reused for the same video.
const ANSWER_LIFETIME: Duration = Duration::from_secs(50 * 60);
const CANCELLED: &str = "Cancelled";
const FAILED: &str = "Could not download this video";
const NO_FORMAT: &str = "YouTube offers no format of this video that an iPhone can save.";
const NO_SPACE: &str = "Not enough space on this iPhone.";
const LIMITED: &str = "YouTube is temporarily limiting playback. Try again later.";
const DENIED: &str = "YouTube refused the download. Try again later.";

// ---------------------------------------------------------------------------------------------------------------
// Links

/// Where a shared or pasted link goes.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum Route {
    /// A single YouTube video (watch, youtu.be, Shorts, live, embed, music.youtube.com): the core downloads it.
    YouTube { video_id: String, url: String },
    /// A YouTube playlist, channel or page without one video: not downloadable yet.
    YouTubeOther { url: String },
    /// Any other web address: yt-dlp in the app.
    Site { url: String, host: String },
    /// No web address in the text.
    Invalid,
}

fn video_id(id: &str) -> bool { id.len() == 11 && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-') }

/// The first web address in a shared text ("Look at this! https://vm.tiktok.com/ZM123/ #fyp"), with trailing
/// punctuation taken off. A bare "vm.tiktok.com/ZM123" without its scheme counts as https.
pub(crate) fn first_link(text: &str) -> Option<String> {
    let trim = |word: &str| word.trim_end_matches(|c: char| ".,;:!?)]}>\"'\u{bb}\u{201d}\u{2019}".contains(c)).to_owned();
    let words: Vec<&str> = text.split(|c: char| c.is_whitespace() || c == '<' || c == '"' || c == '\u{ab}' || c == '\u{201c}').filter(|w| !w.is_empty()).collect();
    for word in &words {
        let lower = word.to_ascii_lowercase();
        if let Some(at) = lower.find("https://").or_else(|| lower.find("http://")) {
            let link = trim(&word[at..]);
            if url::Url::parse(&link).is_ok_and(|url| url.host_str().is_some_and(|host| host.contains('.'))) { return Some(link); }
        }
    }
    words.iter().map(|word| trim(word)).find(|word| {
        let host = word.split('/').next().unwrap_or_default();
        host.contains('.') && !host.starts_with('.') && !host.ends_with('.') && !host.contains('@')
            && host.split('.').next_back().is_some_and(|tld| tld.len() >= 2 && tld.chars().all(|c| c.is_ascii_alphabetic()))
            && url::Url::parse(&format!("https://{word}")).is_ok()
    }).map(|word| format!("https://{word}"))
}

fn youtube_host(host: &str) -> bool {
    let host = host.strip_prefix("www.").unwrap_or(host);
    matches!(host, "youtube.com" | "m.youtube.com" | "music.youtube.com" | "youtu.be" | "youtube-nocookie.com" | "gaming.youtube.com")
}

/// Decides who downloads a link: YouTube videos the core, every other site yt-dlp.
pub(crate) fn route(text: &str) -> Route {
    let Some(link) = first_link(text) else { return Route::Invalid };
    let Ok(url) = url::Url::parse(&link) else { return Route::Invalid };
    if !matches!(url.scheme(), "http" | "https") { return Route::Invalid; }
    let host = url.host_str().unwrap_or_default().to_ascii_lowercase();
    if !youtube_host(&host) { return Route::Site { url: link, host: host.strip_prefix("www.").unwrap_or(&host).to_owned() }; }
    let segments: Vec<&str> = url.path_segments().map(|s| s.filter(|part| !part.is_empty()).collect()).unwrap_or_default();
    let found = if host.ends_with("youtu.be") {
        segments.first().map(|id| id.to_string())
    } else if let Some(v) = url.query_pairs().find(|(key, _)| key == "v").map(|(_, v)| v.into_owned()) {
        Some(v)
    } else {
        match segments.as_slice() {
            [kind, id, ..] if matches!(*kind, "shorts" | "live" | "embed" | "v" | "e") => Some(id.to_string()),
            _ => None,
        }
    };
    match found.filter(|id| video_id(id)) {
        Some(video_id) => Route::YouTube { url: format!("https://www.youtube.com/watch?v={video_id}"), video_id },
        None => Route::YouTubeOther { url: link },
    }
}

// ---------------------------------------------------------------------------------------------------------------
// Formats

/// One file of a video: its signed link, size, picture size (0 for sound) and itag.
#[derive(Debug, Clone, PartialEq)]
pub(crate) struct Stream { pub url: url::Url, pub size: u64, pub width: u32, pub height: u32, pub itag: u64 }

/// What to fetch for one download.
#[derive(Debug, Clone, PartialEq)]
pub(crate) enum Plan {
    /// The AAC sound alone (an .m4a).
    Audio(Stream),
    /// The H.264 picture and the AAC sound, joined by the app.
    Pair { video: Stream, audio: Stream },
    /// The progressive MP4 with picture and sound (itag 18), when there is no separate picture.
    Single(Stream),
}

fn number(value: &Value) -> Option<u64> { value.as_str().and_then(|v| v.parse().ok()).or_else(|| value.as_u64()) }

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

fn stream(format: &Value) -> Option<Stream> {
    if format.get("signatureCipher").is_some() || format.get("cipher").is_some() { return None; }
    let url = url::Url::parse(format["url"].as_str()?).ok().filter(trusted_url)?;
    let size = number(&format["contentLength"]).or_else(|| url.query_pairs().find(|(key, _)| key == "clen").and_then(|(_, v)| v.parse().ok()))
        .filter(|size| *size > 0 && *size <= FILE_LIMIT)?;
    let dimension = |key: &str| format[key].as_u64().and_then(|v| u32::try_from(v).ok()).unwrap_or(0);
    Some(Stream { url, size, width: dimension("width"), height: dimension("height"), itag: format["itag"].as_u64().unwrap_or(0) })
}

fn mime(format: &Value) -> &str { format["mimeType"].as_str().unwrap_or_default() }

/// H.264 pictures without sound, tallest first (the higher bitrate first at the same height).
pub(crate) fn pictures(response: &Value) -> Vec<Stream> {
    let mut found: Vec<(Stream, u64)> = response["streamingData"]["adaptiveFormats"].as_array().into_iter().flatten()
        .filter(|format| mime(format).starts_with("video/mp4") && mime(format).contains("avc1"))
        .filter_map(|format| stream(format).filter(|s| s.height > 0).map(|s| (s, format["bitrate"].as_u64().unwrap_or(0))))
        .collect();
    found.sort_by_key(|(s, bitrate)| std::cmp::Reverse((s.height, *bitrate)));
    found.into_iter().map(|(s, _)| s).collect()
}

/// The AAC sound: itag 141 (256 kbps) when offered, else 140, else the best other AAC; never a DRC copy.
pub(crate) fn sound(response: &Value) -> Option<Stream> {
    let formats: Vec<&Value> = response["streamingData"]["adaptiveFormats"].as_array().into_iter().flatten()
        .filter(|format| mime(format).starts_with("audio/mp4") && mime(format).contains("mp4a") && !is_drc(format)).collect();
    for itag in [141, 140] {
        if let Some(found) = formats.iter().filter(|f| f["itag"].as_u64() == Some(itag)).find_map(|f| stream(f)) { return Some(found); }
    }
    formats.iter().filter_map(|f| stream(f).map(|s| (s, f["bitrate"].as_u64().unwrap_or(0)))).max_by_key(|(_, bitrate)| *bitrate).map(|(s, _)| s)
}

/// The progressive MP4 with picture and sound (itag 18), the tallest when there are several.
pub(crate) fn progressive(response: &Value) -> Option<Stream> {
    response["streamingData"]["formats"].as_array().into_iter().flatten()
        .filter(|format| mime(format).starts_with("video/mp4") && mime(format).contains("avc1"))
        .filter_map(stream).max_by_key(|s| s.height)
}

/// The picture at most `max_height` lines tall (0: the tallest), else the smallest there is.
fn fitting(pictures: Vec<Stream>, max_height: u32) -> Option<Stream> {
    if max_height == 0 { return pictures.into_iter().next(); }
    let mut pictures = pictures;
    match pictures.iter().position(|s| s.height <= max_height) { Some(at) => Some(pictures.swap_remove(at)), None => pictures.pop() }
}

pub(crate) fn plan(response: &Value, audio_only: bool, max_height: u32) -> Result<Plan, String> {
    let audio = sound(response);
    if audio_only { return audio.map(Plan::Audio).ok_or_else(|| NO_FORMAT.to_owned()); }
    let muxed = progressive(response);
    let all = pictures(response);
    let any_fits = max_height == 0 || all.iter().any(|s| s.height <= max_height);
    let within = |height: u32| max_height == 0 || height <= max_height;
    match (fitting(all, max_height), audio) {
        (Some(video), Some(audio)) => {
            // The progressive file only when it is as sharp, or when no separate picture is low enough.
            let progressive_better = muxed.as_ref().is_some_and(|m| within(m.height) && (m.height >= video.height || !any_fits));
            match muxed { Some(m) if progressive_better => Ok(Plan::Single(m)), _ => Ok(Plan::Pair { video, audio }) }
        }
        _ => muxed.map(Plan::Single).ok_or_else(|| NO_FORMAT.to_owned()),
    }
}

// ---------------------------------------------------------------------------------------------------------------
// About a video (for the card shown before downloading)

#[derive(Debug, Clone, PartialEq)]
pub(crate) struct About {
    pub title: String,
    pub uploader: String,
    pub duration_seconds: Option<u32>,
    pub thumbnail: String,
    /// The picture heights an iPhone can save, tallest first.
    pub heights: Vec<u32>,
    pub has_sound: bool,
}

pub(crate) fn about(response: &Value) -> About {
    let details = &response["videoDetails"];
    let thumbnail = details["thumbnail"]["thumbnails"].as_array().into_iter().flatten()
        .filter_map(|t| Some((t["url"].as_str()?.to_owned(), t["width"].as_u64().unwrap_or(0))))
        .max_by_key(|(_, width)| *width).map(|(url, _)| url).unwrap_or_default();
    let mut heights: Vec<u32> = pictures(response).iter().map(|s| s.height).chain(progressive(response).map(|s| s.height)).collect();
    heights.sort_unstable_by(|a, b| b.cmp(a));
    heights.dedup();
    About {
        title: details["title"].as_str().unwrap_or_default().to_owned(),
        uploader: details["author"].as_str().unwrap_or_default().to_owned(),
        duration_seconds: number(&details["lengthSeconds"]).and_then(|v| u32::try_from(v).ok()).filter(|v| *v > 0),
        thumbnail,
        heights,
        has_sound: sound(response).is_some(),
    }
}

// ---------------------------------------------------------------------------------------------------------------
// Player answers, kept for a while so the card and the download share one request

static ANSWERS: Mutex<Vec<(String, Instant, Value)>> = Mutex::new(Vec::new());

pub(crate) fn answer(id: &str, dir: &Path, cancelled: &dyn Fn() -> bool) -> Result<Value, String> {
    {
        let mut kept = ANSWERS.lock().unwrap_or_else(|p| p.into_inner());
        kept.retain(|(_, at, _)| at.elapsed() < ANSWER_LIFETIME);
        if let Some((_, _, value)) = kept.iter().find(|(key, _, _)| key == id) { return Ok(value.clone()); }
    }
    let value = crate::playback::resolve_media(id, dir, cancelled)?;
    let mut kept = ANSWERS.lock().unwrap_or_else(|p| p.into_inner());
    kept.retain(|(key, _, _)| key != id);
    kept.push((id.to_owned(), Instant::now(), value.clone()));
    if kept.len() > 8 { kept.remove(0); }
    Ok(value)
}

fn forget(id: &str) { ANSWERS.lock().unwrap_or_else(|p| p.into_inner()).retain(|(key, _, _)| key != id); }

// ---------------------------------------------------------------------------------------------------------------
// Fetching

static CANCELS: Mutex<Option<HashSet<String>>> = Mutex::new(None);

pub(crate) fn cancel(job: &str) { CANCELS.lock().unwrap_or_else(|p| p.into_inner()).get_or_insert_with(HashSet::new).insert(job.to_owned()); }
fn cancelled(job: &str) -> bool { CANCELS.lock().unwrap_or_else(|p| p.into_inner()).as_ref().is_some_and(|set| set.contains(job)) }
fn clear_cancel(job: &str) { if let Some(set) = CANCELS.lock().unwrap_or_else(|p| p.into_inner()).as_mut() { set.remove(job); } }

// Keep signed parameters byte-for-byte; only replace the byte-range field.
fn ranged(source: &url::Url, start: u64, end: u64) -> url::Url {
    let mut result = source.clone();
    let mut query = source.query().unwrap_or("").split('&').filter(|part| !part.is_empty() &&
        !url::form_urlencoded::parse(part.as_bytes()).any(|(key, _)| key == "range")).collect::<Vec<_>>().join("&");
    if !query.is_empty() { query.push('&'); }
    query.push_str(&format!("range={start}-{end}"));
    result.set_query(Some(&query));
    result
}

fn client() -> Result<Client, String> {
    let _ = rustls::crypto::ring::default_provider().install_default();
    Client::builder().no_gzip().no_brotli().connect_timeout(Duration::from_secs(8)).timeout(Duration::from_secs(60))
        .redirect(reqwest::redirect::Policy::custom(|attempt| {
            if attempt.previous().len() < 3 && trusted_url(attempt.url()) { attempt.follow() } else { attempt.stop() }
        }))
        .user_agent(crate::playback::VISIONOS_UA).build().map_err(|_| FAILED.to_owned())
}

enum PieceError { Network, Limited, Denied, Other }

fn piece(client: &Client, url: &url::Url, start: u64, end: u64, stop: &dyn Fn() -> bool) -> Result<Vec<u8>, PieceError> {
    let limit = crate::playback::shared_limit();
    let length = end - start + 1;
    for attempt in 0..3u64 {
        if attempt > 0 {
            let until = Instant::now() + Duration::from_secs(attempt * 2);
            while Instant::now() < until { if stop() { return Err(PieceError::Other); } std::thread::sleep(Duration::from_millis(50)); }
        }
        if stop() { return Err(PieceError::Other); }
        if limit.active() { return Err(PieceError::Limited); }
        let timeout = Duration::from_secs(10).max(Duration::from_millis(length / 32));
        let Ok(response) = client.get(ranged(url, start, end)).timeout(timeout).send() else { continue };
        let status = response.status().as_u16();
        if !response.status().is_success() {
            if status == 429 {
                limit.note(response.headers().get("Retry-After").and_then(|v| v.to_str().ok()).and_then(|v| crate::music_audio::retry_after_seconds(v, SystemTime::now())));
                return Err(PieceError::Limited);
            }
            match status { 401 | 403 => return Err(PieceError::Denied), 408 | 500..=599 => continue, _ => return Err(PieceError::Other) }
        }
        let mut bytes = Vec::with_capacity(length as usize);
        if response.take(length + 1).read_to_end(&mut bytes).is_err() || bytes.len() as u64 != length { continue; }
        return Ok(bytes);
    }
    Err(PieceError::Network)
}

/// One file into `target`, resuming a `.part` left by an earlier attempt at the same format. `progress` gets the
/// bytes of this file received so far.
fn fetch(client: &Client, stream: &Stream, target: &Path, stop: &dyn Fn() -> bool, progress: &dyn Fn(u64)) -> Result<(), String> {
    if fs::metadata(target).is_ok_and(|meta| meta.len() == stream.size) { progress(stream.size); return Ok(()); }
    let part = target.with_extension(format!("{}.part", target.extension().and_then(|e| e.to_str()).unwrap_or("bin")));
    let mark = part.with_extension("part.format");
    let label = format!("{}:{}", stream.itag, stream.size);
    let mut start = if fs::read_to_string(&mark).is_ok_and(|text| text == label) { fs::metadata(&part).map(|m| m.len()).unwrap_or(0) } else { 0 };
    if start > stream.size { start = 0; }
    let mut file = fs::OpenOptions::new().create(true).write(true).truncate(start == 0).open(&part).map_err(|_| FAILED.to_owned())?;
    if start > 0 {
        file.set_len(start).map_err(|_| FAILED.to_owned())?;
        std::io::Seek::seek(&mut file, std::io::SeekFrom::Start(start)).map_err(|_| FAILED.to_owned())?;
    }
    fs::write(&mark, &label).map_err(|_| FAILED.to_owned())?;
    progress(start);
    while start < stream.size {
        if stop() { return Err(CANCELLED.into()); }
        let end = (start + PIECE - 1).min(stream.size - 1);
        let bytes = piece(client, &stream.url, start, end, stop).map_err(|error| match error {
            _ if stop() => CANCELLED.to_owned(),
            PieceError::Limited => LIMITED.to_owned(),
            PieceError::Denied => DENIED.to_owned(),
            PieceError::Network => "The network stopped. Try again.".to_owned(),
            PieceError::Other => FAILED.to_owned(),
        })?;
        file.write_all(&bytes).map_err(|_| NO_SPACE.to_owned())?;
        start = end + 1;
        progress(start);
    }
    file.sync_all().map_err(|_| FAILED.to_owned())?;
    drop(file);
    let _ = fs::remove_file(&mark);
    fs::rename(&part, target).map_err(|_| FAILED.to_owned())
}

/// What a download left on disk.
#[derive(Debug, Clone, PartialEq)]
pub(crate) struct Saved {
    pub video: Option<PathBuf>,
    pub audio: Option<PathBuf>,
    /// The video file already has its sound (the progressive MP4).
    pub muxed: bool,
    pub width: u32,
    pub height: u32,
    pub duration_ms: Option<u64>,
}

/// Downloads one YouTube video (or its sound) into `folder` as `<job>.video.mp4` and `<job>.audio.m4a`, or
/// `<job>.mp4` for the progressive file. `progress(received, total)` covers all files of the job.
pub(crate) fn download(job: &str, id: &str, audio_only: bool, max_height: u32, folder: &Path, dir: &Path, progress: &dyn Fn(u64, u64)) -> Result<Saved, String> {
    clear_cancel(job);
    let result = (|| {
        let stop = || cancelled(job);
        fs::create_dir_all(folder).map_err(|_| FAILED.to_owned())?;
        let response = answer(id, dir, &stop)?;
        let chosen = plan(&response, audio_only, max_height)?;
        let duration_ms = response["streamingData"]["adaptiveFormats"].as_array().into_iter().flatten()
            .find_map(|f| number(&f["approxDurationMs"])).or_else(|| number(&response["videoDetails"]["lengthSeconds"]).map(|s| s * 1000));
        let files: Vec<(Stream, PathBuf)> = match &chosen {
            Plan::Audio(audio) => vec![(audio.clone(), folder.join(format!("{job}.audio.m4a")))],
            Plan::Pair { video, audio } => vec![(video.clone(), folder.join(format!("{job}.video.mp4"))), (audio.clone(), folder.join(format!("{job}.audio.m4a")))],
            Plan::Single(muxed) => vec![(muxed.clone(), folder.join(format!("{job}.mp4")))],
        };
        let total: u64 = files.iter().map(|(s, _)| s.size).sum();
        let client = client()?;
        let mut before = 0;
        for (stream, path) in &files {
            let done = before;
            fetch(&client, stream, path, &stop, &|received| progress(done + received, total)).inspect_err(|error| {
                // An expired or refused link: the next try asks YouTube again.
                if error == DENIED { forget(id); }
            })?;
            before += stream.size;
        }
        let picture = match &chosen { Plan::Pair { video, .. } => Some(video.clone()), Plan::Single(muxed) => Some(muxed.clone()), Plan::Audio(_) => None };
        Ok(Saved {
            video: match &chosen { Plan::Audio(_) => None, _ => Some(files[0].1.clone()) },
            audio: match &chosen { Plan::Audio(_) => Some(files[0].1.clone()), Plan::Pair { .. } => Some(files[1].1.clone()), Plan::Single(_) => None },
            muxed: matches!(chosen, Plan::Single(_)),
            width: picture.as_ref().map_or(0, |s| s.width),
            height: picture.as_ref().map_or(0, |s| s.height),
            duration_ms,
        })
    })();
    clear_cancel(job);
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn site(text: &str) -> Option<String> { match route(text) { Route::Site { host, .. } => Some(host), _ => None } }
    fn youtube(text: &str) -> Option<String> { match route(text) { Route::YouTube { video_id, .. } => Some(video_id), _ => None } }

    #[test]
    fn other_sites_go_to_ytdlp() {
        assert_eq!(site("https://www.tiktok.com/@scout2015/video/6718335390845095173").as_deref(), Some("tiktok.com"));
        assert_eq!(site("Watch this https://vm.tiktok.com/ZMabc123/ #fyp").as_deref(), Some("vm.tiktok.com"));
        assert_eq!(site("https://www.instagram.com/reel/C1a2b3c4d5e/?igsh=abc").as_deref(), Some("instagram.com"));
        assert_eq!(site("https://vk.com/video-12345_67890").as_deref(), Some("vk.com"));
        assert_eq!(site("https://vkvideo.ru/video-12345_67890").as_deref(), Some("vkvideo.ru"));
        assert_eq!(site("https://x.com/user/status/1234567890123456789").as_deref(), Some("x.com"));
        assert_eq!(site("https://twitter.com/user/status/1234567890123456789?s=20").as_deref(), Some("twitter.com"));
        assert_eq!(site("https://soundcloud.com/artist/track-name").as_deref(), Some("soundcloud.com"));
        assert_eq!(site("https://on.soundcloud.com/AbCdE").as_deref(), Some("on.soundcloud.com"));
        // Look-alike hosts are not YouTube.
        assert_eq!(site("https://notyoutube.com/watch?v=dQw4w9WgXcQ").as_deref(), Some("notyoutube.com"));
    }

    #[test]
    fn youtube_videos_go_to_the_core() {
        for link in [
            "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            "https://youtube.com/watch?v=dQw4w9WgXcQ&list=PL123&index=2",
            "https://m.youtube.com/watch?v=dQw4w9WgXcQ&feature=share",
            "https://music.youtube.com/watch?v=dQw4w9WgXcQ&si=xyz",
            "https://youtu.be/dQw4w9WgXcQ?si=abc",
            "https://www.youtube.com/shorts/dQw4w9WgXcQ",
            "https://www.youtube.com/live/dQw4w9WgXcQ?feature=shared",
            "https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ",
            "Check it out: https://youtu.be/dQw4w9WgXcQ.",
            "youtu.be/dQw4w9WgXcQ",
        ] {
            assert_eq!(youtube(link).as_deref(), Some("dQw4w9WgXcQ"), "{link}");
        }
        assert!(matches!(route("https://www.youtube.com/playlist?list=PL123"), Route::YouTubeOther { .. }));
        assert!(matches!(route("https://www.youtube.com/@channel"), Route::YouTubeOther { .. }));
        assert_eq!(route("hello there"), Route::Invalid);
        assert_eq!(route(""), Route::Invalid);
        assert_eq!(route("mailto:someone@example.com"), Route::Invalid);
    }

    #[test]
    fn links_are_found_inside_shared_text() {
        assert_eq!(first_link("Look «https://example.com/a?b=1».").as_deref(), Some("https://example.com/a?b=1"));
        assert_eq!(first_link("(https://x.com/u/status/1)").as_deref(), Some("https://x.com/u/status/1"));
        assert_eq!(first_link("vm.tiktok.com/ZM123/").as_deref(), Some("https://vm.tiktok.com/ZM123/"));
        assert_eq!(first_link("version 1.2 is out"), None);
        assert_eq!(first_link("write to a@b.com"), None);
    }

    fn format(itag: u64, mime: &str, height: u64, size: u64) -> Value {
        json!({"itag": itag, "mimeType": mime, "height": height, "width": height * 16 / 9, "bitrate": height * 1000 + itag,
               "contentLength": size.to_string(), "url": format!("https://rr1---sn-x.googlevideo.com/videoplayback?itag={itag}&expire=1"), "approxDurationMs": "212000"})
    }

    fn answer_json() -> Value {
        json!({
            "videoDetails": {"title": "Clip", "author": "Channel", "lengthSeconds": "212",
                             "thumbnail": {"thumbnails": [{"url": "https://i.ytimg.com/vi/x/default.jpg", "width": 120}, {"url": "https://i.ytimg.com/vi/x/maxresdefault.jpg", "width": 1280}]}},
            "streamingData": {
                "formats": [format(18, "video/mp4; codecs=\"avc1.42001E, mp4a.40.2\"", 360, 9_000_000)],
                "adaptiveFormats": [
                    format(137, "video/mp4; codecs=\"avc1.640028\"", 1080, 80_000_000),
                    format(248, "video/webm; codecs=\"vp9\"", 1080, 60_000_000),
                    format(136, "video/mp4; codecs=\"avc1.4d401f\"", 720, 40_000_000),
                    format(135, "video/mp4; codecs=\"avc1.4d401e\"", 480, 20_000_000),
                    format(140, "audio/mp4; codecs=\"mp4a.40.2\"", 0, 3_400_000),
                    format(251, "audio/webm; codecs=\"opus\"", 0, 3_000_000),
                    {"itag": 140, "mimeType": "audio/mp4; codecs=\"mp4a.40.2\"", "isDrc": true, "contentLength": "3400000", "url": "https://rr1---sn-x.googlevideo.com/videoplayback?itag=140&drc=1"},
                    {"itag": 299, "mimeType": "video/mp4; codecs=\"avc1.64002a\"", "height": 1080, "signatureCipher": "s=abc"}
                ]
            }
        })
    }

    #[test]
    fn video_takes_h264_at_the_asked_height_with_aac() {
        let response = answer_json();
        let Plan::Pair { video, audio } = plan(&response, false, 0).unwrap() else { panic!("pair expected") };
        assert_eq!((video.itag, video.height, audio.itag), (137, 1080, 140));
        assert!(!audio.url.as_str().contains("drc"));
        let Plan::Pair { video, .. } = plan(&response, false, 720).unwrap() else { panic!() };
        assert_eq!(video.itag, 136);
        let Plan::Pair { video, .. } = plan(&response, false, 600).unwrap() else { panic!() };
        assert_eq!(video.itag, 135);
        // Lower than every picture: the smallest picture, or the progressive file when it fits better.
        assert_eq!(plan(&response, false, 360).unwrap(), Plan::Single(progressive(&response).unwrap()));
        assert_eq!(plan(&response, true, 0).unwrap(), Plan::Audio(sound(&response).unwrap()));
    }

    #[test]
    fn without_separate_streams_the_progressive_file_serves() {
        let mut response = answer_json();
        response["streamingData"]["adaptiveFormats"] = json!([]);
        assert!(matches!(plan(&response, false, 1080).unwrap(), Plan::Single(Stream { itag: 18, .. })));
        assert_eq!(plan(&response, true, 0).unwrap_err(), NO_FORMAT);
        response["streamingData"]["formats"] = json!([]);
        assert_eq!(plan(&response, false, 0).unwrap_err(), NO_FORMAT);
    }

    #[test]
    fn the_card_names_the_video_and_its_heights() {
        let about = about(&answer_json());
        assert_eq!(about.title, "Clip");
        assert_eq!(about.uploader, "Channel");
        assert_eq!(about.duration_seconds, Some(212));
        assert_eq!(about.thumbnail, "https://i.ytimg.com/vi/x/maxresdefault.jpg");
        assert_eq!(about.heights, vec![1080, 720, 480, 360]);
        assert!(about.has_sound);
    }

    #[test]
    fn only_googlevideo_links_are_fetched_and_range_is_replaced() {
        let mut response = answer_json();
        response["streamingData"]["adaptiveFormats"][0]["url"] = json!("https://evil.example.com/videoplayback?itag=137");
        assert_eq!(pictures(&response)[0].itag, 136);
        let url = url::Url::parse("https://rr1---sn-x.googlevideo.com/videoplayback?a=1&range=0-10&sig=x%3D").unwrap();
        assert_eq!(ranged(&url, 5, 9).as_str(), "https://rr1---sn-x.googlevideo.com/videoplayback?a=1&sig=x%3D&range=5-9");
    }

    #[test]
    fn cancelling_marks_only_that_job() {
        cancel("job-a");
        assert!(cancelled("job-a") && !cancelled("job-b"));
        clear_cancel("job-a");
        assert!(!cancelled("job-a"));
    }
}

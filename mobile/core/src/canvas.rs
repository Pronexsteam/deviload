//! Canvas for the iPhone: a short looping video for the song in place of its cover, from the community Canvas
//! collection desktop Devil Music also uses (`src-tauri/src/music_motion.rs` fetch, same host, same exact-match
//! rule, same limits). The desktop file cannot be compiled into the core as it is: its sibling module asks Spotify
//! and Apple Music through a Deno script, which iOS cannot run, so the collection lookup is written here again.
//!
//! The index is fetched at most every half hour (a failure is remembered too, so an unavailable host is not asked
//! again and again); a found clip downloads once into `music-motion-v1` (at most 24 MB a clip, 128 MB in all,
//! oldest first out) and plays from the file.
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{fs, io::Read, path::{Path, PathBuf}, sync::Mutex, time::{Duration, Instant}};

const HOST: &str = "vivimusicanvas.mkmdevilmi.workers.dev";
const CLIP_LIMIT: u64 = 24 * 1024 * 1024;
const CACHE_LIMIT: u64 = 128 * 1024 * 1024;
static INDEX: Mutex<Option<(Instant, Value)>> = Mutex::new(None);
static DOWNLOAD: Mutex<()> = Mutex::new(());

fn normalized(text: &str) -> String { text.chars().filter(|c| c.is_alphanumeric()).flat_map(char::to_lowercase).collect() }

fn clip_url(raw: &str) -> bool {
    url::Url::parse(raw).is_ok_and(|u| u.scheme() == "https" && u.host_str() == Some(HOST) && u.port_or_known_default() == Some(443)
        && u.username().is_empty() && u.password().is_none() && u.path().starts_with("/Song/") && u.path().ends_with(".mp4") && u.query().is_none())
}

/// The exact recording only: the same title and artist, and the same album when both name one.
fn choose(index: &Value, title: &str, artist: &str, album: &str) -> Option<String> {
    let (title, artist) = (normalized(title), normalized(artist));
    if title.is_empty() || artist.is_empty() { return None; }
    index["items"].as_array()?.iter().take(5000).find_map(|item| {
        let url = item["url"].as_str()?;
        (normalized(item["song"].as_str()?) == title && normalized(item["artist"].as_str()?) == artist
            && (album.is_empty() || item["album"].as_str().is_none_or(|a| a.is_empty() || normalized(a) == normalized(album))) && clip_url(url)).then(|| url.to_owned())
    })
}

fn bounded(response: reqwest::blocking::Response, limit: u64) -> Option<Vec<u8>> {
    let response = response.error_for_status().ok()?;
    if response.content_length().is_some_and(|n| n > limit) { return None; }
    let mut bytes = Vec::new();
    response.take(limit + 1).read_to_end(&mut bytes).ok()?;
    (bytes.len() as u64 <= limit).then_some(bytes)
}

fn cached(cache: &Path) -> Vec<(PathBuf, u64, std::time::SystemTime)> {
    let Ok(entries) = fs::read_dir(cache) else { return vec![] };
    entries.flatten().filter_map(|entry| {
        let name = entry.file_name();
        let name = name.to_str()?;
        if name.len() != 68 || !name.ends_with(".mp4") || !name[..64].bytes().all(|b| b.is_ascii_hexdigit()) { return None; }
        let meta = fs::symlink_metadata(entry.path()).ok()?;
        if !meta.is_file() || meta.file_type().is_symlink() { return None; }
        Some((entry.path(), meta.len(), meta.modified().ok()?))
    }).collect()
}

/// The song's Canvas as a local MP4, or None.
pub(crate) fn fetch(dir: &Path, title: &str, artist: &str, album: &str) -> Option<PathBuf> {
    if title.len() > 1000 || artist.len() > 500 || album.len() > 1000 || title.trim().is_empty() || artist.trim().is_empty() { return None; }
    let client = reqwest::blocking::Client::builder().timeout(Duration::from_secs(12)).connect_timeout(Duration::from_secs(3))
        .redirect(reqwest::redirect::Policy::none()).user_agent(concat!("DevilMusic-iOS/", env!("CARGO_PKG_VERSION"))).build().ok()?;
    let url = {
        let mut index = INDEX.lock().unwrap_or_else(|p| p.into_inner());
        if index.as_ref().is_none_or(|(at, _)| at.elapsed() > Duration::from_secs(1800)) {
            let value = client.get(format!("https://{HOST}/canvas.json")).timeout(Duration::from_secs(5)).send().ok()
                .and_then(|r| bounded(r, 2 * 1024 * 1024)).and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or(Value::Null);
            *index = Some((Instant::now(), value));
        }
        choose(&index.as_ref()?.1, title, artist, album)?
    };
    let cache = dir.join("music-motion-v1");
    fs::create_dir_all(&cache).ok()?;
    if fs::symlink_metadata(&cache).ok()?.file_type().is_symlink() { return None; }
    let hash = format!("{:x}", Sha256::digest(url.as_bytes()));
    let file = cache.join(format!("{hash}.mp4"));
    let stored = |file: &Path| fs::symlink_metadata(file).ok().map(|m| m.is_file() && !m.file_type().is_symlink() && m.len() > 12 && m.len() <= CLIP_LIMIT);
    if let Some(usable) = stored(&file) { return usable.then_some(file); }
    let _one = DOWNLOAD.lock().unwrap_or_else(|p| p.into_inner());
    if let Some(usable) = stored(&file) { return usable.then_some(file); }
    let bytes = bounded(client.get(&url).send().ok()?, CLIP_LIMIT)?;
    if bytes.len() < 12 || &bytes[4..8] != b"ftyp" { return None; }
    let mut files = cached(&cache);
    files.sort_by_key(|f| f.2);
    let mut total: u64 = files.iter().map(|f| f.1).sum();
    for (path, length, _) in files {
        if total + bytes.len() as u64 <= CACHE_LIMIT { break; }
        if fs::remove_file(path).is_ok() { total = total.saturating_sub(length); }
    }
    if total + bytes.len() as u64 > CACHE_LIMIT { return None; }
    let temporary = cache.join(format!("{hash}.part"));
    let _ = fs::remove_file(&temporary);
    if fs::write(&temporary, &bytes).is_err() || fs::rename(&temporary, &file).is_err() { let _ = fs::remove_file(&temporary); return None; }
    Some(file)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn only_the_exact_recording_on_the_known_host() {
        let index = json!({"items": [{"song": "Flowers", "artist": "Miley Cyrus", "album": "Endless Summer Vacation", "url": format!("https://{HOST}/Song/2.mp4")}]});
        assert!(choose(&index, "FLOWERS", "Miley Cyrus", "").is_some());
        for (title, artist, album) in [("Flowers (Live)", "Miley Cyrus", ""), ("Flowers", "Other", ""), ("Flowers", "Miley Cyrus", "Other"), ("", "", "")] {
            assert!(choose(&index, title, artist, album).is_none());
        }
        for url in ["http://127.0.0.1/Song/a.mp4", "https://example.com/Song/a.mp4", "https://vivimusicanvas.mkmdevilmi.workers.dev/Song/a.m3u8"] { assert!(!clip_url(url)); }
    }

    #[test]
    fn only_our_hashed_clips_count_for_the_cache() {
        let dir = tempfile::tempdir().unwrap();
        fs::write(dir.path().join("user.mp4"), b"keep").unwrap();
        fs::write(dir.path().join(format!("{}.mp4", "a".repeat(64))), b"cached").unwrap();
        let files = cached(dir.path());
        assert_eq!(files.len(), 1);
        assert_eq!(files[0].1, 6);
    }
}

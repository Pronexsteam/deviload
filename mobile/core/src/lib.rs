//! Devil Music's native core for the SwiftUI iPhone app (`mobile/ios`).
//!
//! The catalog, lyrics and the local audio relay are the desktop app's own modules, compiled unchanged from
//! `src-tauri/src`; song resolution is the Tauri phone build's `playback.rs` (YouTube's VISIONOS client and the
//! relay), also compiled unchanged. Those files name a few Tauri items (`#[tauri::command]`, `tauri::State`,
//! `tauri::async_runtime`), which `shim/tauri` supplies without the Tauri runtime, and a few desktop crate items,
//! which `shims` supplies. This file is the API the Swift app sees, exported with UniFFI: typed records instead
//! of the JSON the web page reads.
//!
//! Rate limits are respected exactly as in the phone build: a 429 or a bot check stops playback for the relay's
//! cooldown, nothing retries around it and no identity is rotated. Cookies, visitor data and signed links are
//! never logged.
use serde_json::Value;
use std::{path::PathBuf, sync::OnceLock};

// Desktop modules, unchanged. Each also holds code the phone does not call (yt-dlp streams, the worker).
#[path = "../../../src-tauri/src/cookies.rs"]
#[allow(dead_code)]
mod cookies;
#[path = "../../../src-tauri/src/music.rs"]
#[allow(dead_code)]
mod music;
#[path = "../../../src-tauri/src/music_audio.rs"]
#[allow(dead_code)]
mod music_audio;
#[path = "../../../src-tauri/src/music_lyrics.rs"]
#[allow(dead_code)]
mod music_lyrics;

// Tauri phone build modules, unchanged: the engine stand-in (with the desktop's diagnostics ring and refusal
// guard) and VISIONOS playback.
#[path = "../../src-tauri/src/music_engine.rs"]
#[allow(dead_code)]
mod music_engine;
#[path = "../../src-tauri/src/playback.rs"]
#[allow(dead_code)]
mod playback;

mod lrc;
mod shims;

#[allow(unused_imports)]
pub(crate) use shims::{binary, cinema, engine_update, stored_proxy, ytdlp_command_with, YOUTUBE_SIGNED_IN};

uniffi::setup_scaffolding!();

/// What the shared modules read from the app state: only the app's own data folder.
#[derive(Clone)]
pub(crate) struct Engine {
    pub(crate) dir: PathBuf,
}

static ENGINE: OnceLock<Engine> = OnceLock::new();

fn engine() -> Result<tauri::State<'static, Engine>, CoreError> {
    ENGINE.get().map(tauri::State::new).ok_or(CoreError::NotStarted)
}

// ---------------------------------------------------------------------------------------------------------------
// Errors

/// Why a call failed, in words the app can show. `Limited` means YouTube asked us to slow down: the app must wait
/// (the core refuses further songs until the cooldown ends) and never retry around it.
#[derive(Debug, Clone, PartialEq, uniffi::Error)]
pub enum CoreError {
    /// `start` has not been called yet.
    NotStarted,
    /// A newer request replaced this one.
    Cancelled,
    /// YouTube is limiting requests for now.
    Limited { message: String },
    /// Anything else, with the desktop app's own message.
    Failed { message: String },
}

impl std::fmt::Display for CoreError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::NotStarted => formatter.write_str("Devil Music is still starting"),
            Self::Cancelled => formatter.write_str("Cancelled"),
            Self::Limited { message } | Self::Failed { message } => formatter.write_str(message),
        }
    }
}
impl std::error::Error for CoreError {}

impl CoreError {
    fn from_message(message: String) -> Self {
        if message == "Cancelled" { return Self::Cancelled; }
        if message.to_ascii_lowercase().contains("temporarily limit") { return Self::Limited { message }; }
        Self::Failed { message }
    }
}

// ---------------------------------------------------------------------------------------------------------------
// Records

/// What a card stands for. `Mix` is an endless radio list ("RD..."), `Category` a mood or genre button.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum ItemKind { Song, Album, Artist, Playlist, Mix, Category, Unknown }

impl ItemKind {
    fn parse(kind: &str) -> Self {
        match kind {
            "song" => Self::Song,
            "album" => Self::Album,
            "artist" => Self::Artist,
            "playlist" => Self::Playlist,
            "mix" => Self::Mix,
            "category" => Self::Category,
            _ => Self::Unknown,
        }
    }
}

/// One card or row: a song, album, artist, playlist, mix or category.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct MediaItem {
    /// A video id for songs, a browse id (MPRE..., UC..., VL...) for pages, a list id for mixes.
    pub id: String,
    pub kind: ItemKind,
    pub title: String,
    pub subtitle: String,
    pub artists: Vec<String>,
    /// Empty when YouTube gave no cover; pass through `artwork_url` for a sharp size.
    pub artwork_url: String,
    pub duration_seconds: Option<u32>,
    /// The official music video paired with a song, when YouTube Music names one.
    pub video_id: Option<String>,
}

/// A "more" page of a shelf.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct BrowseLink { pub id: String, pub params: String }

/// A named row of cards.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct Shelf {
    pub title: String,
    /// The small line above some shelf titles ("SIMILAR TO").
    pub strapline: Option<String>,
    pub items: Vec<MediaItem>,
    pub more: Option<BrowseLink>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct HomeFeed { pub shelves: Vec<Shelf>, pub signed_in: bool }

/// A catalog page: search results, an album, artist or playlist page, or a radio list.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct CatalogPage {
    pub shelves: Vec<Shelf>,
    /// Pass back to `catalog` for the next page.
    pub continuation: Option<String>,
    /// The page's own cover (album or playlist header), when it has one.
    pub artwork_url: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum SearchFilter { All, Songs, Albums, Artists, Videos }

impl SearchFilter {
    fn name(self) -> &'static str {
        match self { Self::All => "all", Self::Songs => "songs", Self::Albums => "albums", Self::Artists => "artists", Self::Videos => "videos" }
    }
}

/// A song ready to play: a local relay address (http://127.0.0.1:port/token) that AVPlayer can open.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct StreamInfo {
    pub url: String,
    /// The song's loudness against YouTube's reference, in dB, when known.
    pub loudness_db: Option<f64>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct LyricLine {
    /// Seconds from the start of the song.
    pub start: f64,
    pub end: Option<f64>,
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct Lyrics {
    /// Time-synced lines, sorted by start; empty when only plain text exists.
    pub lines: Vec<LyricLine>,
    pub plain: Option<String>,
    pub instrumental: bool,
}

// The shared modules' records have private fields and serialize to the JSON the web page reads; the core reads
// that JSON into its own records, so the desktop files need no change.
fn text_field(value: &Value, key: &str) -> String { value[key].as_str().unwrap_or_default().to_owned() }

fn media_item(value: &Value) -> Option<MediaItem> {
    let id = value["id"].as_str().filter(|id| !id.is_empty())?;
    Some(MediaItem {
        id: id.to_owned(),
        kind: ItemKind::parse(value["kind"].as_str().unwrap_or_default()),
        title: text_field(value, "title"),
        subtitle: text_field(value, "subtitle"),
        artists: value["artists"].as_array().map(|names| names.iter().filter_map(Value::as_str).map(str::to_owned).collect()).unwrap_or_default(),
        artwork_url: text_field(value, "image"),
        duration_seconds: value["duration"].as_u64().and_then(|seconds| u32::try_from(seconds).ok()),
        video_id: value["video"].as_str().map(str::to_owned),
    })
}

fn shelves(value: &Value) -> Vec<Shelf> {
    value["sections"].as_array().map(|sections| sections.iter().map(|section| Shelf {
        title: text_field(section, "title"),
        strapline: section["strapline"].as_str().map(str::to_owned),
        items: section["items"].as_array().map(|items| items.iter().filter_map(media_item).collect()).unwrap_or_default(),
        more: section["more"]["id"].as_str().map(|id| BrowseLink { id: id.to_owned(), params: text_field(&section["more"], "params") }),
    }).filter(|shelf| !shelf.items.is_empty()).collect()).unwrap_or_default()
}

fn json<T: serde::Serialize>(value: &T) -> Result<Value, CoreError> {
    serde_json::to_value(value).map_err(|_| CoreError::Failed { message: "Unexpected answer".into() })
}

fn home_from(value: &Value) -> HomeFeed { HomeFeed { shelves: shelves(value), signed_in: value["signedIn"].as_bool().unwrap_or(false) } }

fn page_from(value: &Value) -> CatalogPage {
    CatalogPage {
        shelves: shelves(value),
        continuation: value["continuation"].as_str().map(str::to_owned),
        artwork_url: value["artwork"]["image"].as_str().filter(|url| !url.is_empty()).map(str::to_owned),
    }
}

fn lyrics_from(value: &Value) -> Option<Lyrics> {
    if !value.is_object() { return None; }
    let instrumental = value["instrumental"].as_bool().unwrap_or(false);
    let plain = value["plain"].as_str().map(str::trim).filter(|text| !text.is_empty()).map(str::to_owned);
    // Word-timed lines (lrclib's lyricsfile) first, as on the desktop; otherwise the LRC text.
    let mut lines: Vec<LyricLine> = value["lines"].as_array().map(|lines| lines.iter().filter_map(|line| Some(LyricLine {
        start: line["at"].as_f64().filter(|at| at.is_finite() && *at >= 0.0)?,
        end: line["end"].as_f64().filter(|end| end.is_finite()),
        text: line["text"].as_str()?.to_owned(),
    })).collect()).unwrap_or_default();
    if lines.is_empty() {
        lines = value["synced"].as_str().map(lrc::parse).unwrap_or_default().into_iter().map(|line| LyricLine { start: line.start, end: None, text: line.text }).collect();
    }
    if instrumental { lines.clear(); }
    if lines.is_empty() && plain.is_none() && !instrumental { return None; }
    Some(Lyrics { lines, plain: if instrumental { None } else { plain }, instrumental })
}

// ---------------------------------------------------------------------------------------------------------------
// API

/// Starts the core with the app's own data folder (Application Support). Later calls keep the first folder.
#[uniffi::export]
pub fn start(data_dir: String) -> Result<(), CoreError> {
    let dir = PathBuf::from(data_dir);
    std::fs::create_dir_all(&dir).map_err(|error| CoreError::Failed { message: format!("Could not create the data folder: {error}") })?;
    let _ = rustls::crypto::ring::default_provider().install_default();
    if ENGINE.get().is_none() {
        // The saved YouTube sign-in, for the listener's own home feed and mixes (music.rs account mode). The native
        // app has no sign-in screen yet; the file name matches the Tauri phone build (accounts.rs).
        music::set_account_session(dir.join("youtube-cookies.txt"));
    }
    let _ = ENGINE.set(Engine { dir });
    Ok(())
}

/// The core's version, for the about screen and bug reports.
#[uniffi::export]
pub fn core_version() -> String { env!("CARGO_PKG_VERSION").to_owned() }

/// YouTube Music's home shelves. With `account` and a saved sign-in they are the listener's own; otherwise the
/// guest home. `language` is "en", "ru" or "es" (others fall back to English).
#[uniffi::export]
pub async fn home_feed(language: String, account: bool) -> Result<HomeFeed, CoreError> {
    let feed = music::music_home_feed(tauri::WebviewWindow::main(), language, Some(account), engine()?).await.map_err(CoreError::from_message)?;
    Ok(home_from(&json(&feed)?))
}

/// The desktop catalog request as is: `kind` is "search", "browse", "radio" or "mix"; `value` the query, browse
/// id, video id or mix JSON. Prefer `search`, `open_item` and `open_link`, which build these for you.
#[uniffi::export]
pub async fn catalog(kind: String, value: String, language: String, filter: Option<String>, continuation: Option<String>, params: Option<String>, account: bool) -> Result<CatalogPage, CoreError> {
    let page = playback::mobile_music_catalog(kind, value, language, filter, continuation, params, None, Some(account), engine()?).await.map_err(CoreError::from_message)?;
    Ok(page_from(&json(&page)?))
}

/// Search results, grouped in shelves (top result, songs, albums, artists...) for `All`, one list otherwise.
#[uniffi::export]
pub async fn search(query: String, filter: SearchFilter, language: String, continuation: Option<String>) -> Result<CatalogPage, CoreError> {
    catalog("search".into(), query, language, Some(filter.name().into()), continuation, None, false).await
}

/// The catalog request that opens a card: the page of an album, artist or playlist, the songs of a mix or
/// category, or the radio that starts from a song.
fn item_request(kind: ItemKind, id: &str) -> Result<(String, String, Option<String>), CoreError> {
    Ok(match kind {
        ItemKind::Album | ItemKind::Artist | ItemKind::Playlist => ("browse".into(), id.to_owned(), None),
        ItemKind::Mix => ("mix".into(), serde_json::json!({"playlistId": id}).to_string(), None),
        ItemKind::Category => ("browse".into(), "FEmusic_moods_and_genres_category".into(), Some(id.to_owned())),
        ItemKind::Song => ("radio".into(), id.to_owned(), None),
        ItemKind::Unknown => return Err(CoreError::Failed { message: "Invalid music request".into() }),
    })
}

#[uniffi::export]
pub async fn open_item(kind: ItemKind, id: String, language: String, account: bool) -> Result<CatalogPage, CoreError> {
    let (kind, value, params) = item_request(kind, &id)?;
    catalog(kind, value, language, None, None, params, account).await
}

/// A shelf's "more" page.
#[uniffi::export]
pub async fn open_link(link: BrowseLink, language: String) -> Result<CatalogPage, CoreError> {
    let params = (!link.params.is_empty()).then_some(link.params);
    catalog("browse".into(), link.id, language, None, None, params, false).await
}

/// Search suggestions while typing (two characters or more).
#[uniffi::export]
pub async fn suggestions(query: String, language: String) -> Result<Vec<String>, CoreError> {
    music::music_suggestions(query, language, engine()?).await.map_err(CoreError::from_message)
}

/// Warms the visitor session, so the first song needs only the player request. Call when the app opens.
#[uniffi::export]
pub async fn prepare() {
    if let Ok(engine) = engine() { let _ = playback::mobile_music_prepare(engine).await; }
}

/// The song's audio through the local relay, with the phone build's rules: one resolution at a time, at most one
/// request every five seconds in the background, one retry for a network failure only, nothing while YouTube's
/// cooldown runs. `refresh` asks for a new link after the old one failed (it never bypasses a refusal).
#[uniffi::export]
pub async fn stream(id: String, refresh: bool) -> Result<StreamInfo, CoreError> {
    let found = playback::mobile_music_stream(id.clone(), Some(refresh), None, None, None, None, None, engine()?).await.map_err(CoreError::from_message)?;
    let url = json(&found)?["url"].as_str().map(str::to_owned).ok_or(CoreError::Failed { message: "Could not open this track".into() })?;
    let loudness_db = playback::music_loudness(id).await.ok().flatten();
    Ok(StreamInfo { url, loudness_db })
}

/// Stops waiting for a song the listener has moved away from.
#[uniffi::export]
pub fn cancel_stream() { playback::mobile_music_cancel_stream(Some(false)); }

/// Synced lyrics from lrclib.net, or None when the song has none.
#[uniffi::export]
pub async fn lyrics(title: String, artist: String, duration_seconds: f64) -> Result<Option<Lyrics>, CoreError> {
    let value = music_lyrics::music_lyrics(title, artist, duration_seconds, engine()?).await.map_err(CoreError::from_message)?;
    Ok(lyrics_from(&value))
}

/// A cover address at about `size` pixels (as the desktop's `artworkCandidates`): YouTube video stills switch to
/// the matching still, Google image addresses get the size in their `=w..-h..` or `=s..` suffix.
#[uniffi::export]
pub fn artwork_url(url: String, size: u32) -> String {
    let size = size.clamp(64, 1024);
    let Ok(parsed) = url::Url::parse(&url) else { return url };
    if parsed.scheme() != "https" { return url; }
    if parsed.host_str() == Some("i.ytimg.com") {
        let variant = if size <= 180 { "mqdefault" } else { "hqdefault" };
        for still in ["default", "mqdefault", "hqdefault", "sddefault", "maxresdefault"] {
            for extension in ["jpg", "webp"] {
                let name = format!("/{still}.{extension}");
                if let Some(at) = url.find(&name) {
                    let end = at + name.len();
                    if url[end..].is_empty() || url[end..].starts_with(['?', '#']) {
                        return format!("{}/{variant}.{extension}{}", &url[..at], &url[end..]);
                    }
                }
            }
        }
        return url;
    }
    resize_suffix(&url, size)
}

/// Replaces `=w<digits>-h<digits>` or `=s<digits>` (followed by `-`, `?`, `&`, `#` or the end) with `size`.
fn resize_suffix(url: &str, size: u32) -> String {
    let bytes = url.as_bytes();
    let digits = |from: usize| bytes[from..].iter().take_while(|b| b.is_ascii_digit()).count();
    let boundary = |at: usize| at == bytes.len() || matches!(bytes[at], b'-' | b'?' | b'&' | b'#');
    let mut search = 0;
    while let Some(found) = url[search..].find('=') {
        let at = search + found;
        let rest = at + 1;
        if bytes.get(rest) == Some(&b'w') {
            let width = digits(rest + 1);
            let h = rest + 1 + width;
            if width > 0 && url[h..].starts_with("-h") {
                let height = digits(h + 2);
                if height > 0 && boundary(h + 2 + height) {
                    return format!("{}=w{size}-h{size}{}", &url[..at], &url[h + 2 + height..]);
                }
            }
        } else if bytes.get(rest) == Some(&b's') {
            let length = digits(rest + 1);
            if length > 0 && boundary(rest + 1 + length) {
                return format!("{}=s{size}{}", &url[..at], &url[rest + 1 + length..]);
            }
        }
        search = rest;
    }
    url.to_owned()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn catalog_json_becomes_typed_shelves() {
        // The shape music.rs serializes (Catalog / Section / Item, camelCase).
        let page = page_from(&json!({
            "sections": [
                {"title": "Songs", "items": [
                    {"id": "abcdefghijk", "kind": "song", "title": "Song", "subtitle": "Artist · 3:05", "artists": ["Artist"], "image": "https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg", "duration": 185, "video": "ABCDEFGHIJK"},
                    {"id": "MPREb_x", "kind": "album", "title": "Album", "subtitle": "", "artists": [], "image": ""},
                    {"id": "", "kind": "song", "title": "No id"}
                ], "more": {"id": "VLPL123", "params": ""}, "strapline": "SIMILAR TO"},
                {"title": "Empty", "items": []}
            ],
            "continuation": "token",
            "artwork": {"id": "MPREb_x", "image": "https://lh3.googleusercontent.com/a=w120-h120"}
        }));
        assert_eq!(page.shelves.len(), 1);
        let shelf = &page.shelves[0];
        assert_eq!(shelf.strapline.as_deref(), Some("SIMILAR TO"));
        assert_eq!(shelf.more, Some(BrowseLink { id: "VLPL123".into(), params: String::new() }));
        assert_eq!(shelf.items.len(), 2);
        assert_eq!(shelf.items[0].kind, ItemKind::Song);
        assert_eq!(shelf.items[0].duration_seconds, Some(185));
        assert_eq!(shelf.items[0].video_id.as_deref(), Some("ABCDEFGHIJK"));
        assert_eq!(shelf.items[1].kind, ItemKind::Album);
        assert_eq!(shelf.items[1].duration_seconds, None);
        assert_eq!(page.continuation.as_deref(), Some("token"));
        assert_eq!(page.artwork_url.as_deref(), Some("https://lh3.googleusercontent.com/a=w120-h120"));
        let home = home_from(&json!({"sections": [], "signedIn": true}));
        assert!(home.signed_in && home.shelves.is_empty());
    }

    #[test]
    fn unknown_kinds_are_kept_as_unknown() {
        assert_eq!(ItemKind::parse("podcast"), ItemKind::Unknown);
        assert_eq!(ItemKind::parse("mix"), ItemKind::Mix);
        assert_eq!(ItemKind::parse("category"), ItemKind::Category);
    }

    #[test]
    fn cards_open_the_matching_catalog_request() {
        assert_eq!(item_request(ItemKind::Album, "MPREb_1").unwrap(), ("browse".into(), "MPREb_1".into(), None));
        assert_eq!(item_request(ItemKind::Song, "abcdefghijk").unwrap(), ("radio".into(), "abcdefghijk".into(), None));
        assert_eq!(item_request(ItemKind::Mix, "RDCLAK5uy_x").unwrap().1, r#"{"playlistId":"RDCLAK5uy_x"}"#);
        assert_eq!(item_request(ItemKind::Category, "ggMPOg1").unwrap(), ("browse".into(), "FEmusic_moods_and_genres_category".into(), Some("ggMPOg1".into())));
        assert!(item_request(ItemKind::Unknown, "x").is_err());
    }

    #[test]
    fn errors_keep_the_limit_apart() {
        assert_eq!(CoreError::from_message("Cancelled".into()), CoreError::Cancelled);
        assert!(matches!(CoreError::from_message("YouTube is temporarily limiting playback. Try again later.".into()), CoreError::Limited { .. }));
        assert!(matches!(CoreError::from_message("YouTube is temporarily limiting catalog requests.".into()), CoreError::Limited { .. }));
        assert!(matches!(CoreError::from_message("Could not open this track".into()), CoreError::Failed { .. }));
    }

    #[test]
    fn lyrics_prefer_word_timed_lines_then_lrc() {
        let timed = lyrics_from(&json!({"plain": "A\nB", "synced": "[00:01.00]A", "instrumental": false, "lines": [{"text": "Hello", "at": 1.5, "end": 2.0, "words": []}]})).unwrap();
        assert_eq!(timed.lines, vec![LyricLine { start: 1.5, end: Some(2.0), text: "Hello".into() }]);
        let lrc = lyrics_from(&json!({"plain": "A", "synced": "[00:02.00]B\n[00:01.00]A", "instrumental": false, "lines": []})).unwrap();
        assert_eq!(lrc.lines.iter().map(|line| line.text.as_str()).collect::<Vec<_>>(), ["A", "B"]);
        let plain = lyrics_from(&json!({"plain": "Only text", "synced": null, "instrumental": null, "lines": []})).unwrap();
        assert!(plain.lines.is_empty() && plain.plain.as_deref() == Some("Only text"));
        let instrumental = lyrics_from(&json!({"plain": null, "synced": null, "instrumental": true, "lines": []})).unwrap();
        assert!(instrumental.instrumental && instrumental.lines.is_empty());
        assert!(lyrics_from(&Value::Null).is_none());
        assert!(lyrics_from(&json!({"plain": "  ", "synced": null, "instrumental": false, "lines": []})).is_none());
    }

    #[test]
    fn artwork_addresses_get_the_asked_size() {
        assert_eq!(artwork_url("https://i.ytimg.com/vi/abcdefghijk/default.jpg".into(), 600), "https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg");
        assert_eq!(artwork_url("https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg?sqp=x".into(), 120), "https://i.ytimg.com/vi/abcdefghijk/mqdefault.jpg?sqp=x");
        assert_eq!(artwork_url("https://lh3.googleusercontent.com/abc=w120-h120-l90-rj".into(), 544), "https://lh3.googleusercontent.com/abc=w544-h544-l90-rj");
        assert_eq!(artwork_url("https://yt3.ggpht.com/abc=s88-c-k".into(), 2000), "https://yt3.ggpht.com/abc=s1024-c-k");
        assert_eq!(artwork_url("https://lh3.googleusercontent.com/plain".into(), 300), "https://lh3.googleusercontent.com/plain");
        assert_eq!(artwork_url("not a url".into(), 300), "not a url");
    }
}

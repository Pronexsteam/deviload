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
// Songs saved on the phone, the account library readers: also the phone build's files, unchanged.
#[path = "../../src-tauri/src/offline.rs"]
#[allow(dead_code)]
mod offline;
#[path = "../../src-tauri/src/spotify_library.rs"]
#[allow(dead_code)]
mod spotify_library;
#[path = "../../src-tauri/src/youtube_library.rs"]
#[allow(dead_code)]
mod youtube_library;

// The core's own: sign-in files from the app's web view, the library store, LRC lines, crate items for the above.
mod accounts;
mod clips;
mod desktop_sync;
mod home;
mod library;
mod lrc;
mod mp4;
mod shims;

pub use accounts::WebCookie;
pub use desktop_sync::SyncSummary;
pub use home::{HomePage, HomeShelf, HomeShelfKind};
pub use library::{ImportSummary, LibrarySnapshot, Playlist, SyncedList};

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
    /// The song's real length (the format's `approxDurationMs`). AVPlayer misreads the length of these files
    /// (about twice the real one), so the app uses this for the clock and to end the song.
    pub duration_ms: Option<u64>,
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
        // The saved YouTube sign-in, for the listener's own home feed and mixes (music.rs account mode), in the
        // phone build's file (accounts.rs).
        music::set_account_session(accounts::youtube_session_file(&dir));
        library::open(&dir);
        // offline.rs reports progress as Tauri events; they go to the app's download observer.
        tauri::set_event_sink(forward_event);
        tauri::AppHandle.manage(Engine { dir: dir.clone() });
    }
    let _ = ENGINE.set(Engine { dir });
    Ok(())
}

fn engine_dir() -> Result<PathBuf, CoreError> { Ok(engine()?.dir.clone()) }
fn failed(message: impl Into<String>) -> CoreError { CoreError::from_message(message.into()) }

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
    let signed = account || signed_in();
    let item_kind = kind;
    let (kind, value, params) = item_request(item_kind, &id)?;
    // The listener's own mixes open with their sign-in (a guest gets them empty); as a guest if it is refused.
    if kind == "mix" && signed {
        match catalog(kind.clone(), value.clone(), language.clone(), None, None, params.clone(), true).await {
            Ok(page) if has_songs(&page) => return Ok(page),
            Err(error @ CoreError::Limited { .. }) => return Err(error),
            _ => {}
        }
    }
    let page = catalog(kind, value, language, None, None, params, false).await;
    if signed && item_kind == ItemKind::Playlist { with_account_songs(&id, page).await } else { page }
}

/// A shelf's "more" page.
#[uniffi::export]
pub async fn open_link(link: BrowseLink, language: String) -> Result<CatalogPage, CoreError> {
    let params = (!link.params.is_empty()).then_some(link.params);
    let id = link.id.clone();
    let page = catalog("browse".into(), link.id, language, None, None, params, false).await;
    if id.starts_with("VL") && signed_in() { with_account_songs(&id, page).await } else { page }
}

fn signed_in() -> bool { engine_dir().is_ok_and(|dir| accounts::youtube_signed_in(&dir)) }
fn has_songs(page: &CatalogPage) -> bool { page.shelves.iter().any(|shelf| shelf.items.iter().any(|item| item.kind == ItemKind::Song)) }

/// A playlist page whose songs a guest does not get (the listener's Recap, a private playlist): its songs read
/// with the listener's sign-in, under the guest page's cover. The guest page as it was when that fails.
async fn with_account_songs(id: &str, guest: Result<CatalogPage, CoreError>) -> Result<CatalogPage, CoreError> {
    if guest.as_ref().is_ok_and(has_songs) || matches!(guest, Err(CoreError::Limited { .. })) { return guest; }
    let Ok(dir) = engine_dir() else { return guest };
    let session = accounts::youtube_session_file(&dir);
    let browse_id = id.to_owned();
    let rows = tauri::async_runtime::spawn_blocking(move || youtube_library::account_list_songs(&session, &browse_id, 1000)).await;
    let Ok(Ok(rows)) = rows else { return guest };
    let items: Vec<MediaItem> = rows.iter().filter_map(|row| {
        let id = row["videoId"].as_str()?.to_owned();
        let artists: Vec<String> = row["artists"].as_array().into_iter().flatten().filter_map(Value::as_str).map(str::to_owned).collect();
        Some(MediaItem { id, kind: ItemKind::Song, title: row["title"].as_str().unwrap_or_default().to_owned(), subtitle: artists.join(", "), artists,
            artwork_url: row["image"].as_str().unwrap_or_default().to_owned(), duration_seconds: None, video_id: None })
    }).collect();
    if items.is_empty() { return guest; }
    let artwork_url = guest.as_ref().ok().and_then(|page| page.artwork_url.clone()).or_else(|| items.first().map(|item| item.artwork_url.clone()).filter(|url| !url.is_empty()));
    Ok(CatalogPage { shelves: vec![Shelf { title: String::new(), strapline: None, items, more: None }], continuation: None, artwork_url })
}

// ---------------------------------------------------------------------------------------------------------------
// Music videos (clips.rs, playback.rs resolve_clip)

/// A song's music video id: the one YouTube Music pairs with it, else the artist's own upload found by one video
/// search (desktop `src/music-clip.js`). None when the song has none. Remembered per song.
#[uniffi::export]
pub async fn clip_for_song(item: MediaItem, language: String) -> Result<Option<String>, CoreError> {
    let dir = engine_dir()?;
    if let Some(video) = item.video_id.clone().filter(|id| id.len() == 11) { return Ok(Some(video)); }
    if let Some(known) = clips::known(&dir, &item.id) { return Ok(known); }
    let query = format!("{} {}", item.artists.first().cloned().unwrap_or_default(), item.title).trim().chars().take(120).collect::<String>();
    let page = search(query, SearchFilter::Videos, language, None).await?;
    let found = clips::pick_clip(&item, &page.shelves.into_iter().flat_map(|shelf| shelf.items).collect::<Vec<_>>());
    clips::remember(&dir, &item.id, found.as_deref());
    Ok(found)
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct ClipStream {
    /// A local relay address (http://127.0.0.1:port/token) for AVPlayer: picture only, no sound.
    pub url: String,
    pub width: u32,
    pub height: u32,
}

/// The music video's picture (H.264 MP4 without sound, at most `max_height` lines when it has that) through the
/// local relay, under playback's rules: nothing during YouTube's cooldown, the foreground pace.
#[uniffi::export]
pub async fn clip_stream(video_id: String, max_height: u32) -> Result<ClipStream, CoreError> {
    let dir = engine_dir()?;
    tauri::async_runtime::spawn_blocking(move || {
        let (url, size, width, height) = playback::resolve_clip(&video_id, &dir, u64::from(max_height), &|| false)?;
        let source = music_audio::Source::video(url, size, playback::VISIONOS_UA, "")?;
        let address = music_audio::register_video(std::sync::Arc::new(source))?;
        Ok(ClipStream { url: address, width: width as u32, height: height as u32 })
    }).await.map_err(|_| CoreError::Failed { message: "Could not open the video".into() })?.map_err(CoreError::from_message)
}

/// Stops serving a music video the app no longer shows.
#[uniffi::export]
pub fn release_clip(url: String) { music_audio::release_video(&url); }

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
    let loudness_db = playback::music_loudness(id.clone()).await.ok().flatten();
    Ok(StreamInfo { url, loudness_db, duration_ms: playback::stream_duration_ms(&id) })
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
/// the matching still (hqdefault above 180 pixels; see `artwork_candidates` for the larger one), Google image
/// addresses get the size in their `=w..-h..` or `=s..` suffix (up to 2048).
#[uniffi::export]
pub fn artwork_url(url: String, size: u32) -> String {
    let size = size.clamp(64, 2048);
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

/// The addresses to try for a cover at about `size` pixels, best first (desktop `artworkCandidates`): for a large
/// YouTube still the maxres still, which not every video has, then hqdefault, then the address as given.
#[uniffi::export]
pub fn artwork_candidates(url: String, size: u32) -> Vec<String> {
    let mut candidates = Vec::new();
    let sized = artwork_url(url.clone(), size);
    if size > 480 && sized.contains("i.ytimg.com/") && sized.contains("/hqdefault.") {
        candidates.push(sized.replacen("/hqdefault.", "/maxresdefault.", 1));
    }
    candidates.push(sized);
    candidates.push(url);
    candidates.dedup();
    candidates.retain(|candidate| !candidate.is_empty());
    candidates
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

/// Empties the relay's reuse cache (songs held in memory for replay).
#[uniffi::export]
pub async fn clear_audio_cache() {
    let _ = playback::music_cache(Some(true), None).await;
}

// ---------------------------------------------------------------------------------------------------------------
// Library (library.rs): every change saves at once and answers the whole new library.

#[uniffi::export]
pub fn library_snapshot() -> Result<LibrarySnapshot, CoreError> { library::current().map_err(failed) }

#[uniffi::export]
pub fn set_liked(item: MediaItem, liked: bool) -> Result<LibrarySnapshot, CoreError> { library::set_liked(&item, liked).map_err(failed) }

/// Saves (or forgets) an album, artist or catalog playlist in the library.
#[uniffi::export]
pub fn set_saved(item: MediaItem, saved: bool) -> Result<LibrarySnapshot, CoreError> { library::set_saved(&item, saved).map_err(failed) }

/// Records how long a song was listened to, when it ends or the listener moves on (the desktop's taste: plays,
/// score and last play feed Listen again, You haven't listened in a while and the favourite artists).
#[uniffi::export]
pub fn note_listened(item: MediaItem, seconds: f64, duration_seconds: f64, skipped: bool) -> Result<(), CoreError> {
    library::note_listened(&item, seconds, duration_seconds, skipped).map_err(failed)
}

/// The home at once, with no request: the library's shelves and the catalog shelves kept from the last refresh.
#[uniffi::export]
pub fn home_page_cached(language: String, account: bool) -> Result<HomePage, CoreError> {
    Ok(home::cached(&engine_dir()?, &language, account))
}

/// The home composed as on the desktop, refreshing what is stale (`force` refreshes the catalog shelves now).
#[uniffi::export]
pub async fn home_page(language: String, account: bool, force: bool) -> Result<HomePage, CoreError> {
    Ok(home::load(engine_dir()?, language, account, force).await)
}

/// Records a song in Recently played (at most 80, newest first).
#[uniffi::export]
pub fn note_played(item: MediaItem) -> Result<LibrarySnapshot, CoreError> { library::note_played(&item).map_err(failed) }

#[uniffi::export]
pub fn clear_history() -> Result<LibrarySnapshot, CoreError> { library::clear_recent().map_err(failed) }

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct CreatedPlaylist { pub id: String, pub snapshot: LibrarySnapshot }

#[uniffi::export]
pub fn create_playlist(name: String, items: Vec<MediaItem>) -> Result<CreatedPlaylist, CoreError> {
    library::create_playlist(&name, &items).map(|(id, snapshot)| CreatedPlaylist { id, snapshot }).map_err(failed)
}

#[uniffi::export]
pub fn rename_playlist(id: String, name: String) -> Result<LibrarySnapshot, CoreError> { library::rename_playlist(&id, &name).map_err(failed) }

#[uniffi::export]
pub fn delete_playlist(id: String) -> Result<LibrarySnapshot, CoreError> { library::delete_playlist(&id).map_err(failed) }

#[uniffi::export]
pub fn add_to_playlist(id: String, items: Vec<MediaItem>) -> Result<LibrarySnapshot, CoreError> { library::add_to_playlist(&id, &items).map_err(failed) }

#[uniffi::export]
pub fn remove_from_playlist(id: String, song_id: String) -> Result<LibrarySnapshot, CoreError> { library::remove_from_playlist(&id, &song_id).map_err(failed) }

/// The playlist's songs in this order (ids not named keep their order at the end).
#[uniffi::export]
pub fn reorder_playlist(id: String, song_ids: Vec<String>) -> Result<LibrarySnapshot, CoreError> { library::reorder_playlist(&id, &song_ids).map_err(failed) }

/// Syncs with desktop Devil Music on the same Wi-Fi from its QR code (`devilmusic://sync?...`): the computer's
/// library joins this one, and this one's liked songs and playlists are added on the computer.
#[uniffi::export]
pub async fn sync_with_desktop(link: String) -> Result<SyncSummary, CoreError> {
    tauri::async_runtime::spawn_blocking(move || desktop_sync::run(&link)).await
        .map_err(|_| CoreError::Failed { message: "The sync did not finish".into() })?.map_err(failed)
}

/// The library as a desktop music profile (JSON, `devil-music-profile` version 3).
#[uniffi::export]
pub fn export_library() -> Result<String, CoreError> { library::export().map_err(failed) }

/// A desktop music profile: `replace` swaps the library for it, otherwise it joins the library.
#[uniffi::export]
pub fn import_library(text: String, replace: bool) -> Result<ImportSummary, CoreError> { library::import(&text, replace).map_err(failed) }

// ---------------------------------------------------------------------------------------------------------------
// Accounts (accounts.rs, youtube_library.rs, spotify_library.rs)

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum AccountService { YouTube, Spotify }

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct AccountStatus { pub youtube: bool, pub spotify: bool }

#[uniffi::export]
pub fn account_status() -> Result<AccountStatus, CoreError> {
    let dir = engine_dir()?;
    Ok(AccountStatus { youtube: accounts::youtube_signed_in(&dir), spotify: accounts::saved_spotify(&dir).is_some() })
}

/// Saves the sign-in from the sign-in web view's cookies. True once they hold one (YouTube: LOGIN_INFO on
/// youtube.com; Spotify: sp_dc on spotify.com); the app calls it after each page load until it answers true.
#[uniffi::export]
pub fn save_sign_in(service: AccountService, cookies: Vec<WebCookie>) -> Result<bool, CoreError> {
    let dir = engine_dir()?;
    let saved = match service {
        AccountService::YouTube => accounts::save_youtube(&dir, &cookies),
        AccountService::Spotify => accounts::save_spotify(&dir, &cookies),
    }.map_err(failed)?;
    if saved && service == AccountService::YouTube { home::forget(&dir); }
    Ok(saved)
}

/// Deletes the saved sign-in and forgets the lists read from that account.
#[uniffi::export]
pub fn sign_out(service: AccountService) -> Result<LibrarySnapshot, CoreError> {
    let dir = engine_dir()?;
    if service == AccountService::YouTube { home::forget(&dir); }
    match service {
        AccountService::YouTube => accounts::youtube_sign_out(&dir).and_then(|_| library::forget_account("youtube")),
        AccountService::Spotify => accounts::spotify_sign_out(&dir).and_then(|_| library::forget_account("spotify")),
    }.map_err(failed)
}

/// Reads the account's liked songs and playlists (one read at a time, nothing written to the account) into the
/// library: its playlists replace the ones read before, liked YouTube songs join Liked songs.
#[uniffi::export]
pub async fn sync_account(service: AccountService) -> Result<LibrarySnapshot, CoreError> {
    let data = match service {
        AccountService::YouTube => youtube_library::music_import_youtube_account(tauri::WebviewWindow::main()).await,
        AccountService::Spotify => spotify_library::music_import_spotify_account(tauri::WebviewWindow::main(), engine()?).await,
    }.map_err(failed)?;
    library::apply_account(&data).map_err(failed)
}

/// The YouTube song for a song known only by title and artists (a Spotify song): one search, the closest length
/// among the first results. Remembered for `key` (the synced song's id) so it is searched once.
#[uniffi::export]
pub async fn match_song(key: String, title: String, artists: Vec<String>, duration_seconds: Option<u32>, language: String) -> Result<Option<MediaItem>, CoreError> {
    let query = format!("{} {}", title, artists.first().cloned().unwrap_or_default()).trim().chars().take(120).collect::<String>();
    let page = search(query, SearchFilter::Songs, language, None).await?;
    let songs: Vec<MediaItem> = page.shelves.into_iter().flat_map(|shelf| shelf.items).filter(|item| item.kind == ItemKind::Song).take(5).collect();
    let best = match duration_seconds {
        Some(length) => songs.iter().min_by_key(|item| item.duration_seconds.map_or(u32::MAX, |found| found.abs_diff(length))).cloned(),
        None => songs.first().cloned(),
    };
    if let Some(found) = &best { let _ = library::remember_match(&key, &found.id); }
    Ok(best)
}

// ---------------------------------------------------------------------------------------------------------------
// Downloads (offline.rs): one song at a time from a queue, under playback's own pace and cooldown.

/// Told about downloads as they move. Called on the core's download thread.
#[uniffi::export(callback_interface)]
pub trait DownloadObserver: Send + Sync {
    fn progress(&self, id: String, received: u64, total: u64);
    /// `error` is None when the song is saved.
    fn finished(&self, id: String, error: Option<String>);
}

static OBSERVER: std::sync::RwLock<Option<Box<dyn DownloadObserver>>> = std::sync::RwLock::new(None);

#[uniffi::export]
pub fn set_download_observer(observer: Box<dyn DownloadObserver>) {
    *OBSERVER.write().unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(observer);
}

fn forward_event(event: &str, payload: Value) {
    let observer = OBSERVER.read().unwrap_or_else(|poisoned| poisoned.into_inner());
    let Some(observer) = observer.as_ref() else { return };
    let id = payload["id"].as_str().unwrap_or_default().to_owned();
    match event {
        "mobile-offline-progress" => observer.progress(id, payload["received"].as_u64().unwrap_or(0), payload["total"].as_u64().unwrap_or(0)),
        "mobile-offline-done" => observer.finished(id, payload["error"].as_str().map(str::to_owned)),
        _ => {}
    }
}

/// Queues a song for saving on the phone. False when it is already saved, downloading or waiting.
#[uniffi::export]
pub async fn download(item: MediaItem) -> Result<bool, CoreError> {
    let album = None;
    let duration = item.duration_seconds.map(f64::from);
    let artwork = (!item.artwork_url.is_empty()).then(|| artwork_url(item.artwork_url.clone(), 544));
    offline::mobile_offline_save(item.id, item.title, None, Some(item.artists), album, artwork, duration, engine()?, tauri::AppHandle).await.map_err(failed)
}

/// Stops a waiting or downloading song, or deletes a saved one.
#[uniffi::export]
pub async fn remove_download(id: String) -> Result<bool, CoreError> {
    offline::mobile_offline_remove(id, engine()?).await.map_err(failed)
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct DownloadedSong {
    pub item: MediaItem,
    /// The saved file's real length, read from its own MP4 index (AVPlayer misreads it).
    pub duration_ms: Option<u64>,
    pub size_bytes: u64,
    /// Unix seconds.
    pub added: u64,
    /// The saved m4a, for AVPlayer.
    pub file_path: String,
    /// The saved cover, when one was saved.
    pub cover_path: Option<String>,
}

/// Every saved song, newest first.
#[uniffi::export]
pub async fn downloads() -> Result<Vec<DownloadedSong>, CoreError> {
    let state = engine()?;
    let folder = state.dir.join("offline");
    let rows = offline::mobile_offline_list(state).await.map_err(failed)?;
    Ok(rows.iter().filter_map(|row| {
        let id = row["id"].as_str()?.to_owned();
        let artists: Vec<String> = row["artists"].as_array().into_iter().flatten().filter_map(Value::as_str).map(str::to_owned).collect();
        let cover = folder.join(format!("{id}.jpg"));
        let file = folder.join(format!("{id}.m4a"));
        let duration_ms = saved_length(&file).or_else(|| row["duration"].as_u64().map(|seconds| seconds * 1000));
        Some(DownloadedSong {
            duration_ms,
            item: MediaItem {
                id: id.clone(), kind: ItemKind::Song, title: row["title"].as_str().unwrap_or_default().to_owned(), subtitle: artists.join(", "),
                artists, artwork_url: row["artwork"].as_str().unwrap_or_default().to_owned(),
                duration_seconds: row["duration"].as_u64().and_then(|value| u32::try_from(value).ok()), video_id: None,
            },
            size_bytes: row["size"].as_u64().unwrap_or(0),
            added: row["added"].as_u64().unwrap_or(0),
            file_path: file.to_string_lossy().into_owned(),
            cover_path: cover.is_file().then(|| cover.to_string_lossy().into_owned()),
        })
    }).collect())
}

/// The lengths of saved files, read once per file.
fn saved_length(file: &std::path::Path) -> Option<u64> {
    static LENGTHS: std::sync::Mutex<Option<std::collections::HashMap<PathBuf, (u64, Option<u64>)>>> = std::sync::Mutex::new(None);
    let size = std::fs::metadata(file).ok()?.len();
    let mut lengths = LENGTHS.lock().unwrap_or_else(|p| p.into_inner());
    let map = lengths.get_or_insert_with(Default::default);
    if let Some((known, length)) = map.get(file) { if *known == size { return *length; } }
    let length = mp4::file_duration_ms(file);
    map.insert(file.to_owned(), (size, length));
    length
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum DownloadPhase { Queued, Downloading, Saved }

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct DownloadState { pub id: String, pub phase: DownloadPhase, pub received: u64, pub total: u64 }

/// The state of each asked song that is saved, downloading or waiting (songs not listed are not saved).
#[uniffi::export]
pub async fn download_states(ids: Vec<String>) -> Result<Vec<DownloadState>, CoreError> {
    let value = offline::mobile_offline_status(ids, engine()?).await.map_err(failed)?;
    Ok(value.as_object().into_iter().flatten().filter_map(|(id, state)| {
        let phase = match state["state"].as_str()? { "saved" => DownloadPhase::Saved, "downloading" => DownloadPhase::Downloading, "queued" => DownloadPhase::Queued, _ => return None };
        Some(DownloadState { id: id.clone(), phase, received: state["received"].as_u64().unwrap_or(0), total: state["total"].as_u64().unwrap_or(0) })
    }).collect())
}

/// The saved file of a song, or None when it is not saved (then it streams).
#[uniffi::export]
pub async fn offline_file(id: String) -> Result<Option<String>, CoreError> {
    offline::music_offline_source(id, engine()?, tauri::AppHandle).await.map_err(failed)
}

/// The folder saved songs live in, for the app to keep it out of iCloud backups.
#[uniffi::export]
pub fn offline_folder() -> Result<String, CoreError> {
    let folder = engine_dir()?.join("offline");
    let _ = std::fs::create_dir_all(&folder);
    Ok(folder.to_string_lossy().into_owned())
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
        assert_eq!(artwork_url("https://yt3.ggpht.com/abc=s88-c-k".into(), 4000), "https://yt3.ggpht.com/abc=s2048-c-k");
        assert_eq!(artwork_candidates("https://i.ytimg.com/vi/abcdefghijk/sddefault.jpg".into(), 1200),
            ["https://i.ytimg.com/vi/abcdefghijk/maxresdefault.jpg", "https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg", "https://i.ytimg.com/vi/abcdefghijk/sddefault.jpg"]);
        assert_eq!(artwork_candidates("https://lh3.googleusercontent.com/x=w60-h60".into(), 1200), ["https://lh3.googleusercontent.com/x=w1200-h1200", "https://lh3.googleusercontent.com/x=w60-h60"]);
        assert!(artwork_candidates(String::new(), 300).is_empty());
        assert_eq!(artwork_url("https://lh3.googleusercontent.com/plain".into(), 300), "https://lh3.googleusercontent.com/plain");
        assert_eq!(artwork_url("not a url".into(), 300), "not a url");
    }
}

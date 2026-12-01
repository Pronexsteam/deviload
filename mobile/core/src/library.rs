//! The listener's library on the phone: liked songs, playlists, saved albums and artists, and what was played
//! recently. It is kept in `library.json` in the desktop's own music profile format (`src/music-profile.js`,
//! `{"format": "devil-music-profile", "version": 3, "saved": ..., "taste": ...}`), so exporting it is a copy and a
//! desktop profile imports as is. Fields the phone does not use (taste, volume, interest mixes, source bindings,
//! playlist folders and covers) are kept untouched for the round trip.
//!
//! Lists read from the listener's YouTube Music or Spotify account (`youtube_library`, `spotify_library`) are kept
//! apart in `synced.json`, replaced by each sync, because Spotify songs have no YouTube id yet (the desktop
//! profile accepts only playable ids). Liked YouTube songs also join Liked songs.
use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};
use std::{collections::HashSet, fs, path::{Path, PathBuf}, sync::Mutex};

use crate::{ItemKind, MediaItem};

const FILE: &str = "library.json";
const SYNCED_FILE: &str = "synced.json";
const FILE_LIMIT: u64 = 64 * 1024 * 1024;
const RECENT: usize = 80;
const COLLECTIONS: usize = 200;
const INVALID: &str = "Invalid music profile.";

// ---------------------------------------------------------------------------------------------------------------
// The profile format

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
struct Track {
    id: String,
    kind: String,
    title: String,
    #[serde(default)]
    subtitle: String,
    #[serde(default)]
    artists: Vec<String>,
    #[serde(default)]
    image: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    album: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    duration: Option<f64>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
struct PlaylistData {
    id: String,
    name: String,
    #[serde(default)]
    items: Vec<Track>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    description: Option<String>,
    /// pinned, folder, cover: the desktop's, kept as they are.
    #[serde(flatten)]
    rest: Map<String, Value>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
struct Saved {
    #[serde(default)]
    favorites: Vec<Track>,
    #[serde(default)]
    recent: Vec<Track>,
    #[serde(default)]
    playlists: Vec<PlaylistData>,
    #[serde(default)]
    collections: Vec<Track>,
    /// showRegional, publicDiscovery, volume, interestMixes, sourceBindings...: the desktop's, kept as they are.
    #[serde(flatten)]
    rest: Map<String, Value>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
struct Profile { format: String, version: u32, saved: Saved, taste: Value }

fn empty_taste() -> Value { json!({"version": 1, "entries": {}, "hiddenSongs": [], "blockedArtists": [], "mode": "balanced"}) }

impl Default for Profile {
    fn default() -> Self {
        let mut rest = Map::new();
        for (key, value) in [("showRegional", json!(false)), ("publicDiscovery", json!(true)), ("volume", json!(1)), ("interestMixes", json!([])), ("sourceBindings", json!([]))] {
            rest.insert(key.into(), value);
        }
        Profile { format: "devil-music-profile".into(), version: 3, saved: Saved { favorites: vec![], recent: vec![], playlists: vec![], collections: vec![], rest }, taste: empty_taste() }
    }
}

fn clean(value: &str, limit: usize) -> String {
    value.chars().filter(|c| !c.is_control()).collect::<String>().trim().chars().take(limit).collect()
}
fn video_id(id: &str) -> bool { id.len() == 11 && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-') }
fn local_id(id: &str) -> bool { id.strip_prefix("local:").is_some_and(|hash| hash.len() == 64 && hash.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))) }
fn track_id(id: &str) -> bool { video_id(id) || local_id(id) }
fn collection_id(id: &str) -> bool {
    ["MPRE", "UC", "VL"].iter().any(|prefix| id.strip_prefix(prefix).is_some_and(|rest| (1..=156).contains(&rest.len()) && rest.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')))
}
fn playlist_id(id: &str) -> bool { (1..=64).contains(&id.len()) && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-') }

/// The desktop's `metadata`: bounded text, at most four artists, a cover for songs without one.
fn tidy(mut track: Track) -> Track {
    track.title = clean(&track.title, 240);
    track.subtitle = clean(&track.subtitle, 180);
    let mut seen = HashSet::new();
    track.artists = track.artists.iter().map(|name| clean(name, 80)).filter(|name| !name.is_empty() && seen.insert(name.clone())).take(4).collect();
    if track.image.is_empty() && track.kind == "song" && video_id(&track.id) { track.image = format!("https://i.ytimg.com/vi/{}/hqdefault.jpg", track.id); }
    track.duration = track.duration.filter(|seconds| seconds.is_finite() && *seconds > 0.0 && *seconds <= 86400.0);
    track.album = track.album.map(|album| clean(&album, 240)).filter(|album| !album.is_empty() && local_id(&track.id));
    track
}

fn song(track: Track) -> Option<Track> { (track.kind == "song" && track_id(&track.id) && !track.title.trim().is_empty()).then(|| tidy(track)) }
fn collection(track: Track) -> Option<Track> {
    (["album", "artist", "playlist"].contains(&track.kind.as_str()) && collection_id(&track.id) && !track.title.trim().is_empty()).then(|| tidy(track))
}
fn unique(tracks: impl IntoIterator<Item = Track>, limit: usize) -> Vec<Track> {
    let mut seen = HashSet::new();
    tracks.into_iter().filter(|track| seen.insert(track.id.clone())).take(limit).collect()
}

/// A profile read from a file or an import: invalid entries are dropped (the desktop refuses the whole file; on
/// the phone a partly damaged profile still brings the rest over), the format itself must match.
fn sanitize(value: Value) -> Result<Profile, String> {
    if value["format"] != "devil-music-profile" { return Err(INVALID.into()); }
    if ![1, 2, 3].contains(&value["version"].as_u64().unwrap_or(0)) { return Err("This music profile version is not supported.".into()); }
    if !value["saved"].is_object() || !value["taste"].is_object() { return Err(INVALID.into()); }
    let tracks = |field: &Value| -> Vec<Track> {
        field.as_array().into_iter().flatten().filter_map(|item| serde_json::from_value::<Track>(item.clone()).ok()).collect()
    };
    let saved = &value["saved"];
    let mut rest: Map<String, Value> = saved.as_object().cloned().unwrap_or_default();
    for key in ["favorites", "recent", "playlists", "collections"] { rest.remove(key); }
    let mut ids = HashSet::new();
    let playlists = saved["playlists"].as_array().into_iter().flatten().filter_map(|list| {
        let mut data: PlaylistData = serde_json::from_value(list.clone()).ok()?;
        if !playlist_id(&data.id) || !ids.insert(data.id.clone()) || data.name.trim().is_empty() { return None; }
        data.name = clean(&data.name, 160);
        data.description = data.description.map(|text| clean(&text, 600)).filter(|text| !text.is_empty());
        data.items = unique(tracks(&list["items"]).into_iter().filter_map(song), usize::MAX);
        Some(data)
    }).collect();
    Ok(Profile {
        format: "devil-music-profile".into(),
        version: 3,
        saved: Saved {
            favorites: unique(tracks(&saved["favorites"]).into_iter().filter_map(song), usize::MAX),
            recent: unique(tracks(&saved["recent"]).into_iter().filter_map(song), RECENT),
            playlists,
            collections: unique(tracks(&saved["collections"]).into_iter().filter_map(collection), COLLECTIONS),
            rest,
        },
        taste: value["taste"].clone(),
    })
}

// ---------------------------------------------------------------------------------------------------------------
// Synced account lists

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
struct SyncedData { lists: Vec<SyncedListData> }

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
struct SyncedListData { id: String, source: String, name: String, items: Vec<SyncedTrack> }

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
struct SyncedTrack {
    /// "youtube:<id>" or "spotify:track:<id>": the account's own key.
    key: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    video_id: Option<String>,
    title: String,
    #[serde(default)]
    artists: Vec<String>,
    #[serde(default)]
    album: String,
    #[serde(default)]
    image: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    duration: Option<u32>,
}

/// One account read (`{"source", "entries": [...], "playlists": [{"name", "keys"}]}`, the desktop import shape)
/// as synced lists, and the liked songs that have a YouTube id.
fn account_lists(data: &Value) -> Result<(String, Vec<SyncedListData>, Vec<Track>), String> {
    let source = data["source"].as_str().filter(|source| ["youtube", "spotify"].contains(source)).ok_or("Unexpected account library")?.to_owned();
    let mut tracks = std::collections::HashMap::new();
    let mut liked = Vec::new();
    for entry in data["entries"].as_array().into_iter().flatten() {
        let Some(key) = entry["key"].as_str().filter(|key| !key.is_empty() && key.len() <= 200) else { continue };
        let title = clean(entry["title"].as_str().unwrap_or(""), 300);
        if title.is_empty() { continue; }
        let video = entry["videoId"].as_str().filter(|id| video_id(id)).map(str::to_owned);
        let artists: Vec<String> = entry["artists"].as_array().into_iter().flatten().filter_map(Value::as_str).map(|name| clean(name, 150)).filter(|name| !name.is_empty()).take(10).collect();
        let image = entry["image"].as_str().unwrap_or("").to_owned();
        let duration = entry["durationMs"].as_f64().filter(|ms| ms.is_finite() && *ms > 0.0 && *ms < 86_400_000.0).map(|ms| (ms / 1000.0).round() as u32)
            .or_else(|| entry["duration"].as_f64().filter(|s| s.is_finite() && *s > 0.0 && *s < 86_400.0).map(|s| s.round() as u32));
        let track = SyncedTrack { key: key.to_owned(), video_id: video.clone(), title: title.clone(), artists: artists.clone(), album: clean(entry["album"].as_str().unwrap_or(""), 300), image: image.clone(), duration };
        if entry["liked"] == true {
            if let Some(id) = &video {
                liked.push(tidy(Track { id: id.clone(), kind: "song".into(), title, subtitle: artists.join(", "), artists, image, album: None, duration: duration.map(f64::from) }));
            }
        }
        tracks.insert(key.to_owned(), track);
    }
    let mut lists = Vec::new();
    for (position, group) in data["playlists"].as_array().into_iter().flatten().enumerate() {
        let name = clean(group["name"].as_str().unwrap_or(""), 160);
        // YouTube's likes join Liked songs instead of making a second list of them.
        if name.is_empty() || (source == "youtube" && position == 0 && name == "Liked music") { continue; }
        let mut seen = HashSet::new();
        let items: Vec<SyncedTrack> = group["keys"].as_array().into_iter().flatten().filter_map(Value::as_str)
            .filter(|key| seen.insert(key.to_string())).filter_map(|key| tracks.get(key).cloned()).collect();
        if !items.is_empty() { lists.push(SyncedListData { id: format!("{source}-{position}"), source: source.clone(), name, items }); }
    }
    Ok((source, lists, liked))
}

// ---------------------------------------------------------------------------------------------------------------
// The store

struct Store { dir: PathBuf, profile: Profile, synced: SyncedData }
static STORE: Mutex<Option<Store>> = Mutex::new(None);

fn read_json(path: &Path) -> Option<Value> {
    let meta = fs::metadata(path).ok()?;
    if meta.len() > FILE_LIMIT { return None; }
    serde_json::from_slice(&fs::read(path).ok()?).ok()
}

fn write_json(path: &Path, value: &impl Serialize) -> Result<(), String> {
    let text = serde_json::to_vec(value).map_err(|_| "Could not save the library")?;
    let temporary = path.with_extension("json.tmp");
    let written = fs::write(&temporary, text).and_then(|_| fs::rename(&temporary, path));
    if written.is_err() { let _ = fs::remove_file(&temporary); }
    written.map_err(|error| format!("Could not save the library: {error}"))
}

/// Loads the library from `dir` (a damaged file is kept aside as `library.json.damaged`, never overwritten silently).
pub(crate) fn open(dir: &Path) {
    let path = dir.join(FILE);
    let profile = match read_json(&path).map(sanitize) {
        Some(Ok(profile)) => profile,
        Some(Err(_)) => { let _ = fs::rename(&path, dir.join("library.json.damaged")); Profile::default() }
        None => {
            if path.exists() { let _ = fs::rename(&path, dir.join("library.json.damaged")); }
            Profile::default()
        }
    };
    let synced = read_json(&dir.join(SYNCED_FILE)).and_then(|value| serde_json::from_value(value).ok()).unwrap_or_default();
    *STORE.lock().unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(Store { dir: dir.to_owned(), profile, synced });
}

fn with_store<T>(change: impl FnOnce(&mut Store) -> Result<T, String>) -> Result<T, String> {
    let mut guard = STORE.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
    let store = guard.as_mut().ok_or("Devil Music is still starting")?;
    change(store)
}

fn save(store: &Store) -> Result<(), String> { write_json(&store.dir.join(FILE), &store.profile) }
fn save_synced(store: &Store) -> Result<(), String> { write_json(&store.dir.join(SYNCED_FILE), &store.synced) }

// ---------------------------------------------------------------------------------------------------------------
// Records for Swift

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct Playlist {
    pub id: String,
    pub name: String,
    pub description: Option<String>,
    pub items: Vec<MediaItem>,
    /// Pinned to the top of the library and the home (the desktop's `pinned`).
    pub pinned: bool,
    /// The folder it is filed in (the desktop's `folder`, free text), None outside any folder.
    pub folder: Option<String>,
}

/// A list read from the listener's YouTube Music or Spotify account. Spotify songs have an id starting with
/// "spotify:" until they are matched to a YouTube song (`match_song`).
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct SyncedList {
    pub id: String,
    /// "youtube" or "spotify".
    pub source: String,
    pub name: String,
    pub items: Vec<MediaItem>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct LibrarySnapshot {
    /// Newest first.
    pub liked: Vec<MediaItem>,
    pub playlists: Vec<Playlist>,
    /// Saved albums, artists and playlists of the catalog.
    pub collections: Vec<MediaItem>,
    /// Recently played songs, newest first.
    pub recent: Vec<MediaItem>,
    pub synced: Vec<SyncedList>,
}

fn kind_name(kind: ItemKind) -> &'static str {
    match kind {
        ItemKind::Song => "song",
        ItemKind::Album => "album",
        ItemKind::Artist => "artist",
        ItemKind::Playlist => "playlist",
        ItemKind::Mix => "mix",
        ItemKind::Category => "category",
        ItemKind::Unknown => "",
    }
}

fn item_of(track: &Track) -> MediaItem {
    MediaItem {
        id: track.id.clone(),
        kind: ItemKind::parse(&track.kind),
        title: track.title.clone(),
        subtitle: if track.subtitle.is_empty() { track.artists.join(", ") } else { track.subtitle.clone() },
        artists: track.artists.clone(),
        artwork_url: track.image.clone(),
        duration_seconds: track.duration.map(|seconds| seconds.round() as u32),
        video_id: None,
    }
}

fn track_of(item: &MediaItem) -> Track {
    Track {
        id: item.id.clone(),
        kind: kind_name(item.kind).into(),
        title: item.title.clone(),
        subtitle: item.subtitle.clone(),
        artists: item.artists.clone(),
        image: item.artwork_url.clone(),
        album: None,
        duration: item.duration_seconds.map(f64::from),
    }
}

fn synced_item(track: &SyncedTrack) -> MediaItem {
    MediaItem {
        id: track.video_id.clone().unwrap_or_else(|| track.key.clone()),
        kind: ItemKind::Song,
        title: track.title.clone(),
        subtitle: track.artists.join(", "),
        artists: track.artists.clone(),
        artwork_url: track.image.clone(),
        duration_seconds: track.duration,
        video_id: None,
    }
}

fn snapshot(store: &Store) -> LibrarySnapshot {
    let saved = &store.profile.saved;
    LibrarySnapshot {
        liked: saved.favorites.iter().map(item_of).collect(),
        playlists: saved.playlists.iter().map(|list| Playlist {
            id: list.id.clone(), name: list.name.clone(), description: list.description.clone(), items: list.items.iter().map(item_of).collect(),
            pinned: list.rest.get("pinned").and_then(Value::as_bool) == Some(true),
            folder: list.rest.get("folder").and_then(Value::as_str).map(folder_name).filter(|name| !name.is_empty()),
        }).collect(),
        collections: saved.collections.iter().map(item_of).collect(),
        recent: saved.recent.iter().map(item_of).collect(),
        synced: store.synced.lists.iter().map(|list| SyncedList { id: list.id.clone(), source: list.source.clone(), name: list.name.clone(), items: list.items.iter().map(synced_item).collect() }).collect(),
    }
}

fn checked_song(item: &MediaItem) -> Result<Track, String> { song(track_of(item)).ok_or_else(|| "Only songs can be added here.".into()) }

fn new_playlist_id(existing: &[PlaylistData]) -> String {
    use rand::Rng;
    const ALPHABET: &[u8] = b"abcdefghijklmnopqrstuvwxyz0123456789";
    loop {
        let mut rng = rand::rng();
        let id: String = (0..12).map(|_| ALPHABET[rng.random_range(0..ALPHABET.len())] as char).collect();
        let id = format!("ios-{id}");
        if !existing.iter().any(|list| list.id == id) { return id; }
    }
}

// ---------------------------------------------------------------------------------------------------------------
// Operations (each saves the file and answers the new snapshot)

pub(crate) fn current() -> Result<LibrarySnapshot, String> { with_store(|store| Ok(snapshot(store))) }

fn change(edit: impl FnOnce(&mut Profile) -> Result<(), String>) -> Result<LibrarySnapshot, String> {
    with_store(|store| {
        let before = store.profile.clone();
        edit(&mut store.profile)?;
        if store.profile != before {
            if let Err(error) = save(store) { store.profile = before; return Err(error); }
        }
        Ok(snapshot(store))
    })
}

pub(crate) fn set_liked(item: &MediaItem, liked: bool) -> Result<LibrarySnapshot, String> {
    let track = checked_song(item)?;
    change(|profile| {
        let favorites = &mut profile.saved.favorites;
        let present = favorites.iter().any(|old| old.id == track.id);
        if !liked { favorites.retain(|old| old.id != track.id); } else if !present { favorites.insert(0, track); }
        Ok(())
    })
}

pub(crate) fn set_saved(item: &MediaItem, saved: bool) -> Result<LibrarySnapshot, String> {
    let track = collection(track_of(item)).ok_or("Only albums, artists and playlists can be saved here.")?;
    change(|profile| {
        let collections = &mut profile.saved.collections;
        let present = collections.iter().any(|old| old.id == track.id);
        if !saved {
            collections.retain(|old| old.id != track.id);
        } else if !present {
            if collections.len() >= COLLECTIONS { return Err("Your library holds up to 200 albums, artists and playlists.".into()); }
            collections.insert(0, track);
        }
        Ok(())
    })
}

pub(crate) fn note_played(item: &MediaItem) -> Result<LibrarySnapshot, String> {
    let track = checked_song(item)?;
    change(|profile| {
        let recent = &mut profile.saved.recent;
        recent.retain(|old| old.id != track.id);
        recent.insert(0, track);
        recent.truncate(RECENT);
        Ok(())
    })
}

pub(crate) fn clear_recent() -> Result<LibrarySnapshot, String> { change(|profile| { profile.saved.recent.clear(); Ok(()) }) }

// ---------------------------------------------------------------------------------------------------------------
// Listening (the desktop's taste entries, `src/music-taste.js` recordListening, without its session bookkeeping)

const TASTE_ENTRIES: usize = 1000;
const REPEAT_WINDOW_MS: f64 = 10.0 * 60_000.0;
const HALF_LIFE_DAYS: f64 = 30.0;
const DAY_MS: f64 = 86_400_000.0;

fn now_ms() -> f64 { std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_millis() as f64).unwrap_or(0.0) }
fn finite(value: &Value) -> f64 { value.as_f64().filter(|v| v.is_finite()).unwrap_or(0.0) }

/// Records how long a song was listened to when it ends or the listener moves on. As on the desktop: under two
/// seconds says nothing; most of the song, or 30 seconds, is a play that raises the song's score; skipping in the
/// first seconds lowers it. A second listen within ten minutes changes nothing.
pub(crate) fn note_listened(item: &MediaItem, seconds: f64, duration: f64, skipped: bool) -> Result<(), String> {
    let track = checked_song(item)?;
    if !seconds.is_finite() || seconds < 2.0 { return Ok(()); }
    let duration = if duration.is_finite() && duration > 0.0 { duration } else { 0.0 };
    let ratio = if duration > 0.0 { (seconds / duration).min(1.0) } else { 0.0 };
    let early_skip = skipped && seconds < 20.0 && (duration == 0.0 || ratio < 0.2);
    let qualified = seconds >= 30.0 || ratio >= 0.8;
    let reward = if early_skip { -2.5 } else if ratio >= 0.8 { 2.5 } else if seconds >= 30.0 { 1.0 } else { 0.0 };
    let now = now_ms();
    change(|profile| {
        if !profile.taste.is_object() { profile.taste = empty_taste(); }
        if !profile.taste["entries"].is_object() { profile.taste["entries"] = json!({}); }
        let entries = profile.taste["entries"].as_object_mut().expect("entries is an object");
        let old = entries.get(&track.id).cloned().unwrap_or(Value::Null);
        let (old_score, old_at, old_last, old_plays) = (finite(&old["score"]).clamp(-8.0, 8.0), finite(&old["at"]), finite(&old["lastPlayed"]), finite(&old["plays"]));
        let old_qualified = old_plays > 0.0 || old_score >= 1.0;
        let repeat = !old.is_null() && (old_qualified || old_score < 0.0) && now - old_last < REPEAT_WINDOW_MS;
        let decay = if old.is_null() { 0.0 } else { (-std::f64::consts::LN_2 * ((now - old_at).max(0.0) / DAY_MS) / HALF_LIFE_DAYS).exp() };
        let score = (old_score * decay + if repeat { 0.0 } else { reward }).clamp(-8.0, 8.0);
        let last_played = if old_qualified && !qualified && !early_skip { old_last } else { now };
        let plays = (old_plays + if qualified && !repeat { 1.0 } else { 0.0 }).min(10_000.0);
        let item = serde_json::to_value(&track).map_err(|_| "Could not save the library")?;
        entries.insert(track.id.clone(), json!({"item": item, "score": score, "at": now, "lastPlayed": last_played, "plays": plays}));
        if entries.len() > TASTE_ENTRIES {
            let mut by_age: Vec<(String, f64)> = entries.iter().map(|(id, entry)| (id.clone(), finite(&entry["at"]))).collect();
            by_age.sort_by(|a, b| b.1.total_cmp(&a.1));
            for (id, _) in by_age.into_iter().skip(TASTE_ENTRIES) { entries.remove(&id); }
        }
        Ok(())
    })?;
    Ok(())
}

/// One song the listener has heard, with the desktop's taste numbers.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Heard { pub item: MediaItem, pub score: f64, pub last_played_ms: f64, pub plays: f64 }

/// What the home's own shelves are made from.
#[derive(Clone, Debug, Default, PartialEq)]
pub(crate) struct Listening { pub heard: Vec<Heard>, pub favorites: Vec<MediaItem>, pub collections: Vec<MediaItem>, pub recent: Vec<MediaItem> }

pub(crate) fn listening() -> Listening {
    with_store(|store| {
        let saved = &store.profile.saved;
        let heard = store.profile.taste["entries"].as_object().into_iter().flatten().filter_map(|(_, entry)| {
            let track = serde_json::from_value::<Track>(entry["item"].clone()).ok().and_then(song)?;
            Some(Heard { item: item_of(&track), score: finite(&entry["score"]).clamp(-8.0, 8.0), last_played_ms: finite(&entry["lastPlayed"]), plays: finite(&entry["plays"]) })
        }).collect();
        Ok(Listening { heard, favorites: saved.favorites.iter().map(item_of).collect(), collections: saved.collections.iter().map(item_of).collect(), recent: saved.recent.iter().map(item_of).collect() })
    }).unwrap_or_default()
}

pub(crate) fn create_playlist(name: &str, items: &[MediaItem]) -> Result<(String, LibrarySnapshot), String> {
    let name = clean(name, 160);
    if name.is_empty() { return Err("Give the playlist a name.".into()); }
    let tracks = unique(items.iter().filter_map(|item| checked_song(item).ok()), usize::MAX);
    let mut created = String::new();
    let snapshot = change(|profile| {
        created = new_playlist_id(&profile.saved.playlists);
        profile.saved.playlists.insert(0, PlaylistData { id: created.clone(), name, items: tracks, description: None, rest: Map::new() });
        Ok(())
    })?;
    Ok((created, snapshot))
}

fn playlist<'a>(profile: &'a mut Profile, id: &str) -> Result<&'a mut PlaylistData, String> {
    profile.saved.playlists.iter_mut().find(|list| list.id == id).ok_or_else(|| "This playlist no longer exists.".into())
}

pub(crate) fn rename_playlist(id: &str, name: &str) -> Result<LibrarySnapshot, String> {
    let name = clean(name, 160);
    if name.is_empty() { return Err("Give the playlist a name.".into()); }
    change(|profile| { playlist(profile, id)?.name = name; Ok(()) })
}

/// Desktop `folderName`: spacing collapsed and trimmed, at most 48 characters, so spacing never splits a folder.
pub(crate) fn folder_name(value: &str) -> String {
    value.split_whitespace().collect::<Vec<_>>().join(" ").chars().take(48).collect()
}

/// Pins a playlist to the top of the library and the home, or unpins it (desktop `pinned`, kept only when true).
pub(crate) fn set_playlist_pinned(id: &str, pinned: bool) -> Result<LibrarySnapshot, String> {
    change(|profile| {
        let list = playlist(profile, id)?;
        if pinned { list.rest.insert("pinned".into(), Value::Bool(true)); } else { list.rest.remove("pinned"); }
        Ok(())
    })
}

/// Files a playlist in a folder (None or an empty name takes it out of any folder).
pub(crate) fn set_playlist_folder(id: &str, folder: Option<&str>) -> Result<LibrarySnapshot, String> {
    let name = folder.map(folder_name).filter(|name| !name.is_empty());
    change(|profile| {
        let list = playlist(profile, id)?;
        match name { Some(name) => { list.rest.insert("folder".into(), Value::String(name)); } None => { list.rest.remove("folder"); } }
        Ok(())
    })
}

/// Renames a folder (its playlists follow); an empty name dissolves it, its playlists stay outside any folder.
/// Folders match without regard to case, as on the desktop.
pub(crate) fn rename_folder(old: &str, new: &str) -> Result<LibrarySnapshot, String> {
    let key = folder_name(old).to_lowercase();
    let next = folder_name(new);
    change(|profile| {
        for list in &mut profile.saved.playlists {
            let inside = list.rest.get("folder").and_then(Value::as_str).is_some_and(|name| folder_name(name).to_lowercase() == key);
            if !inside { continue; }
            if next.is_empty() { list.rest.remove("folder"); } else { list.rest.insert("folder".into(), Value::String(next.clone())); }
        }
        Ok(())
    })
}

/// The playlists in this order (ids not named keep their order at the end): the order the library shows.
pub(crate) fn reorder_playlists(ids: &[String]) -> Result<LibrarySnapshot, String> {
    change(|profile| {
        let mut rest = std::mem::take(&mut profile.saved.playlists);
        let mut ordered = Vec::with_capacity(rest.len());
        for id in ids {
            if let Some(at) = rest.iter().position(|list| &list.id == id) { ordered.push(rest.remove(at)); }
        }
        ordered.extend(rest);
        profile.saved.playlists = ordered;
        Ok(())
    })
}

pub(crate) fn delete_playlist(id: &str) -> Result<LibrarySnapshot, String> {
    change(|profile| { profile.saved.playlists.retain(|list| list.id != id); Ok(()) })
}

/// Adds songs at the end; songs already in the playlist stay where they are.
pub(crate) fn add_to_playlist(id: &str, items: &[MediaItem]) -> Result<LibrarySnapshot, String> {
    let tracks: Vec<Track> = items.iter().filter_map(|item| checked_song(item).ok()).collect();
    change(|profile| {
        let list = playlist(profile, id)?;
        for track in tracks { if !list.items.iter().any(|old| old.id == track.id) { list.items.push(track); } }
        Ok(())
    })
}

pub(crate) fn remove_from_playlist(id: &str, song_id: &str) -> Result<LibrarySnapshot, String> {
    change(|profile| { playlist(profile, id)?.items.retain(|old| old.id != song_id); Ok(()) })
}

/// Puts the playlist's songs in the order of `song_ids`; songs not named keep their relative order at the end.
pub(crate) fn reorder_playlist(id: &str, song_ids: &[String]) -> Result<LibrarySnapshot, String> {
    change(|profile| {
        let list = playlist(profile, id)?;
        let mut rest = std::mem::take(&mut list.items);
        let mut ordered = Vec::with_capacity(rest.len());
        for song_id in song_ids {
            if let Some(at) = rest.iter().position(|track| &track.id == song_id) { ordered.push(rest.remove(at)); }
        }
        ordered.extend(rest);
        list.items = ordered;
        Ok(())
    })
}

/// The library as a desktop music profile (version 3).
pub(crate) fn export() -> Result<String, String> {
    with_store(|store| serde_json::to_string(&store.profile).map_err(|_| "Could not export the library".into()))
}

/// The liked songs and playlists as a `devil-music-collection` (version 1), which desktop Devil Music adds to its
/// library without replacing anything (`src/music-collection-transfer.js`). Only YouTube songs travel: the
/// collection format takes no other ids.
pub(crate) fn collection_document() -> Result<String, String> {
    with_store(|store| {
        let saved = &store.profile.saved;
        let songs = |tracks: &[Track]| -> Vec<Value> { tracks.iter().filter(|track| video_id(&track.id)).filter_map(|track| serde_json::to_value(track).ok()).collect() };
        let playlists: Vec<Value> = saved.playlists.iter().map(|list| json!({"id": list.id, "name": list.name, "items": songs(&list.items)})).collect();
        Ok(json!({"format": "devil-music-collection", "version": 1, "favorites": songs(&saved.favorites), "playlists": playlists}).to_string())
    })
}

/// What an import brought.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct ImportSummary { pub liked: u32, pub playlists: u32, pub collections: u32, pub snapshot: LibrarySnapshot }

/// A desktop music profile. `replace` swaps the whole library for it; otherwise its likes, playlists and saved
/// albums join the library (a playlist with the same id is replaced by the imported one).
pub(crate) fn import(text: &str, replace: bool) -> Result<ImportSummary, String> {
    if text.len() as u64 > FILE_LIMIT { return Err(INVALID.into()); }
    let value: Value = serde_json::from_str(text).map_err(|_| INVALID)?;
    let imported = sanitize(value)?;
    let counts = (imported.saved.favorites.len() as u32, imported.saved.playlists.len() as u32, imported.saved.collections.len() as u32);
    let snapshot = change(|profile| {
        if replace { *profile = imported; return Ok(()); }
        let saved = &mut profile.saved;
        let favorites = std::mem::take(&mut saved.favorites);
        saved.favorites = unique(favorites.into_iter().chain(imported.saved.favorites), usize::MAX);
        let recent = std::mem::take(&mut saved.recent);
        saved.recent = unique(recent.into_iter().chain(imported.saved.recent), RECENT);
        let collections = std::mem::take(&mut saved.collections);
        saved.collections = unique(collections.into_iter().chain(imported.saved.collections), COLLECTIONS);
        for list in imported.saved.playlists {
            match saved.playlists.iter_mut().find(|old| old.id == list.id) {
                Some(old) => *old = list,
                None => saved.playlists.push(list),
            }
        }
        let taste_empty = profile.taste["entries"].as_object().is_none_or(|entries| entries.is_empty());
        if taste_empty { profile.taste = imported.taste; }
        Ok(())
    })?;
    Ok(ImportSummary { liked: counts.0, playlists: counts.1, collections: counts.2, snapshot })
}

/// Applies one account read: its lists replace the earlier lists of that account, its liked YouTube songs join
/// Liked songs (newest first, nothing removed).
pub(crate) fn apply_account(data: &Value) -> Result<LibrarySnapshot, String> {
    let (source, lists, liked) = account_lists(data)?;
    with_store(|store| {
        let before = (store.profile.clone(), store.synced.clone());
        store.synced.lists.retain(|list| list.source != source);
        store.synced.lists.extend(lists);
        let favorites = &mut store.profile.saved.favorites;
        let known: HashSet<String> = favorites.iter().map(|track| track.id.clone()).collect();
        let fresh: Vec<Track> = liked.into_iter().filter(|track| !known.contains(&track.id)).collect();
        favorites.splice(0..0, fresh);
        if let Err(error) = save(store).and_then(|_| save_synced(store)) {
            (store.profile, store.synced) = before;
            return Err(error);
        }
        Ok(snapshot(store))
    })
}

/// Forgets the lists read from one account (after signing out).
pub(crate) fn forget_account(source: &str) -> Result<LibrarySnapshot, String> {
    with_store(|store| {
        store.synced.lists.retain(|list| list.source != source);
        save_synced(store)?;
        Ok(snapshot(store))
    })
}

/// Remembers the YouTube song found for a Spotify one, so it is matched only once.
pub(crate) fn remember_match(key: &str, video: &str) -> Result<(), String> {
    if !video_id(video) { return Ok(()); }
    with_store(|store| {
        let mut changed = false;
        for track in store.synced.lists.iter_mut().flat_map(|list| list.items.iter_mut()).filter(|track| track.key == key) {
            track.video_id = Some(video.to_owned());
            changed = true;
        }
        if changed { save_synced(store)?; }
        Ok(())
    })
}

#[cfg(test)]
pub(crate) fn reset_for_tests(dir: &Path) { open(dir); }

/// The library store is one per process: tests elsewhere that use it take this lock too.
#[cfg(test)]
pub(crate) fn tests_serial() -> std::sync::MutexGuard<'static, ()> { tests::SERIAL.lock().unwrap_or_else(|p| p.into_inner()) }

#[cfg(test)]
mod tests {
    use super::*;

    // The store is one per process; the tests that use it run one after another under this lock.
    pub(crate) static SERIAL: Mutex<()> = Mutex::new(());

    fn item(id: &str, kind: ItemKind, title: &str) -> MediaItem {
        MediaItem { id: id.into(), kind, title: title.into(), subtitle: "Artist".into(), artists: vec!["Artist".into()], artwork_url: String::new(), duration_seconds: Some(200), video_id: None }
    }

    const DESKTOP: &str = r#"{"format":"devil-music-profile","version":3,
      "saved":{"favorites":[{"id":"abcdefghijk","kind":"song","title":"Liked","subtitle":"A","artists":["A"],"image":"","duration":201.5},
                            {"id":"bad","kind":"song","title":"Bad id"},
                            {"id":"local:0000000000000000000000000000000000000000000000000000000000000000","kind":"song","title":"Local","album":"Disc"}],
               "recent":[],"playlists":[{"id":"p1","name":" Road ","items":[{"id":"zyxwvutsrq_","kind":"song","title":"Song"}],"pinned":true,"folder":"Trips"},
                                        {"id":"p1","name":"Duplicate","items":[]},{"id":"bad id!","name":"x","items":[]}],
               "collections":[{"id":"MPREb_abc","kind":"album","title":"Album","subtitle":"","artists":[],"image":""},{"id":"XX","kind":"album","title":"No"}],
               "showRegional":false,"publicDiscovery":true,"volume":0.5,"interestMixes":[],"sourceBindings":[]},
      "taste":{"version":1,"entries":{"x":{"score":1}},"hiddenSongs":[],"blockedArtists":[],"mode":"familiar"}}"#;

    #[test]
    fn a_desktop_profile_is_read_with_invalid_entries_dropped_and_desktop_fields_kept() {
        let profile = sanitize(serde_json::from_str(DESKTOP).unwrap()).unwrap();
        assert_eq!(profile.saved.favorites.len(), 2);
        assert_eq!(profile.saved.favorites[0].image, "https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg");
        assert_eq!(profile.saved.favorites[1].album.as_deref(), Some("Disc"));
        assert_eq!(profile.saved.playlists.len(), 1);
        assert_eq!(profile.saved.playlists[0].name, "Road");
        assert_eq!(profile.saved.playlists[0].rest["folder"], "Trips");
        assert_eq!(profile.saved.collections.len(), 1);
        assert_eq!(profile.saved.rest["volume"], 0.5);
        assert_eq!(profile.taste["mode"], "familiar");
        // The export is the same format with the same fields.
        let exported: Value = serde_json::to_value(&profile).unwrap();
        assert_eq!(exported["format"], "devil-music-profile");
        assert_eq!(exported["version"], 3);
        assert_eq!(exported["saved"]["playlists"][0]["pinned"], true);
        assert_eq!(exported["saved"]["favorites"][0]["duration"], 201.5);
        assert!(exported["saved"]["favorites"][0].get("album").is_none());
        assert_eq!(sanitize(exported).unwrap(), profile);
        assert!(sanitize(json!({"format": "other", "version": 3, "saved": {}, "taste": {}})).is_err());
        assert!(sanitize(json!({"format": "devil-music-profile", "version": 9, "saved": {}, "taste": {}})).is_err());
    }

    #[test]
    fn pins_and_folders_use_the_desktop_fields() {
        let _serial = tests_serial();
        let dir = tempfile::tempdir().unwrap();
        reset_for_tests(dir.path());
        let song = item("abcdefghijk", ItemKind::Song, "Song");
        let (first, _) = create_playlist("First", &[song.clone()]).unwrap();
        let (second, _) = create_playlist("Second", &[]).unwrap();
        let snapshot = set_playlist_pinned(&first, true).unwrap();
        assert!(snapshot.playlists.iter().find(|list| list.id == first).unwrap().pinned);
        let snapshot = set_playlist_folder(&second, Some("  Road   trips ")).unwrap();
        assert_eq!(snapshot.playlists.iter().find(|list| list.id == second).unwrap().folder.as_deref(), Some("Road trips"));
        set_playlist_folder(&first, Some("road trips")).unwrap();
        let snapshot = rename_folder("ROAD TRIPS", "Travel").unwrap();
        assert!(snapshot.playlists.iter().all(|list| list.folder.as_deref() == Some("Travel")));
        let snapshot = reorder_playlists(&[first.clone()]).unwrap();
        assert_eq!(snapshot.playlists[0].id, first);
        let file: Value = serde_json::from_slice(&std::fs::read(dir.path().join(FILE)).unwrap()).unwrap();
        let saved = file["saved"]["playlists"].as_array().unwrap();
        assert_eq!(saved[0]["pinned"], true);
        assert_eq!(saved[0]["folder"], "Travel");
        let snapshot = set_playlist_pinned(&first, false).unwrap();
        assert!(!snapshot.playlists[0].pinned);
        let snapshot = rename_folder("travel", "").unwrap();
        assert!(snapshot.playlists.iter().all(|list| list.folder.is_none()));
        let file: Value = serde_json::from_slice(&std::fs::read(dir.path().join(FILE)).unwrap()).unwrap();
        assert!(file["saved"]["playlists"][0].get("pinned").is_none() && file["saved"]["playlists"][0].get("folder").is_none());
    }

    #[test]
    fn library_operations_save_and_answer_the_new_snapshot() {
        let _serial = SERIAL.lock().unwrap_or_else(|p| p.into_inner());
        let dir = tempfile::tempdir().unwrap();
        reset_for_tests(dir.path());
        let song = item("abcdefghijk", ItemKind::Song, "Song");
        let other = item("zyxwvutsrq_", ItemKind::Song, "Other");
        assert_eq!(set_liked(&song, true).unwrap().liked.len(), 1);
        assert_eq!(set_liked(&song, true).unwrap().liked.len(), 1);
        assert!(set_liked(&item("MPREb_x", ItemKind::Album, "Album"), true).is_err());
        let (id, snapshot) = create_playlist("Mix", &[song.clone()]).unwrap();
        assert!(id.starts_with("ios-") && snapshot.playlists[0].items.len() == 1);
        add_to_playlist(&id, &[other.clone(), song.clone()]).unwrap();
        let reordered = reorder_playlist(&id, &["zyxwvutsrq_".into()]).unwrap();
        assert_eq!(reordered.playlists[0].items.iter().map(|i| i.id.as_str()).collect::<Vec<_>>(), ["zyxwvutsrq_", "abcdefghijk"]);
        rename_playlist(&id, "Road").unwrap();
        assert_eq!(remove_from_playlist(&id, "abcdefghijk").unwrap().playlists[0].items.len(), 1);
        assert_eq!(set_saved(&item("MPREb_x", ItemKind::Album, "Album"), true).unwrap().collections.len(), 1);
        for _ in 0..3 { note_played(&song).unwrap(); }
        assert_eq!(note_played(&other).unwrap().recent.iter().map(|i| i.id.as_str()).collect::<Vec<_>>(), ["zyxwvutsrq_", "abcdefghijk"]);
        // What was saved comes back after a restart, and the file is a desktop profile.
        reset_for_tests(dir.path());
        let reloaded = current().unwrap();
        assert_eq!((reloaded.liked.len(), reloaded.playlists[0].name.as_str(), reloaded.collections.len(), reloaded.recent.len()), (1, "Road", 1, 2));
        let file: Value = serde_json::from_slice(&fs::read(dir.path().join(FILE)).unwrap()).unwrap();
        assert_eq!(file["format"], "devil-music-profile");
        assert!(delete_playlist(&id).unwrap().playlists.is_empty());
        assert!(rename_playlist(&id, "Gone").is_err());
    }

    #[test]
    fn listening_feeds_the_taste_entries_in_the_desktop_format() {
        let _serial = SERIAL.lock().unwrap_or_else(|p| p.into_inner());
        let dir = tempfile::tempdir().unwrap();
        reset_for_tests(dir.path());
        let song = item("abcdefghijk", ItemKind::Song, "Song");
        note_listened(&song, 1.0, 200.0, false).unwrap();
        assert!(listening().heard.is_empty(), "under two seconds says nothing");
        note_listened(&song, 190.0, 200.0, false).unwrap();
        let heard = listening().heard;
        assert_eq!((heard.len(), heard[0].plays, heard[0].score), (1, 1.0, 2.5));
        // A second listen within ten minutes changes nothing; an early skip of another song lowers it.
        note_listened(&song, 190.0, 200.0, false).unwrap();
        assert_eq!(listening().heard[0].plays, 1.0);
        let other = item("zyxwvutsrq_", ItemKind::Song, "Other");
        note_listened(&other, 5.0, 200.0, true).unwrap();
        let skipped = listening().heard.into_iter().find(|h| h.item.id == "zyxwvutsrq_").unwrap();
        assert_eq!((skipped.plays, skipped.score), (0.0, -2.5));
        let file: Value = serde_json::from_slice(&fs::read(dir.path().join(FILE)).unwrap()).unwrap();
        assert_eq!(file["taste"]["entries"]["abcdefghijk"]["item"]["kind"], "song");
        assert!(file["taste"]["entries"]["abcdefghijk"]["lastPlayed"].as_f64().unwrap() > 0.0);
    }

    #[test]
    fn the_collection_for_the_desktop_holds_youtube_songs_and_playlists() {
        let _serial = SERIAL.lock().unwrap_or_else(|p| p.into_inner());
        let dir = tempfile::tempdir().unwrap();
        reset_for_tests(dir.path());
        import(DESKTOP, true).unwrap();
        let collection: Value = serde_json::from_str(&collection_document().unwrap()).unwrap();
        assert_eq!((collection["format"].as_str(), collection["version"].as_u64()), (Some("devil-music-collection"), Some(1)));
        assert_eq!(collection["favorites"].as_array().unwrap().len(), 1, "the desktop's local file stays behind");
        assert_eq!(collection["playlists"][0]["id"], "p1");
        assert_eq!(collection["playlists"][0]["items"][0]["id"], "zyxwvutsrq_");
    }

    #[test]
    fn imports_merge_or_replace() {
        let _serial = SERIAL.lock().unwrap_or_else(|p| p.into_inner());
        let dir = tempfile::tempdir().unwrap();
        reset_for_tests(dir.path());
        set_liked(&item("aaaaaaaaaaa", ItemKind::Song, "Mine"), true).unwrap();
        let merged = import(DESKTOP, false).unwrap();
        assert_eq!((merged.liked, merged.playlists, merged.collections), (2, 1, 1));
        assert_eq!(merged.snapshot.liked.len(), 3);
        assert_eq!(merged.snapshot.liked[0].id, "aaaaaaaaaaa");
        let replaced = import(DESKTOP, true).unwrap();
        assert_eq!(replaced.snapshot.liked.len(), 2);
        assert!(import("{}", true).is_err());
        assert_eq!(current().unwrap().liked.len(), 2);
        let exported: Value = serde_json::from_str(&export().unwrap()).unwrap();
        assert_eq!(exported["taste"]["mode"], "familiar");
    }

    #[test]
    fn account_reads_become_synced_lists_and_youtube_likes_join_liked_songs() {
        let _serial = SERIAL.lock().unwrap_or_else(|p| p.into_inner());
        let dir = tempfile::tempdir().unwrap();
        reset_for_tests(dir.path());
        let youtube = json!({"source": "youtube", "entries": [
            {"key": "youtube:abcdefghijk", "videoId": "abcdefghijk", "title": "Liked", "artists": ["A"], "image": "https://i.ytimg.com/vi/abcdefghijk/sddefault.jpg", "liked": true},
            {"key": "youtube:zyxwvutsrq_", "videoId": "zyxwvutsrq_", "title": "In list", "artists": ["B"], "liked": false}],
            "playlists": [{"name": "Liked music", "keys": ["youtube:abcdefghijk"]}, {"name": "Road", "keys": ["youtube:zyxwvutsrq_", "youtube:missing"]}]});
        let snapshot = apply_account(&youtube).unwrap();
        assert_eq!(snapshot.liked.iter().map(|i| i.id.as_str()).collect::<Vec<_>>(), ["abcdefghijk"]);
        assert_eq!(snapshot.synced.len(), 1);
        assert_eq!((snapshot.synced[0].name.as_str(), snapshot.synced[0].items[0].id.as_str()), ("Road", "zyxwvutsrq_"));
        let spotify = json!({"source": "spotify", "entries": [{"key": "spotify:track:4uLU6hMCjMI75M1A2tKUQC", "spotifyId": "4uLU6hMCjMI75M1A2tKUQC", "title": "Song", "artists": ["C"], "album": "X", "liked": true, "durationMs": 212000}],
            "playlists": [{"name": "Liked Songs", "keys": ["spotify:track:4uLU6hMCjMI75M1A2tKUQC"]}]});
        let snapshot = apply_account(&spotify).unwrap();
        assert_eq!(snapshot.synced.len(), 2);
        let spotify_song = &snapshot.synced[1].items[0];
        assert_eq!((spotify_song.id.as_str(), spotify_song.duration_seconds), ("spotify:track:4uLU6hMCjMI75M1A2tKUQC", Some(212)));
        assert_eq!(snapshot.liked.len(), 1, "a Spotify like has no YouTube id to join Liked songs with");
        remember_match("spotify:track:4uLU6hMCjMI75M1A2tKUQC", "bbbbbbbbbbb").unwrap();
        assert_eq!(current().unwrap().synced[1].items[0].id, "bbbbbbbbbbb");
        // A new read replaces that account's lists only; signing out forgets them.
        let snapshot = apply_account(&json!({"source": "youtube", "entries": [], "playlists": []})).unwrap();
        assert_eq!((snapshot.synced.len(), snapshot.liked.len()), (1, 1));
        assert!(forget_account("spotify").unwrap().synced.is_empty());
        assert!(apply_account(&json!({"source": "other"})).is_err());
    }
}

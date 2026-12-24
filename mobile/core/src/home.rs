//! The music home, composed as the desktop composes it (`src/music-home-catalog.js`, `src/music-home-shelves.js`,
//! `src/music-new-releases.js` and `homeSections` in `src/devil-music.js`):
//!
//! 1. the listener's own shelves, made from this phone's library with no request: new releases of their artists,
//!    Recently played, Listen again, Liked lately, You haven't listened in a while, Your artists, Saved albums and
//!    playlists;
//! 2. the catalog shelves: mixes of their favourite artists (no request), then YouTube Music's home, the
//!    international charts, today's top hits, artists similar to a favourite, a genre chart that changes daily,
//!    live performances and covers. Signed in, YouTube Music's own home is shown as served instead.
//!
//! Guests get the international (US) charts instead of YouTube's local new releases and local song shelves, which
//! always follow the country of the connection. At most eight catalog requests per refresh, one after another;
//! the result is kept half an hour in memory and six hours on disk, new releases twelve hours. A limit from
//! YouTube stops the refresh where it is.
use serde::{Deserialize, Serialize};
use std::{collections::{HashMap, HashSet}, fs, path::{Path, PathBuf}, sync::{atomic::{AtomicBool, Ordering}, Mutex}, time::Duration};

use crate::{library, BrowseLink, CoreError, ItemKind, MediaItem, SearchFilter, Shelf};

const CATALOG_FILE: &str = "home-catalog.json";
const PAGES_FILE: &str = "artist-pages.json";
const RELEASES_FILE: &str = "new-releases.json";
const FRESH: u64 = 30 * 60;
const STORED: u64 = 6 * 3600;
const RELEASES_KEPT: u64 = 12 * 3600;
const REQUEST_LIMIT: u32 = 8;
const SHELF_ITEMS: usize = 18;
const KEPT_ITEMS: usize = 30;
const MINIMUM: usize = 4;
const HITS: &str = "VLPL4fGSI1pDJn61unMfmrUSz68RT8IFFnks";
const POPULAR_GENRES: [&str; 5] = ["VLPL4fGSI1pDJn77aK7sAW2AT0oOzo5inWY8", "VLPL4fGSI1pDJn4fmCoF1vKHLtivI0f9yHiF", "VLPL4fGSI1pDJn4rBU0RHnR6-b1_uE20CzRH",
    "VLPL4fGSI1pDJn5LOptOQixqnzXNGjNXAgYY", "VLPL4fGSI1pDJn5O8siDeZuI_4hbk6JWtTX1"];
const SLOTS: [&str; 8] = ["home", "charts", "trending", "similar", "genre", "live", "covers", "world"];
const PRIORITY: [&str; 7] = ["home", "charts", "genre", "similar", "live", "trending", "covers"];

/// The genres of the world home, each with a song whose radio stands for it. Nothing here depends on a country: neither
/// a chart nor the place of the connection has a say. The names are English; the app says them in its own language.
pub(crate) const WORLD: [(&str, &str); 12] = [("World pop", "J7p4bzqLvCw"), ("Rock", "BSTsnWoslP4"), ("Hip-hop", "zlJ0Aj9y67c"), ("Electronic", "xAgv1mAyxr8"),
    ("Alternative", "9RfVp-GhKfs"), ("Disco and funk", "4D7u5KF7SP8"), ("Metal", "CHIWNDAwTqQ"), ("R&B and soul", "VqQeT7wKqvs"), ("Indie", "pqrUQrAcfo4"),
    ("K-pop", "HaEYUJ2aRHs"), ("Jazz", "ryA6eHZNnXY"), ("New classical", "2MHsDNV9lgY")];

/// Which home is asked for: YouTube Music's for a guest or an account, or the one of the world.
#[derive(Clone, Copy, PartialEq)]
pub(crate) enum Source { Guest, Account, World }
impl Source {
    pub(crate) fn of(account: bool) -> Self { if account { Self::Account } else { Self::Guest } }
    fn key(self, language: &str) -> String { format!("{language}|{}", match self { Self::Guest => "guest", Self::Account => "account", Self::World => "world" }) }
}

/// The genres for today: another place in the list each day, so the page is not the same all week.
fn genres_of(day: u64, count: usize) -> Vec<(&'static str, &'static str)> {
    (0..count.min(WORLD.len())).map(|n| WORLD[(day as usize * 5 + n) % WORLD.len()]).collect()
}

/// What a home shelf is; the app names the listener's shelves in its own language and shows the catalog's titles.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum HomeShelfKind {
    NewFromArtists, RecentlyPlayed, ListenAgain, LikedLately, Forgotten, YourArtists, SavedAlbums,
    MixesForYou, Served, Chart, TopHits, Genre, Similar, Live, Covers,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct HomeShelf {
    pub kind: HomeShelfKind,
    /// The catalog's own title (Served, Chart, Genre); an English name for the others.
    pub title: String,
    /// The artist of a Similar shelf.
    pub subject: Option<String>,
    pub items: Vec<MediaItem>,
    pub more: Option<BrowseLink>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct HomePage {
    pub shelves: Vec<HomeShelf>,
    pub signed_in: bool,
    /// False while the catalog shelves are older than they should be (a refresh will bring new ones).
    pub fresh: bool,
}

// ---------------------------------------------------------------------------------------------------------------
// Kept shelves

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
struct KeptItem { id: String, kind: String, title: String, subtitle: String, artists: Vec<String>, image: String, duration: Option<u32> }

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
struct KeptShelf { kind: HomeShelfKind, title: String, subject: Option<String>, items: Vec<KeptItem>, more: Option<(String, String)>, minimum: Option<usize> }

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
struct Catalog { key: String, at: u64, signed_in: bool, slots: HashMap<String, Vec<KeptShelf>>, #[serde(skip)] memory: bool }

fn kind_name(kind: ItemKind) -> &'static str {
    match kind {
        ItemKind::Song => "song", ItemKind::Album => "album", ItemKind::Artist => "artist", ItemKind::Playlist => "playlist",
        ItemKind::Mix => "mix", ItemKind::Category => "category", ItemKind::Unknown => "",
    }
}
fn keep_item(item: &MediaItem) -> KeptItem {
    KeptItem { id: item.id.clone(), kind: kind_name(item.kind).into(), title: item.title.clone(), subtitle: item.subtitle.clone(), artists: item.artists.clone(), image: item.artwork_url.clone(), duration: item.duration_seconds }
}
fn item_of(kept: &KeptItem) -> MediaItem {
    MediaItem { id: kept.id.clone(), kind: ItemKind::parse(&kept.kind), title: kept.title.clone(), subtitle: kept.subtitle.clone(), artists: kept.artists.clone(), artwork_url: kept.image.clone(), duration_seconds: kept.duration, video_id: None }
}
fn kept(kind: HomeShelfKind, title: impl Into<String>, subject: Option<String>, items: &[MediaItem], more: Option<&BrowseLink>) -> KeptShelf {
    KeptShelf { kind, title: title.into(), subject, items: items.iter().take(KEPT_ITEMS).map(keep_item).collect(), more: more.map(|link| (link.id.clone(), link.params.clone())), minimum: None }
}
fn shelf_of(kept: &KeptShelf, items: Vec<MediaItem>) -> HomeShelf {
    HomeShelf { kind: kept.kind, title: kept.title.clone(), subject: kept.subject.clone(), items, more: kept.more.as_ref().map(|(id, params)| BrowseLink { id: id.clone(), params: params.clone() }) }
}

fn now_seconds() -> u64 { std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0) }
fn read<T: for<'a> Deserialize<'a>>(path: &Path) -> Option<T> {
    if fs::metadata(path).ok()?.len() > 8 * 1024 * 1024 { return None; }
    serde_json::from_slice(&fs::read(path).ok()?).ok()
}
fn write<T: Serialize>(path: &Path, value: &T) {
    let Ok(text) = serde_json::to_vec(value) else { return };
    let temporary = path.with_extension("json.tmp");
    if fs::write(&temporary, text).and_then(|_| fs::rename(&temporary, path)).is_err() { let _ = fs::remove_file(&temporary); }
}

static CATALOG: Mutex<Option<Catalog>> = Mutex::new(None);
static LOADING: AtomicBool = AtomicBool::new(false);

fn catalog_for(dir: &Path, key: &str) -> Option<Catalog> {
    let mut slot = CATALOG.lock().unwrap_or_else(|p| p.into_inner());
    if slot.as_ref().is_some_and(|catalog| catalog.key == key) { return slot.clone(); }
    let stored: Catalog = read(&dir.join(CATALOG_FILE)).filter(|catalog: &Catalog| catalog.key == key)?;
    *slot = Some(stored.clone());
    Some(stored)
}

fn is_fresh(catalog: &Catalog, now: u64) -> bool {
    let age = now.saturating_sub(catalog.at);
    age < if catalog.memory { FRESH } else { STORED }
}

/// Forgets the kept catalog shelves (a sign-in or sign-out).
pub(crate) fn forget(dir: &Path) {
    *CATALOG.lock().unwrap_or_else(|p| p.into_inner()) = None;
    let _ = fs::remove_file(dir.join(CATALOG_FILE));
}

// ---------------------------------------------------------------------------------------------------------------
// Pure parts (tested)

fn name_key(value: &str) -> String { value.trim().to_lowercase() }

fn contains_word(haystack: &str, term: &str) -> bool {
    let mut from = 0;
    while let Some(found) = haystack[from..].find(term) {
        let start = from + found;
        let end = start + term.len();
        let before = haystack[..start].chars().next_back().is_none_or(|c| !c.is_alphanumeric());
        let after = haystack[end..].chars().next().is_none_or(|c| !c.is_alphanumeric());
        if before && after { return true; }
        from = start + term.chars().next().map_or(1, char::len_utf8);
    }
    false
}

const LIVE_WORDS: [&str; 11] = ["live", "concert", "unplugged", "tiny desk", "en vivo", "en directo", "concierto",
    "\u{43a}\u{43e}\u{43d}\u{446}\u{435}\u{440}\u{442}", "\u{432}\u{436}\u{438}\u{432}\u{443}\u{44e}",
    "\u{436}\u{438}\u{432}\u{43e}\u{435} \u{432}\u{44b}\u{441}\u{442}\u{443}\u{43f}\u{43b}\u{435}\u{43d}\u{438}\u{435}",
    "\u{436}\u{438}\u{432}\u{43e}\u{439} \u{437}\u{432}\u{443}\u{43a}"];
const COVER_WORDS: [&str; 17] = ["cover", "covers", "covered", "remix", "remixed", "rework", "bootleg", "mashup", "mash-up", "sped up", "slowed", "nightcore",
    "\u{43a}\u{430}\u{432}\u{435}\u{440}", "\u{43a}\u{430}\u{432}\u{435}\u{440}\u{44b}", "\u{440}\u{435}\u{43c}\u{438}\u{43a}\u{441}", "versi\u{f3}n", "remezcla"];

/// Songs and videos whose own title says they are a live performance, or a cover or remix (desktop `titled`).
fn titled(items: &[MediaItem], live: bool) -> Vec<MediaItem> {
    let words: &[&str] = if live { &LIVE_WORDS } else { &COVER_WORDS };
    items.iter().filter(|item| item.kind == ItemKind::Song && {
        let title = item.title.to_lowercase();
        words.iter().any(|word| contains_word(&title, word))
    }).cloned().collect()
}

const COUNTRIES: [&str; 3] = ["\u{421}\u{428}\u{410}", "United States", "Estados Unidos"];

/// A chart's title without the country the charts page is set to (desktop `chartTitle`).
fn chart_title(title: &str) -> String {
    let mut plain = title.to_owned();
    for country in COUNTRIES {
        let wrapped = format!("({country})");
        while let Some(at) = plain.find(&wrapped) {
            let start = plain[..at].trim_end().len();
            plain.replace_range(start..at + wrapped.len(), "");
        }
    }
    for country in COUNTRIES {
        if let Some(rest) = plain.strip_prefix(country) {
            plain = rest.trim_start().trim_start_matches(['-', '\u{2013}']).trim_start().to_owned();
        }
        if let Some(rest) = plain.strip_suffix(country) {
            let mut rest = rest.trim_end().to_owned();
            if rest.ends_with(['-', '\u{2013}']) { rest.pop(); }
            for word in [" in", " en", " de"] { if rest.ends_with(word) { rest.truncate(rest.len() - word.len()); } }
            plain = rest.trim_end().to_owned();
        }
    }
    let plain = plain.trim();
    let mut chars = plain.chars();
    match chars.next() {
        Some(first) => first.to_uppercase().chain(chars).collect(),
        None => title.to_owned(),
    }
}

fn sentence(text: &str) -> String {
    let lower = text.trim().to_lowercase();
    let mut chars = lower.chars();
    chars.next().map(|first| first.to_uppercase().chain(chars).collect()).unwrap_or_default()
}

/// Shelves as YouTube Music served them: the strapline joined to the title, mood buttons left out.
fn served(shelves: &[Shelf], kind: HomeShelfKind) -> Vec<KeptShelf> {
    shelves.iter().filter_map(|shelf| {
        let items: Vec<MediaItem> = shelf.items.iter().filter(|item| item.kind != ItemKind::Category && item.kind != ItemKind::Unknown).cloned().collect();
        if items.is_empty() { return None; }
        let own = shelf.title.trim();
        let line = shelf.strapline.as_deref().map(sentence).unwrap_or_default();
        let title = match (line.is_empty(), own.is_empty()) {
            (false, false) => format!("{line}: {own}"),
            (true, false) => own.to_owned(),
            (false, true) => line,
            (true, true) => return None,
        };
        Some(kept(kind, title, None, &items, shelf.more.as_ref()))
    }).collect()
}

fn local_releases(shelf: &KeptShelf) -> bool { shelf.more.as_ref().is_some_and(|(id, _)| id.starts_with("FEmusic_new_releases")) }
/// A guest's home without the local new releases and the local song shelves (desktop `guestHome`).
fn guest_home(shelves: Vec<KeptShelf>) -> Vec<KeptShelf> {
    shelves.into_iter().filter(|shelf| !local_releases(shelf) && !shelf.items.iter().any(|item| item.kind == "song")).collect()
}

/// The genre chart for today: a popular genre, a different one each day (desktop `pickGenre`).
fn pick_genre(charts: &[MediaItem], day: u64) -> Option<MediaItem> {
    let lists: Vec<&MediaItem> = charts.iter().filter(|item| item.kind == ItemKind::Playlist && !item.id.is_empty() && !item.title.is_empty()).collect();
    let popular: Vec<&MediaItem> = POPULAR_GENRES.iter().filter_map(|id| lists.iter().copied().find(|item| item.id == *id)).collect();
    let from = if popular.is_empty() { lists } else { popular };
    (!from.is_empty()).then(|| from[(day % from.len() as u64) as usize].clone())
}

/// One favourite artist: name, page id when followed, and their best-loved song here.
#[derive(Clone, Debug, PartialEq)]
struct Favourite { name: String, id: String, seed: Option<MediaItem> }

/// The listener's favourite artists, best first (desktop `topArtists`).
fn top_artists(listening: &library::Listening, now_ms: f64, limit: usize) -> Vec<Favourite> {
    struct Row { favourite: Favourite, score: f64, best: f64, order: usize }
    let mut table: HashMap<String, Row> = HashMap::new();
    for heard in &listening.heard {
        let Some(name) = heard.item.artists.first().filter(|name| !name.trim().is_empty()) else { continue };
        if heard.score <= 0.0 { continue; }
        let age = ((now_ms - heard.last_played_ms) / 86_400_000.0).max(0.0);
        let weight = heard.score / (1.0 + age / 60.0);
        let order = table.len();
        let row = table.entry(name_key(name)).or_insert(Row { favourite: Favourite { name: name.trim().to_owned(), id: String::new(), seed: None }, score: 0.0, best: f64::NEG_INFINITY, order });
        row.score += weight;
        if weight > row.best { row.best = weight; row.favourite.seed = Some(heard.item.clone()); }
    }
    for artist in listening.collections.iter().filter(|item| item.kind == ItemKind::Artist && !item.title.is_empty()) {
        let order = table.len();
        let row = table.entry(name_key(&artist.title)).or_insert(Row { favourite: Favourite { name: artist.title.clone(), id: String::new(), seed: None }, score: 0.0, best: 0.0, order });
        row.favourite.id = artist.id.clone();
    }
    let mut rows: Vec<Row> = table.into_values().collect();
    rows.sort_by(|a, b| b.score.total_cmp(&a.score).then(a.order.cmp(&b.order)));
    rows.into_iter().take(limit).map(|row| row.favourite).collect()
}

/// One card per favourite artist that starts the radio of their best-loved song (desktop `mixCards`).
fn mix_cards(artists: &[Favourite]) -> Vec<MediaItem> {
    artists.iter().filter_map(|artist| {
        let seed = artist.seed.as_ref()?;
        Some(MediaItem { id: format!("RDAMVM{}", seed.id), kind: ItemKind::Mix, title: artist.name.clone(), subtitle: seed.title.clone(), artists: vec![], artwork_url: seed.artwork_url.clone(), duration_seconds: None, video_id: None })
    }).collect()
}

/// The listener's own shelves from the library (desktop `personalShelves`), after Recently played.
fn personal_shelves(listening: &library::Listening, shown: &mut HashSet<String>, now_ms: f64) -> Vec<(HomeShelfKind, Vec<MediaItem>)> {
    let limit = 24;
    let mut take = |items: Vec<MediaItem>| -> Vec<MediaItem> {
        let mut result = Vec::new();
        for item in items {
            if item.id.is_empty() || shown.contains(&item.id) { continue; }
            shown.insert(item.id.clone());
            result.push(item);
            if result.len() >= limit { break; }
        }
        if result.len() < MINIMUM { for item in &result { shown.remove(&item.id); } }
        result
    };
    let age = |heard: &library::Heard| (now_ms - heard.last_played_ms) / 86_400_000.0;
    let mut again: Vec<&library::Heard> = listening.heard.iter().filter(|h| h.plays >= 2.0 && age(h) <= 60.0 && h.score > 0.0).collect();
    again.sort_by(|a, b| (b.plays / (1.0 + age(b) / 30.0)).total_cmp(&(a.plays / (1.0 + age(a) / 30.0))));
    let again = take(again.into_iter().map(|h| h.item.clone()).collect());
    let liked = take(listening.favorites.clone());
    let mut forgotten: Vec<&library::Heard> = listening.heard.iter().filter(|h| h.score >= 3.0 && age(h) >= 21.0).collect();
    forgotten.sort_by(|a, b| b.score.total_cmp(&a.score));
    let forgotten = take(forgotten.into_iter().map(|h| h.item.clone()).collect());
    let artists = take(listening.collections.iter().filter(|item| item.kind == ItemKind::Artist).cloned().collect());
    let saved = take(listening.collections.iter().filter(|item| matches!(item.kind, ItemKind::Album | ItemKind::Playlist)).cloned().collect());
    [(HomeShelfKind::ListenAgain, again), (HomeShelfKind::LikedLately, liked), (HomeShelfKind::Forgotten, forgotten),
     (HomeShelfKind::YourArtists, artists), (HomeShelfKind::SavedAlbums, saved)]
        .into_iter().filter(|(_, items)| items.len() >= MINIMUM).collect()
}

/// The catalog shelves in page order; a guest's repeat no card and no title and need four cards (desktop
/// `assembleShelves`).
fn assemble(catalog: &Catalog, shown: &mut HashSet<String>) -> Vec<HomeShelf> {
    let mut titles = HashSet::new();
    let mut result = Vec::new();
    for name in SLOTS {
        let Some(shelves) = catalog.slots.get(name) else { continue };
        for shelf in shelves {
            let title = shelf.title.trim();
            if title.is_empty() { continue; }
            let mut items: Vec<&KeptItem> = shelf.items.iter().filter(|item| !item.id.is_empty()).collect();
            if !catalog.signed_in {
                if titles.contains(&name_key(title)) { continue; }
                items.retain(|item| !shown.contains(&format!("{}:{}", item.kind, item.id)));
                if items.len() < shelf.minimum.unwrap_or(MINIMUM) { continue; }
            } else if items.is_empty() { continue; }
            items.truncate(SHELF_ITEMS);
            titles.insert(name_key(title));
            for item in &items { shown.insert(format!("{}:{}", item.kind, item.id)); }
            result.push(shelf_of(shelf, items.into_iter().map(item_of).collect()));
        }
    }
    result
}

/// The year in a release card's subtitle ("Album · 2025").
fn year_of(item: &MediaItem) -> u32 {
    let text = item.subtitle.as_bytes();
    let mut year = 0;
    for start in 0..text.len().saturating_sub(3) {
        let window = &text[start..start + 4];
        let boundary = |at: Option<&u8>| at.is_none_or(|b| !b.is_ascii_digit());
        if window.iter().all(u8::is_ascii_digit) && (window.starts_with(b"19") || window.starts_with(b"20"))
            && boundary(start.checked_sub(1).and_then(|i| text.get(i))) && boundary(text.get(start + 4)) {
            year = std::str::from_utf8(window).ok().and_then(|y| y.parse().ok()).unwrap_or(year);
        }
    }
    year
}

/// The albums and singles of this year and the last on one artist page (desktop `releasesFromPage`).
fn releases_from_page(shelves: &[Shelf], artist: &str, this_year: u32) -> Vec<(MediaItem, u32)> {
    shelves.iter().flat_map(|shelf| shelf.items.iter()).filter(|item| item.kind == ItemKind::Album).filter_map(|item| {
        let year = year_of(item);
        (year + 1 >= this_year).then(|| {
            let mut card = item.clone();
            card.subtitle = [artist, item.subtitle.as_str()].iter().filter(|part| !part.is_empty()).copied().collect::<Vec<_>>().join(" \u{b7} ");
            (card, year)
        })
    }).collect()
}

/// Newest year first, artists taking turns within a year (desktop `mergeReleases`).
fn merge_releases(lists: Vec<Vec<(MediaItem, u32)>>, limit: usize) -> Vec<MediaItem> {
    let mut seen = HashSet::new();
    let mut entries = Vec::new();
    for (artist, list) in lists.into_iter().enumerate() {
        for (position, (item, year)) in list.into_iter().enumerate() {
            if seen.insert(item.id.clone()) { entries.push((year, position, artist, item)); }
        }
    }
    entries.sort_by(|a, b| b.0.cmp(&a.0).then(a.1.cmp(&b.1)).then(a.2.cmp(&b.2)));
    entries.into_iter().take(limit).map(|entry| entry.3).collect()
}

/// The calendar year of a Unix time.
fn year_from(seconds: u64) -> u32 {
    let days = (seconds / 86_400) as i64 + 719_468;
    let era = days.div_euclid(146_097);
    let day_of_era = days - era * 146_097;
    let year_of_era = (day_of_era - day_of_era / 1460 + day_of_era / 36_524 - day_of_era / 146_096) / 365;
    let day_of_year = day_of_era - (365 * year_of_era + year_of_era / 4 - year_of_era / 100);
    let month = (5 * day_of_year + 2) / 153;
    let month = if month < 10 { month + 3 } else { month - 9 };
    (year_of_era + era * 400 + i64::from(month <= 2)) as u32
}

// ---------------------------------------------------------------------------------------------------------------
// New releases

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
struct Releases { key: String, at: u64, items: Vec<KeptItem> }

/// Whose new releases the home shows: followed artists, then the ones played most (at most eight).
fn release_artists(listening: &library::Listening, pages: &HashMap<String, String>, favourites: &[Favourite]) -> Vec<(String, String)> {
    let mut seen = HashSet::new();
    let mut list = Vec::new();
    for artist in listening.collections.iter().filter(|item| item.kind == ItemKind::Artist) {
        if seen.insert(artist.id.clone()) { list.push((artist.id.clone(), artist.title.clone())); }
    }
    for favourite in favourites {
        let id = if favourite.id.is_empty() { pages.get(&name_key(&favourite.name)).cloned().unwrap_or_default() } else { favourite.id.clone() };
        if !id.is_empty() && seen.insert(id.clone()) { list.push((id, favourite.name.clone())); }
    }
    list.truncate(8);
    list
}

// ---------------------------------------------------------------------------------------------------------------
// Composing the page

fn compose(dir: &Path, language: &str, source: Source) -> HomePage {
    let listening = library::listening();
    let now_ms = now_seconds() as f64 * 1000.0;
    let mut shelves = Vec::new();
    let mut shown_ids: HashSet<String> = HashSet::new();
    if let Some(releases) = read::<Releases>(&dir.join(RELEASES_FILE)) {
        let items: Vec<MediaItem> = releases.items.iter().map(item_of).collect();
        if !items.is_empty() {
            shown_ids.extend(items.iter().map(|item| item.id.clone()));
            shelves.push(HomeShelf { kind: HomeShelfKind::NewFromArtists, title: "New from your artists".into(), subject: None, items, more: None });
        }
    }
    if !listening.recent.is_empty() {
        let items: Vec<MediaItem> = listening.recent.iter().take(24).cloned().collect();
        shown_ids.extend(items.iter().map(|item| item.id.clone()));
        shelves.push(HomeShelf { kind: HomeShelfKind::RecentlyPlayed, title: "Recently played".into(), subject: None, items, more: None });
    }
    for (kind, items) in personal_shelves(&listening, &mut shown_ids, now_ms) {
        shelves.push(HomeShelf { kind, title: String::new(), subject: None, items, more: None });
    }
    let key = source.key(language);
    let catalog = catalog_for(dir, &key);
    let signed_in = catalog.as_ref().is_some_and(|catalog| catalog.signed_in);
    if !signed_in {
        let mixes = mix_cards(&top_artists(&listening, now_ms, 6));
        if mixes.len() >= 3 { shelves.push(HomeShelf { kind: HomeShelfKind::MixesForYou, title: "Mixes for you".into(), subject: None, items: mixes.into_iter().take(6).collect(), more: None }); }
    }
    let fresh = catalog.as_ref().is_some_and(|catalog| is_fresh(catalog, now_seconds()));
    if let Some(catalog) = &catalog {
        let mut shown: HashSet<String> = HashSet::new();
        shelves.extend(assemble(catalog, &mut shown));
    }
    HomePage { shelves, signed_in, fresh }
}

/// The home as it can be shown at once: the library's shelves and the kept catalog shelves, with no request.
pub(crate) fn cached(dir: &Path, language: &str, source: Source) -> HomePage { compose(dir, language, source) }

async fn pause(milliseconds: u64) {
    let _ = tauri::async_runtime::spawn_blocking(move || std::thread::sleep(Duration::from_millis(milliseconds))).await;
}

fn items_of(page: &crate::CatalogPage) -> Vec<MediaItem> { page.shelves.iter().flat_map(|shelf| shelf.items.iter().cloned()).collect() }

/// One catalog request, unless YouTube asked to slow down earlier in this refresh.
struct Requests { left: u32, stopped: bool }
impl Requests {
    fn note<T>(&mut self, result: &Result<T, CoreError>) { if matches!(result, Err(CoreError::Limited { .. })) { self.stopped = true; } }
    fn may(&self) -> bool { !self.stopped && self.left > 0 }
}

async fn browse(requests: &mut Requests, id: &str, language: &str) -> Option<crate::CatalogPage> {
    if !requests.may() { return None; }
    requests.left -= 1;
    let result = crate::catalog("browse".into(), id.into(), language.into(), None, None, None, false).await;
    requests.note(&result);
    pause(150).await;
    result.ok()
}

async fn find(requests: &mut Requests, query: &str, filter: SearchFilter, language: &str) -> Option<crate::CatalogPage> {
    if !requests.may() { return None; }
    requests.left -= 1;
    let result = crate::search(query.into(), filter, language.into(), None).await;
    requests.note(&result);
    pause(150).await;
    result.ok()
}

async fn load_catalog(dir: &Path, key: &str, language: &str, source: Source, favourite: Option<Favourite>) -> Option<Catalog> {
    // Requests are handed out before anything is sent, so the count never depends on what answers first.
    let mut costs: HashMap<&str, u32> = if source == Source::World { HashMap::new() } else { HashMap::from([("home", 1), ("charts", 1), ("genre", 1), ("trending", 1)]) };
    if let Some(favourite) = &favourite {
        costs.insert("similar", if favourite.id.is_empty() { 3 } else { 2 });
        costs.insert("live", 1);
        costs.insert("covers", 1);
    }
    let mut budget = REQUEST_LIMIT;
    let granted: HashSet<&str> = PRIORITY.iter().copied().filter(|name| match costs.get(name) {
        Some(cost) if budget >= *cost => { budget -= cost; true }
        _ => false,
    }).collect();
    let mut requests = Requests { left: REQUEST_LIMIT, stopped: false };
    let mut catalog = Catalog { key: key.to_owned(), at: now_seconds(), signed_in: false, slots: HashMap::new(), memory: true };

    let home = if source == Source::World { None } else {
        requests.left -= 1;
        let home = crate::home_feed(language.into(), source == Source::Account).await;
        requests.note(&home);
        home.ok()
    };
    catalog.signed_in = home.as_ref().is_some_and(|feed| feed.signed_in);
    let served_home = home.as_ref().map(|feed| served(&feed.shelves, HomeShelfKind::Served)).unwrap_or_default();
    catalog.slots.insert("home".into(), if catalog.signed_in { served_home } else { guest_home(served_home) });
    if !catalog.signed_in {
        pause(150).await;
        let mut genres = Vec::new();
        let mut chart: Option<MediaItem> = None;
        if granted.contains("charts") {
            if let Some(page) = browse(&mut requests, "FEmusic_charts", language).await {
                let lists: Vec<MediaItem> = items_of(&page).into_iter().filter(|item| item.kind == ItemKind::Playlist).collect();
                chart = lists.iter().find(|item| item.id == HITS).or(lists.first()).cloned();
                let playlist_shelves: Vec<&Shelf> = page.shelves.iter().filter(|shelf| !shelf.items.is_empty() && shelf.items.iter().all(|item| item.kind == ItemKind::Playlist)).collect();
                genres = playlist_shelves.get(1).map(|shelf| shelf.items.clone()).unwrap_or_default();
                let mut shelves = served(&page.shelves, HomeShelfKind::Chart);
                for shelf in &mut shelves { for item in &mut shelf.items { if item.kind == "playlist" { item.title = chart_title(&item.title); } } }
                catalog.slots.insert("charts".into(), shelves);
            }
        }
        if granted.contains("trending") {
            if let Some(chart) = &chart {
                if let Some(page) = browse(&mut requests, &chart.id, language).await {
                    let songs: Vec<MediaItem> = items_of(&page).into_iter().filter(|item| item.kind == ItemKind::Song).collect();
                    catalog.slots.insert("trending".into(), vec![kept(HomeShelfKind::TopHits, "Top hits", None, &songs, None)]);
                }
            }
        }
        if let (true, Some(favourite)) = (granted.contains("similar"), &favourite) {
            let mut artist = (!favourite.id.is_empty()).then(|| (favourite.id.clone(), favourite.name.clone()));
            if artist.is_none() {
                if let Some(page) = find(&mut requests, &favourite.name, SearchFilter::Artists, language).await {
                    artist = items_of(&page).into_iter().find(|item| item.kind == ItemKind::Artist && name_key(&item.title) == name_key(&favourite.name)).map(|item| (item.id, item.title));
                }
            }
            if let Some((id, name)) = artist {
                if let Some(page) = browse(&mut requests, &id, language).await {
                    let related = page.shelves.iter().find(|shelf| !shelf.items.is_empty() && shelf.items.iter().all(|item| item.kind == ItemKind::Artist));
                    let items: Vec<MediaItem> = related.map(|shelf| shelf.items.iter().filter(|item| item.id != id).cloned().collect()).unwrap_or_default();
                    catalog.slots.insert("similar".into(), vec![kept(HomeShelfKind::Similar, format!("Similar to: {name}"), Some(name), &items, None)]);
                }
            }
        }
        if granted.contains("genre") {
            if let Some(chosen) = pick_genre(&genres, now_seconds() / 86_400) {
                if let Some(page) = browse(&mut requests, &chosen.id, language).await {
                    let songs: Vec<MediaItem> = items_of(&page).into_iter().filter(|item| item.kind == ItemKind::Song).collect();
                    catalog.slots.insert("genre".into(), vec![kept(HomeShelfKind::Genre, chart_title(&chosen.title), None, &songs, None)]);
                }
            }
        }
        if let (true, Some(favourite)) = (granted.contains("live"), &favourite) {
            if let Some(page) = find(&mut requests, &format!("{} live", favourite.name), SearchFilter::Videos, language).await {
                catalog.slots.insert("live".into(), vec![kept(HomeShelfKind::Live, "Live performances", None, &titled(&items_of(&page), true), None)]);
            }
        }
        if let (true, Some(favourite)) = (granted.contains("covers"), &favourite) {
            let query = format!("{} {} cover remix", favourite.seed.as_ref().map(|seed| seed.title.as_str()).unwrap_or(""), favourite.name).trim().to_owned();
            if let Some(page) = find(&mut requests, &query, SearchFilter::Videos, language).await {
                catalog.slots.insert("covers".into(), vec![kept(HomeShelfKind::Covers, "Covers and remixes", None, &titled(&items_of(&page), false), None)]);
            }
        }
    }
    if source == Source::World {
        // What the listener's own artist left of the budget goes to genres.
        let mut shelves = Vec::new();
        for (name, seed) in genres_of(now_seconds() / 86_400, budget as usize) {
            if !requests.may() { break; }
            requests.left -= 1;
            let result = crate::catalog("radio".into(), seed.into(), language.into(), None, None, None, false).await;
            requests.note(&result);
            pause(150).await;
            let songs: Vec<MediaItem> = result.map(|page| items_of(&page)).unwrap_or_default().into_iter().filter(|item| item.kind == ItemKind::Song).collect();
            if songs.len() >= MINIMUM { shelves.push(kept(HomeShelfKind::Genre, name, None, &songs, None)); }
        }
        catalog.slots.insert("world".into(), shelves);
    }
    // Nothing arrived at all (offline, or YouTube refusing): keep what was there.
    if SLOTS.iter().all(|name| catalog.slots.get(*name).is_none_or(Vec::is_empty)) { return None; }
    write(&dir.join(CATALOG_FILE), &catalog);
    *CATALOG.lock().unwrap_or_else(|p| p.into_inner()) = Some(catalog.clone());
    Some(catalog)
}

async fn refresh_releases(dir: &Path, language: &str, listening: &library::Listening, favourites: &[Favourite]) {
    let pages_path = dir.join(PAGES_FILE);
    let mut pages: HashMap<String, String> = read(&pages_path).unwrap_or_default();
    // Artist pages of the artists played most, found once by name (songs name their artists, not their pages).
    let mut requests = Requests { left: 6, stopped: false };
    let mut changed = false;
    for favourite in favourites.iter().filter(|favourite| favourite.id.is_empty()) {
        let name = name_key(&favourite.name);
        if pages.contains_key(&name) { continue; }
        let Some(page) = find(&mut requests, &favourite.name, SearchFilter::Artists, language).await else { break };
        let id = items_of(&page).into_iter().find(|item| item.kind == ItemKind::Artist && name_key(&item.title) == name).map(|item| item.id).unwrap_or_default();
        pages.insert(name, id);
        changed = true;
    }
    if changed { write(&pages_path, &pages); }
    let artists = release_artists(listening, &pages, favourites);
    let key = format!("{language}|{}", artists.iter().map(|(id, _)| id.as_str()).collect::<Vec<_>>().join(","));
    let kept_releases: Option<Releases> = read(&dir.join(RELEASES_FILE));
    if artists.is_empty() || kept_releases.as_ref().is_some_and(|kept| kept.key == key && now_seconds().saturating_sub(kept.at) < RELEASES_KEPT) { return; }
    let this_year = year_from(now_seconds());
    let mut requests = Requests { left: 8, stopped: false };
    let mut lists = Vec::new();
    let mut answered = false;
    for (id, name) in &artists {
        let Some(page) = browse(&mut requests, id, language).await else { continue };
        answered = true;
        lists.push(releases_from_page(&page.shelves, name, this_year));
        pause(300).await;
    }
    // A reading that failed for every artist keeps the shelf that was there.
    if !answered { return; }
    let items = merge_releases(lists, 16);
    write(&dir.join(RELEASES_FILE), &Releases { key, at: now_seconds(), items: items.iter().map(keep_item).collect() });
}

/// Refreshes what is stale (unless `force`) and answers the whole home. One refresh at a time: a second caller
/// gets the page as it stands.
pub(crate) async fn load(dir: PathBuf, language: String, source: Source, force: bool) -> HomePage {
    let key = source.key(&language);
    if LOADING.swap(true, Ordering::AcqRel) { return compose(&dir, &language, source); }
    let listening = library::listening();
    let favourites = top_artists(&listening, now_seconds() as f64 * 1000.0, 6);
    let stale = force || catalog_for(&dir, &key).is_none_or(|catalog| !is_fresh(&catalog, now_seconds()));
    if stale {
        let favourite = favourites.iter().find(|favourite| favourite.seed.is_some()).or(favourites.first()).cloned();
        load_catalog(&dir, &key, &language, source, favourite).await;
    }
    if !favourites.is_empty() || listening.collections.iter().any(|item| item.kind == ItemKind::Artist) {
        refresh_releases(&dir, &language, &listening, &favourites).await;
    }
    LOADING.store(false, Ordering::Release);
    compose(&dir, &language, source)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn item(id: &str, kind: ItemKind, title: &str, subtitle: &str) -> MediaItem {
        MediaItem { id: id.into(), kind, title: title.into(), subtitle: subtitle.into(), artists: vec![], artwork_url: String::new(), duration_seconds: None, video_id: None }
    }
    fn song(id: &str, title: &str, artist: &str) -> MediaItem {
        let mut song = item(id, ItemKind::Song, title, artist);
        song.artists = vec![artist.into()];
        song
    }

    #[test]
    fn genres_of_the_world_change_every_day_and_never_repeat() {
        let names = |day| genres_of(day, 4).into_iter().map(|genre| genre.0).collect::<Vec<_>>();
        assert_eq!(names(0), ["World pop", "Rock", "Hip-hop", "Electronic"]);
        assert_ne!(names(0), names(1));
        for day in 0..30 { assert_eq!(genres_of(day, 12).iter().map(|genre| genre.1).collect::<HashSet<_>>().len(), 12); }
        assert_eq!(genres_of(3, 99).len(), WORLD.len());
        assert!(WORLD.iter().all(|(name, seed)| !name.is_empty() && seed.len() == 11));
    }

    #[test]
    fn every_home_is_kept_apart() {
        assert_eq!([Source::of(false).key("ru"), Source::of(true).key("ru"), Source::World.key("ru")], ["ru|guest", "ru|account", "ru|world"]);
    }

    #[test]
    fn chart_titles_lose_the_country() {
        assert_eq!(chart_title("Daily Top Music Videos - United States"), "Daily Top Music Videos");
        assert_eq!(chart_title("Top songs (United States)"), "Top songs");
        assert_eq!(chart_title("United States \u{2013} top 100"), "Top 100");
        assert_eq!(chart_title("Lo mejor en Estados Unidos"), "Lo mejor");
        assert_eq!(chart_title("\u{445}\u{438}\u{442}\u{44b} \u{421}\u{428}\u{410}"), "\u{425}\u{438}\u{442}\u{44b}");
        assert_eq!(chart_title("United States"), "United States");
    }

    #[test]
    fn live_and_cover_titles_are_words_not_parts_of_words() {
        let items = vec![song("aaaaaaaaaaa", "Song (Live at Wembley)", "A"), song("bbbbbbbbbbb", "Deliverance", "A"),
            song("ccccccccccc", "Song - Remix", "A"), song("ddddddddddd", "\u{41f}\u{435}\u{441}\u{43d}\u{44f} (\u{43a}\u{43e}\u{43d}\u{446}\u{435}\u{440}\u{442})", "A"),
            item("MPREb_x", ItemKind::Album, "Live", "")];
        assert_eq!(titled(&items, true).iter().map(|i| i.id.as_str()).collect::<Vec<_>>(), ["aaaaaaaaaaa", "ddddddddddd"]);
        assert_eq!(titled(&items, false).iter().map(|i| i.id.as_str()).collect::<Vec<_>>(), ["ccccccccccc"]);
    }

    #[test]
    fn served_shelves_join_straplines_and_guests_lose_local_shelves() {
        let shelves = vec![
            Shelf { title: "Daft Punk".into(), strapline: Some("SIMILAR TO".into()), items: vec![item("UC1", ItemKind::Artist, "A", "")], more: None },
            Shelf { title: "New releases".into(), strapline: None, items: vec![item("MPREb_1", ItemKind::Album, "B", "")], more: Some(BrowseLink { id: "FEmusic_new_releases_albums".into(), params: String::new() }) },
            Shelf { title: "Quick picks".into(), strapline: None, items: vec![song("aaaaaaaaaaa", "S", "A")], more: None },
            Shelf { title: "Moods".into(), strapline: None, items: vec![item("ggMP", ItemKind::Category, "Chill", "")], more: None },
        ];
        let kept = served(&shelves, HomeShelfKind::Served);
        assert_eq!(kept.iter().map(|s| s.title.as_str()).collect::<Vec<_>>(), ["Similar to: Daft Punk", "New releases", "Quick picks"]);
        assert_eq!(guest_home(kept).iter().map(|s| s.title.as_str()).collect::<Vec<_>>(), ["Similar to: Daft Punk"]);
    }

    #[test]
    fn genres_rotate_by_day_among_the_popular_ones() {
        let charts = vec![item("VLother", ItemKind::Playlist, "Other", ""), item(POPULAR_GENRES[0], ItemKind::Playlist, "Pop", ""), item(POPULAR_GENRES[2], ItemKind::Playlist, "Dance", "")];
        assert_eq!(pick_genre(&charts, 0).unwrap().title, "Pop");
        assert_eq!(pick_genre(&charts, 1).unwrap().title, "Dance");
        assert_eq!(pick_genre(&charts[..1], 7).unwrap().title, "Other");
        assert!(pick_genre(&[], 3).is_none());
    }

    fn heard(id: &str, artist: &str, score: f64, days_ago: f64, plays: f64, now: f64) -> library::Heard {
        library::Heard { item: song(id, &format!("Song {id}"), artist), score, last_played_ms: now - days_ago * 86_400_000.0, plays }
    }

    #[test]
    fn favourite_artists_and_their_mixes_come_from_listening_and_follows() {
        let now = 1_000.0 * 86_400_000.0;
        let listening = library::Listening {
            heard: vec![heard("aaaaaaaaaaa", "Daft Punk", 6.0, 1.0, 9.0, now), heard("bbbbbbbbbbb", "Daft Punk", 2.0, 1.0, 2.0, now),
                heard("ccccccccccc", "Justice", 3.0, 200.0, 4.0, now), heard("ddddddddddd", "Disliked", -3.0, 1.0, 1.0, now)],
            collections: vec![item("UCjustice", ItemKind::Artist, "Justice", ""), item("UCnew", ItemKind::Artist, "New Artist", "")],
            ..Default::default()
        };
        let artists = top_artists(&listening, now, 6);
        assert_eq!(artists.iter().map(|a| a.name.as_str()).collect::<Vec<_>>(), ["Daft Punk", "Justice", "New Artist"]);
        assert_eq!(artists[0].seed.as_ref().unwrap().id, "aaaaaaaaaaa");
        assert_eq!(artists[1].id, "UCjustice");
        let mixes = mix_cards(&artists);
        assert_eq!(mixes.len(), 2);
        assert_eq!((mixes[0].id.as_str(), mixes[0].kind), ("RDAMVMaaaaaaaaaaa", ItemKind::Mix));
    }

    #[test]
    fn personal_shelves_need_four_songs_and_never_repeat_one() {
        let now = 1_000.0 * 86_400_000.0;
        let heard: Vec<library::Heard> = (0..6).map(|n| heard(&format!("again{n:06}"), "A", 2.0, 3.0, 5.0, now))
            .chain((0..5).map(|n| heard(&format!("old{n:08}"), "B", 5.0, 40.0, 1.0, now))).collect();
        let favorites: Vec<MediaItem> = (0..3).map(|n| song(&format!("again{n:06}"), "x", "A")).chain((0..5).map(|n| song(&format!("like{n:07}"), "y", "C"))).collect();
        let listening = library::Listening { heard, favorites, ..Default::default() };
        let mut shown = HashSet::new();
        let shelves = personal_shelves(&listening, &mut shown, now);
        assert_eq!(shelves.iter().map(|(kind, items)| (*kind, items.len())).collect::<Vec<_>>(),
            [(HomeShelfKind::ListenAgain, 6), (HomeShelfKind::LikedLately, 5), (HomeShelfKind::Forgotten, 5)]);
    }

    #[test]
    fn a_guest_page_repeats_no_card_and_skips_short_shelves() {
        let shelf = |title: &str, ids: &[&str]| { let items: Vec<MediaItem> = ids.iter().map(|id| song(id, "S", "A")).collect(); kept(HomeShelfKind::Chart, title, None, &items, None) };
        let mut catalog = Catalog { signed_in: false, ..Default::default() };
        catalog.slots.insert("home".into(), vec![shelf("One", &["a1", "a2", "a3", "a4"])]);
        catalog.slots.insert("charts".into(), vec![shelf("Two", &["a1", "b2", "b3", "b4", "b5"]), shelf("one", &["c1", "c2", "c3", "c4"]), shelf("Short", &["d1"])]);
        let page = assemble(&catalog, &mut HashSet::new());
        assert_eq!(page.iter().map(|s| (s.title.as_str(), s.items.len())).collect::<Vec<_>>(), [("One", 4), ("Two", 4)]);
        catalog.signed_in = true;
        assert_eq!(assemble(&catalog, &mut HashSet::new()).len(), 4);
    }

    #[test]
    fn releases_are_this_and_last_year_newest_first() {
        let page = vec![Shelf { title: "Albums".into(), strapline: None, items: vec![
            item("MPREb_new", ItemKind::Album, "New", "Album \u{b7} 2026"), item("MPREb_last", ItemKind::Album, "Last", "Single \u{b7} 2025"),
            item("MPREb_old", ItemKind::Album, "Old", "Album \u{b7} 2019"), item("aaaaaaaaaaa", ItemKind::Song, "Song", "2026")], more: None }];
        let found = releases_from_page(&page, "Artist", 2026);
        assert_eq!(found.iter().map(|(item, year)| (item.id.as_str(), *year)).collect::<Vec<_>>(), [("MPREb_new", 2026), ("MPREb_last", 2025)]);
        assert_eq!(found[0].0.subtitle, "Artist \u{b7} Album \u{b7} 2026");
        let other = vec![(item("MPREb_b", ItemKind::Album, "B", ""), 2026)];
        assert_eq!(merge_releases(vec![found, other], 16).iter().map(|i| i.id.as_str()).collect::<Vec<_>>(), ["MPREb_new", "MPREb_b", "MPREb_last"]);
        assert_eq!(year_from(1_798_761_600), 2027);
        assert_eq!(year_from(1_767_225_599), 2025);
    }
}

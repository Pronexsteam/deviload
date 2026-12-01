//! Finding a song's music video, as desktop Devil Music does (`src/music-clip.js` lookup and pickClip): the video
//! YouTube Music pairs with the song (its official video counterpart, `video_id`), else one video search for the
//! artist and title and only the artist's own upload of exactly this song, about as long. Found ids (and songs
//! with none) are remembered, so each song is searched once.
use serde::{Deserialize, Serialize};
use std::{collections::HashMap, fs, path::Path, sync::Mutex};

use crate::{ItemKind, MediaItem};

const FILE: &str = "clip-ids.json";
const KEPT: usize = 300;
/// The picture follows the song's clock: an end card may add a little, a much longer video would run out of step.
const LONGER_BY: i64 = 20;
const SHORTER_BY: i64 = 5;

fn video_id(id: &str) -> bool { id.len() == 11 && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-') }

/// Lower case, without bracketed parts, other than letters and digits turned into single spaces.
fn plain(value: &str) -> String {
    let mut out = String::new();
    let mut depth = 0i32;
    for c in value.to_lowercase().chars() {
        match c {
            '(' | '[' => depth += 1,
            ')' | ']' => depth = (depth - 1).max(0),
            _ if depth > 0 => {}
            c if c.is_alphanumeric() => out.push(c),
            _ => out.push(' '),
        }
    }
    out.split_whitespace().collect::<Vec<_>>().join(" ")
}
fn compact(value: &str) -> String { plain(value).replace(' ', "") }

fn channel_of(name: &str) -> String {
    let mut name = compact(name);
    for suffix in ["vevo", "official", "oficial", "officiel", "music", "tv", "channel"] {
        if name.len() > suffix.len() && name.ends_with(suffix) { name.truncate(name.len() - suffix.len()); break; }
    }
    if let Some(rest) = name.strip_prefix("official") { name = rest.to_owned(); }
    name
}

fn has_phrase(text: &str, phrases: &[&str]) -> bool {
    let text = text.to_lowercase();
    phrases.iter().any(|phrase| {
        let mut from = 0;
        while let Some(found) = text[from..].find(phrase) {
            let start = from + found;
            let end = start + phrase.len();
            let before = text[..start].chars().next_back().is_none_or(|c| !c.is_alphanumeric());
            let after = text[end..].chars().next().is_none_or(|c| !c.is_alphanumeric());
            if before && after { return true; }
            from = start + phrase.chars().next().map_or(1, char::len_utf8);
        }
        false
    })
}

/// "432 hz", "8hz": a frequency in the title.
fn has_hertz(text: &str) -> bool {
    let text = text.to_lowercase();
    let bytes = text.as_bytes();
    text.match_indices("hz").any(|(at, _)| {
        let after = text[at + 2..].chars().next().is_none_or(|c| !c.is_alphanumeric());
        let mut start = at;
        if start > 0 && bytes[start - 1] == b' ' { start -= 1; }
        after && start > 0 && bytes[start - 1].is_ascii_digit()
    })
}

// Uploads that are never the song's video, whoever posts them.
const NOT_VIDEO: [&str; 35] = ["lyric", "lyrics", "letra", "letras", "paroles", "testo", "\u{43f}\u{435}\u{440}\u{435}\u{432}\u{43e}\u{434}", "\u{442}\u{435}\u{43a}\u{441}\u{442}",
    "karaoke", "instrumental", "reaction", "tutorial", "lesson", "slowed", "sped up", "speed up", "nightcore", "8d", "fan made", "fanmade", "remix",
    "mashup", "parody", "ai cover", "official audio", "audio only", "audio oficial", "bass boosted", "bassboosted", "boosted", "reverb", "daycore",
    "1 hour", "10 hours", "loop"];
// Another performance of the song: fine only when the song is that performance itself.
const OTHER_TAKE: [&str; 8] = ["cover", "acoustic", "unplugged", "live", "en vivo", "ao vivo", "concert", "session"];

fn clock_seconds(text: &str) -> Option<i64> {
    text.split(|c: char| !(c.is_ascii_digit() || c == ':')).find_map(|part| {
        let pieces: Vec<&str> = part.split(':').collect();
        if !(2..=3).contains(&pieces.len()) || pieces.iter().any(|p| p.is_empty()) { return None; }
        let numbers: Vec<i64> = pieces.iter().map(|p| p.parse().ok()).collect::<Option<_>>()?;
        Some(numbers.iter().fold(0, |total, n| total * 60 + n))
    })
}

fn strip_decorations(mut core: String) -> String {
    loop {
        let before = core.clone();
        for prefix in ["official", "musicvideo", "video"] { if let Some(rest) = core.strip_prefix(prefix) { core = rest.to_owned(); } }
        for suffix in ["officialmusicvideo", "officialvideo", "musicvideo", "video", "official", "hd", "4k"] { if let Some(rest) = core.strip_suffix(suffix) { core = rest.to_owned(); } }
        if core == before { return core; }
    }
}

/// The song's music video among video search results: the artist's own upload of exactly this song, or none.
pub(crate) fn pick_clip(song: &MediaItem, items: &[MediaItem]) -> Option<String> {
    let title = compact(&song.title);
    let artists: Vec<String> = song.artists.iter().map(|name| compact(name)).filter(|name| !name.is_empty()).collect();
    if title.is_empty() || artists.is_empty() { return None; }
    let length = song.duration_seconds.map(i64::from).unwrap_or(0);
    let marked = |phrases: &[&str], text: &str| has_phrase(text, phrases) && !has_phrase(&song.title, phrases);
    items.iter().find(|item| {
        if !video_id(&item.id) || item.kind != ItemKind::Song { return false; }
        let words = &item.title;
        if marked(&NOT_VIDEO, words) || marked(&OTHER_TAKE, words) || (has_hertz(words) && !has_hertz(&song.title)) { return false; }
        // The channel: the subtitle's part before its first separator (a dot, a bar or a dash between spaces).
        let lead = item.subtitle.split_whitespace().take_while(|word| !["\u{2022}", "\u{b7}", "|", "-"].contains(word)).collect::<Vec<_>>().join(" ");
        let channels: Vec<String> = item.artists.iter().map(String::as_str).chain(std::iter::once(lead.as_str())).map(channel_of).filter(|c| !c.is_empty()).collect();
        if !channels.iter().any(|channel| artists.contains(channel)) { return false; }
        let mut core = compact(words);
        for name in artists.iter().chain(channels.iter()) { core = core.replace(name.as_str(), ""); }
        if strip_decorations(core) != title { return false; }
        let seconds = item.duration_seconds.map(i64::from).or_else(|| clock_seconds(&item.subtitle)).unwrap_or(0);
        length == 0 || seconds == 0 || (seconds - length <= LONGER_BY && length - seconds <= SHORTER_BY)
    }).map(|item| item.id.clone())
}

#[derive(Default, Serialize, Deserialize)]
struct Found { order: Vec<String>, ids: HashMap<String, String> }
static FOUND: Mutex<Option<Found>> = Mutex::new(None);

/// What was found before for a song: Some(Some(id)), Some(None) for a song with no video, None when not looked up.
pub(crate) fn known(dir: &Path, song: &str) -> Option<Option<String>> {
    let mut found = FOUND.lock().unwrap_or_else(|p| p.into_inner());
    let found = found.get_or_insert_with(|| fs::read(dir.join(FILE)).ok().and_then(|bytes| serde_json::from_slice(&bytes).ok()).unwrap_or_default());
    found.ids.get(song).map(|id| (!id.is_empty()).then(|| id.clone()))
}

pub(crate) fn remember(dir: &Path, song: &str, video: Option<&str>) {
    let mut guard = FOUND.lock().unwrap_or_else(|p| p.into_inner());
    let found = guard.get_or_insert_with(Found::default);
    found.order.retain(|key| key != song);
    found.order.push(song.to_owned());
    found.ids.insert(song.to_owned(), video.unwrap_or("").to_owned());
    while found.order.len() > KEPT { let old = found.order.remove(0); found.ids.remove(&old); }
    if let Ok(text) = serde_json::to_vec(&*found) { let _ = fs::write(dir.join(FILE), text); }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn item(id: &str, title: &str, subtitle: &str, artists: &[&str], duration: Option<u32>) -> MediaItem {
        MediaItem { id: id.into(), kind: ItemKind::Song, title: title.into(), subtitle: subtitle.into(), artists: artists.iter().map(|a| a.to_string()).collect(), artwork_url: String::new(), duration_seconds: duration, video_id: None }
    }

    #[test]
    fn only_the_artists_own_video_of_this_song_is_taken() {
        let song = item("songaaaaaaa", "Get Lucky (feat. Pharrell Williams)", "", &["Daft Punk"], Some(248));
        let results = vec![
            item("lyricsaaaaa", "Daft Punk - Get Lucky (Lyrics)", "Some Channel \u{2022} 4:08", &["Some Channel"], Some(248)),
            item("coveraaaaaa", "Get Lucky (cover)", "Daft Punk \u{2022} 4:10", &["Daft Punk"], Some(250)),
            item("longaaaaaaa", "Daft Punk - Get Lucky (Official Video)", "Daft Punk \u{2022} 6:10", &["Daft Punk"], Some(370)),
            item("otheraaaaaa", "Get Lucky", "Fan Uploads \u{2022} 4:08", &["Fan Uploads"], Some(248)),
            item("rightaaaaaa", "Daft Punk - Get Lucky (Official Video)", "DaftPunkVEVO \u{2022} 4:15", &["DaftPunkVEVO"], Some(255)),
        ];
        assert_eq!(pick_clip(&song, &results).as_deref(), Some("rightaaaaaa"));
        assert_eq!(pick_clip(&song, &results[..4]), None);
    }

    #[test]
    fn a_song_that_is_itself_a_version_may_match_that_version() {
        let song = item("songaaaaaaa", "Song (Live)", "", &["Artist"], None);
        let live = item("liveaaaaaaa", "Artist - Song (Live)", "Artist \u{2022} 3:00", &["Artist"], None);
        assert_eq!(pick_clip(&song, &[live]).as_deref(), Some("liveaaaaaaa"));
        assert!(has_hertz("Song 432 Hz") && has_hertz("song 8hz") && !has_hertz("Song Hz") && !has_hertz("hz"));
        assert_eq!(clock_seconds("Artist \u{2022} 1:02:03"), Some(3723));
        assert_eq!(channel_of("Daft Punk VEVO"), "daftpunk");
    }

    #[test]
    fn found_videos_are_remembered() {
        let dir = tempfile::tempdir().unwrap();
        assert_eq!(known(dir.path(), "songaaaaaaa"), None);
        remember(dir.path(), "songaaaaaaa", Some("videoaaaaaa"));
        remember(dir.path(), "songbbbbbbb", None);
        assert_eq!(known(dir.path(), "songaaaaaaa"), Some(Some("videoaaaaaa".into())));
        assert_eq!(known(dir.path(), "songbbbbbbb"), Some(None));
    }
}

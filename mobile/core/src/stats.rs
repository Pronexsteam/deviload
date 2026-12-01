//! Listening statistics and Wrapped for the iPhone app (desktop `src/music-stats-window.js`,
//! `src/music-wrapped-model.js`): every song listened to for five seconds or more is noted with its time and how
//! long it played (`listening-log.json`, the last 40 000 plays, about two years for a heavy listener), and a week,
//! a month or a year is summed from that: minutes, plays, top songs and artists, and the listening per day (per
//! month for a year). Nothing leaves the phone.
use serde::{Deserialize, Serialize};
use std::{collections::HashMap, path::Path, sync::Mutex};

use crate::{ItemKind, MediaItem};

const FILE: &str = "listening-log.json";
const KEPT: usize = 40_000;
const SHORTEST: f64 = 5.0;
const TOP: usize = 10;

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum StatsPeriod { Week, Month, Year }

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct StatSong { pub item: MediaItem, pub plays: u32, pub seconds: f64 }

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct StatArtist { pub name: String, pub plays: u32, pub seconds: f64 }

/// One bar of the chart: a day ("2026-12-01") or, for a year, a month ("2026-12").
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct StatDay { pub label: String, pub seconds: f64 }

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct ListeningStats {
    pub period: StatsPeriod,
    /// The first and last day of the period, "2026-11-25".
    pub from: String,
    pub to: String,
    pub minutes: u32,
    pub plays: u32,
    pub songs: Vec<StatSong>,
    pub artists: Vec<StatArtist>,
    pub days: Vec<StatDay>,
    pub distinct_songs: u32,
    pub distinct_artists: u32,
}

#[derive(Serialize, Deserialize, Clone)]
struct Song { title: String, #[serde(default)] artists: Vec<String>, #[serde(default)] artwork: String }

#[derive(Serialize, Deserialize, Default)]
struct Log { #[serde(default)] songs: HashMap<String, Song>, #[serde(default)] plays: Vec<(String, i64, f64)> }

static LOG: Mutex<Option<(std::path::PathBuf, Log)>> = Mutex::new(None);

fn with_log<T>(dir: &Path, work: impl FnOnce(&mut Log) -> T) -> T {
    let mut guard = LOG.lock().unwrap_or_else(|p| p.into_inner());
    if guard.as_ref().is_none_or(|(known, _)| known != dir) {
        let log = std::fs::read(dir.join(FILE)).ok().and_then(|bytes| serde_json::from_slice(&bytes).ok()).unwrap_or_default();
        *guard = Some((dir.to_owned(), log));
    }
    work(&mut guard.as_mut().expect("loaded").1)
}

/// Notes a listening of `seconds` that ended at `at` (Unix seconds).
pub(crate) fn note(dir: &Path, item: &MediaItem, seconds: f64, at: i64) {
    if !seconds.is_finite() || seconds < SHORTEST || item.id.is_empty() || item.title.trim().is_empty() { return; }
    let text = with_log(dir, |log| {
        log.songs.insert(item.id.clone(), Song { title: item.title.chars().take(300).collect(), artists: item.artists.iter().take(8).map(|a| a.chars().take(200).collect()).collect(), artwork: item.artwork_url.chars().take(2000).collect() });
        log.plays.push((item.id.clone(), at, seconds.min(86_400.0)));
        if log.plays.len() > KEPT {
            let extra = log.plays.len() - KEPT;
            log.plays.drain(..extra);
            let used: std::collections::HashSet<&String> = log.plays.iter().map(|(id, _, _)| id).collect();
            log.songs.retain(|id, _| used.contains(id));
        }
        serde_json::to_vec(log).ok()
    });
    if let Some(text) = text {
        let temporary = dir.join(format!("{FILE}.tmp"));
        if std::fs::write(&temporary, text).is_ok() && std::fs::rename(&temporary, dir.join(FILE)).is_err() { let _ = std::fs::remove_file(&temporary); }
    }
}

// Civil dates from day numbers (days since 1970-01-01), Howard Hinnant's algorithms.
fn civil(days: i64) -> (i64, u32, u32) {
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let month = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    (yoe + era * 400 + i64::from(month <= 2), month, day)
}

fn day_number(year: i64, month: u32, day: u32) -> i64 {
    let year = if month <= 2 { year - 1 } else { year };
    let era = year.div_euclid(400);
    let yoe = year.rem_euclid(400);
    let m = i64::from(month);
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + i64::from(day) - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}

fn label(days: i64) -> String { let (y, m, d) = civil(days); format!("{y:04}-{m:02}-{d:02}") }

/// The period's days (first, last), `back` periods before the current one, in local days.
fn range(period: StatsPeriod, today: i64, back: u32) -> (i64, i64) {
    let (year, month, _) = civil(today);
    match period {
        StatsPeriod::Week => { let last = today - 7 * i64::from(back); (last - 6, last) }
        StatsPeriod::Month => {
            let index = year * 12 + i64::from(month) - 1 - i64::from(back);
            let (y, m) = (index.div_euclid(12), (index.rem_euclid(12) + 1) as u32);
            let first = day_number(y, m, 1);
            let next = if m == 12 { day_number(y + 1, 1, 1) } else { day_number(y, m + 1, 1) };
            (first, (next - 1).min(today))
        }
        StatsPeriod::Year => {
            let y = year - i64::from(back);
            (day_number(y, 1, 1), (day_number(y + 1, 1, 1) - 1).min(today))
        }
    }
}

/// A summary of a period: `back` periods before the current one, local time at `utc_offset_minutes`.
pub(crate) fn summary(dir: &Path, period: StatsPeriod, back: u32, utc_offset_minutes: i32, now: i64) -> ListeningStats {
    let offset = i64::from(utc_offset_minutes) * 60;
    let today = (now + offset).div_euclid(86_400);
    let (first, last) = range(period, today, back);
    with_log(dir, |log| {
        let mut songs: HashMap<&str, (u32, f64)> = HashMap::new();
        let mut artists: HashMap<String, (String, u32, f64)> = HashMap::new();
        let mut buckets: Vec<(String, f64)> = match period {
            StatsPeriod::Year => (1..=12).map(|m| (format!("{:04}-{m:02}", civil(first).0), 0.0)).collect(),
            _ => (first..=last).map(|day| (label(day), 0.0)).collect(),
        };
        let (mut total, mut plays) = (0.0, 0u32);
        for (id, at, seconds) in &log.plays {
            let day = (at + offset).div_euclid(86_400);
            if day < first || day > last { continue; }
            total += seconds;
            plays += 1;
            let entry = songs.entry(id.as_str()).or_default();
            entry.0 += 1;
            entry.1 += seconds;
            if let Some(song) = log.songs.get(id) {
                for name in song.artists.iter().take(1) {
                    let entry = artists.entry(name.trim().to_lowercase()).or_insert_with(|| (name.trim().to_owned(), 0, 0.0));
                    entry.1 += 1;
                    entry.2 += seconds;
                }
            }
            let index = match period { StatsPeriod::Year => civil(day).1 as usize - 1, _ => (day - first) as usize };
            if let Some(bucket) = buckets.get_mut(index) { bucket.1 += seconds; }
        }
        let mut top_songs: Vec<StatSong> = songs.iter().filter_map(|(id, (count, seconds))| {
            let song = log.songs.get(*id)?;
            Some(StatSong { item: MediaItem { id: (*id).to_owned(), kind: ItemKind::Song, title: song.title.clone(), subtitle: song.artists.join(", "), artists: song.artists.clone(), artwork_url: song.artwork.clone(), duration_seconds: None, video_id: None }, plays: *count, seconds: *seconds })
        }).collect();
        top_songs.sort_by(|a, b| b.seconds.partial_cmp(&a.seconds).unwrap_or(std::cmp::Ordering::Equal).then(b.plays.cmp(&a.plays)).then(a.item.title.cmp(&b.item.title)));
        let distinct_songs = top_songs.len() as u32;
        top_songs.truncate(TOP);
        let mut top_artists: Vec<StatArtist> = artists.into_values().map(|(name, plays, seconds)| StatArtist { name, plays, seconds }).collect();
        top_artists.sort_by(|a, b| b.seconds.partial_cmp(&a.seconds).unwrap_or(std::cmp::Ordering::Equal).then(a.name.cmp(&b.name)));
        let distinct_artists = top_artists.len() as u32;
        top_artists.truncate(TOP);
        ListeningStats {
            period, from: label(first), to: label(last), minutes: (total / 60.0).floor() as u32, plays, songs: top_songs, artists: top_artists,
            days: buckets.into_iter().map(|(label, seconds)| StatDay { label, seconds }).collect(), distinct_songs, distinct_artists,
        }
    })
}

/// Forgets the whole log (Settings, Clear history).
pub(crate) fn clear(dir: &Path) {
    with_log(dir, |log| *log = Log::default());
    let _ = std::fs::remove_file(dir.join(FILE));
}

#[cfg(test)]
mod tests {
    use super::*;

    fn song(id: &str, artist: &str) -> MediaItem {
        MediaItem { id: id.into(), kind: ItemKind::Song, title: format!("Song {id}"), subtitle: String::new(), artists: vec![artist.into()], artwork_url: String::new(), duration_seconds: Some(200), video_id: None }
    }

    #[test]
    fn dates_round_trip() {
        for days in [-1000, 0, 365, 19_000, 20_423, 30_000] {
            let (y, m, d) = civil(days);
            assert_eq!(day_number(y, m, d), days);
        }
        assert_eq!(label(0), "1970-01-01");
        assert_eq!(label(day_number(2024, 2, 29)), "2024-02-29");
    }

    #[test]
    fn periods_sum_their_own_plays() {
        let dir = tempfile::tempdir().unwrap();
        // 2026-12-01 12:00 UTC.
        let now = day_number(2026, 12, 1) * 86_400 + 12 * 3600;
        note(dir.path(), &song("a", "Daft Punk"), 240.0, now - 3600);
        note(dir.path(), &song("a", "Daft Punk"), 120.0, now - 2 * 86_400);
        note(dir.path(), &song("b", "Queen"), 600.0, now - 10 * 86_400);
        note(dir.path(), &song("c", "Queen"), 3.0, now);
        let week = summary(dir.path(), StatsPeriod::Week, 0, 0, now);
        assert_eq!((week.minutes, week.plays, week.days.len()), (6, 2, 7));
        assert_eq!(week.songs[0].item.id, "a");
        assert_eq!(week.artists[0].name, "Daft Punk");
        assert_eq!(week.to, "2026-12-01");
        assert_eq!(week.days[6].seconds, 240.0);
        let month = summary(dir.path(), StatsPeriod::Month, 0, 0, now);
        assert_eq!((month.plays, month.days.len(), month.from.as_str()), (1, 1, "2026-12-01"));
        let last_month = summary(dir.path(), StatsPeriod::Month, 1, 0, now);
        assert_eq!((last_month.plays, last_month.days.len(), last_month.artists[0].name.as_str()), (2, 30, "Queen"));
        let year = summary(dir.path(), StatsPeriod::Year, 0, 0, now);
        assert_eq!((year.plays, year.days.len(), year.minutes), (3, 12, 16));
        assert_eq!(year.days[10].seconds, 720.0);
        // Moscow time moves an evening play to the next day.
        let late = summary(dir.path(), StatsPeriod::Week, 0, 180, now);
        assert_eq!(late.to, "2026-12-01");
        clear(dir.path());
        assert_eq!(summary(dir.path(), StatsPeriod::Year, 0, 0, now).plays, 0);
    }
}

//! Smart shuffle and DJ mix, as desktop Devil Music does them (`src/music-smart-shuffle-model.js`,
//! `src/music-smart-shuffle.js`, `src/music-dj-model.js`, `src/music-dj.js`), for the iPhone app.
//!
//! The beat grid comes from the desktop's own finder (`music_beats::beat_grid`) over samples the app decodes
//! itself (11025 Hz mono), since iOS cannot run ffmpeg. Tempos of analysed songs are kept on the phone
//! (`tempos.json`, the last 400), so smart shuffle can draw the next song toward the current one's tempo.
use rand::Rng;
use std::{collections::HashSet, path::Path, sync::Mutex};

use crate::MediaItem;

const DAY_MS: f64 = 86_400_000.0;
const TEMPO_FILE: &str = "tempos.json";
const TEMPOS_KEPT: usize = 400;

/// The arithmetic of a DJ transition (desktop `DJ`).
pub(crate) const CONFIDENCE: f64 = 1.6;
pub(crate) const STRETCH: f64 = 0.08;
const SHORTEST: f64 = 6.0;
const LONGEST: f64 = 20.0;
/// The stretch of each song analysed: the end of the one playing and the start of the next.
pub(crate) const TAIL: f64 = 50.0;
pub(crate) const HEAD: f64 = 40.0;

/// Smart shuffle's numbers (desktop `SMART`).
const MINIMUM: usize = 15;
pub(crate) const SHARE: f64 = 0.25;
const MAX_SHARE: f64 = 0.5;
const BACKOFF: u32 = 2;
const MAX_BACKOFF: u32 = 6;

/// A stretch of a song's beat: its tempo, one beat in seconds from the start of the song, and how far the beat
/// stands out (about 1 for none, 2 and more for a steady one).
#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct BeatGrid { pub bpm: f64, pub first: f64, pub confidence: f64 }

/// When the next song starts (`start_at`, in the current song's seconds), from where (`in_start`, in its own),
/// how long both play, and how much faster the next song plays at first to meet the current tempo (`ratio`).
#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct MixPlan { pub start_at: f64, pub in_start: f64, pub length: f64, pub beats: u32, pub ratio: f64, pub in_period: f64, pub out_period: f64 }

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FadeLevels { pub incoming: f64, pub outgoing: f64 }

/// How much faster the next song must play to meet the current tempo (half and double time allowed), with that
/// factor; None when they are too far apart to meet unheard.
pub(crate) fn match_tempo(out_bpm: f64, in_bpm: f64) -> Option<(f64, f64)> {
    if !(out_bpm > 0.0) || !(in_bpm > 0.0) { return None; }
    let mut best: Option<(f64, f64)> = None;
    for factor in [0.5, 1.0, 2.0] {
        let ratio = out_bpm / (in_bpm * factor);
        if (ratio - 1.0).abs() <= STRETCH && best.is_none_or(|(b, _)| (ratio - 1.0).abs() < (b - 1.0).abs()) { best = Some((ratio, factor)); }
    }
    best
}

fn usable(grid: &BeatGrid) -> bool { grid.bpm > 0.0 && grid.first.is_finite() && grid.confidence >= CONFIDENCE }

/// Desktop mixPlan: a whole phrase of overlap on the current song's beats, past its middle.
pub(crate) fn mix_plan(out_grid: &BeatGrid, in_grid: &BeatGrid, duration: f64) -> Option<MixPlan> {
    if !usable(out_grid) || !usable(in_grid) || !(duration > 0.0) { return None; }
    let (ratio, factor) = match_tempo(out_grid.bpm, in_grid.bpm)?;
    let period = 60.0 / out_grid.bpm;
    let mut beats: u32 = if out_grid.bpm < 100.0 { 8 } else { 16 };
    while f64::from(beats) * period > LONGEST && beats > 4 { beats /= 2; }
    if f64::from(beats) * period < SHORTEST { beats *= 2; }
    let length = f64::from(beats) * period;
    let latest = duration - length - 0.5;
    if latest < out_grid.first { return None; }
    let start_at = out_grid.first + ((latest - out_grid.first) / period).floor() * period;
    if start_at < duration * 0.5 { return None; }
    let in_period = 60.0 / (in_grid.bpm * factor);
    let mut in_start = in_grid.first;
    while in_start > 12.0 { in_start -= in_period * 4.0; }
    if in_start < 0.0 { in_start += (-in_start / in_period).ceil() * in_period; }
    Some(MixPlan { start_at, in_start, length, beats, ratio, in_period, out_period: period })
}

/// Desktop beatOffset: how far the next song's beats are from the current one's, in the next song's seconds
/// (positive when it is ahead), the nearest way round.
pub(crate) fn beat_offset(out_time: f64, out_grid: &BeatGrid, out_period: f64, in_time: f64, in_grid: &BeatGrid, in_period: f64) -> f64 {
    let out_phase = ((out_time - out_grid.first) / out_period).rem_euclid(1.0);
    let in_phase = ((in_time - in_grid.first) / in_period).rem_euclid(1.0);
    let mut difference = in_phase - out_phase;
    if difference > 0.5 { difference -= 1.0; }
    if difference < -0.5 { difference += 1.0; }
    difference * in_period
}

/// Desktop djFade: the next song is up before the middle, the current one leaves after it.
pub(crate) fn dj_fade(progress: f64) -> FadeLevels {
    let p = progress.clamp(0.0, 1.0);
    FadeLevels {
        incoming: ((p / 0.55).min(1.0) * std::f64::consts::FRAC_PI_2).sin(),
        outgoing: (((p - 0.45) / 0.55).max(0.0) * std::f64::consts::FRAC_PI_2).cos(),
    }
}

/// How readily a song comes up from the listener's history of it: heard lately or often skipped, later.
pub(crate) fn repeat_weight(last_played_ms: f64, score: f64, now_ms: f64) -> f64 {
    let mut weight = 1.0;
    if last_played_ms.is_finite() && last_played_ms > 0.0 {
        let days = (now_ms - last_played_ms) / DAY_MS;
        weight = if days < 1.0 { 0.2 } else if days < 2.0 { 0.4 } else if days < 4.0 { 0.7 } else { 1.0 };
    }
    if score.is_finite() { weight *= if score <= -4.0 { 0.35 } else if score <= -2.0 { 0.6 } else { 1.0 }; }
    weight
}

/// With DJ mix on: a song that can meet the current tempo is drawn more often, one too far from it less.
pub(crate) fn tempo_weight(current_bpm: f64, bpm: f64) -> f64 {
    if !(current_bpm > 0.0) || !(bpm > 0.0) { return 1.0; }
    if match_tempo(current_bpm, bpm).is_some() { return 2.5; }
    if [0.5, 1.0, 2.0].iter().any(|factor| (current_bpm / (bpm * factor) - 1.0).abs() <= STRETCH * 2.0) { return 1.3; }
    0.5
}

pub(crate) fn clamp_share(value: f64) -> f64 { if value.is_finite() { value.clamp(0.0, MAX_SHARE) } else { SHARE } }

/// Playlist songs between two recommendations, or None for none.
pub(crate) fn recommendation_gap(share: f64, missed: u32) -> Option<u32> {
    let value = clamp_share(share);
    if value <= 0.0 { return None; }
    let base = ((1.0 / value).round() as i64 - 1).max(1) as u32;
    Some(base + (missed / 2 * BACKOFF).min(MAX_BACKOFF))
}

/// An index drawn in proportion to the weights; uniform when they are all zero.
pub(crate) fn weighted_index(weights: &[f64], draw: f64) -> usize {
    if weights.is_empty() { return 0; }
    let draw = if draw.is_finite() { draw.clamp(0.0, 0.999_999) } else { 0.0 };
    let total: f64 = weights.iter().map(|w| w.max(0.0)).sum();
    if total <= 0.0 { return ((draw * weights.len() as f64) as usize).min(weights.len() - 1); }
    let mut target = draw * total;
    for (index, weight) in weights.iter().enumerate() {
        let weight = weight.max(0.0);
        if target < weight { return index; }
        target -= weight;
    }
    weights.len() - 1
}

// ---------------------------------------------------------------------------------------------------------------
// Tempos

static TEMPOS: Mutex<Option<Vec<(String, f64)>>> = Mutex::new(None);

fn tempos(dir: &Path) -> std::sync::MutexGuard<'static, Option<Vec<(String, f64)>>> {
    let mut guard = TEMPOS.lock().unwrap_or_else(|p| p.into_inner());
    if guard.is_none() {
        let saved: Vec<(String, f64)> = std::fs::read(dir.join(TEMPO_FILE)).ok().and_then(|bytes| serde_json::from_slice(&bytes).ok()).unwrap_or_default();
        *guard = Some(saved.into_iter().filter(|(id, bpm)| !id.is_empty() && *bpm > 0.0).collect());
    }
    guard
}

/// Keeps a song's tempo when its beat was clear enough.
pub(crate) fn learn(dir: &Path, id: &str, grid: &BeatGrid) {
    if id.is_empty() || !(grid.bpm > 0.0) || grid.confidence < CONFIDENCE { return; }
    let mut guard = tempos(dir);
    let list = guard.get_or_insert_with(Vec::new);
    list.retain(|(known, _)| known != id);
    list.push((id.to_owned(), (grid.bpm * 10.0).round() / 10.0));
    if list.len() > TEMPOS_KEPT { let extra = list.len() - TEMPOS_KEPT; list.drain(..extra); }
    if let Ok(text) = serde_json::to_vec(&*list) { let _ = std::fs::write(dir.join(TEMPO_FILE), text); }
}

pub(crate) fn tempo_of(dir: &Path, id: &str) -> Option<f64> {
    tempos(dir).as_ref()?.iter().find(|(known, _)| known == id).map(|(_, bpm)| *bpm)
}

/// The artist a song is by, for spreading them out (desktop `artistOf`): the first linked artist, else the
/// subtitle's first part.
fn artist_of(item: &MediaItem) -> String {
    let name = item.artists.first().cloned().unwrap_or_else(|| item.subtitle.split(" \u{b7} ").next().unwrap_or("").split(" \u{2022} ").next().unwrap_or("").to_owned());
    name.trim().to_lowercase()
}

/// The shuffled order (desktop `createPlaybackOrder` with `spreadDraw` and the shuffle weights): each next song is
/// drawn in proportion to how readily it should come up (heard lately or often skipped: later) and, with smart
/// shuffle and DJ mix on (`dj`), how well it meets the tempo of the song before it; a song by the same artist as
/// the one before is drawn again, up to four times, when the pool allows it.
pub(crate) fn smart_order(dir: &Path, items: Vec<MediaItem>, dj: bool, first_bpm: Option<f64>, history: &dyn Fn(&str) -> Option<(f64, f64)>, now_ms: f64) -> Vec<MediaItem> {
    let mut rng = rand::rng();
    smart_order_with(dir, items, dj, first_bpm, history, now_ms, &mut || rng.random::<f64>(), None)
}

#[allow(clippy::too_many_arguments)]
fn smart_order_with(dir: &Path, items: Vec<MediaItem>, dj: bool, first_bpm: Option<f64>, history: &dyn Fn(&str) -> Option<(f64, f64)>, now_ms: f64, random: &mut dyn FnMut() -> f64, previous: Option<String>) -> Vec<MediaItem> {
    let mut pool: Vec<(MediaItem, f64, Option<f64>)> = items.into_iter().map(|item| {
        let weight = history(&item.id).map_or(1.0, |(last, score)| repeat_weight(last, score, now_ms));
        let bpm = if dj { tempo_of(dir, &item.id) } else { None };
        (item, weight, bpm)
    }).collect();
    let mut order = Vec::with_capacity(pool.len());
    let mut current = first_bpm;
    let mut last_artist = previous;
    while !pool.is_empty() {
        let weights: Vec<f64> = pool.iter().map(|(_, weight, bpm)| weight * current.zip(*bpm).map_or(1.0, |(c, b)| tempo_weight(c, b))).collect();
        let mut index = weighted_index(&weights, random());
        for _ in 0..4 {
            let same = last_artist.as_deref().is_some_and(|artist| !artist.is_empty() && artist_of(&pool[index].0) == artist);
            if !same || pool.len() < 2 { break; }
            index = weighted_index(&weights, random());
        }
        let (item, _, bpm) = pool.remove(index);
        if bpm.is_some() { current = bpm; }
        last_artist = Some(artist_of(&item));
        order.push(item);
    }
    order
}

// ---------------------------------------------------------------------------------------------------------------
// Smart shuffle state (desktop createSmartShuffle, without its storage: the app keeps the switch and the share)

#[derive(Default)]
struct SmartState { ids: HashSet<String>, since: u32, missed: u32, pending: Option<String>, pool: Vec<MediaItem> }

/// One listening of smart shuffle: which queued songs are its recommendations, how many playlist songs played
/// since the last one, how many in a row were skipped, and the recommendations waiting their turn.
#[derive(uniffi::Object, Default)]
pub struct SmartShuffle { state: Mutex<SmartState> }

#[uniffi::export]
impl SmartShuffle {
    #[uniffi::constructor]
    pub fn new() -> Self { Self::default() }

    /// A song started. True when a recommendation should follow it.
    pub fn started(&self, id: String, playlist_size: u32, share: f64) -> bool {
        let mut state = self.state.lock().unwrap_or_else(|p| p.into_inner());
        if state.ids.contains(&id) {
            if state.pending.as_deref() == Some(id.as_str()) { state.pending = None; }
            state.since = 0;
            return false;
        }
        state.since += 1;
        state.pending.is_none() && playlist_size as usize >= MINIMUM && recommendation_gap(share, state.missed).is_some_and(|gap| state.since >= gap)
    }

    /// A song ended or was skipped: recommendations skipped in a row space the next ones out.
    pub fn finished(&self, id: String, skipped: bool) {
        let mut state = self.state.lock().unwrap_or_else(|p| p.into_inner());
        if state.ids.contains(&id) { state.missed = if skipped { state.missed + 1 } else { 0 }; }
    }

    /// Recommendations for this playlist, best first (at most 30 wait).
    pub fn offer(&self, items: Vec<MediaItem>) {
        let mut state = self.state.lock().unwrap_or_else(|p| p.into_inner());
        let mut known: HashSet<String> = state.pool.iter().map(|item| item.id.clone()).collect();
        for item in items {
            if item.id.is_empty() || state.ids.contains(&item.id) || !known.insert(item.id.clone()) { continue; }
            state.pool.push(item);
        }
        state.pool.truncate(30);
    }

    /// The next waiting recommendation not in `queued`, marked as on its way.
    pub fn take(&self, queued: Vec<String>) -> Option<MediaItem> {
        let mut state = self.state.lock().unwrap_or_else(|p| p.into_inner());
        while !state.pool.is_empty() {
            let item = state.pool.remove(0);
            if queued.contains(&item.id) || state.ids.contains(&item.id) { continue; }
            state.ids.insert(item.id.clone());
            state.pending = Some(item.id.clone());
            return Some(item);
        }
        None
    }

    pub fn waiting(&self) -> u32 { self.state.lock().unwrap_or_else(|p| p.into_inner()).pool.len() as u32 }

    /// Whether a queued song is one of smart shuffle's recommendations.
    pub fn is_recommendation(&self, id: String) -> bool { self.state.lock().unwrap_or_else(|p| p.into_inner()).ids.contains(&id) }

    /// A recommendation kept or turned down by the listener: it is no longer one.
    pub fn forget(&self, id: String) {
        let mut state = self.state.lock().unwrap_or_else(|p| p.into_inner());
        state.ids.remove(&id);
        if state.pending.as_deref() == Some(id.as_str()) { state.pending = None; }
    }

    /// A new playlist, or smart shuffle switched off: start over. Answers the recommendations to take out.
    pub fn reset(&self) -> Vec<String> {
        let mut state = self.state.lock().unwrap_or_else(|p| p.into_inner());
        let taken: Vec<String> = state.ids.drain().collect();
        *state = SmartState::default();
        taken
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn grid(bpm: f64, first: f64) -> BeatGrid { BeatGrid { bpm, first, confidence: 2.5 } }

    #[test]
    fn tempos_meet_within_the_stretch_in_half_and_double_time() {
        assert!(match_tempo(128.0, 124.0).is_some());
        assert_eq!(match_tempo(128.0, 64.0).unwrap().1, 2.0, "half time plays doubled");
        assert!(match_tempo(128.0, 100.0).is_none());
        assert!(match_tempo(0.0, 120.0).is_none());
    }

    #[test]
    fn a_mix_is_a_phrase_on_the_beat_past_the_middle() {
        let plan = mix_plan(&grid(128.0, 0.3), &grid(126.0, 0.5), 200.0).unwrap();
        assert_eq!(plan.beats, 16);
        assert!((plan.length - 16.0 * 60.0 / 128.0).abs() < 1e-9);
        assert!(plan.start_at + plan.length <= 200.0 - 0.5 && plan.start_at >= 100.0);
        let phase = ((plan.start_at - 0.3) / (60.0 / 128.0)).fract();
        assert!(phase.min(1.0 - phase) < 1e-6);
        assert!(mix_plan(&grid(128.0, 0.3), &grid(90.0, 0.5), 200.0).is_none());
        assert!(mix_plan(&BeatGrid { confidence: 1.0, ..grid(128.0, 0.3) }, &grid(128.0, 0.5), 200.0).is_none());
        let slow = mix_plan(&grid(80.0, 0.0), &grid(80.0, 0.0), 240.0).unwrap();
        assert_eq!(slow.beats, 8);
    }

    #[test]
    fn fades_and_offsets_follow_the_desktop() {
        let start = dj_fade(0.0);
        assert!((start.incoming - 0.0).abs() < 1e-9 && (start.outgoing - 1.0).abs() < 1e-9);
        let end = dj_fade(1.0);
        assert!((end.incoming - 1.0).abs() < 1e-9 && end.outgoing.abs() < 1e-9);
        let offset = beat_offset(10.0, &grid(120.0, 0.0), 0.5, 5.1, &grid(120.0, 0.0), 0.5);
        assert!((offset - 0.1).abs() < 1e-9);
    }

    #[test]
    fn weights_and_gaps() {
        let now = 10.0 * DAY_MS;
        assert_eq!(repeat_weight(now - 0.5 * DAY_MS, 0.0, now), 0.2);
        assert_eq!(repeat_weight(now - 3.0 * DAY_MS, -5.0, now), 0.7 * 0.35);
        assert_eq!(repeat_weight(0.0, f64::NAN, now), 1.0);
        assert_eq!(tempo_weight(128.0, 126.0), 2.5);
        assert_eq!(tempo_weight(128.0, 0.0), 1.0);
        assert_eq!(recommendation_gap(0.25, 0), Some(3));
        assert_eq!(recommendation_gap(0.25, 4), Some(7));
        assert_eq!(recommendation_gap(0.0, 0), None);
        assert_eq!(weighted_index(&[0.0, 1.0, 0.0], 0.5), 1);
        assert_eq!(weighted_index(&[0.0, 0.0], 0.9), 1);
    }

    #[test]
    fn smart_shuffle_spaces_recommendations_out() {
        let shuffle = SmartShuffle::new();
        let item = |id: &str| MediaItem { id: id.into(), kind: crate::ItemKind::Song, title: id.into(), subtitle: String::new(), artists: vec![], artwork_url: String::new(), duration_seconds: None, video_id: None };
        assert!(!shuffle.started("a".into(), 20, 0.25));
        assert!(!shuffle.started("b".into(), 20, 0.25));
        assert!(shuffle.started("c".into(), 20, 0.25));
        assert!(!shuffle.started("d".into(), 10, 0.25), "small playlists get none");
        shuffle.offer(vec![item("r1"), item("r2"), item("r1")]);
        assert_eq!(shuffle.waiting(), 2);
        assert_eq!(shuffle.take(vec!["r1".into()]).unwrap().id, "r2");
        assert!(shuffle.is_recommendation("r2".into()));
        assert!(!shuffle.started("e".into(), 20, 0.25), "one waits at a time");
        assert!(!shuffle.started("r2".into(), 20, 0.25));
        assert_eq!(shuffle.reset(), vec!["r2".to_owned()]);
        assert_eq!(shuffle.waiting(), 0);
    }

    #[test]
    fn the_same_artist_is_drawn_again_when_the_pool_allows() {
        let dir = tempfile::tempdir().unwrap();
        let item = |id: &str, artist: &str| MediaItem { id: id.into(), kind: crate::ItemKind::Song, title: id.into(), subtitle: String::new(), artists: vec![artist.into()], artwork_url: String::new(), duration_seconds: None, video_id: None };
        // The first draw always lands on the first song; the redraw on the last.
        let draws = [0.0, 0.0, 0.99, 0.0, 0.0];
        let mut next = 0;
        let mut random = || { let value = draws.get(next).copied().unwrap_or(0.0); next += 1; value };
        let order = smart_order_with(dir.path(), vec![item("a", "One"), item("b", "One"), item("c", "Two")], false, None, &|_| None, 0.0, &mut random, None);
        assert_eq!(order[0].id, "a");
        assert_eq!(order[1].id, "c", "a song by another artist follows when there is one");
        // Songs heard today come up less readily: with a draw in the middle, the fresh song wins.
        let heard = |id: &str| (id == "a").then_some((1_000.0, 0.0));
        let mut middle = || 0.5;
        let order = smart_order_with(dir.path(), vec![item("a", "One"), item("c", "Two")], false, None, &heard, 2_000.0, &mut middle, None);
        assert_eq!(order[0].id, "c");
    }

    #[test]
    fn smart_order_keeps_every_song_and_learns_tempos() {
        let dir = tempfile::tempdir().unwrap();
        learn(dir.path(), "a", &grid(128.0, 0.0));
        learn(dir.path(), "b", &BeatGrid { confidence: 1.0, ..grid(90.0, 0.0) });
        assert_eq!(tempo_of(dir.path(), "a"), Some(128.0));
        assert_eq!(tempo_of(dir.path(), "b"), None);
        let item = |id: &str| MediaItem { id: id.into(), kind: crate::ItemKind::Song, title: id.into(), subtitle: String::new(), artists: vec![], artwork_url: String::new(), duration_seconds: None, video_id: None };
        let order = smart_order(dir.path(), vec![item("a"), item("b"), item("c")], true, Some(126.0), &|_| None, 0.0);
        let mut ids: Vec<String> = order.into_iter().map(|item| item.id).collect();
        ids.sort();
        assert_eq!(ids, ["a", "b", "c"]);
    }
}

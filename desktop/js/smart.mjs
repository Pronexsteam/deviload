// From Deviload's music-smart-shuffle-model.js by port.mjs.
// Smart shuffle: the playlist in a mixed order with recommendations in its spirit worked in, like Spotify's,
// plus three things of our own. Songs heard in the last days and songs usually skipped come up later; the share
// of new songs is the listener's choice; and with DJ mix on, the next song is drawn toward the current tempo,
// so a shuffled playlist plays like a set.
import { DJ, matchTempo } from "mix.mjs";

const DAY = 86400000;

export const SMART = {
  // Recommendations join playlists of at least this many songs, as in Spotify.
  minimum: 15,
  // A quarter of the songs by default: one after every three of the playlist.
  share: 0.25,
  maxShare: 0.5,
  // Two recommendations skipped in a row space the next ones out by this many songs more.
  backoff: 2,
  maxBackoff: 6,
};

/** How readily a song comes up, from the listener's history of it: heard lately or often skipped, later. */
export function repeatWeight(entry, now = Date.now()) {
  if (!entry || typeof entry !== "object") return 1;
  let weight = 1;
  const last = Number(entry.lastPlayed);
  if (Number.isFinite(last) && last > 0) {
    const days = (now - last) / DAY;
    weight = days < 1 ? 0.2 : days < 2 ? 0.4 : days < 4 ? 0.7 : 1;
  }
  const score = Number(entry.score);
  if (Number.isFinite(score)) weight *= score <= -4 ? 0.35 : score <= -2 ? 0.6 : 1;
  return weight;
}

/** With DJ mix on: a song that can meet the current tempo is drawn more often, one too far from it less. */
export function tempoWeight(currentBpm, bpm) {
  if (!(currentBpm > 0) || !(bpm > 0)) return 1;
  if (matchTempo(currentBpm, bpm)) return 2.5;
  // Close enough to blend after a short ease, though not to beat-match outright.
  for (const factor of [0.5, 1, 2])
    if (Math.abs(currentBpm / (bpm * factor) - 1) <= DJ.stretch * 2) return 1.3;
  return 0.5;
}

/** A share of new songs as the slider gives it, 0 to 50 percent. */
export function clampShare(value) {
  const number = Number(value);
  return Number.isFinite(number) ? Math.max(0, Math.min(SMART.maxShare, number)) : SMART.share;
}

/** Playlist songs to play between two recommendations, or Infinity for none. */
export function recommendationGap(share, missed = 0) {
  const value = clampShare(share);
  if (value <= 0) return Infinity;
  const base = Math.max(1, Math.round(1 / value) - 1);
  const backoff = Math.min(SMART.maxBackoff, Math.floor(Math.max(0, missed) / 2) * SMART.backoff);
  return base + backoff;
}

/** Whether a recommendation goes in now: a big enough playlist, enough of its songs since the last one. */
export function recommendationDue({ playlistSize, since, share, missed }) {
  return playlistSize >= SMART.minimum && since >= recommendationGap(share, missed);
}

/** An index into the pool, drawn in proportion to the weights; uniform when they are all equal or missing. */
export function weightedIndex(weights, random = Math.random) {
  const total = weights.reduce((sum, weight) => sum + (weight > 0 ? weight : 0), 0);
  const value = Number(random());
  const draw = Number.isFinite(value) ? Math.max(0, Math.min(0.999999, value)) : 0;
  if (!(total > 0)) return Math.min(weights.length - 1, Math.floor(draw * weights.length));
  let target = draw * total;
  for (let index = 0; index < weights.length; index++) {
    const weight = weights[index] > 0 ? weights[index] : 0;
    if (target < weight) return index;
    target -= weight;
  }
  return weights.length - 1;
}

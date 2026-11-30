import test from "node:test";
import assert from "node:assert/strict";
import {
  SMART,
  repeatWeight,
  tempoWeight,
  clampShare,
  recommendationGap,
  recommendationDue,
  weightedIndex,
} from "../src/music-smart-shuffle-model.js";
import { createPlaybackOrder } from "../src/music-session.js";

const DAY = 86400000;
const now = Date.UTC(2026, 10, 30, 12);

test("songs heard lately or often skipped come up later", () => {
  assert.equal(repeatWeight(undefined, now), 1, "a song never heard is drawn as usual");
  assert.equal(repeatWeight({ lastPlayed: now - 3600000 }, now), 0.2, "heard an hour ago");
  assert.equal(repeatWeight({ lastPlayed: now - 1.5 * DAY }, now), 0.4, "heard yesterday");
  assert.equal(repeatWeight({ lastPlayed: now - 3 * DAY }, now), 0.7);
  assert.equal(repeatWeight({ lastPlayed: now - 10 * DAY }, now), 1, "a week and more ago counts as fresh");
  assert.equal(repeatWeight({ lastPlayed: now - 10 * DAY, score: -3 }, now), 0.6, "often skipped");
  assert.equal(repeatWeight({ lastPlayed: now - 10 * DAY, score: -6 }, now), 0.35);
  assert.equal(repeatWeight({ score: 5 }, now), 1, "a liked song is not held back");
});

test("with DJ mix a song near the current tempo is drawn more often", () => {
  assert.equal(tempoWeight(0, 120), 1, "an unknown tempo changes nothing");
  assert.equal(tempoWeight(120, 0), 1);
  assert.equal(tempoWeight(120, 124), 2.5, "close enough to beat-match");
  assert.equal(tempoWeight(120, 62), 2.5, "half time counts");
  assert.equal(tempoWeight(120, 135), 1.3, "close, though not to match outright");
  assert.equal(tempoWeight(120, 160), 0.5, "too far apart");
});

test("the slider sets how many new songs join, and skipping them spaces them out", () => {
  assert.equal(clampShare(0.9), SMART.maxShare);
  assert.equal(clampShare(-1), 0);
  assert.equal(clampShare("x"), SMART.share);
  assert.equal(recommendationGap(0), Infinity, "familiar only: no recommendations");
  assert.equal(recommendationGap(0.25), 3, "one after every three, as in Spotify");
  assert.equal(recommendationGap(0.5), 1, "half: one after every song, never two in a row");
  assert.equal(recommendationGap(0.1), 9);
  assert.equal(recommendationGap(0.25, 1), 3, "one skip is not a pattern");
  assert.equal(recommendationGap(0.25, 2), 5, "two skipped in a row: fewer");
  assert.equal(recommendationGap(0.25, 20), 3 + SMART.maxBackoff, "never switched off by skipping");
  assert.equal(recommendationDue({ playlistSize: 14, since: 10, share: 0.25, missed: 0 }), false);
  assert.equal(recommendationDue({ playlistSize: 15, since: 2, share: 0.25, missed: 0 }), false);
  assert.equal(recommendationDue({ playlistSize: 15, since: 3, share: 0.25, missed: 0 }), true);
});

test("a weighted draw follows the weights", () => {
  assert.equal(
    weightedIndex([1, 1, 1, 1], () => 0.6),
    2,
    "equal weights draw evenly",
  );
  assert.equal(
    weightedIndex([0, 0, 5], () => 0.1),
    2,
    "only the weighted one can come up",
  );
  assert.equal(
    weightedIndex([3, 1], () => 0.74),
    0,
  );
  assert.equal(
    weightedIndex([3, 1], () => 0.76),
    1,
  );
  assert.equal(
    weightedIndex([0, 0], () => 0.6),
    1,
    "no weights at all fall back to an even draw",
  );
});

test("shuffle draws by the weights it is given", () => {
  const songs = ["a", "b", "c", "d"].map(id => ({ id, title: id, artists: [id] }));
  const order = createPlaybackOrder(() => 0.5);
  order.reset("a");
  order.weights(item => (item.id === "d" ? 1 : 0));
  assert.equal(songs[order.next(songs, 0, false, true)].id, "d");
  order.weights(null);
  order.reset("a");
  assert.notEqual(order.next(songs, 0, false, true), 0);
});

test("smart shuffle puts one recommendation after every three playlist songs, never two in a row", async () => {
  const { createSmartShuffle } = await import("../src/music-smart-shuffle.js");
  const store = new Map();
  const storage = { getItem: key => store.get(key) ?? null, setItem: (key, value) => store.set(key, value) };
  const smart = createSmartShuffle({ storage });
  assert.equal(smart.enabled, true, "on until turned off in Settings");
  assert.equal(smart.share, SMART.share);
  smart.offer([{ id: "r1" }, { id: "r2" }, { id: "p2" }]);
  assert.equal(smart.started("p1", 20), false);
  assert.equal(smart.started("p2", 20), false);
  assert.equal(smart.started("p3", 20), true, "after the third song one is due");
  const pick = smart.take(id => id === "r1");
  assert.equal(pick.id, "r2", "a song already in the queue is passed over");
  assert.equal(smart.has("r2"), true);
  assert.equal(smart.started("p4", 20), false, "while one is on its way no second one is asked for");
  assert.equal(smart.started("r2", 20), false, "the recommendation itself does not count");
  assert.equal(smart.started("p5", 10), false, "a short playlist gets none");
  smart.finished("r2", true);
  assert.equal(smart.missed, 1);
  smart.forget("r2");
  assert.equal(smart.has("r2"), false);
  assert.deepEqual(smart.reset(), []);
  smart.setShare(0);
  assert.equal(smart.share, 0);
  for (const id of ["a", "b", "c", "d", "e"]) assert.equal(smart.started(id, 40), false, "familiar only");
  smart.setEnabled(false);
  assert.equal(smart.enabled, false);
});

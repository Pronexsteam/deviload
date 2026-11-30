import test from "node:test";
import assert from "node:assert/strict";
import { personalShelves } from "../src/music-home-shelves.js";

const DAY = 86400000;
const now = Date.UTC(2026, 11, 1);
const song = id => ({ kind: "song", id, title: id });
const entry = (id, plays, score, daysAgo) => ({
  item: song(id),
  plays,
  score,
  lastPlayed: now - daysAgo * DAY,
});

test("the home gets shelves from what this device knows, each song on one shelf only", () => {
  const shelves = personalShelves({
    now,
    entries: {
      a: entry("a", 9, 5, 2),
      b: entry("b", 3, 2, 1),
      c: entry("c", 1, 4, 40),
      d: entry("d", 6, 6, 30),
      e: entry("e", 5, -3, 1),
      old: entry("old", 9, 5, 90),
    },
    favorites: [song("a"), song("f")],
    collections: [
      { kind: "artist", id: "UC1", title: "Artist" },
      { kind: "album", id: "MPRE1", title: "Album" },
      { kind: "playlist", id: "VL1", title: "List" },
    ],
    shown: new Set(["b"]),
    minimum: 1,
  });
  const byKey = Object.fromEntries(shelves.map(shelf => [shelf.key, shelf.items.map(item => item.id)]));
  assert.deepEqual(byKey.again, ["a", "d"], "played often lately; b is already shown, e is disliked");
  assert.deepEqual(byKey.liked, ["f"], "a liked song already on Listen again is not repeated");
  assert.deepEqual(byKey.forgotten, ["old", "c"], "loved and not heard for three weeks");
  assert.deepEqual(byKey.artists, ["UC1"]);
  assert.deepEqual(byKey.saved, ["MPRE1", "VL1"]);
});

test("a new listener gets no empty shelves", () => {
  assert.deepEqual(personalShelves({ now }), []);
  assert.deepEqual(personalShelves({ now, entries: null, favorites: [], collections: [] }), []);
});

test("a shelf with fewer than four cards waits until it has more", () => {
  const shelves = personalShelves({ now, favorites: [song("x"), song("y")] });
  assert.deepEqual(shelves, []);
});

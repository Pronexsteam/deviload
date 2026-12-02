import test from "node:test";
import assert from "node:assert/strict";
import ru from "../src/locales/ru.js";
import es from "../src/locales/es.js";
import {
  daylistSlot,
  slotOf,
  buildDaylist,
  daylistTitle,
  describe,
  genresIn,
  readDaylistClock,
  recordDaylistPlay,
  stableNoise,
  DAYLIST,
} from "../src/music-daylist-model.js";

const translate = table => (key, params = {}) =>
  String(table?.[key] ?? key).replace(/\{(\w+)\}/g, (_, name) => params[name] ?? "");
const at = (day, hour, minute = 0) => new Date(2026, 11, day, hour, minute).getTime(); // 2026-12-07 is a Monday.
const song = (id, artist, extra = {}) => ({ kind: "song", id, title: `Song ${id}`, artists: [artist], ...extra });
const history = (count, { now = at(11, 19), artists = 20, plays = 3, score = 3 } = {}) =>
  Object.fromEntries(
    Array.from({ length: count }, (_, i) => {
      const item = song(`id${String(i).padStart(9, "0")}`, `Artist ${i % artists}`);
      return [item.id, { item, plays, score, lastPlayed: now - (i + 5) * 86400000 }];
    }),
  );

test("the day has four parts and a night after midnight belongs to the day before", () => {
  assert.deepEqual([4, 5, 10, 11, 16, 17, 21, 22, 23, 0].map(slotOf), [
    "night", "morning", "morning", "afternoon", "afternoon", "evening", "evening", "night", "night", "night",
  ]);
  const friday = daylistSlot(at(11, 19));
  assert.equal(friday.slot, "evening");
  assert.equal(friday.weekday, 5);
  assert.equal(friday.weekend, false);
  assert.equal(friday.next, at(11, 22), "the evening's daylist lasts until the night begins");
  const late = daylistSlot(at(12, 1, 30));
  assert.equal(late.slot, "night");
  assert.equal(late.weekday, 5, "1:30 on Saturday is still Friday night");
  assert.equal(late.key, daylistSlot(at(11, 23)).key, "one night, one daylist");
  assert.equal(late.next, at(12, 5));
  const saturday = daylistSlot(at(12, 9));
  assert.equal(saturday.weekend, true);
  assert.equal(saturday.bucket, "morning:weekend");
});

test("the title names the day, the part of the day, a mood and a genre in each language", () => {
  const friday = { weekday: 5, slot: "evening", mood: "chill", genre: "indie" };
  assert.equal(daylistTitle(friday, translate(null)), "Friday evening chill indie");
  assert.equal(daylistTitle(friday, translate(ru)), "\u041f\u044f\u0442\u043d\u0438\u0447\u043d\u044b\u0439 \u0432\u0435\u0447\u0435\u0440\u043d\u0438\u0439 \u0441\u043f\u043e\u043a\u043e\u0439\u043d\u044b\u0439 \u0438\u043d\u0434\u0438");
  assert.equal(daylistTitle(friday, translate(es)), "Indie relajado de viernes al anochecer");
  // Without a genre the mood names a mix.
  assert.equal(daylistTitle({ weekday: 1, slot: "morning", mood: "upbeat", genre: "" }, translate(null)), "Monday morning upbeat mix");
  assert.equal(daylistTitle({ weekday: 0, slot: "night", mood: "dreamy", genre: "" }, translate(es)), "Mix soñador de domingo por la noche");
  // Every day and part of the day has its phrase in both translations.
  for (let weekday = 0; weekday < 7; weekday++)
    for (const slot of ["morning", "afternoon", "evening", "night"])
      for (const table of [ru, es]) {
        const title = daylistTitle({ weekday, slot, mood: "fresh", genre: "rock" }, translate(table));
        assert.ok(!/[{}]/.test(title) && !/^[a-z]/.test(title), title);
        assert.ok(!/(Sunday|Monday|Tuesday|Wednesday|Thursday|Friday|Saturday)/.test(title), title);
      }
});

test("genre words come from playlist names and titles, the longer name first", () => {
  assert.deepEqual(genresIn("My K-Pop favourites"), ["k-pop"]);
  assert.deepEqual(genresIn("\u0420\u0443\u0441\u0441\u043a\u0438\u0439 \u0440\u043e\u043a"), ["rock"]);
  assert.deepEqual(genresIn("trap and rap"), ["rap", "trap"]);
  assert.deepEqual(genresIn("Live Forever"), []);
  assert.deepEqual(genresIn("Popcorn"), [], "a genre is a whole word");
});

test("too little history makes no daylist; enough makes a bounded, varied one", () => {
  assert.equal(buildDaylist({ entries: history(DAYLIST.minimum - 1), time: at(11, 19) }), null);
  const list = buildDaylist({ entries: history(120), time: at(11, 19) });
  assert.equal(list.items.length, DAYLIST.size);
  const perArtist = new Map();
  for (const item of list.items) perArtist.set(item.artists[0], (perArtist.get(item.artists[0]) || 0) + 1);
  assert.ok(Math.max(...perArtist.values()) <= DAYLIST.perArtist);
  for (let i = 1; i < list.items.length; i++)
    assert.notEqual(list.items[i].artists[0], list.items[i - 1].artists[0], "the same artist twice in a row is moved apart");
});

test("a daylist stays put within its part of the day and changes with the next", () => {
  const entries = history(120);
  const a = buildDaylist({ entries, time: at(11, 18) }),
    b = buildDaylist({ entries, time: at(11, 21, 50) }),
    c = buildDaylist({ entries, time: at(11, 22, 5) });
  assert.deepEqual(a.items.map(item => item.id), b.items.map(item => item.id));
  assert.equal(a.key, b.key);
  assert.notEqual(c.key, a.key);
  assert.notDeepEqual(c.items.map(item => item.id), a.items.map(item => item.id));
  assert.equal(stableNoise("x"), stableNoise("x"));
});

test("songs heard at this time of day lead, skipped ones never come and hidden ones stay out", () => {
  const entries = history(60);
  const evening = Object.values(entries).slice(40, 50).map(entry => entry.item);
  const clock = readDaylistClock(null);
  for (const item of evening) for (let i = 0; i < 6; i++) recordDaylistPlay(clock, item, at(10, 19));
  const skipped = Object.values(entries)[0];
  skipped.score = -3;
  const hidden = new Set([Object.values(entries)[1].item.id]);
  const list = buildDaylist({ entries, clock, hidden, time: at(11, 20) });
  const top = new Set(list.items.slice(0, 15).map(item => item.id));
  assert.ok(evening.filter(item => top.has(item.id)).length >= 6, "evening songs come first in the evening");
  assert.ok(!list.items.some(item => item.id === skipped.item.id));
  assert.ok(!list.items.some(item => hidden.has(item.id)));
  const restored = readDaylistClock(JSON.parse(JSON.stringify(clock)));
  assert.deepEqual(restored.buckets["evening:weekday"].songs, clock.buckets["evening:weekday"].songs);
  assert.deepEqual(readDaylistClock({ buckets: { "evening:weekday": { songs: { "bad id!": 3 } }, x: 1 } }).buckets, {
    "evening:weekday": { songs: {}, artists: {} },
  });
});

test("the mood comes from titles, then tempo, then the time of day; a genre needs a quarter of the songs", () => {
  const rows = Array.from({ length: 12 }, (_, i) => ({ item: song(`s${i}`, `A${i}`), entry: { plays: 4, lastPlayed: at(10, 12) } }));
  const slot = daylistSlot(at(11, 19));
  const playlists = [{ name: "Indie nights", items: rows.slice(0, 4).map(row => row.item) }];
  assert.deepEqual(describe(rows, { slot, playlists, time: at(11, 19) }).genre, "indie");
  assert.equal(describe(rows, { slot, playlists: [{ name: "Indie", items: rows.slice(0, 2).map(row => row.item) }], time: at(11, 19) }).genre, "");
  assert.equal(describe(rows, { slot, tempoOf: () => 130, time: at(11, 19) }).mood, "energetic");
  assert.equal(describe(rows, { slot, tempoOf: () => 80, time: at(11, 19) }).mood, "mellow");
  const acoustic = rows.map((row, i) => (i < 4 ? { ...row, item: { ...row.item, title: `Song ${i} (Acoustic)` } } : row));
  assert.equal(describe(acoustic, { slot, tempoOf: () => 130, time: at(11, 19) }).mood, "acoustic");
  const quiet = describe(rows, { slot, time: at(11, 19) }).mood;
  assert.ok(["chill", "dreamy"].includes(quiet), quiet);
});

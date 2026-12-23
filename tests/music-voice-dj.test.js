import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { DJ_LINES } from "../src/music-voice-dj-lines.js";
import { moduleText } from "../scripts/dj-lines/build-table.mjs";
import {
  chooseLine,
  nextGap,
  quietReason,
  readVoiceDj,
  trackFacts,
  energyChange,
  djMoment,
  DJ_FREQUENCIES,
  DJ_DUCK,
} from "../src/music-voice-dj-model.js";
import { createMusicDecks } from "../src/music-decks.js";

const root = fileURLToPath(new URL("../", import.meta.url));
const at = (day, hour) => new Date(2026, 11, day, hour, 15).getTime(); // 2026-12-07 is a Monday.
const fixed = value => () => value;
const ids = lines => lines.map(line => line.id);

test("every recorded line is in the runtime table, with its audio in Russian and English, and no text", () => {
  const source = JSON.parse(readFileSync(root + "scripts/dj-lines/lines.json", "utf8"));
  assert.deepEqual(ids(DJ_LINES), source.lines.map(line => line.id));
  for (const line of DJ_LINES)
    for (const language of ["ru", "en"])
      assert.ok(existsSync(`${root}src/assets/dj/${language}/${line.id}.mp3`), `${language}/${line.id}.mp3`);
  const table = readFileSync(root + "src/music-voice-dj-lines.js", "utf8");
  assert.equal(table.replace(/\r\n/g, "\n"), moduleText(), "the table is generated from lines.json");
  assert.ok(!/\p{Script=Cyrillic}/u.test(table));
});

test("the first song of a session gets a greeting for the time of day or the day", () => {
  const morning = chooseLine(DJ_LINES, { time: at(8, 8), first: true, songsSince: 0, gap: 5 }, { random: fixed(0.9) });
  assert.equal(morning.kind, "time");
  assert.ok(morning.slots.includes("morning"));
  // Half the time the day speaks instead: Friday night has its own lines.
  const friday = chooseLine(DJ_LINES, { time: at(11, 21), first: true }, { random: fixed(0.1) });
  assert.equal(friday.kind, "day");
  assert.ok(friday.days.includes(5));
  // A Monday line never plays on a Friday.
  const lines = new Set();
  for (let i = 0; i < 40; i++) lines.add(chooseLine(DJ_LINES, { time: at(11, 21), first: true }, { random: fixed(i / 40) })?.id);
  assert.ok(![...lines].some(id => id?.startsWith("monday")));
});

test("no line repeats within a session; when a kind runs out the next one fits, then silence", () => {
  const used = new Set();
  const context = { time: at(9, 15), songsSince: 10, gap: 2, track: { top: true } };
  const spoken = [];
  for (let i = 0; i < 40; i++) {
    const line = chooseLine(DJ_LINES, context, { used, random: Math.random });
    if (!line) break;
    assert.ok(!used.has(line.id), "never twice");
    used.add(line.id);
    spoken.push(line);
  }
  assert.deepEqual(spoken.slice(0, 5).map(line => line.kind), ["top", "top", "top", "top", "top"]);
  assert.ok(spoken.slice(5).every(line => line.kind === "generic"), "then only the lines for any time");
  assert.equal(chooseLine(DJ_LINES, context, { used }), null, "every line spoken: the DJ stays quiet");
});

test("ordinary lines wait for the frequency's gap; the special moments do not", () => {
  const base = { time: at(9, 15), songsSince: 1, gap: 3 };
  assert.equal(chooseLine(DJ_LINES, { ...base, track: { top: true } }), null);
  assert.equal(chooseLine(DJ_LINES, { ...base, songsSince: 3, track: { top: true } }).kind, "top");
  assert.equal(chooseLine(DJ_LINES, { ...base, daylist: "start" }).daylist, "start");
  assert.equal(chooseLine(DJ_LINES, { ...base, daylist: "changed" }).id, "daylist-3");
  assert.equal(chooseLine(DJ_LINES, { ...base, sleep: "ending" }).id, "sleep-2");
  assert.equal(chooseLine(DJ_LINES, { ...base, skipStreak: 3 }).kind, "skip");
  assert.equal(chooseLine(DJ_LINES, { ...base, skipStreak: 2 }), null);
  assert.equal(chooseLine(DJ_LINES, { ...base, focusStart: true }).id, "focus-1");
  for (const [frequency, [low, high]] of Object.entries(DJ_FREQUENCIES))
    for (const random of [0, 0.3, 0.6, 0.999]) {
      const gap = nextGap(frequency, fixed(random));
      assert.ok(gap >= low && gap <= high, `${frequency} ${gap}`);
    }
  assert.deepEqual([nextGap("rare", fixed(0)), nextGap("rare", fixed(0.99))], [4, 6]);
  assert.equal(nextGap("often", fixed(0.5)), 2);
});

test("at night the excited lines are left out and the quiet ones come first", () => {
  for (let i = 0; i < 30; i++) {
    const line = chooseLine(DJ_LINES, { time: at(9, 1), songsSince: 9, gap: 1 }, { random: fixed(i / 30) });
    assert.ok(!line.loud, line.id);
    assert.ok(line.soft, line.id);
  }
  const first = chooseLine(DJ_LINES, { time: at(9, 23), first: true }, { random: fixed(0.9) });
  assert.ok(first.id.startsWith("night-") && first.soft, first.id);
  assert.equal(djMoment(at(12, 2)).day, 5, "after midnight it is still the day before");
});

test("long sessions, energy, new releases and the rest follow what the device knows", () => {
  const base = { time: at(9, 15), songsSince: 9, gap: 1 };
  assert.equal(chooseLine(DJ_LINES, { ...base, sessionMinutes: 65 }).id, "session-1");
  assert.equal(chooseLine(DJ_LINES, { ...base, sessionMinutes: 125 }).id, "session-2");
  assert.equal(chooseLine(DJ_LINES, { ...base, sessionMinutes: 125 }, { used: new Set(["session-2"]) }).id, "session-1");
  assert.equal(chooseLine(DJ_LINES, { ...base, energy: "up" }).kind, "energy-up");
  assert.equal(chooseLine(DJ_LINES, { ...base, energy: "mix" }).kind, "mix");
  assert.equal(chooseLine(DJ_LINES, { ...base, moodChange: true }).kind, "mood");
  assert.equal(chooseLine(DJ_LINES, { ...base, tempo: 132 }).kind, "workout");
  assert.equal(chooseLine(DJ_LINES, { ...base, track: { throwback: true } }, { random: fixed(0.99) }).id, "throwback-2");
  assert.equal(chooseLine(DJ_LINES, { ...base, track: { lastYear: true } }, { random: fixed(0.99) }).id, "throwback-3");
  assert.equal(energyChange({ dj: true, from: 100, to: 120 }), "up");
  assert.equal(energyChange({ dj: true, from: 120, to: 100 }), "down");
  assert.equal(energyChange({ dj: true, mixed: true, from: 120, to: 121 }), "mix");
  assert.equal(energyChange({ dj: false, from: 100, to: 140 }), "");
  const now = at(9, 15),
    item = { id: "abcdefghijk", title: "Song", artists: ["Artist"] };
  const entries = { [item.id]: { plays: 5, score: 4, lastPlayed: now - 90 * 86400000 } };
  assert.deepEqual(
    trackFacts(item, { entries, favorites: [item], topSong: item.id, topArtist: "artist", now }),
    { top: true, topArtist: true, fresh: false, liked: false, forgotten: true, throwback: true, lastYear: false, discovery: false },
  );
  assert.equal(trackFacts(item, { now }).discovery, true);
  assert.equal(trackFacts(item, { releases: [{ id: "x", title: "song", artists: ["ARTIST"] }], now }).fresh, true);
});

test("the DJ is off by default and quiet in focus, under other audio, while casting and when muted", () => {
  assert.deepEqual(readVoiceDj(null), { enabled: false, frequency: "sometimes", volume: 0.9 });
  assert.deepEqual(readVoiceDj({ enabled: true, frequency: "nope", volume: 7 }), { enabled: true, frequency: "sometimes", volume: 1 });
  assert.equal(quietReason({}), "off");
  assert.equal(quietReason({ enabled: true }), "");
  for (const reason of ["focus", "yielded", "otherAudio", "casting", "guest", "muted", "speaking"])
    assert.notEqual(quietReason({ enabled: true, [reason]: true }), "", reason);
});

test("the music steps back by 10 dB under the voice and comes back", () => {
  let clock = 0;
  const timers = new Map();
  let next = 1;
  const decks = createMusicDecks({
    makeAudio: () => ({ volume: 1, paused: true, pause() {}, load() {}, removeAttribute() {}, addEventListener() {} }),
    now: () => clock,
    schedule: fn => (timers.set(next, fn), next++),
    cancel: id => timers.delete(id),
  });
  decks.setVolume(1);
  const run = ms => {
    clock += ms;
    for (const fn of [...timers.values()]) fn();
  };
  decks.duck(DJ_DUCK, 0.4);
  run(200);
  assert.ok(decks.current.volume < 1 && decks.current.volume > DJ_DUCK);
  run(300);
  assert.ok(Math.abs(decks.current.volume - DJ_DUCK) < 1e-9);
  assert.equal(timers.size, 0, "the glide stops when it arrives");
  decks.setDim(0.5);
  assert.ok(Math.abs(decks.current.volume - DJ_DUCK * 0.5) < 1e-9, "the sleep timer's dim and the duck combine");
  decks.duck(1, 0.9);
  run(1000);
  assert.ok(Math.abs(decks.current.volume - 0.5) < 1e-9);
});

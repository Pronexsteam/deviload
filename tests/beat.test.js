import test from "node:test";
import assert from "node:assert/strict";
import { BEAT, createBeat, untilBeat } from "../src/beat.js";
import { createMusicTurn } from "../src/music-turn.js";
import { coverRect, washAddress } from "../src/artwork-wash.js";

test("loops that started at different times land on the same beat", () => {
  const ends = [1000, 1003, 1011, 1019].map(now => now + untilBeat(now));
  for (const end of ends) assert.ok(Math.abs(end / BEAT - Math.round(end / BEAT)) < 1e-6, `${end} is on the grid`);
  assert.ok(Math.max(...ends) - Math.min(...ends) <= BEAT + 1e-6);
  for (let now = 0; now < 100; now += 0.7) assert.ok(untilBeat(now) >= BEAT / 4, "a loop never runs twice on one beat");
});

test("the wash covers its box from the centre, with room for the blur past every edge", () => {
  const at = coverRect(100, 100, 240, 120, 10);
  assert.ok(at.x <= -10 && at.y <= -10 && at.x + at.width >= 250 && at.y + at.height >= 130);
  assert.ok(Math.abs(at.x + at.width / 2 - 120) < 1e-9 && Math.abs(at.y + at.height / 2 - 60) < 1e-9);
  assert.equal(washAddress('url("https://lh3.googleusercontent.com/a=w1")'), "https://lh3.googleusercontent.com/a=w1");
  assert.equal(washAddress("none"), "");
});

function clock() {
  const page = { hidden: false, addEventListener: (_, fn) => (page.change = fn) },
    state = { timer: null, frame: null, frames: 0 };
  const beat = createBeat({
    page,
    later: fn => ((state.timer = fn), 1),
    never: () => (state.timer = null),
    frame: fn => ((state.frame = fn), state.frames++, 1),
    noFrame: () => (state.frame = null),
    until: () => 33,
  });
  const pass = name => {
    const fn = state[name];
    state[name] = null;
    fn?.();
  };
  return { page, state, beat, pass, step: () => (pass("timer"), pass("frame")) };
}

test("everything on the beat shares one frame, and an empty beat asks for none", () => {
  const h = clock(),
    ran = [];
  const first = h.beat(() => ran.push("a")),
    second = h.beat(() => ran.push("b"));
  h.step();
  assert.deepEqual(ran, ["a", "b"]);
  assert.equal(h.state.frames, 1);
  first();
  h.step();
  assert.deepEqual(ran, ["a", "b", "b"]);
  second();
  assert.equal(h.state.timer, null);
  h.step();
  assert.equal(h.state.frames, 2);
});

test("a minimised window keeps the beat without frames, and one waiting for a frame does not stall", () => {
  const h = clock();
  let ran = 0;
  h.beat(() => ran++);
  h.pass("timer");
  h.page.hidden = true;
  h.page.change();
  h.pass("timer");
  h.pass("timer");
  assert.equal(ran, 2);
  assert.equal(h.state.frames, 1);
});

test("discs turn on the beat only while a song plays, and go on from where they stopped", () => {
  let task = null,
    playing = true;
  const box = { left: 0, top: 0, right: 40, bottom: 40 };
  const node = kind => ({
    made: 0,
    closest: () => (playing ? {} : null),
    checkVisibility: () => true,
    getBoundingClientRect: () => box,
    matches: query => query.includes(kind),
    animate(frames, timing) {
      this.made++;
      return (this.turn = { frames, timing, running: false, play() { this.running = true; }, pause() { this.running = false; } });
    },
  });
  const disc = node("disc"),
    second = node("disc");
  const page = {
    documentElement: { dataset: {} },
    querySelectorAll: () => [disc, second],
  };
  const wake = createMusicTurn({ page, view: { innerWidth: 800, innerHeight: 600 }, beat: fn => ((task = fn), () => (task = null)) });
  wake();
  for (let now = 1000; now <= 2000; now += BEAT) task(now);
  assert.equal(disc.turn.timing.easing, "steps(480)", "one step a beat");
  assert.ok(disc.turn.running && second.turn.running);
  assert.equal(disc.turn.startTime, second.turn.startTime);
  assert.ok(Math.abs(disc.turn.startTime / BEAT - Math.round(disc.turn.startTime / BEAT)) < 1e-6);
  playing = false;
  task(2000);
  assert.equal(task, null, "the beat is let go");
  assert.ok(!disc.turn.running && !second.turn.running);
  playing = true;
  wake();
  task(9000);
  assert.ok(Math.abs(9000 - disc.turn.startTime - 1000) < 1, "a second had been played");
  assert.equal(disc.made, 1);
  box.right = -10;
  task(9500);
  assert.equal(task, null, "what is off the screen does not turn");
});

import test from "node:test";
import assert from "node:assert/strict";

// Just enough of a page for the clip to create its video elements, hear their events and place them.
const nodes = [];
globalThis.addEventListener ??= () => {};
globalThis.document ??= { addEventListener() {}, hidden: false };
const element = () => {
  const classes = new Set();
  const node = {
    handlers: {},
    style: {},
    classList: { add: name => classes.add(name), contains: name => classes.has(name) },
    buffered: { length: 0 },
    readyState: 0,
    currentTime: 0,
    duration: 240,
    paused: true,
    released: false,
    setAttribute() {},
    removeAttribute() {},
    pause() {
      node.paused = true;
    },
    load() {},
    remove() {
      node.released = true;
    },
    play: async () => {
      node.paused = false;
    },
  };
  node.addEventListener = (name, fn) => (node.handlers[name] = fn);
  nodes.push(node);
  return node;
};
globalThis.document.createElement = element;
console.debug = () => {};
const { createMusicClip, clipOpeningHeight, CLIP_QUICK } = await import("../src/music-clip.js");
const settle = async () => {
  for (let i = 0; i < 8; i++) await new Promise(resolve => setImmediate(resolve));
};
const memory = (entries = {}) => {
  const map = new Map(Object.entries(entries));
  return {
    getItem: k => map.get(k) ?? null,
    setItem: (k, v) => map.set(k, String(v)),
    removeItem: k => map.delete(k),
  };
};
const VIDEO = "AbCdEfGhIjK";
const search = {
  sections: [
    {
      items: [
        {
          id: VIDEO,
          kind: "song",
          title: "Believer (Official Music Video)",
          artists: ["Imagine Dragons"],
          duration: "3:37",
        },
      ],
    },
  ],
};
const song = (id = "song-1") => ({ id, title: "Believer", artists: ["Imagine Dragons"], duration: 216 });
// The picture arrives: the file's index is read, then the frame at the song's moment.
const arrive = node => {
  node.handlers.loadedmetadata();
  node.readyState = 4;
  node.handlers.loadeddata();
};

test("a video starts at the chosen height unless the link is known to be too slow for it", () => {
  const mbps = value => (value * 1e6) / 8;
  // Nothing measured yet: no reason to start lower.
  assert.equal(clipOpeningHeight(720), 720);
  assert.equal(clipOpeningHeight(1080, { speed: 0 }), 1080);
  // A fast link starts at the chosen height; a slow one starts low and upgrades.
  assert.equal(clipOpeningHeight(720, { speed: mbps(20) }), 720);
  assert.equal(clipOpeningHeight(720, { speed: mbps(2) }), CLIP_QUICK);
  assert.equal(clipOpeningHeight(1080, { speed: mbps(4) }), CLIP_QUICK);
  assert.equal(clipOpeningHeight(480, { speed: mbps(1) }), CLIP_QUICK);
  assert.equal(clipOpeningHeight(480, { speed: mbps(2) }), 480);
  // The chosen height is already open for the song: it is used as it is, however slow the link.
  assert.equal(clipOpeningHeight(1080, { speed: mbps(1), buffered: true }), 1080);
  // Nothing is lower than the quick height itself.
  assert.equal(clipOpeningHeight(360, { speed: mbps(0.2) }), 360);
  assert.equal(clipOpeningHeight(240, { speed: mbps(0.2) }), 240);
});

test("the stream is opened at the song's moment, in the place's own slot, and the picture jumps there at once", async () => {
  const calls = [];
  const invoke = async (command, args) => {
    calls.push([command, args]);
    if (command === "music_catalog") return search;
    if (command === "music_clip_stream")
      return args.id ? { url: "http://127.0.0.1/engine", height: 720 } : null;
    return null;
  };
  const audio = { paused: false, currentTime: 61.5, playbackRate: 1, addEventListener() {} };
  const seen = [];
  const clip = createMusicClip({
    invoke,
    slot: "mini",
    language: () => "en",
    storage: memory(),
    getItem: song,
    getHost: () => ({ append() {}, contains: () => true }),
    isVisible: () => true,
    getAudio: () => audio,
    getLatency: () => 0.5,
    getOffset: () => 2,
    onTiming: entry => seen.push(entry),
  });
  clip.toggle();
  await settle();
  const open = calls.find(([command]) => command === "music_clip_stream")[1];
  assert.deepEqual(open, { id: VIDEO, height: 720, at: 63, slot: "mini" });
  const node = nodes.at(-1);
  arrive(node);
  // A little ahead of the song, so the picture is in place when the song gets there.
  assert.ok(node.currentTime >= 63 && node.currentTime <= 66, String(node.currentTime));
  audio.currentTime += 0.5;
  clip.align();
  assert.ok(node.classList.contains("is-ready"));
  // Each step of showing it was timed.
  assert.equal(seen.length, 1);
  for (const step of ["lookup", "open", "metadata", "frame", "shown"])
    assert.equal(typeof seen[0][step], "number", step);
  assert.equal(seen[0].route, "engine");
  assert.equal(seen[0].slot, "mini");
  assert.deepEqual(clip.timings().at(-1), seen[0]);
  assert.equal(JSON.stringify(seen[0]).includes(VIDEO), false);
});

test("someone who watches music videos gets each song's video opened ahead, and skipped songs get none", async t => {
  t.mock.timers.enable({ apis: ["setTimeout", "Date"], now: Date.UTC(2026, 11, 1) });
  const calls = [];
  const invoke = async (command, args) => {
    calls.push([command, args]);
    if (command === "music_catalog") return search;
    if (command === "music_clip_stream")
      return args.id ? { url: "http://127.0.0.1/engine", height: 720, speed: 5e6 } : null;
    return null;
  };
  const audio = { paused: false, currentTime: 0, playbackRate: 1, addEventListener() {} };
  const make = storage =>
    createMusicClip({
      invoke,
      language: () => "en",
      storage,
      getItem: song,
      getHost: () => ({ append() {}, contains: () => true }),
      isVisible: () => true,
      getAudio: () => audio,
    });
  const streams = () =>
    calls.filter(([command, args]) => command === "music_clip_stream" && args.id).map(([, args]) => args);
  // Never watched one: nothing is opened for a song that only plays.
  const fresh = make(memory());
  fresh.update(song("a"));
  t.mock.timers.tick(5000);
  await settle();
  assert.deepEqual(streams(), []);
  // Watched a minute ago (remembered across restarts): the video opens a moment into the song, warm only.
  const clip = make(memory({ "deviload-music-clip-used": String(Date.UTC(2026, 11, 1) - 60000) }));
  clip.update(song("skipped"));
  t.mock.timers.tick(500);
  clip.update(song("kept"));
  // The same song again (the player redraws) starts nothing new.
  clip.update(song("kept"));
  t.mock.timers.tick(1200);
  await settle();
  assert.deepEqual(streams(), [{ id: VIDEO, height: 720, at: 0, slot: "clip", warm: true }]);
  assert.equal(calls.filter(([command]) => command === "music_catalog").length, 1);
  // A pointer on the button later in the song points the opened stream at where the song is now.
  audio.currentTime = 90;
  t.mock.timers.tick(3000);
  clip.prepare(song("kept"));
  await settle();
  assert.deepEqual(streams().at(-1), { id: VIDEO, height: 720, at: 90, slot: "clip", warm: true });
  // Watching it then opens the chosen height straight away: it is already there.
  clip.toggle();
  await settle();
  assert.deepEqual(streams().at(-1), { id: VIDEO, height: 720, at: 90, slot: "clip" });
});

test("on a slow link a low picture shows first and the chosen height takes over beside it", async () => {
  const calls = [];
  const slow = 150_000;
  const invoke = async (command, args) => {
    calls.push([command, args]);
    if (command === "music_catalog") return search;
    if (command === "music_clip_stream")
      return args.id
        ? { url: `http://127.0.0.1/${args.slot}-${args.height}`, height: args.height, speed: slow }
        : null;
    return null;
  };
  const audio = { paused: false, currentTime: 30, playbackRate: 1, addEventListener() {} };
  let current = song("first");
  const clip = createMusicClip({
    invoke,
    language: () => "en",
    storage: memory(),
    getItem: () => current,
    getHost: () => ({ append() {}, contains: () => true }),
    isVisible: () => true,
    getAudio: () => audio,
  });
  const streams = () => calls.filter(([command]) => command === "music_clip_stream").map(([, args]) => args);
  const show = async node => {
    arrive(node);
    audio.currentTime += 0.5;
    clip.align();
    await settle();
  };
  // The first video of the session: the link's speed is not known, so it opens at the chosen height.
  clip.toggle();
  await settle();
  assert.equal(streams().at(-1).height, 720);
  await show(nodes.at(-1));
  assert.equal(streams().length, 1);
  // The engine reported a slow link with it. The next song opens low...
  current = song("second");
  clip.update(current);
  await settle();
  const low = nodes.at(-1);
  assert.deepEqual(streams().at(-1), { id: VIDEO, height: 360, at: 30.5, slot: "clip" });
  assert.equal(low.src, "http://127.0.0.1/clip-360");
  // ...and once that picture is on screen, the chosen height opens on the pair's other stream.
  await show(low);
  assert.deepEqual(streams().at(-1), { id: VIDEO, height: 720, at: 31, slot: "clip-b" });
  const sharp = nodes.at(-1);
  assert.notEqual(sharp, low);
  assert.equal(sharp.src, "http://127.0.0.1/clip-b-720");
  // Meanwhile the low picture stays and keeps playing.
  assert.equal(low.released, false);
  assert.equal(low.paused, false);
  assert.equal(sharp.classList.contains("is-ready"), false);
  // The sharper picture is in step: it takes over, the low one leaves and its stream is let go.
  await show(sharp);
  assert.ok(sharp.classList.contains("is-ready"));
  assert.ok(low.classList.contains("is-leaving"));
  assert.deepEqual(streams().at(-1), { id: null, slot: "clip" });
});

test("a sharper picture that fails leaves the quick one on screen", async () => {
  const calls = [];
  const invoke = async (command, args) => {
    calls.push([command, args]);
    if (command === "music_catalog") return search;
    if (command === "music_clip_stream")
      return args.id
        ? { url: `http://127.0.0.1/${args.slot}-${args.height}`, height: args.height, speed: 150_000 }
        : null;
    return null;
  };
  const audio = { paused: false, currentTime: 30, playbackRate: 1, addEventListener() {} };
  let current = song("first");
  const states = [];
  const clip = createMusicClip({
    invoke,
    language: () => "en",
    storage: memory(),
    getItem: () => current,
    getHost: () => ({ append() {}, contains: () => true }),
    isVisible: () => true,
    getAudio: () => audio,
    onState: state => states.push(state),
  });
  const show = async node => {
    arrive(node);
    audio.currentTime += 0.5;
    clip.align();
    await settle();
  };
  clip.toggle();
  await settle();
  await show(nodes.at(-1));
  current = song("second");
  clip.update(current);
  await settle();
  const low = nodes.at(-1);
  await show(low);
  const sharp = nodes.at(-1);
  assert.notEqual(sharp, low);
  sharp.handlers.error();
  await settle();
  assert.equal(sharp.released, true);
  assert.equal(low.released, false);
  assert.equal(states.at(-1).ready, true);
  assert.equal(states.at(-1).offer.height, 360);
  assert.equal(
    states.some(state => state.failed),
    false,
  );
  // Only the sharper stream was let go; the quick one still plays.
  const stops = calls
    .filter(([command, args]) => command === "music_clip_stream" && !args.id)
    .map(([, args]) => args.slot);
  assert.deepEqual(stops, ["clip-b"]);
});

test("a song that YouTube Music pairs with its official video needs no search", async () => {
  const calls = [];
  const invoke = async (command, args) => {
    calls.push([command, args]);
    return command === "music_clip_stream" ? { url: "http://127.0.0.1/clip" } : null;
  };
  const storage = memory();
  const clip = createMusicClip({ invoke, language: () => "en", storage });
  assert.equal(await clip.find({ ...song("paired"), video: "ZyXwVuTsRqP" }), "ZyXwVuTsRqP");
  assert.equal(calls.filter(([command]) => command === "music_catalog").length, 0);
  // It is remembered for the other window like any found video.
  assert.equal(JSON.parse(storage.getItem("deviload-music-clip-ids")).paired, "ZyXwVuTsRqP");
  // Anything that is not a video id is ignored and the search runs as before.
  await clip.find({ ...song("odd"), video: "not a video id" });
  assert.equal(calls.filter(([command]) => command === "music_catalog").length, 1);
});

test("the song after this one is opened beside the video being watched, once", async () => {
  const calls = [];
  const invoke = async (command, args) => {
    calls.push([command, args]);
    if (command === "music_catalog") return search;
    if (command === "music_clip_stream")
      return args.id ? { url: "http://127.0.0.1/engine", height: 720 } : null;
    return null;
  };
  const audio = { paused: false, currentTime: 5, playbackRate: 1, addEventListener() {} };
  const clip = createMusicClip({
    invoke,
    language: () => "en",
    storage: memory(),
    getItem: () => song("now"),
    getHost: () => ({ append() {}, contains: () => true }),
    isVisible: () => true,
    getAudio: () => audio,
  });
  const ahead = () =>
    calls.filter(([command, args]) => command === "music_clip_stream" && args.ahead).map(([, args]) => args);
  // Nobody is watching a video: nothing is opened for the next song.
  clip.prepareNext(song("next"));
  await settle();
  assert.deepEqual(ahead(), []);
  clip.toggle();
  await settle();
  clip.prepareNext(song("next"));
  await settle();
  clip.prepareNext(song("next"));
  await settle();
  assert.deepEqual(ahead(), [{ id: VIDEO, height: 720, at: 0, slot: "clip", ahead: true }]);
  // The song now playing is never "the next one".
  clip.prepareNext(song("now"));
  await settle();
  assert.equal(ahead().length, 1);
});

test("videos are opened ahead only within half an hour of watching one", async t => {
  t.mock.timers.enable({ apis: ["setTimeout", "Date"], now: Date.UTC(2026, 11, 1) });
  const calls = [];
  const { createMusicClip } = await import("../src/music-clip.js");
  const storage = new Map([["deviload-music-clip-used", String(Date.UTC(2026, 11, 1) - 45 * 60000)]]);
  const clip = createMusicClip({
    invoke: async (command, args) => {
      calls.push([command, args]);
      return null;
    },
    language: () => "en",
    storage: { getItem: key => storage.get(key) ?? null, setItem: (key, value) => storage.set(key, value) },
    getItem: () => null,
    getHost: () => ({ append() {}, contains: () => true }),
    isVisible: () => true,
    getAudio: () => ({ currentTime: 0, paused: false, addEventListener() {}, removeEventListener() {} }),
  });
  clip.update({ kind: "song", id: "abcdefghijk", title: "x", artists: ["y"] });
  t.mock.timers.tick(6000);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(calls.length, 0, "watched 45 minutes ago: no request goes out for a song that only plays");
});

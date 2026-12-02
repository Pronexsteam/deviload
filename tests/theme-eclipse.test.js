import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
globalThis.document ??= { documentElement: { lang: "en" } };
const { coronaLevel, pulseCorona, playEclipseIntro, ECLIPSE_INTRO, ECLIPSE_INTRO_KEY } = await import(
  "../src/theme-eclipse.js"
);
const { THEMES, THEME_BASE, normalizeTheme, readTheme, THEME_COLLECTION_KEY, THEME_COLLECTION } = await import(
  "../src/appearance.js"
);
const read = path => readFileSync(new URL("../" + path, import.meta.url), "utf8");

test("Eclipse is a theme of its own over Prism, and Ambient stays the default", () => {
  assert.ok(THEMES.includes("eclipse"));
  assert.equal(THEME_BASE.eclipse, "prism");
  assert.equal(normalizeTheme(undefined), "ambient");
  assert.equal(readTheme({ getItem: key => (key === THEME_COLLECTION_KEY ? THEME_COLLECTION : null) }), "ambient");
  const html = read("src/index.html");
  assert.match(html, /data-theme-choice="eclipse"[^>]*><span class="quick-theme-swatch"/);
  assert.match(html, /<option value="eclipse">Eclipse<\/option>/);
  assert.match(html, /href="theme-eclipse\.css"/);
  const variants = read("src/theme-variants.css");
  assert.match(variants, /\[data-theme-choice="eclipse"\] \.quick-theme-swatch/);
  assert.match(variants, /:root\[data-theme\]\[data-variant="eclipse"\] \{/);
  // The corona keeps still while the window is hidden, whatever its own animation rule says.
  assert.match(variants, /\[data-variant="eclipse"\]\[data-atmosphere-paused="true"\] body::before \{\s*animation-play-state: paused !important;/);
  for (const file of ["src/music-mini.js", "src/music-remote.js"]) assert.match(read(file), /"eclipse"\]/, file);
});

test("the corona follows the bass in steps, only in Eclipse", () => {
  assert.equal(coronaLevel(0.537, { theme: "eclipse" }), 0.54);
  assert.equal(coronaLevel(3, { theme: "eclipse" }), 1);
  assert.equal(coronaLevel(NaN, { theme: "eclipse" }), 0);
  assert.equal(coronaLevel(0.5, { theme: "noir" }), 0);
  const writes = [];
  const node = {
    style: {
      setProperty: (name, value) => writes.push([name, value]),
      removeProperty: name => writes.push([name, null]),
    },
  };
  const page = (variant, open) => ({
    documentElement: { dataset: { variant } },
    body: { classList: { contains: name => open && name === "music-stage-open" } },
  });
  pulseCorona(node, 0.5, page("eclipse", true));
  pulseCorona(node, 0.505, page("eclipse", true));
  assert.deepEqual(writes, [["--eclipse-bass", "0.5"]], "an unchanged step writes nothing");
  pulseCorona(node, 0.5, page("prism", true));
  assert.deepEqual(writes.at(-1), ["--eclipse-bass", null], "another theme clears it");
  pulseCorona(node, 0.9, page("prism", false));
  assert.equal(writes.length, 2);
});

function introPage() {
  const appended = [],
    listeners = {};
  const element = tag => ({
    tag,
    children: [],
    classList: { add() {} },
    setAttribute() {},
    addEventListener() {},
    append(...nodes) {
      this.children.push(...nodes);
    },
    remove() {},
    play: () => Promise.resolve(),
    currentTime: 0,
  });
  return {
    appended,
    document: {
      createElement: element,
      body: { append: node => appended.push(node) },
      addEventListener: (name, fn) => (listeners[name] = fn),
      removeEventListener() {},
    },
  };
}
const file = type => ({ ok: true, headers: { get: name => (name === "content-type" ? type : null) } });
const memory = () => {
  const values = new Map();
  return { values, getItem: key => values.get(key) ?? null, setItem: (key, value) => values.set(key, value) };
};

test("the 2.20 intro plays once, only when its video ships, silently", async () => {
  const missing = introPage(),
    storage = memory();
  const absent = await playEclipseIntro({
    document: missing.document,
    storage,
    fetch: async () => ({ ok: false }),
    reduced: () => false,
  });
  assert.equal(absent, false);
  assert.equal(missing.appended.length, 0);
  assert.equal(storage.values.has(ECLIPSE_INTRO_KEY), false, "asked again once the video is there");
  const present = introPage();
  const asked = [];
  playEclipseIntro({
    document: present.document,
    storage,
    fetch: async url => (asked.push(url), file("video/webm")),
    reduced: () => false,
  });
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(asked, [ECLIPSE_INTRO]);
  assert.equal(present.appended.length, 1);
  const video = present.appended[0].children[0];
  assert.equal(video.tag, "video");
  assert.equal(video.muted, true);
  assert.equal(storage.values.get(ECLIPSE_INTRO_KEY), "1");
  const again = introPage();
  assert.equal(await playEclipseIntro({ document: again.document, storage, fetch: async () => file("video/webm") }), false);
  // A missing file comes back as the app's own page: no intro, asked again next time.
  const page = introPage(), fresh = memory();
  assert.equal(await playEclipseIntro({ document: page.document, storage: fresh, fetch: async () => file("text/html"), reduced: () => false }), false);
  assert.equal(fresh.values.has(ECLIPSE_INTRO_KEY), false);
  const calm = introPage();
  assert.equal(
    await playEclipseIntro({ document: calm.document, storage: memory(), fetch: async () => file("video/webm"), reduced: () => true }),
    false,
  );
});

test("the eclipse behind the app is one fixed layer, and the rendered corona replaces the drawn one when it ships", async () => {
  const { wireEclipseSky, ECLIPSE_IMAGES } = await import("../src/theme-eclipse.js");
  const make = tag => ({
    tag,
    className: "",
    children: [],
    style: { props: {}, setProperty(name, value) { this.props[name] = value; } },
    classList: { names: new Set(), add(name) { this.names.add(name); } },
    dataset: {},
    setAttribute() {},
    append(...nodes) { this.children.push(...nodes); },
    get lastChild() { return this.children.at(-1); },
  });
  const listeners = {};
  const page = variant => ({
    documentElement: { dataset: { variant } },
    body: { first: null, prepend(node) { this.first = node; } },
    createElement: make,
    querySelector: () => null,
    addEventListener: (name, fn) => (listeners[name] = fn),
  });
  const asked = [];
  const off = page("");
  const wired = wireEclipseSky({ document: off, window: { innerHeight: 1000, devicePixelRatio: 1 }, fetch: async url => (asked.push(url), file("image/webp")) });
  assert.equal(off.body.first, wired.sky);
  assert.equal(wired.sky.children[0].className, "eclipse-dusk");
  assert.deepEqual(wired.sky.children[1].children.map(part => part.className), ["eclipse-godrays", "eclipse-sun", "eclipse-glow", "eclipse-veil", "eclipse-rays", "eclipse-chromo", "eclipse-moon"]);
  assert.equal(wired.sky.children[1].children.at(-1).children[0].className, "eclipse-glint", "the glint rides on the moon");
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(asked, [], "nothing is fetched while another theme is on");
  off.documentElement.dataset.variant = "eclipse";
  assert.equal(await wired.look(), ECLIPSE_IMAGES.large);
  assert.ok(wired.sky.classList.names.has("has-image"));
  const small = page("eclipse");
  const none = wireEclipseSky({ document: small, window: { innerHeight: 700, devicePixelRatio: 1 }, fetch: async url => (asked.push(url), file("text/html")) });
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(asked.slice(-2), [ECLIPSE_IMAGES.small, ECLIPSE_IMAGES.large], "a small window asks for the small picture first");
  for (const path of Object.values(ECLIPSE_IMAGES)) assert.ok(readFileSync(new URL("../src/" + path, import.meta.url)).length > 10000, path);
  assert.equal(none.sky.classList.names.has("has-image"), false);
});

test("the About icon loops only on screen, with the window visible and motion allowed", async () => {
  const { wireAboutIcon } = await import("../src/theme-eclipse.js");
  const calls = [];
  const video = {
    dataset: { src: "assets/brand/icon-loop-512.webm" },
    poster: "assets/brand/icon-256.png",
    src: "",
    hidden: false,
    play: () => (calls.push("play"), Promise.resolve()),
    pause: () => calls.push("pause"),
    addEventListener() {},
  };
  let observe = null,
    reduced = false;
  const page = { hidden: false, getElementById: () => video, addEventListener() {} };
  const window = {
    Image: class {
      set src(value) {
        this.onerror?.();
      }
    },
    IntersectionObserver: class {
      constructor(fn) {
        observe = fn;
      }
      observe() {}
    },
  };
  const icon = wireAboutIcon({ document: page, window, reduced: () => reduced });
  assert.equal(video.hidden, true, "no still picture: the icon steps aside");
  assert.equal(video.src, "", "nothing loads before it is seen");
  observe([{ isIntersecting: true }]);
  assert.equal(video.src, "assets/brand/icon-loop-512.webm");
  assert.equal(calls.at(-1), "play");
  page.hidden = true;
  icon.sync();
  assert.equal(calls.at(-1), "pause");
  page.hidden = false;
  reduced = true;
  icon.sync();
  assert.equal(calls.at(-1), "pause", "still under reduced motion");
  assert.match(read("src/index.html"), /<video id="about-icon"[^>]*poster="assets\/brand\/icon-256\.png"[^>]*muted[^>]*loop/);
  const html = read("src/index.html");
  assert.match(html, /<span class="brand-symbol brand-mark-ui" data-mark-size="32"><\/span>/);
  assert.match(html, /<span class="brand-mark-ui about-version-mark" data-mark-size="32"><\/span>/);
  assert.ok(!html.includes("mark-loop-256"), "one still mark design in the app; only its halo moves");
  assert.ok(!html.includes('src="assets/deviload-mark.svg"'), "the sidebar no longer shows the old symbol");
});

test("the living background runs only when it may, and stays light on big windows", async () => {
  const { livingMode, livingCounts, readLiving, LIVING } = await import("../src/theme-eclipse-living.js");
  assert.equal(livingMode({ eclipse: true }), "full");
  assert.equal(livingMode({ eclipse: false }), "off");
  for (const pause of [{ hidden: true }, { stageOpen: true }, { cinema: true }, { unfocusedFor: LIVING.unfocusedPause + 1 }])
    assert.equal(livingMode({ eclipse: true, ...pause }), "off", JSON.stringify(pause));
  assert.equal(livingMode({ eclipse: true, unfocusedFor: 5000 }), "full", "a short trip to another window keeps it");
  // The system asks for less motion: slow drift only, unless the listener turned the living background off.
  assert.equal(livingMode({ eclipse: true, reducedMotion: true }), "calm");
  assert.equal(livingMode({ eclipse: true, reducedMotion: true, living: false }), "off");
  assert.equal(livingMode({ eclipse: true, living: false }), "off");
  assert.equal(livingCounts(800, 600).particles, LIVING.minParticles);
  assert.equal(livingCounts(3840, 2160).particles, LIVING.maxParticles);
  assert.ok(livingCounts(3840, 2160).stars <= 420);
  assert.equal(readLiving({ getItem: () => null }), true, "on by default");
  assert.equal(readLiving({ getItem: () => "0" }), false);
  assert.ok(LIVING.fps <= 30 && LIVING.maxRatio <= 1.5);
});

test("the eclipse cycle: one phase, kept across restarts, totality and the diamond ring in order", async () => {
  const { CYCLE, cyclePhase, cycleOrigin, totality, KEYFRAMES } = await import("../src/theme-eclipse-cycle.js");
  const values = new Map();
  const storage = { getItem: key => values.get(key) ?? null, setItem: (key, value) => values.set(key, value) };
  const origin = cycleOrigin({ storage, now: 1_000_000_000, random: () => 0.25 });
  assert.equal(origin, 1_000_000_000 - CYCLE.period * 0.25, "a first start lands somewhere in the cycle");
  assert.equal(cycleOrigin({ storage, now: 1_000_100_000, random: () => 0.9 }), origin, "and keeps going after a restart");
  assert.ok(Math.abs(cyclePhase(1_000_000_000, origin) - 0.25) < 1e-9);
  assert.ok(Math.abs(cyclePhase(origin + CYCLE.period * 1.5, origin) - 0.5) < 1e-9);
  assert.equal(totality(0.45), 1);
  assert.equal(totality(0.05), 0);
  assert.ok(totality(0.33) > 0 && totality(0.33) < 1);
  const [start, end] = CYCLE.totality;
  assert.ok(start < CYCLE.diamond && CYCLE.diamond > end && CYCLE.diamond < end + 0.02, "the diamond ring comes as totality ends");
  for (const frames of Object.values(KEYFRAMES)) {
    assert.equal(frames[0].offset, 0);
    assert.equal(frames.at(-1).offset, 1);
    for (let i = 1; i < frames.length; i++) assert.ok(frames[i].offset >= frames[i - 1].offset);
  }
  const moonAt = offset => KEYFRAMES.moon.find(frame => frame.offset === offset).transform;
  assert.equal(moonAt(0.38), "translate(0, 0)", "the moon covers the sun in totality");
});

test("the marks pulse with the bass in steps, each written only when the step changes", async () => {
  const { pulseMarks } = await import("../src/theme-eclipse.js");
  const writes = [];
  const mark = { isConnected: true, style: { setProperty: (k, v) => writes.push([k, v]), removeProperty: k => writes.push([k, null]) } };
  const page = { querySelectorAll: () => [mark] };
  assert.equal(pulseMarks(0.42, page, 1), 0.4);
  assert.equal(pulseMarks(0.41, page, 2), 0.4);
  assert.deepEqual(writes, [["--mark-bass", "0.4"]]);
  pulseMarks(0, page, 3);
  assert.deepEqual(writes.at(-1), ["--mark-bass", null], "silence clears it");
});

test("the mark component: a still core in front, its halo behind at 13/8, each chosen by srcset", async () => {
  const { createBrandMark, markSrcset, HALO_SIZES } = await import("../src/brand-mark.js");
  assert.equal(markSrcset("mark-core", 32), "assets/brand/mark-core-32.png 32w, assets/brand/mark-core-64.png 64w, assets/brand/mark-core-96.png 96w");
  assert.equal(markSrcset("mark-halo", 52, HALO_SIZES), "assets/brand/mark-halo-52.png 52w, assets/brand/mark-halo-104.png 104w, assets/brand/mark-halo-208.png 208w");
  const listeners = new Map();
  const node = tag => ({
    tag, className: "", dataset: {}, children: [], childElementCount: 0,
    style: { setProperty(k, v) { this[k] = v; } },
    classList: { names: new Set(), add(n) { this.names.add(n); }, contains(n) { return this.names.has(n); } },
    setAttribute() {},
    addEventListener(name, fn) { listeners.set(this.className + ":" + name, fn); },
    append(...items) { this.children.push(...items); this.childElementCount = this.children.length; },
  });
  const mark = createBrandMark(64, "music-welcome-mark", { createElement: node });
  assert.equal(mark.className, "brand-mark-ui music-welcome-mark");
  assert.deepEqual(mark.children.map(child => child.className), ["brand-mark-halo", "brand-mark-core"], "the halo lies behind the core");
  const [halo, core] = mark.children;
  assert.match(core.srcset, /mark-core-64\.png 64w/);
  assert.equal(halo.sizes, "104px");
  assert.match(halo.srcset, /mark-halo-104\.png 104w/);
  listeners.get("brand-mark-halo:error")();
  assert.ok(mark.classList.contains("no-halo"), "without its halo the mark stays, still");
  listeners.get("brand-mark-core:error")();
  assert.ok(mark.classList.contains("is-missing"), "without its core it steps aside");
  for (const size of [24, 32, 48, 64, 96, 128, 256]) assert.ok(readFileSync(new URL(`../src/assets/brand/mark-core-${size}.png`, import.meta.url)).length > 100);
  for (const size of HALO_SIZES) assert.ok(readFileSync(new URL(`../src/assets/brand/mark-halo-${size}.png`, import.meta.url)).length > 100);
});

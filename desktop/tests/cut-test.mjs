import assert from "node:assert/strict"; import * as C from "../js/cut.mjs";
const near = (a, b, e = 1e-6) => assert.ok(Math.abs(a - b) < e, a + " ≠ " + b);
const c = (s, e, look) => C.clip("o1", s, e, look);
{ const clips = [c(0, 4), c(1, 3, { transition: "fade" }), c(0, 0.6, { transition: "fade", speed: 2 })], l = C.layout(clips);
  near(l[1].at, 3.5); near(l[1].over, 0.5); near(l[2].over, 0.15); near(l[2].at, 5.35); near(C.total(l), 5.65);
  assert.equal(C.under(l, 3.4), 0); assert.equal(C.under(l, 3.5), 1); assert.equal(C.under([], 1), -1); }
{ const clips = [c(2, 6, { speed: 2, fadeOut: true, transition: "fade" })], got = C.split(clips, C.layout(clips), 0.5);
  assert.equal(got.clips.length, 2); near(got.clips[0].end, 3); near(got.clips[1].start, 3); assert.equal(got.clips[1].id, got.id); assert.equal(got.clips[0].look.fadeOut, false); assert.equal(got.clips[1].look.fadeOut, true); assert.equal(got.clips[1].look.transition, "none"); assert.equal(got.clips[0].look.transition, "fade");
  assert.equal(C.split(clips, C.layout(clips), 0.01), null); assert.equal(C.split([], [], 0), null); near(clips[0].end, 6); }
near(C.trimmed(c(1, 3), "start", 9, 10).start, 2.9); near(C.trimmed(c(1, 3), "end", 99, 10).end, 10); near(C.trimmed(c(1, 3), "start", -4, 10).start, 0);
assert.deepEqual(C.snap(1.04, [0, 1, 2], 0.05), { at: 1, hit: true }); assert.deepEqual(C.snap(1.4, [0, 1, 2], 0.05), { at: 1.4, hit: false });
const beats = Array.from({ length: 200 }, (_, n) => 0.3 + n * 0.5);
{ const on = C.beatsOn(beats, { start: 10 }, 3); near(on[0], 0.3); assert.equal(on.length, 6); assert.deepEqual(C.beatsOn(beats, null, 3), []); assert.deepEqual(C.beatsOn([1, 2], { start: 1.5 }, 9, 4), [0.5, 3.5, 4.5, 7.5, 8.5]); }
{ // One lasts video becomes pieces, all of them ending on beats and taken from the whole of it.
  const out = C.rhythm([c(0, 60)], beats, 4), l = C.layout(out);
  assert.ok(out.length > 20 && out.length <= C.MOST); for (const one of l.slice(1)) near((one.at - 0.3) / 0.5 % 1 % 1, Math.round((one.at - 0.3) / 0.5 % 1), 1e-6);
  assert.ok(out[out.length - 1].start > 50 && out.every(one => one.end <= 60 && one.start >= 0)); assert.equal(new Set(out.map(one => one.id)).size, out.length);
  assert.equal(C.rhythm([c(0, 1)], beats, 4), null); assert.equal(C.rhythm([c(0, 60)], [1, 2], 4), null); }
{ // Many clips keep their beginnings.
  const out = C.rhythm([c(0, 5), c(2, 9, { transition: "fade" }), c(0, 1.2), c(0, 0.2)], beats, 4), l = C.layout(out);
  for (const one of l.slice(1, 4)) { const n = (one.at - 0.3) / 0.5; near(n, Math.round(n), 1e-6); } near(out[1].start, 2); assert.equal(out.length, 4); near(out[3].end, 0.2); }
{ const out = C.without(c(0, 10, { fadeOut: true, fadeIn: true }), [[2, 3], [5, 5.1], [9, 12]], 60); assert.deepEqual(out.map(one => [one.start, one.end]), [[0, 2], [3, 9]]); assert.ok(out[1].look.fadeOut && !out[0].look.fadeOut && out[0].look.fadeIn && !out[1].look.fadeIn);
  assert.equal(C.without(c(0, 10), [], 60), null); assert.equal(C.without(c(0, 10), [[1, 2], [4, 7], [8, 9]], 2).length, 2); assert.deepEqual(C.without(c(0, 10), [[1, 2], [4, 7], [8, 9]], 2).map(one => one.start), [0, 7]); }
for (const [w, s] of [[117, 0.01], [117, 0.5], [50, 3], [117, 0.0001]]) { const step = C.stride(w, s); assert.ok(step >= w * s && (step < 2 * w * s || step === 1 / 32), step + ""); }
assert.equal(C.tick(100), 1); assert.equal(C.tick(400), 0.2); assert.equal(C.tick(0.001), 3600);
assert.equal(C.clock(65.25, true), "1:05.3"); assert.equal(C.clock(59.96, true), "1:00.0"); assert.equal(C.clock(3725), "1:02:05");
{ const w = C.whole({ clips: [{ key: "o1", start: 0, end: 2, look: { speed: 9, volume: 5, transition: "nothing" } }, { key: "", start: 0, end: 1 }, { key: "o1", start: 3, end: 1 }], canvas: "x", music: { key: "o2" } });
  assert.equal(w.clips.length, 1); assert.deepEqual([w.clips[0].look.speed, w.clips[0].look.volume, w.clips[0].look.transition, w.canvas, w.music.start], [1, 2, "none", "16:9", 0]); assert.deepEqual(C.whole(null).clips, []); }
{ const all = C.fromDeviload({ p1: { name: "А", canvas: "9:16", fit: "blur", updated: 5, clips: [{ jobId: 7, start: 0, end: 2, look: { speed: 2 } }], audio: [{ jobId: 7, start: 0, end: 1, at: 3 }], music: { jobId: 9, volume: 0.4 } }, "Старый": { clips: [{ jobId: 1, start: 0, end: 1 }], audioId: 4 } });
  const p = all["deviload-p1"]; assert.deepEqual([p.clips[0].key, p.clips[0].look.speed, p.sounds[0].key, p.music.key, p.canvas], ["d7", 2, "d7", "d9", "9:16"]); assert.equal(Object.values(all)[1].name, "Старый"); assert.equal(Object.values(all)[1].music.key, "d4"); }
{ const r = C.rows([{ id: "a", at: 0, start: 0, end: 3, speed: 1 }, { id: "b", at: 1, start: 0, end: 1, speed: 1 }, { id: "c", at: 2, start: 0, end: 1, speed: 1 }]); assert.deepEqual([r.of.get("a"), r.of.get("b"), r.of.get("c"), r.count], [0, 1, 1, 2]); }
for (let first = 0; first < 30; first++) { const got = Array.from({ length: 7 }, (_, n) => C.slot(n, first, 7)).sort((a, b) => a - b); assert.deepEqual(got, Array.from({ length: 7 }, (_, n) => first + n)); }
assert.equal(C.agreed({ format: "webm", codec: "h264" }).codec, "vp9"); assert.deepEqual(C.agreed({ format: "tiff" }), { format: "mp4", codec: "h264", grade: "normal" }); assert.equal(C.agreed({ format: "mp3", codec: "av1", grade: "best" }).codec, "av1");
for (const format in C.FORMATS) for (const codec of C.FORMATS[format].length ? C.FORMATS[format] : ["h264"]) { assert.ok(C.told({ format, codec })); assert.ok(C.guess(10, { format, codec, grade: "best", quality: 720, fps: 30 }) >= C.guess(10, { format, codec, grade: "light", quality: 720, fps: 30 })); }
// ---- Layers, the camera and the beats
{ const old = C.whole({ clips: [{ id: "a", key: "o1", start: 0, end: 4, look: { caption: "Привет", captionStyle: "box", captionPosition: "top" } }, { id: "b", key: "o1", start: 4, end: 8 }] }), one = old.layers[0];
  assert.deepEqual([old.layers.length, one.words, one.style, one.at, one.lasts, old.clips[0].look.caption, C.plainly(old)], [1, "Привет", "box", 0, 4, "", false]);
  const next = [old.clips[1], old.clips[0]]; assert.equal(C.followed(old.layers, old.clips, C.layout(old.clips), next, C.layout(next))[0].at, 4);
  assert.deepEqual(C.whole(JSON.parse(JSON.stringify(old))).layers, old.layers); }
{ const kept = C.whole({ clips: [{ key: "p", start: 0, end: 3, photo: true }, { key: "o1", start: 0, end: 2, hold: 5.5 }], layers: [{ kind: "video", key: "o2", start: 1, at: 0, lasts: 2, x: 9, size: "x" }, { kind: "video", at: 0, lasts: 2 }, { kind: "text", words: "а", at: -4, lasts: 1 }] });
  assert.ok(kept.clips[0].photo && kept.clips[1].hold === 5.5 && !C.plainly(kept)); assert.equal(kept.layers.length, 2); assert.equal(typeof kept.layers[0].size, "number"); assert.ok(kept.layers[1].at >= 0); }
{ const one = C.layer("text", { words: "Раз два", at: 1, lasts: 3, come: "pop", go: "fade" }); near(C.motion(one, 1, null).alpha, 0); near(C.motion(one, 2.5, null).alpha, 1); near(C.motion(one, 2.5, null).scale, 1); near(C.motion(one, 4, null).alpha, 0);
  for (const [way] of C.COMINGS) for (const [loop] of C.LOOPS) for (let t = 1; t <= 4; t += 0.05) for (const v of Object.values(C.motion({ ...one, come: way, go: way, loop }, t, [1, 1.5, 2]))) assert.ok(typeof v === "boolean" || Number.isFinite(v)); }
assert.equal(C.written("а<б", 1, false), "а&lt;б"); assert.ok(C.written("раз два", 0.5, true).startsWith("раз<font")); assert.ok(C.written("👍👍", 0.5, false).startsWith("👍<font"));
{ const p = C.piled([{ id: "a", at: 0, lasts: 3 }, { id: "b", at: 1, lasts: 1 }, { id: "c", at: 4, lasts: 1 }]); assert.deepEqual([p.of.get("a"), p.of.get("b"), p.of.get("c"), p.count], [0, 1, 0, 2]); }
near(C.hit([1, 2], 2), 1); assert.ok(C.hit([1, 2], 2.9) < 0.01); assert.equal(C.hit([1, 2], 0.5), 0);
for (const [move] of C.MOVES) for (let p = 0; p <= 1; p += 0.1) { const s = C.camera({ ...C.LOOK, move }, p, 0), room = (1 - 1 / s.zoom) / 2 + 1e-9; assert.ok(Math.abs(s.x) <= room && Math.abs(s.y) <= room, move + p + JSON.stringify(s)); }
assert.equal(C.layout([c(0, 4), c(0, 4, { transition: "burn", joint: 1.5 })])[1].at, 2.5);
console.log("cut ok");

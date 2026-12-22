import assert from "node:assert/strict";
import fs from "node:fs";
// The files are read as modules whatever their place.
const M = await import("../js/morph.mjs");
const film = { kind: "video", path: "C:/a.mkv", name: "a.mkv", bytes: 5e8, duration: 600, width: 1920, height: 1080, fps: 60, audio: true, videoCodec: "h264", audioCodec: "aac", tracks: [{ index: 0, kind: "video", codec: "h264" }, { index: 1, kind: "audio", codec: "aac" }, { index: 2, kind: "audio", codec: "dts" }, { index: 3, kind: "subtitle", codec: "hdmv_pgs_subtitle" }] };
const pick = (kind, more) => M.agreed(kind, Object.assign({}, M.USUAL[kind], more));
for (const kind of ["video", "audio", "photo"]) { M.READY[kind].forEach((one, n) => { const choice = M.ready(kind, n); assert.equal(M.readyAt(kind, choice), n, one[0]); assert.ok(M.told(kind, choice), one[0]); }); }
assert.equal(pick("video", { format: "webm" }).codec, "vp9");
assert.equal(pick("video", { format: "mp3" }).codec, "");
assert.deepEqual([pick("video", { format: "mkv", codec: "av1", limit: 10 }).format, pick("video", { format: "mkv", limit: 10 }).codec, pick("audio", { format: "flac", limit: 5 }).format], ["mp4", "h264", "mp3"]);
assert.equal(pick("photo", { format: "mp4" }).format, "jpg");
assert.equal(pick("video", { format: "webm", copy: true }).copy, false);
assert.ok(M.fits(film, "mp4") && M.fits(film, "mkv") && !M.fits(Object.assign({}, film, { own: { sounds: [2] } }), "mp4"));
assert.equal(M.wrong(film, pick("video", {})), "");
assert.match(M.wrong(film, pick("video", { format: "gif" })), /минуты/);
assert.match(M.wrong(Object.assign({}, film, { own: { words: [3] } }), pick("video", {})), /MKV/);
assert.equal(M.wrong(Object.assign({}, film, { own: { words: [3] } }), pick("video", { format: "mkv" })), "");
assert.match(M.wrong(Object.assign({}, film, { audio: false }), pick("video", { format: "mp3" })), /нет звука/);
assert.match(M.wrong(Object.assign({}, film, { bytes: 5e6 }), pick("video", { limit: 10 })), /уже меньше/);
const job = M.jobOf(Object.assign({}, film, { title: "Б" }), pick("video", { format: "mp3" }), "D:/x", true);
assert.deepEqual([job.audioTracks, job.subtitleTracks, job.name, job.folder], [[1], [], "Б", "D:/x"]);
assert.equal(M.mark(film, pick("video", {}), true), M.mark(Object.assign({}, film, { title: "другое" }), pick("video", {}), true));
assert.notEqual(M.mark(film, pick("video", {}), true), M.mark(film, pick("video", {}), false));
assert.equal(M.facts(film), "MKV · 1080p · H.264 · 10:00 · 477 МБ");
for (const n of [0, 1, 2]) assert.ok(M.guess(film, pick("video", { grade: M.GRADES[n][0], size: 480 })) < M.guess(film, pick("video", { grade: M.GRADES[n + 1][0], size: 480 })));
assert.ok(Math.abs(M.guess(film, pick("video", { size: 480 }), [50, 100]) - M.guess(film, pick("video", { size: 480 })) / 2) < 2);
assert.deepEqual([M.change(100, 28), M.change(100, 120), M.change(100, 100), M.change(100, 500), M.change(100, 300), M.change(100, 1200)], ["−72%", "+20%", "столько же", "в 5 раз больше", "в 3 раза больше", "в 12 раз больше"]);
for (const text of ["The file was not found", "FFmpeg could not convert the file: No space left on device"]) assert.notEqual(M.trouble(text), "Не получилось перевести этот файл");
console.log("morph ok");

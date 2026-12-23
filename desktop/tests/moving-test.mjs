import { moved } from "../js/moving.mjs"; import assert from "node:assert";
const song = n => ({ kind: "song", id: "id" + n, title: "T" + n, artists: ["A"] });
const got = moved({ "deviload-music-v1": JSON.stringify({ favorites: [song(1), { kind: "video", id: "x" }], recent: [song(2)], playlists: [{ id: "p", name: "P", items: [song(3)] }], volume: 0.4 }),
  "deviload-music-taste-v1": JSON.stringify({ entries: { id5: { item: song(5), lastPlayed: 50 }, id6: { item: song(6), lastPlayed: 90 } }, hiddenSongs: ["h"], blockedArtists: ["b"] }),
  "deviload-music-session-v1": JSON.stringify({ queue: [song(1), song(2), song(3)], id: "id2", position: 12.5 }), "deviload-lyrics-offsets-v1": '[["id1",0.4],["id2",0]]', "deviload-theme": "aurora", "deviload-lang": "es", "deviload-music-voice-dj": '{"enabled":true,"frequency":"often"}', "deviload-discord-presence": "true" }); assert.equal(got.discord, true); assert.equal(moved(null).discord, false);
assert.equal(got.profile.saved.favorites.length, 1); assert.deepEqual(got.history.map(o => o.id), ["id6", "id5"]); assert.deepEqual([got.last.index, got.last.at, got.last.queue.length], [1, 12.5, 3]);
assert.deepEqual(got.shifts, { id1: 0.4 }); assert.deepEqual([got.theme, got.language, got.volume, got.dj.often], ["polar", "es", 0.4, "often"]);
const none = moved(null); assert.equal(none.profile, null); assert.equal(moved({ "deviload-music-v1": "{bad" }).profile, null); console.log("moving ok");

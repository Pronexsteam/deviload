import { bare, readings, best } from "../js/titles.mjs"; import assert from "node:assert";
assert.equal(bare("Get Lucky (feat. Pharrell Williams) [Official Video]"), "Get Lucky"); assert.equal(bare("Судно (Борис Рыжий)"), "Судно"); assert.equal(bare("Song (dir. by @blood"), "Song");
assert.deepEqual(readings("Molchat Doma - Sudno (dir. by @blood.doves)", "Molchat Doma"), [["Sudno", "Molchat Doma"]]);
assert.deepEqual(readings("Daft Punk ft. Pharrell - Get Lucky | HD", "EXent")[0], ["Get Lucky", "Daft Punk"]);
assert.deepEqual(readings("Around the World", "Daft Punk"), [["Around the World", "Daft Punk"]]); assert.deepEqual(readings("Song - Artist", "Artist")[0], ["Song", "Artist"]);
const found = [{ id: 1, title: "Sudno", artist: "Molchat Doma", duration: 300, synced: true }, { id: 2, title: "Судно (Борис Рыжий)", artist: "Molchat Doma", duration: 142, synced: true }, { id: 3, title: "Sudno", artist: "Another", duration: 141, words: true }];
assert.deepEqual(best(found, "Sudno", "Molchat Doma", 141), { id: 2, timed: true }); assert.deepEqual(best(found, "Sudno", "Molchat Doma", 200), { id: 1, timed: false }); assert.equal(best(found, "Nothing", "Nobody", 10), null); assert.equal(best(null, "a", "b", 1), null);
console.log("titles ok");

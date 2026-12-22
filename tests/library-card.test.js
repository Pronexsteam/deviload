import test from "node:test";
import assert from "node:assert/strict";
globalThis.document ??= { documentElement: { lang: "en" }, addEventListener() {} };
const { coverAddress, libraryCover, tagRows } = await import("../src/library-card.js");

test("tags come in a familiar order, long ones are marked and repeats are shown once", () => {
  const rows = tagRows({ zebra: "1", comment: "https://a", purl: "https://a", artist: "Singer", title: "Song", "lyrics-eng": "la la", description: "words" });
  assert.deepEqual(rows.map(row => row[0]), ["title", "artist", "comment", "description", "lyrics", "zebra"]);
  assert.equal(rows.find(row => row[0] === "lyrics")[2], true);
  assert.equal(rows[0][2], false);
  assert.deepEqual(tagRows(null), []);
});

test("a cover is asked for once per file, again after an error, and only a real cover name becomes an address", async () => {
  const name = `${"a".repeat(64)}.jpg`;
  assert.equal(coverAddress(name, (path, scheme) => `${scheme}:${path}`), `music-art:library-${name}`);
  assert.equal(coverAddress("../state.json", () => "bad"), "");
  let asked = 0;
  const job = { id: 1, file: "C:\\a.mp3", bytes: 5 };
  const broken = async () => { asked++; throw new Error("busy"); };
  assert.equal(await libraryCover(job, broken), "");
  assert.equal(await libraryCover(job, broken), "");
  assert.equal(asked, 2);
  const none = async () => { asked++; return null; };
  await libraryCover(job, none);
  await libraryCover(job, none);
  assert.equal(asked, 3);
});

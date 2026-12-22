import test from "node:test";
import assert from "node:assert/strict";
import { arrangeScene, artistFaces } from "../src/music-scene-model.js";

const song = (id, artist = "a" + id) => ({
  id,
  title: id,
  artists: [artist],
  image: "https://i.ytimg.com/" + id,
});
const places = list => list.map(({ item, slot }) => slot + item.id).join(" ");

test("the queue hangs around the song: what played before on the left, what comes next on the right", () => {
  const queue = ["a", "b", "c", "d", "e", "f"].map(id => song(id));
  assert.equal(places(arrangeScene({ item: queue[2], queue })), "-2a -1b 0c 1d 2e 3f");
});

test("free places take other songs, none twice and none without a picture", () => {
  const item = song("x");
  const others = [
    item,
    song("p"),
    { ...song("bare"), image: "" },
    song("q"),
    song("p"),
    song("r"),
    song("s"),
  ];
  assert.equal(places(arrangeScene({ item, others, side: 2 })), "-2s -1r 0x 1p 2q");
  assert.deepEqual(arrangeScene({ others }), []);
});

test("the taste map's door shows each artist once", () => {
  const faces = artistFaces([
    song("a", "Mara"),
    song("b", "mara"),
    song("c", "Ilo"),
    { id: "d", artists: ["No cover"] },
  ]);
  assert.deepEqual(
    faces.map(item => item.id),
    ["a", "c"],
  );
});

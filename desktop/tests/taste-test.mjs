import assert from "node:assert"; import * as T from "../js/taste.mjs"; import * as L from "../js/loads.mjs";
const song = (id, ...artists) => ({ id, title: id, artists, image: "i" + id }), when = n => 1e12 + n * 60000;
const a = song("a", "Кино"), b = song("b", "Queen", "Bowie"), c = song("c", "Кино"), d = song("d", "Queen"), e = song("e", "Bowie");
const history = [a, b, c, d, e, a, b].map((one, n) => ({ ...one, when: when(n) })), entries = [a, b, c, d, e].map(item => ({ item, plays: 2, score: 2, lastPlayed: 1 }));
const graph = T.tasteGraph({ entries, recent: history, maxNodes: 36, maxLinks: 100 });
assert.equal(graph.nodes.length, 3); assert(graph.links.length > 0); assert(graph.links.some(link => link.sung), "those who sing together are told from neighbours");
// Everybody has one seat, and a neighbourhood is not torn apart.
const nodes = Array.from({ length: 17 }, (_, n) => ({ key: "k" + n, name: "n" + n, weight: 20 - n, group: n % 4 })), links = [{ a: "k0", b: "k1", weight: 3 }, { a: "k1", b: "k6", weight: 5 }, { a: "k3", b: "k0", weight: 1 }];
const seats = T.seatArtists(nodes, links); assert.equal(new Set(seats.map(one => one.key)).size, 17);
const runs = seats.filter((one, n) => !n || seats[n - 1].group !== one.group).length; assert.equal(runs, 4);
const crew = seats.filter(one => one.group === 0).map(one => one.weight), top = crew.indexOf(Math.max(...crew)); assert(top > 0 && top < crew.length - 1, "the one heard most sits inside");
assert.deepEqual(T.seatArtists([], []), []); assert.equal(T.seatArtists(nodes.slice(0, 1), []).length, 1);
// The way round is measured along the line: equal parts are equally far apart, and it closes.
const ring = T.ringOf(515, 235), spots = Array.from({ length: 40 }, (_, n) => ring.spot(n / 40)), steps = spots.map((p, n) => Math.hypot(p.x - spots[(n + 1) % 40].x, p.y - spots[(n + 1) % 40].y));
assert(Math.max(...steps) / Math.min(...steps) < 1.06, `${Math.min(...steps)}..${Math.max(...steps)}`); assert(Math.abs(ring.spot(0.25).x) < 0.5 && ring.spot(0.25).y > 234); assert(Math.abs(ring.spot(-0.25).y - ring.spot(0.75).y) < 1e-6);
for (const p of spots) { assert(Math.abs((p.x / 515) ** 2 + (p.y / 235) ** 2 - 1) < 1e-6); assert(Math.abs(Math.hypot(p.nx, p.ny) - 1) < 1e-9); assert(p.x * p.nx + p.y * p.ny > 0); }
// Links without their beginning are links, words are words.
assert.deepEqual(L.links("youtu.be/abcdefghijk"), ["https://youtu.be/abcdefghijk"]); assert.deepEqual(L.links(" www.tiktok.com/@a/video/1 "), ["https://www.tiktok.com/@a/video/1"]);
for (const words of ["AC/DC", "a.b c", "Mr. X/Y", "lofi music", "24.12/2026", "...a/b"]) assert.deepEqual(L.links(words), [], words);
console.log("taste ok");

// The search among one's own: what is found, in which order, and how long it takes in a large library.
import { near, named, beyond } from "../js/near.mjs";
let bad = 0; const is = (name, got, want) => { const a = JSON.stringify(got), b = JSON.stringify(want); if (a !== b) { bad++; console.log("WRONG " + name + ": " + a + " and not " + b); } };
const song = (id, title, ...artists) => ({ kind: "song", id, title, artists }), ids = list => list.map(one => one.id);
const liked = [song("a", "Полёт", "Ёлка"), song("b", "One More Time", "Daft Punk"), song("c", "Time", "Pink Floyd")], history = [song("c", "Time", "Pink Floyd"), song("d", "Timeless", "The Weeknd"), song("e", "Out of Time", "Blur")];
const lists = [{ from: liked, worth: 40 }, { from: history, worth: 1 }];
is("the name itself first, then what begins so, then the rest", ids(near("time", lists)), ["c", "d", "b", "e"]);
is("ё and е are one letter", ids(near("полет елка", lists)), ["a"]);
is("artist and name in any order", ids(near("punk one", lists)), ["b"]);
is("the middle of a word is not asked for", ids(near("ime", lists)), []);
is("one letter is not a question", near("t", lists), []);
is("each song once", ids(near("pink floyd", lists)), ["c"]);
is("a changed list is seen", ids(near("new", [{ from: [song("n", "New", "X")], worth: 1 }])), ["n"]);
is("one's own playlists", named("доро", [{ title: "В дорогу" }, { title: "Сон" }]).map(one => one.title), ["В дорогу"]);
is("what stands above is not said twice", ids(beyond([song("z", "Time", "Pink Floyd"), song("y", "Time", "Hans Zimmer"), { kind: "album", id: "q", title: "Time" }], liked)), ["y", "q"]);
const many = []; for (let n = 0; n < 5000; n++) many.push(song("m" + n, "Song number " + n, "Artist " + n % 300));
const big = [{ from: many, worth: 1 }]; let at = performance.now(); near("artist 12", big); const first = performance.now() - at; at = performance.now(); for (let n = 0; n < 20; n++) near("song number " + n, big); console.log("5000 songs: the first question " + first.toFixed(1) + " ms, every other " + ((performance.now() - at) / 20).toFixed(1) + " ms (node)");
console.log(bad ? bad + " wrong" : "near: all right"); process.exit(bad ? 1 : 0);

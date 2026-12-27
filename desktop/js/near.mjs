// The search among what the listener already has: liked songs, playlists, history and files. It is looked through in the
// page itself, before anything is asked from the network, so it answers at once and without the internet.
import { Set, Map } from "./fast.mjs";
const plain = text => String(text ?? "").toLowerCase().replace(/ё/g, "е").replace(/[^a-zа-я0-9\u00c0-\u024f\u3040-\u30ff\u4e00-\u9fff\uac00-\ud7af]+/g, " ").trim();
let known = null, marks = [];
/// One list of all of it, each song once, with the words it is found by. It is made anew only when a list became another one.
function gathered(lists) {
  if (known && marks.length === lists.length && marks.every((one, n) => one === lists[n].from)) return known;
  const all = new Map();
  for (const { from, worth } of lists) for (const song of from) {
    if (!song?.id || !song.title) continue;
    const old = all.get(song.id);
    if (old) { old.worth += worth; old.times++; continue; }
    const title = plain(song.title);
    all.set(song.id, { song: song, title: title, words: " " + title + " " + plain((song.artists ?? []).join(" ") || song.subtitle), worth: worth, times: 1 });
  }
  marks = lists.map(one => one.from); known = Array.from(all.values());
  return known;
}
/// Songs in which every word of the question begins one of their own words. Those named so come before those that only have it somewhere.
export function near(text, lists, most) {
  const asked = plain(text); if (asked.length < 2) return [];
  const words = asked.split(" ").map(one => " " + one), out = [];
  for (const one of gathered(lists)) {
    if (!words.every(word => one.words.includes(word))) continue;
    const place = one.title === asked ? 400 : one.title.startsWith(asked) ? 300 : one.words.includes(" " + asked) ? 200 : 100;
    out.push({ song: one.song, rank: place + Math.min(90, one.worth + one.times) });
  }
  out.sort((a, b) => b.rank - a.rank);
  return out.slice(0, most ?? 50).map(one => one.song);
}
/// The listener's own playlists with that in their name.
export function named(text, lists) { const asked = plain(text); return asked.length < 2 ? [] : lists.filter(one => (" " + plain(one.title)).includes(" " + asked)); }
/// What the network answered, without the songs that stand above it already.
export function beyond(items, own) {
  const ids = new Set(own.map(one => one.id)), key = one => plain(one.title) + "|" + plain((one.artists ?? [])[0]), names = new Set(own.map(key));
  return items.filter(item => item.kind !== "song" || !ids.has(item.id) && !names.has(key(item)));
}

const KINDS = [["live", /\blive\b|концерт|en vivo|en directo/], ["remix", /\bremix\b|\brmx\b|ремикс/], ["acoustic", /\bacoustic\b|\bunplugged\b|акустич|acústic/], ["instrumental", /\binstrumental\b|\bkaraoke\b|инструментал|караоке|минус/], ["demo", /\bdemo\b|демо/],
  ["cover", /\bcover\b|кавер/], ["slow", /\bslowed\b/], ["fast", /\bsped up\b|\bnightcore\b/], ["edit", /\bedit\b|\bextended\b/], ["clean", /\bclean\b/]];
/// Which take of a song its title names in brackets or after a dash: a concert is not the record, though they share the name.
export function kind(title) {
  const text = String(title ?? "").toLowerCase(), said = (text.match(/[([][^)\]]*[)\]]?|\s[-–—]\s.*$/g) ?? []).join(" ");
  return KINDS.filter(one => one[1].test(said)).map(one => "|" + one[0]).join("");
}

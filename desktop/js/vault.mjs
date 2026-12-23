// What the file library works out by itself: names, order, sums. No drawing and no disk here.
import { named, clock, bytes } from "./loads.mjs";
import { Set, Map } from "./fast.mjs";
export { clock, bytes };
export const KINDS = [["all", qsTr("Всё")], ["video", qsTr("Видео")], ["audio", qsTr("Музыка")], ["photo", qsTr("Фото")]];
export const SORTS = [["new", qsTr("Сначала новые")], ["old", qsTr("Сначала старые")], ["big", qsTr("Сначала большие")], ["long", qsTr("Сначала длинные")], ["name", qsTr("По названию")], ["by", qsTr("По каналу")], ["list", qsTr("По спискам")]];
/// Marks belong to the file, however its path is written.
export function place(file) { return String(file).replace(/\\/g, "/").toLowerCase(); }
export function title(item) { return named(item.name) || item.name; }
export function ending(name) { const found = /\.([^.]+)$/.exec(name); return found ? found[1].toUpperCase() : ""; }
export function moving(item) { return ending(item.name) === "GIF"; }
const NOTHING = { fav: false, group: "", tags: [] };
/// The listener's own marks win over the ones made in Deviload, and both over the collection the file was downloaded into.
export function mark(item, own, theirs) {
  const spot = item.spot ?? place(item.file), mine = own[spot];
  if (mine) return mine;
  const other = theirs[spot];
  return other ? { fav: other.favorite === true, group: String(other.collection ?? ""), tags: Array.from(other.tags ?? [], String) } : item.collection ? { fav: false, group: item.collection, tags: [] } : NOTHING;
}
export function placed(marks) { const out = {}; for (const file in marks ?? {}) out[place(file)] = marks[file]; return out; }
export function tags(text) { return Array.from(new Set(String(text).split(/[,#\n]/).map(one => one.trim().replace(/\s+/g, " ").slice(0, 40)).filter(one => one))).slice(0, 20); }
export function groups(items, marks) {
  const count = new Map();
  for (const item of items) { const name = marks.get(item.key)?.group; if (name) count.set(name, (count.get(name) ?? 0) + 1); }
  return Array.from(count).sort((a, b) => a[0].localeCompare(b[0]));
}
const plain = text => String(text ?? "").toLowerCase().replace(/ё/g, qsTr("е"));
/// What a file is sorted and found by, worked out once: comparing by the rules of a language is slow here, and 2 has to come before 10.
export function ready(item) {
  const name = title(item);
  return Object.assign({ title: name, spot: place(item.file), order: plain(name).replace(/\d+/g, one => one.padStart(10, "0")), chain: plain(item.channel).replace(/\d+/g, one => one.padStart(10, "0")), words: plain([name, item.name, item.channel, item.url].join(" ")) }, item);
}
/// How many files of each kind there are and what they take.
export function sums(items) {
  const out = { all: { count: 0, bytes: 0 }, video: { count: 0, bytes: 0 }, audio: { count: 0, bytes: 0 }, photo: { count: 0, bytes: 0 } };
  for (const item of items) for (const name of ["all", item.kind]) { out[name].count++; if (!item.gone) out[name].bytes += item.bytes; }
  return out;
}
export function sorted(items, by) {
  const less = (a, b) => a < b ? -1 : a > b ? 1 : 0, name = (a, b) => less(a.order, b.order), last = (a, b) => (a ? 0 : 1) - (b ? 0 : 1);
  const order = { new: (a, b) => b.at - a.at, old: (a, b) => a.at - b.at, big: (a, b) => b.bytes - a.bytes, long: (a, b) => b.duration - a.duration, name: name,
    by: (a, b) => last(a.chain, b.chain) || less(a.chain, b.chain) || b.at - a.at,
    list: (a, b) => last(a.list, b.list) || less(a.list ?? "", b.list ?? "") || name(a, b) }[by];
  return items.slice().sort((a, b) => (order ? order(a, b) : 0) || name(a, b));
}
/// want: { text, kind, only: "" | "fav" | "gone" | a collection as "=name", sort }
export function chosen(items, marks, want) {
  const words = plain(want.text).split(/\s+/).filter(one => one);
  return sorted(items.filter(item => {
    const own = marks.get(item.key) ?? NOTHING;
    if (want.kind !== "all" && item.kind !== want.kind) return false;
    if (want.only === "fav" && !own.fav || want.only === "gone" && !item.gone || want.only.startsWith("=") && own.group !== want.only.slice(1)) return false;
    if (!words.length) return true;
    const more = own.group || own.tags.length ? plain(own.group + " " + own.tags.join(" ")) : "";
    return words.every(word => item.words.includes(word) || more.includes(word));
  }), want.sort);
}
/// Files with the same contents side by side, and what the spare ones take.
export function twins(found, items) {
  const near = new Map(items.map(item => [place(item.file), item])), list = [];
  let spare = 0;
  Array.from(found).forEach((one, group) => {
    const same = Array.from(one.files, file => near.get(place(file))).filter(item => item && !item.gone);
    if (same.length < 2) return;
    spare += one.bytes * (same.length - 1);
    for (const item of same) list.push({ key: item.key, group: group });
  });
  return { list: list, spare: spare };
}
export function ago(at, now) {
  if (!(at > 0)) return "";
  const day = time => new Date(time).setHours(0, 0, 0, 0), days = Math.round((day(now) - day(at)) / 86400000);
  if (days <= 0) return qsTr("Сегодня");
  if (days === 1) return qsTr("Вчера");
  const date = new Date(at), months = [qsTr("января"), qsTr("февраля"), qsTr("марта"), qsTr("апреля"), qsTr("мая"), qsTr("июня"), qsTr("июля"), qsTr("августа"), qsTr("сентября"), qsTr("октября"), qsTr("ноября"), qsTr("декабря")];
  return date.getDate() + " " + months[date.getMonth()] + (date.getFullYear() === new Date(now).getFullYear() ? "" : " " + date.getFullYear());
}
/// The place to go on from: not the very beginning, and not the credits.
export function resume(at, length) { return at > 10 && length > 60 && at < length - Math.max(10, length * 0.04) ? at : 0; }
/// How to turn the shown rows into the wanted ones: "same" order needs only additions, "few" can be moved, "all" is drawn anew.
export function change(now, want) {
  const wanted = new Set(want), kept = now.filter(key => wanted.has(key)), here = new Set(kept), order = want.filter(key => here.has(key));
  return kept.every((key, n) => key === order[n]) ? "same" : want.length <= 150 ? "few" : "all";
}
/// Subtitles that lie beside the film: .srt and .vtt, as [from, to, words] in seconds.
export function cues(text) {
  const time = one => { const part = /(?:(\d+):)?(\d+):(\d+)[.,](\d+)/.exec(one); return part ? Number(part[1] ?? 0) * 3600 + Number(part[2]) * 60 + Number(part[3]) + Number("0." + part[4]) : null; };
  const out = [];
  for (const block of String(text).replace(/\r/g, "").split(/\n\s*\n/)) {
    const lines = block.split("\n"), at = lines.findIndex(line => line.includes("-->"));
    if (at < 0) continue;
    const ends = lines[at].split("-->"), from = time(ends[0]), to = time(ends[1]);
    const words = lines.slice(at + 1).map(line => line.replace(/<[^>]*>|\{\\[^}]*\}/g, "").replace(/&nbsp;/g, " ").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&").trim()).filter(line => line).join("\n");
    if (from !== null && to > from && words) out.push([from, to, words]);
  }
  return out.sort((a, b) => a[0] - b[0]);
}
/// What is said at this moment: the last line begun that has not ended.
export function said(list, at) {
  let low = 0, high = list.length;
  while (low < high) { const middle = (low + high) >> 1; if (list[middle][0] <= at) low = middle + 1; else high = middle; }
  for (let n = low - 1; n >= Math.max(0, low - 3); n--) if (list[n][1] > at) return list[n][2];
  return "";
}
/// The names subtitles beside a film can have.
export function beside(file) { const base = String(file).replace(/\.[^.\\\/]+$/, ""), out = []; for (const [mark, name] of [[".ru", qsTr("Русские")], [".en", qsTr("Английские")], ["", qsTr("Рядом с файлом")]]) for (const kind of [".srt", ".vtt"]) out.push([base + mark + kind, name]); return out; }

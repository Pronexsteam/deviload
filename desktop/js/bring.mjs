// Finding a song from another service in YouTube Music: which of the answers is really it. No drawing, no network.
import { Set, Map } from "./fast.mjs";
const LETTERS = /[^0-9a-z\u00DF-\u024F\u0370-\u1FFF\u3040-\u30FF\u3400-\u9FFF\uAC00-\uD7AF]+/g;
export function flat(text) { return String(text ?? "").normalize("NFKC").toLowerCase().replace(/ё/g, qsTr("е")).replace(LETTERS, " ").trim() }
// Without the accents too: "Beyoncé" is also written "Beyonce".
function bare(text) { return flat(String(text ?? "").normalize("NFD").replace(/[\u0300-\u036F]/g, "")) }
const GUESTS = /[(\[]\s*(?:feat\.?|ft\.?|featuring|with|при уч\.?|при участии)\s+([^)\]]*)[)\]]|\s(?:feat\.?|ft\.?|featuring)\s+(.+)$/i;
const VERSIONS = /\b(live|remix|mix|slowed|sped up|speed up|nightcore|acoustic|instrumental|karaoke|cover|extended|reverb|demo|8d|edit)\b/g;
// What only says when it was printed is no other recording.
function plainTitle(title) { return String(title ?? "").replace(GUESTS, " ").replace(/\b(official\s+(music\s+)?(audio|video)|official\s+visuali[sz]er|lyrics?\s+video)\b/gi, " ").replace(/[-–(\[]\s*(\d{4}\s*)?(digital(ly)?\s*)?remaster(ed)?(\s*\d{4})?(\s*version)?\s*[)\]]?/gi, " ").replace(/[-–(\[]\s*(from|из)\s+[^)\]]*[)\]]?$/i, " ") }
function versions(title) { return (bare(title).match(VERSIONS) ?? []).filter(one => one !== "mix" && one !== "edit" || !/original mix|radio edit/.test(bare(title))).sort().join() }
function words(text) { return new Set(text.split(" ").filter(one => one)) }
function overlap(a, b) { const left = words(a), right = words(b); if (!left.size || !right.size) return a === b && a ? 1 : 0; let same = 0; for (const one of left) if (right.has(one)) same++; return same / (left.size + right.size - same) }
function people(item) {
    const guest = String(item.title ?? "").match(GUESTS), all = Array.from(item.artists ?? []).concat(guest ? (guest[1] ?? guest[2]).split(/\s*(?:,|&|\band\b|\bи\b)\s*/i) : []), out = [];
    for (const name of all) for (const one of String(name).split(/\s*,\s*/)) { const said = bare(one); if (said && !out.includes(said)) out.push(said) }
    return out;
}
const CYRILLIC = { а: "a", б: "b", в: "v", г: "g", д: "d", е: "e", ж: "zh", з: "z", и: "i", й: "y", к: "k", л: "l", м: "m", н: "n", о: "o", п: "p", р: "r", с: "s", т: "t", у: "u", ф: "f", х: "kh", ц: "ts", ч: "ch", ш: "sh", щ: "shch", ъ: "", ы: "y", ь: "", э: "e", ю: "yu", я: "ya" };
function latin(text) { return text.split("").map(one => CYRILLIC[one] ?? one).join("").replace(/iy\b|yy\b/g, "y").replace(/kh/g, "h") }
function samePerson(a, b) { return a === b || a.length > 3 && b.length > 3 && (" " + a + " ").includes(" " + b + " ") || a.length > 3 && b.length > 3 && (" " + b + " ").includes(" " + a + " ") || a.length > 2 && latin(a) === latin(b) }
/// How well an answer fits, -1..1.2, and whether there can be no doubt.
export function weigh(wanted, item) {
    const a = bare(plainTitle(wanted.title)), b = bare(plainTitle(item.title)), title = a === b ? 1 : overlap(a, b);
    const mine = people(wanted), its = people(item), artist = mine.length ? mine.some(one => its.some(other => samePerson(one, other))) ? 1 : 0 : 0.5;
    const need = Number(wanted.durationMs) / 1000, has = Number(item.duration), timed = need > 0 && has > 0, off = timed ? Math.abs(need - has) : 0;
    const version = versions(wanted.title) === versions(item.title);
    const score = title * 0.55 + artist * 0.45 + (timed ? off <= 3 ? 0.15 : -Math.min(0.4, (off - 3) / 60) : 0) - (version ? 0 : 0.4);
    return { score: score, sure: version && artist === 1 && title >= 0.99 && (!timed || off <= Math.max(6, need * 0.04)) || version && artist === 1 && title >= 0.6 && timed && off <= 2 };
}
/// The right one of the answers, or the likeliest with a doubt, or none.
export function pick(wanted, items) {
    let best = null;
    Array.from(items ?? []).forEach((item, n) => { const got = weigh(wanted, item), rank = got.score + (got.sure ? 1 : 0) - n * 0.01; if (!best || rank > best.rank) best = { item: item, sure: got.sure, score: got.score, rank: rank } });
    return best && best.score > 0.45 ? { item: best.item, sure: best.sure } : { item: null, sure: false };
}
export function query(wanted) { return ((wanted.artists?.[0] ?? "").split(/\s*,\s*/)[0] + " " + plainTitle(wanted.title)).replace(/\s+/g, " ").trim() }
/// Songs already here answer without a question to YouTube.
export function shelf(songs) {
    const by = new Map();
    for (const song of songs) { if (!/^[\w-]{11}$/.test(song?.id ?? "")) continue; const key = bare(plainTitle(song.title)), had = by.get(key); if (!had) by.set(key, [song]); else if (had.length < 6 && !had.some(one => one.id === song.id)) had.push(song) }
    return wanted => { const got = pick(wanted, by.get(bare(plainTitle(wanted.title))) ?? []); return got.sure ? got.item : null };
}
export function link(text) {
    const line = String(text ?? "").trim(), spot = /^https:\/\/open\.spotify\.com\/(?:[\w-]+\/)?(playlist)\/([A-Za-z0-9]{22})/.exec(line);
    if (spot) return { service: "spotify", link: "https://open.spotify.com/" + spot[1] + "/" + spot[2] };
    const tube = /^https:\/\/([\w-]+\.)*(youtube\.com|youtu\.be)\/.*[?&]list=([\w-]+)/.exec(line);
    return tube ? { service: "youtube", list: tube[3] } : null;
}
/// Where a list came from, by the name it is remembered under; lists of an account have no link.
export function address(key) { const tube = /^list:([\w-]+)$/.exec(key); return tube ? "https://www.youtube.com/playlist?list=" + tube[1] : /^https:\/\/open\.spotify\.com\/playlist\/[A-Za-z0-9]{22}$/.test(key) ? key : ""; }
/// What to put in a list that was brought before: its songs in the service's order, then those added here by hand.
export function renew(old, brought, before) { const ids = new Set(brought.map(one => one.id)), came = new Set(before); return brought.concat(old.filter(one => !ids.has(one.id) && !came.has(one.id))) }

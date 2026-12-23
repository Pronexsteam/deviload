// Genre pages come from YouTube Music mixed with what is popular in the listener's country. Their songs, videos and
// albums are chosen by country, and a name in Latin letters does not tell: those shelves go whole, the playlists stay
// (a genre of one place, like K-Pop, keeps all). Of what stays, what is written in a
// script the listener has never played is taken out, and a shelf mostly made of it goes whole.
const SCRIPTS = [["ka", /[\u10A0-\u10FF\u1C90-\u1CBF]/g], ["hy", /[\u0530-\u058F]/g], ["he", /[\u0590-\u05FF]/g], ["ar", /[\u0600-\u06FF]/g], ["hi", /[\u0900-\u097F]/g],
    ["in", /[\u0980-\u0DFF]/g], ["th", /[\u0E00-\u0E7F]/g], ["ja", /[\u3040-\u30FF]/g], ["ko", /[\uAC00-\uD7AF]/g], ["zh", /[\u4E00-\u9FFF]/g]];
/// The scripts, besides Latin and Cyrillic, that a line is written in.
export function scripts(text) { const line = String(text ?? ""); return SCRIPTS.filter(one => (line.match(one[1]) ?? []).length > 2).map(one => one[0]) }
const line = item => [item.title, item.subtitle].concat(Array.from(item.artists ?? [])).join(" ");
/// The scripts the listener really listens to: at least three songs.
export function heard(songs) {
    const count = {};
    for (const song of songs) for (const name of scripts(line(song))) count[name] = (count[name] ?? 0) + 1;
    return new Set(Object.keys(count).filter(name => count[name] > 2));
}
/// A genre that is itself of one country or language keeps its own.
export function ofPlace(title) { return /арабск|африк|болливуд|мандопоп|кантопоп|джей-?поп|j-?pop|k-?pop|кей-?поп|латин|arab|afric|bollywood|mandopop|cantopop|latin|desi|punjabi/i.test(String(title ?? "")) }
/// A shelf of playlists, put together by somebody and the same in every country.
const byHand = section => { const all = Array.from(section.items ?? []); return all.length > 0 && all.every(item => item.kind === "playlist") };
export function sieve(sections, known, title) {
    if (ofPlace(title)) {
        const count = {}; let all = 0;
        for (const section of sections) for (const item of Array.from(section.items ?? [])) { all++; for (const name of scripts(line(item))) count[name] = (count[name] ?? 0) + 1 }
        known = new Set(Array.from(known).concat(Object.keys(count).filter(name => count[name] / all > 0.15)));
    }
    const out = [], place = ofPlace(title), lists = sections.some(section => byHand(section));
    for (const section of sections) {
        if (lists && !place && !byHand(section)) continue;
        const all = Array.from(section.items ?? []), kept = all.filter(item => !scripts(line(item)).some(name => !known.has(name)));
        const strange = all.length - kept.length;
        if (all.length && (!kept.length || all.length > 3 && strange / all.length > 0.2)) continue;
        out.push(strange ? Object.assign({}, section, { items: kept }) : section);
    }
    return out;
}

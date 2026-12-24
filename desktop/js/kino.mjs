// What the cinema works out by itself: links, times, what to advise, what comes next, which quality fits. No drawing, no network.
import { said } from "./vault.mjs";
import { Set, Map } from "./fast.mjs";
export { said };
export const TOPICS = [[qsTr("Природа"), qsTr("дикая природа документальный фильм")], [qsTr("Космос"), qsTr("космос документальный фильм")], [qsTr("Наука"), qsTr("научно популярное")], [qsTr("Технологии"), qsTr("технологии обзор")], [qsTr("Путешествия"), "walking tour 4K"], [qsTr("Кино"), qsTr("короткометражный фильм")], [qsTr("Анимация"), "animated short film award"], [qsTr("Истории"), qsTr("документальная история")], [qsTr("Игры"), qsTr("разбор игры")], [qsTr("Музыка живьём"), "full concert live 4K"]];
// Who makes good films on each topic, in the viewer's tongue. A search by general words brings what shouts the loudest.
const MAKERS = {
    ru: [["BBC Earth", "National Geographic"], ["Kurzgesagt на русском", "Veritasium на русском"], ["Vert Dider", "TED-Ed на русском", "Veritasium на русском"], ["Wylsacom", "Marques Brownlee"], ["Rambalac", "Tourister"], ["Omeleto", "DUST"], ["Союзмультфильм", "Blender Studio", "CGMeetup"], ["Free Documentary", "Johnny Harris"], ["StopGame", "Noclip"], ["KEXP", "NPR Music"]],
    en: [["BBC Earth", "National Geographic", "Free Documentary Nature"], ["Kurzgesagt", "NASA"], ["Veritasium", "TED-Ed", "Mark Rober"], ["Marques Brownlee", "Linus Tech Tips"], ["Rambalac", "Tourister"], ["Omeleto", "DUST"], ["Blender Studio", "CGMeetup"], ["Free Documentary", "Johnny Harris"], ["Noclip", "Digital Foundry"], ["KEXP", "NPR Music"]]
}
/// Whom to ask about a topic today: another one every day.
export function maker(topic, day) { const all = (MAKERS[qsTr("ru")] ?? MAKERS.en)[TOPICS.findIndex(one => one[0] === topic)] ?? []; return all.length ? all[day % all.length] : "" }
const plainName = text => String(text ?? "").toLowerCase().replace(/[^a-zа-яё0-9]+/g, " ").trim();
/// What a search for a maker brought: his own films if there are enough of them, otherwise all that are not rubbish.
export function made(items, name) {
    const key = plainName(name).split(" ")[0], own = items.filter(one => key && plainName(one.channel).includes(key));
    return own.length > 3 ? own : items.filter(one => !cheap(one) && (!one.views || views(one.views) >= 100000));
}
const DRAMA = /(^|[^а-яёa-z])(муж|жен[аеуы]|свекров|невестк|т[её]щ|любовни|измен(ил|а|ы)|развод|разв[её]л|бросил|выгнал|наследств|миллионер|миллиардер|олигарх|уборщиц|беременн|сирот|начальник|унизил|квартир|на вахт|husband|wife|mother in law|billionaire|cheated|cheating|pregnant|inheritance|janitor|humiliated|esposa|marido|suegra|millonario)/gi;
const LURE = /(для сна|чтобы уснуть|for sleep|para dormir|вы не поверите|you won.?t believe|no vas a creer|шок(?![а-яё])|шокир|до мурашек|топ[- ]?\d{2,}|top[- ]?\d{2,}|100 ?%|мелодрам|аллатра|alatra|!!|\?\?|√|полный фильм)/i;
/// Yellow stories, lectures to fall asleep to and other rubbish that a search gives first.
export function cheap(item) { const title = String(item.title ?? ""); return LURE.test(title) || (title.match(DRAMA) ?? []).length > 1 || (title.match(/[А-ЯЁA-Z]{4,}/g) ?? []).length > 4 }
export const KINDS = [["", qsTr("Всё")], ["new", qsTr("Новое")], ["long", qsTr("Длинные")], ["4k", "4K"], ["best", qsTr("Популярное")], ["list", qsTr("Плейлисты")], ["channel", qsTr("Каналы")], ["live", qsTr("Прямой эфир")]];
export const SPEEDS = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2];
const DAY = 86400000;

export function clock(s) {
    s = Math.max(0, Math.floor(s || 0));
    const h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, two = n => String(n).padStart(2, "0");
    return h ? h + ":" + two(m) + ":" + two(s % 60) : m + ":" + two(s % 60);
}
/// What a pasted line leads to: a video (with its time and list), a playlist or a channel.
export function link(text) {
    text = String(text ?? "").trim();
    if (!/^(https?:\/\/)?([\w-]+\.)*youtu(be\.com|be-nocookie\.com|\.be)\//i.test(text)) return null;
    const list = /[?&]list=([\w-]+)/.exec(text)?.[1] ?? "", video = /(?:[?&]v=|youtu\.be\/|\/shorts\/|\/live\/|\/embed\/)([\w-]{11})(?![\w-])/.exec(text)?.[1] ?? "";
    const time = /[?&#](?:t|start)=((?:\d+[hms]?)+)/.exec(text)?.[1] ?? "";
    let at = 0;
    for (const part of time.match(/\d+[hms]?/g) ?? []) at += parseInt(part) * (/h$/.test(part) ? 3600 : /m$/.test(part) ? 60 : 1);
    const real = /^(RD|WL$|LL$)/.test(list) ? "" : list;   // a mix or somebody's own list cannot be opened by others
    if (video) return { kind: "video", id: video, list: real, at: at };
    if (real) return { kind: "list", id: real };
    const by = /youtube\.com\/((?:channel\/(UC[\w-]+))|(?:@[^\/?#\s]+)|(?:(?:c|user)\/[^\/?#\s]+))/i.exec(text);
    return by ? { kind: "channel", id: by[2] ?? "https://www.youtube.com/" + by[1] } : null;
}
/// "3 дня назад", "2 weeks ago" in days; null when nothing is said.
export function age(text) {
    const found = /(\d+)\s*([a-zа-яё]+)/i.exec(String(text ?? ""));
    if (!found) return /вчера|yesterday/i.test(text) ? 1 : null;
    const n = Number(found[1]), word = found[2].toLowerCase();
    const one = /^(с|s)/.test(word) ? 0 : /^(мес|mo)/.test(word) ? 30 : /^(м|min|m)/.test(word) ? 1 / 1440 : /^(ч|h)/.test(word) ? 1 / 24 : /^(д|d)/.test(word) ? 1 : /^(н|w)/.test(word) ? 7 : /^(г|л|y)/.test(word) ? 365 : null;
    return one === null ? null : n * one;
}
/// "2,6 млн просмотров", "370K views", "1 204 просмотра" as a number.
export function views(text) {
    const found = /([\d][\d\s\u00a0.,]*)\s*(тыс|млн|млрд|k|m|b)?/i.exec(String(text ?? ""));
    if (!found) return 0;
    const size = { "тыс": 1e3, "k": 1e3, "млн": 1e6, "m": 1e6, "млрд": 1e9, "b": 1e9 }[(found[2] ?? "").toLowerCase()] ?? 1;
    const plain = found[1].replace(/[\s\u00a0]/g, "");
    return Math.round(size > 1 ? parseFloat(plain.replace(",", ".")) * size : Number(plain.replace(/[.,]/g, "")) || 0);
}

// ---- Taste. Everything is counted here, on this computer, from what was watched and how far.
const COMMON = new Set((qsTr("это как что чтобы для или при без под над про его она они все всё так вот был была было были есть если еще ещё уже нет даже когда где кто чем том тот эта эти мой моя мои твой наш ваш самый самые самое которые который из-за после перед между через очень только можно почему какой какие новый новая новое лучший лучшие лучшее топ часть серия выпуск сезон эпизод видео фильм полный полностью русском озвучка ")
    + "the and for with you your this that from are was how what why who when not new best top all full official video movie film part episode season trailer live hd 4k uhd 60fps los las del por para con una que como").split(" "));
export function words(title) {
    const out = new Set();
    // Six letters hold the meaning, the rest are endings.
    for (const word of String(title ?? "").toLowerCase().match(/[a-z0-9а-яёáéíóúñü]+/g) ?? []) if (word.length > 2 && !COMMON.has(word) && !/^\d+$/.test(word)) out.add(word.slice(0, 6));
    return Array.from(out);
}
/// How much one watched video was to the viewer's liking: -0.5 left at once … about 1.6 watched whole and kept.
export function liking(one) {
    const whole = one.seconds > 0 ? one.seconds : 1200, part = Math.min(1, (one.spent || 0) / whole);
    if ((one.spent || 0) < 45 && part < 0.2) return -0.5;
    // Half an hour of a three hour film says more than a minute clip watched to its end.
    return 0.2 + 0.7 * part + 0.35 * Math.min(1, Math.log(1 + (one.spent || 0) / 60) / Math.log(61)) + ((one.times || 1) > 1 ? 0.2 : 0);
}
export function taste(past, subs, nope, now, asked) {
    const channels = new Map(), themes = new Map(), add = (map, key, value) => { if (key) map.set(key, (map.get(key) ?? 0) + value) };
    for (const one of past) {
        // What was watched three weeks ago counts for half.
        const value = liking(one) * Math.pow(0.5, Math.max(0, now - one.when) / DAY / 21);
        add(channels, one.item.channelId, value);
        for (const word of words(one.item.title)) add(themes, word, value);
    }
    for (const one of subs) add(channels, one.id, 1.2);
    // What was looked for is wanted too, if less surely than what was watched.
    for (const one of (asked ?? []).slice(0, 30)) for (const word of words(one.text)) add(themes, word, 0.7 * Math.pow(0.5, Math.max(0, now - one.when) / DAY / 10));
    for (const word of nope?.words ?? []) add(themes, word, -1.5);
    // One repeated word is a theme, a word met once is chance.
    for (const [word, value] of themes) themes.set(word, value > 0 ? Math.tanh(value / 2.2) : Math.max(-1, value));
    for (const [id, value] of channels) channels.set(id, Math.tanh(value / 1.6));
    for (const id of nope?.channels ?? []) channels.set(id, -9);
    return { channels: channels, words: themes };
}
/// The videos whose neighbours are worth asking for: liked, recent, of different channels.
export function seeds(past, now, count) {
    const met = new Map(), out = [];
    const all = past.filter(one => one.item.kind === "video" && !one.item.live).map(one => ({ one: one, worth: liking(one) * Math.pow(0.5, Math.max(0, now - one.when) / DAY / 10) })).filter(one => one.worth > 0.12).sort((a, b) => b.worth - a.worth);
    for (const { one, worth } of all) {
        const by = one.item.channelId || one.item.id;
        if ((met.get(by) ?? 0) >= 2) continue;
        met.set(by, (met.get(by) ?? 0) + 1); out.push({ id: one.item.id, title: one.item.title, worth: worth });
        if (out.length >= count) break;
    }
    return out;
}
/// The searches worth asking for again: the latest ones, and none older than a week.
export function wishes(asked, now, count) { return (asked ?? []).filter(one => now - one.when < 7 * DAY).slice(0, count).map(one => ({ text: one.text, worth: 0.9 * Math.pow(0.5, Math.max(0, now - one.when) / DAY / 3) })) }
// ---- What was looked for: [{ text, when }], the latest first
export function noted(asked, text, now) {
    text = String(text ?? "").replace(/\s+/g, " ").trim().slice(0, 120);
    if (!text || /^https?:|^www\./i.test(text)) return asked;
    const key = text.toLowerCase();
    return [{ text: text, when: now }].concat(asked.filter(one => one.text.toLowerCase() !== key)).slice(0, 100);
}
/// What stands under the line of a search. Nothing typed yet: the last searches. Then those of them that begin a word the same way, and the site's advice.
export function hints(past, found, typed) {
    const text = String(typed ?? "").trim().toLowerCase();
    if (!text) return past.slice(0, 8);
    const own = past.filter(one => (" " + one.toLowerCase()).includes(" " + text)).slice(0, 3), had = new Set(own.map(one => one.toLowerCase()));
    return own.concat(Array.from(found ?? []).filter(one => !had.has(String(one).toLowerCase()))).slice(0, 8);
}
/// How well one video fits the taste, without where it came from.
export function fit(item, mind) {
    const of = words(item.title);
    let sum = 0;
    for (const word of of) sum += mind.words.get(word) ?? 0;
    return (mind.channels.get(item.channelId) ?? 0) * 0.9 + sum / Math.sqrt(Math.max(2, of.length)) * 0.8;
}
/// Puts what was found in the order of the viewer's taste.
/// sources: [{ items, worth, why, title, id }], why: "like" (neighbours of a watched one), "sub" (a channel of one's own), "wish" (found by a search of one's own), "kept" (the last storefront), "topic".
/// about: { now, watched: Map id -> { part, when }, shown: { id: times }, nope: { ids, channels } }
export function advise(sources, mind, about, count) {
    const found = new Map();
    for (const source of sources) source.items.forEach((item, place) => {
        if (item.kind !== "video" || (about.nope?.ids ?? []).includes(item.id) || (about.nope?.channels ?? []).includes(item.channelId)) return;
        if (source.why !== "sub" && !(mind.channels.get(item.channelId) > 0.2) && cheap(item)) return;
        const seen = about.watched.get(item.id);
        if (seen && (seen.part > 0.6 || about.now - seen.when < 3 * DAY)) return;
        const like = source.why === "like" ? 1 : 0, value = ({ sub: 0.75, topic: 0.3, wish: 0.6, kept: 0.6 }[source.why] ?? 0.9) * source.worth / (1 + place / 9);
        const old = found.get(item.id);
        // Met beside several liked films: each time it is a stronger sign than any place in a list.
        if (old) { old.near += value * 0.8; old.hits += like; if (value > old.best) { old.best = value; old.source = source } }
        else found.set(item.id, { item: item, near: value, best: value, hits: like, source: source });
    });
    const all = [];
    for (const one of found.values()) {
        const item = one.item, days = age(item.when), crowd = Math.log10(1 + views(item.views)) / 9;
        const fresh = days === null ? 0 : one.source.why === "sub" ? Math.exp(-days / 5) * 0.9 : Math.exp(-days / 240) * 0.2;
        // Shown again and again and never opened: the viewer has answered.
        const tired = Math.min(5, about.shown?.[item.id] ?? 0) * 0.16;
        const short = item.seconds > 0 && item.seconds < 75 ? 0.35 : 0;
        const own = fit(item, mind);
        one.score = one.near + own + crowd * 0.35 + fresh - tired - short - (item.live ? 0.15 : 0);
        one.own = own; all.push(one);
    }
    // The best first, but not one channel or one reason in a row; every seventh place is for something unlike the rest.
    const out = [], by = new Map(), from = new Map();
    const left = all.sort((a, b) => b.score - a.score).slice(0, Math.max(120, count * 4));
    while (out.length < count && left.length) {
        const odd = out.length % 7 === 5;
        let best = -1, top = -Infinity;
        left.forEach((one, n) => {
            const again = by.get(one.item.channelId) ?? 0, same = from.get(one.source.id) ?? 0;
            const value = odd ? (mind.channels.has(one.item.channelId) ? -5 : one.near + Math.log10(1 + views(one.item.views)) / 9 - Math.max(0, one.own) * 0.6) - same * 0.1 : one.score - again * 0.45 - same * 0.07;
            if (value > top) { top = value; best = n; }
        });
        const one = left.splice(best, 1)[0];
        by.set(one.item.channelId, (by.get(one.item.channelId) ?? 0) + 1); from.set(one.source.id, (from.get(one.source.id) ?? 0) + 1);
        out.push(Object.assign({}, one.item, { reason: reason(one, odd, mind), odd: odd }));
    }
    return out;
}
function reason(one, odd, mind) {
    if (one.source.why === "sub") return qsTr("Новое на вашем канале");
    if (one.source.why === "kept" && one.item.reason) return one.item.reason;
    if (odd && one.own < 0.2) return qsTr("Попробуйте другое");
    if ((mind.channels.get(one.item.channelId) ?? 0) > 0.35) return qsTr("Канал, который вы смотрите");
    if (one.hits > 2) return qsTr("Рядом с ") + one.hits + qsTr(" вашими видео");
    if (one.source.why === "wish") return qsTr("Вы искали: ") + one.source.title.slice(0, 40);
    if (one.source.why === "like") return qsTr("После «") + (one.source.title.length > 34 ? one.source.title.slice(0, 33).trim() + "…" : one.source.title) + "»";
    return one.source.title;
}
/// New videos of one's own channels, the latest first, at most three in a row from one of them.
export function fresh(lists, days, count) {
    const all = [];
    for (const list of lists) list.slice(0, 12).forEach((item, place) => { const old = age(item.when); if (item.kind === "video" && (item.live || old !== null && old <= days)) all.push({ item: item, old: item.live ? 0 : old + place * 0.001 }) });
    const by = new Map();
    return all.sort((a, b) => a.old - b.old).filter(one => { const n = by.get(one.item.channelId) ?? 0; by.set(one.item.channelId, n + 1); return n < 3 }).slice(0, count).map(one => one.item);
}

// ---- What YouTube slips in by the country of the connection: news of the neighbourhood and films in its tongue
/// The language the neighbours are asked in: that of the film. Asked in another one, the answer is a third local.
export function tongue(title) { return /[а-яёіїєґў]/i.test(String(title ?? "")) ? "ru" : "en" }
const SCRIPTS = [["ru", /[а-яёіїєґў]/gi], ["en", /[a-zà-ÿ]/gi], ["ka", /[\u10a0-\u10ff]/g], ["ar", /[\u0600-\u06ff]/g], ["he", /[\u0590-\u05ff]/g], ["hy", /[\u0530-\u058f]/g], ["in", /[\u0900-\u0dff]/g], ["th", /[\u0e00-\u0e7f]/g], ["el", /[\u0370-\u03ff]/g], ["zh", /[\u3040-\u30ff\u4e00-\u9fff]/g], ["ko", /[\uac00-\ud7af]/g]];
function strange(title, film) { return SCRIPTS.slice(2).some(([name, form]) => (String(title ?? "").match(form) ?? []).length > 3 && !(String(film ?? "").match(form) ?? []).length) }
function script(title) { let best = "", most = 0; for (const [name, form] of SCRIPTS) { const n = (String(title ?? "").match(form) ?? []).length; if (n > most) { most = n; best = name } } return best }
const NEWS = /(^|[^а-яёa-z])(всу|сво|рф|нато|путин|зеленск|трамп|байден|лукашенк|кремл|госдум|мобилизац|санкци|фронт|спецоперац|дрон[ыао]в?|обстрел|ракетн\S* удар|удар по|наступа\S*|войн\S* (в|на|с)|перемири|переговор|крым|донбас|киев|хамас|израил|иран|газ[аеу] |срочн\S* новост|новости|митинг|putin|zelensk|trump|ukrain|kremlin|nato|gaza|ceasefire|breaking news)/i;
/// Whether it belongs beside the film rather than being pushed in because of where the viewer is.
export function belongs(item, film, liked) {
    if (item.channelId && (item.channelId === film.channelId || liked?.has?.(item.channelId))) return true;
    const own = script(film.title), its = script(item.title);
    if (strange(item.title, film.title) || its && own && its !== own && !(its === "en" || own === "" )) return false;
    return !NEWS.test(item.title) || NEWS.test(film.title);
}
/// The neighbours of a film: without what was slipped in, and with numbers in Russian.
export function near(film, items, liked) { return items.filter(one => belongs(one, film, liked)).map(russian) }
const HERE = qsTr("ru");      // the dictionaries answer with their own name
const SPANS = { second: [qsTr("секунду"), qsTr("секунды"), qsTr("секунд")], minute: [qsTr("минуту"), qsTr("минуты"), qsTr("минут")], hour: [qsTr("час"), qsTr("часа"), qsTr("часов")], day: [qsTr("день"), qsTr("дня"), qsTr("дней")], week: [qsTr("неделю"), qsTr("недели"), qsTr("недель")], month: [qsTr("месяц"), qsTr("месяца"), qsTr("месяцев")], year: [qsTr("год"), qsTr("года"), qsTr("лет")] };
function russian(item) {
    // In English the site's own words are right as they are.
    if (HERE === "en") return item;
    const seen = /^([\d.,]+)\s*([KMB]?)(\s*(views?|watching))?$/i.exec(item.views ?? ""), when = /(\d+)\s+(second|minute|hour|day|week|month|year)s? ago/i.exec(item.when ?? "");
    if (!seen && !when) return item;
    const out = Object.assign({}, item);
    if (seen) { const number = seen[2] ? seen[1].replace(".", qsTr(",")) + " " + { k: qsTr("тыс."), m: qsTr("млн"), b: qsTr("млрд") }[seen[2].toLowerCase()] : seen[1].replace(/,/g, " "); out.views = /watching/i.test(seen[4] ?? "") ? qsTr("Зрителей: ") + number : number + (seen[4] ? qsTr(" просмотров") : "") }
    if (when) { const n = Number(when[1]), forms = SPANS[when[2].toLowerCase()], ten = n % 100; out.when = n + " " + (HERE !== "ru" ? forms[n === 1 ? 0 : 2] : ten > 10 && ten < 20 ? forms[2] : n % 10 === 1 ? forms[0] : n % 10 > 1 && n % 10 < 5 ? forms[1] : forms[2]) + qsTr(" назад") }
    return out;
}

// ---- What comes next
function series(title) {
    const text = String(title ?? "").toLowerCase(), marks = [];
    const plain = text.replace(/\d+/g, (found, at) => { marks.push(Number(found)); return "#" }).replace(/[^a-zа-яё#]+/g, " ").trim();
    return { plain: plain, marks: marks };
}
/// Whether the second title is the next part of the first: the same words, one number greater by one.
export function follows(now, next) {
    const a = series(now), b = series(next);
    if (!a.marks.length || a.marks.length !== b.marks.length) return false;
    // The part may have a name of its own after its number.
    const head = text => text.slice(0, text.indexOf("#") + 1);
    const alike = a.plain === b.plain || a.plain.indexOf("#") > 3 && head(a.plain) === head(b.plain);
    let grown = 0;
    for (let n = 0; n < a.marks.length; n++) { if (a.marks[n] === b.marks[n]) continue; if (b.marks[n] - a.marks[n] === 1 && !grown) grown++; else return false; }
    return alike && grown === 1;
}
/// The order in which one film leads to others: its next part, then what is near it and to the viewer's taste.
export function after(item, related, mind, about) {
    const all = related.filter(one => one.kind === "video" && one.id !== item.id && !(about.nope?.ids ?? []).includes(one.id) && !(about.nope?.channels ?? []).includes(one.channelId));
    const own = new Set(words(item.title));
    return all.map((one, place) => {
        const seen = about.watched.get(one.id), same = words(one.title).filter(word => own.has(word)).length;
        return { one: one, score: (follows(item.title, one.title) && one.channelId === item.channelId ? 9 : 0) + 1.3 / (1 + place / 6) + fit(one, mind) * 0.6 + Math.min(3, same) * 0.14
            + (one.channelId && one.channelId === item.channelId ? 0.15 : 0) - (seen ? seen.part > 0.6 ? 2.5 : 0.4 : 0) - (one.live ? 0.8 : 0) - (one.seconds > 0 && one.seconds < 75 ? 0.6 : 0) - (item.seconds < 1500 && one.seconds > 7200 ? 0.35 : 0) };
    }).sort((a, b) => b.score - a.score).map(one => one.one);
}

// ---- Which quality fits: by the screen, by the line, and by how it has gone so far.
export function level(levels, tall, wish, speed, most) {
    if (!levels.length) return 0;
    const sorted = levels.slice().sort((a, b) => b.level - a.level);
    if (wish) return (sorted.find(one => one.level <= wish) ?? sorted[sorted.length - 1]).level;
    // The first level that is not smaller than the place for it; a little less than whole is not seen.
    const enough = sorted.slice().reverse().find(one => one.level >= tall * 0.95)?.level ?? sorted[0].level;
    const room = sorted.filter(one => one.level <= enough && (!most || one.level <= most));
    // The line has to bring it half as fast again as it is played.
    const fits = room.find(one => !speed || !one.rate || one.rate / 8 * 1.5 <= speed);
    return (fits ?? room[room.length - 1] ?? sorted[sorted.length - 1]).level;
}
/// One look at how it goes. state: { stalls: [ms], held, since, calm }. Answers "down", "up" or "".
export function steer(state, now, ahead, playing) {
    const late = state.stalls.filter(at => now - at < 60000);
    if (late.length >= 2 || state.held > 5000) return "down";
    // After a fall it has to go well longer each time before it tries again.
    if (playing && state.most && ahead > 35 && now - state.since > state.calm) return "up";
    return "";
}

// ---- The seek line
export function chapterAt(chapters, at) { let found = -1; for (let n = 0; n < chapters.length; n++) if (chapters[n].at <= at + 0.05) found = n; return found }
/// One small picture out of YouTube's sheets of them.
export function still(boards, seconds, length, wide) {
    const usable = boards.filter(one => one.count > 0 && one.columns > 0 && one.rows > 0);
    if (!usable.length || !(length > 0)) return null;
    const board = usable.slice().sort((a, b) => a.wide - b.wide).find(one => one.wide >= (wide ?? 160)) ?? usable.reduce((a, b) => b.wide > a.wide ? b : a);
    const every = board.every > 0 ? board.every / 1000 : length / board.count, n = Math.max(0, Math.min(board.count - 1, Math.floor(seconds / every))), page = board.columns * board.rows;
    const sheet = Math.floor(n / page), at = n % page;
    return { url: board.url.replace("$M", String(sheet)), x: at % board.columns * board.wide, y: Math.floor(at / board.columns) * board.tall, wide: board.wide, tall: board.tall, across: board.columns * board.wide };
}
// A chapter the author has named as advertising: the whole name, or the name before a colon or a dash ("Реклама: …"),
// so that a film ABOUT advertising stays whole.
const BOUGHT = /^[^a-zа-яё]*(реклама|рекламная (пауза|вставка|интеграция)|интеграция|спонсоры?( (выпуска|видео|ролика))?|партн[её]р (выпуска|видео|ролика)|ads?|ad break|advert|advertisement|sponsors?|sponsored( segment)?|sponsor (segment|message|break|spot)|(a )?(word|message) from (our|today'?s) sponsors?|today'?s sponsor|publicidad|anuncios?|patrocinador(es)?)\s*([:—–-].*|[^a-zа-яё]*)$/i;
/// The advertising inside a film: marked by the viewers of SponsorBlock for a film of this very length, or named so
/// among its chapters. Parts with nothing to see between them are one.
export function inserts(data, length, chapters) {
    if (!(length > 0)) return [];
    const marked = Number(data?.duration) || 0, fits = !(marked > 0 && Math.abs(marked - length) > 3), named = Array.from(chapters ?? []);
    const found = (fits ? Array.from(data?.segments ?? []) : []).filter(one => one.end - one.start >= 1 && one.start < length && one.category !== "music_offtopic").map(one => ({ start: one.start, end: Math.min(length, one.end), own: one.category === "selfpromo" || one.category === "interaction" }));
    named.forEach((one, n) => { const end = Math.min(length, named[n + 1]?.at ?? length); if (BOUGHT.test(String(one.title ?? "")) && end - one.at >= 3 && end - one.at <= Math.min(420, length / 4)) found.push({ start: one.at, end: end, own: false }) });
    const whole = [];
    for (const one of found.sort((a, b) => a.start - b.start)) { const last = whole[whole.length - 1]; if (last && one.start <= last.end + 3) { last.end = Math.max(last.end, one.end); last.own = last.own && one.own } else whole.push(one) }
    return whole;
}
/// The most rewatched place that is not simply the beginning.
export function peak(heat, length) {
    if (heat.length < 20 || !(length > 0)) return null;
    let best = -1;
    for (let n = 4; n < heat.length - 1; n++) if (best < 0 || heat[n] > heat[best]) best = n;
    return heat[best] >= 0.6 ? Math.max(0, best / heat.length * length - 2) : null;
}
export function smooth(heat) { return heat.map((one, n) => (heat[Math.max(0, n - 1)] + one * 2 + heat[Math.min(heat.length - 1, n + 1)]) / 4) }

// ---- What is kept
/// Puts a film on top of the past; the past is not endless.
export function remember(past, item, spent, at, now) {
    const old = past.find(one => one.item.id === item.id), kept = { kind: "video", id: item.id, title: item.title, channel: item.channel ?? "", channelId: item.channelId ?? "", face: item.face ?? "", seconds: item.seconds ?? 0, image: item.image ?? "", live: !!item.live };
    const again = old && now - old.when > 6 * 3600000 && spent > 30;
    return [{ item: kept, seconds: kept.seconds || old?.seconds || 0, spent: Math.round((old?.spent ?? 0) + spent), at: Math.round(at), when: now, times: (old?.times ?? 1) + (again ? 1 : 0) }].concat(past.filter(one => one.item.id !== item.id)).slice(0, 500);
}
/// Begun and not finished: worth going on with.
export function begun(past, now) {
    return past.filter(one => one.seconds > 90 && one.at > 25 && one.at < one.seconds - Math.max(20, one.seconds * 0.05) && now - one.when < 45 * DAY && !one.left);
}
export function when(at, now) {
    const day = new Date(at).toDateString();
    return day === new Date(now).toDateString() ? qsTr("Сегодня") : day === new Date(now - DAY).toDateString() ? qsTr("Вчера") : now - at < 7 * DAY ? qsTr("На этой неделе") : now - at < 31 * DAY ? qsTr("В этом месяце") : qsTr("Раньше");
}
/// "1:02:03" in a description becomes a place to go to.
export function linked(text) {
    return String(text ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
        .replace(/https?:\/\/[^\s<]+/g, found => { const end = /[).,;]+$/.exec(found)?.[0] ?? "", clean = found.slice(0, found.length - end.length); return "<a href=\"" + clean.replace(/"/g, "%22") + "\">" + (clean.length > 52 ? clean.slice(0, 50) + "…" : clean) + "</a>" + end })
        .replace(/(^|[\s(\[])((?:\d{1,2}:)?\d{1,2}:\d{2})(?=$|[\s)\].,—–-])/g, (all, before, time) => before + "<a href=\"at:" + time.split(":").reduce((sum, part) => sum * 60 + Number(part), 0) + "\">" + time + "</a>").replace(/\n/g, "<br>");
}
const TONGUES = { ru: qsTr("Русский"), en: qsTr("Английский"), uk: qsTr("Украинский"), be: qsTr("Белорусский"), ka: qsTr("Грузинский"), de: qsTr("Немецкий"), fr: qsTr("Французский"), es: qsTr("Испанский"), it: qsTr("Итальянский"), pt: qsTr("Португальский"), pl: qsTr("Польский"), tr: qsTr("Турецкий"), ja: qsTr("Японский"), ko: qsTr("Корейский"), zh: qsTr("Китайский"), ar: qsTr("Арабский"), hi: qsTr("Хинди"), nl: qsTr("Нидерландский"), sv: qsTr("Шведский"), no: qsTr("Норвежский"), da: qsTr("Датский"), fi: qsTr("Финский"), cs: qsTr("Чешский"), el: qsTr("Греческий"), he: qsTr("Иврит"), iw: qsTr("Иврит"), hu: qsTr("Венгерский"), ro: qsTr("Румынский"), bg: qsTr("Болгарский"), sr: qsTr("Сербский"), hr: qsTr("Хорватский"), sk: qsTr("Словацкий"), vi: qsTr("Вьетнамский"), th: qsTr("Тайский"), id: qsTr("Индонезийский"), ms: qsTr("Малайский"), fa: qsTr("Персидский"), kk: qsTr("Казахский"), hy: qsTr("Армянский"), az: qsTr("Азербайджанский"), lt: qsTr("Литовский"), lv: qsTr("Латышский"), et: qsTr("Эстонский"), fil: qsTr("Филиппинский"), bn: qsTr("Бенгальский"), ta: qsTr("Тамильский"), te: qsTr("Телугу"), ml: qsTr("Малаялам"), ur: qsTr("Урду"), ca: qsTr("Каталанский"), sl: qsTr("Словенский") };
const LANDS = { "en-GB": qsTr("британский"), "en-US": qsTr("США"), "es-419": qsTr("Латинская Америка"), "pt-BR": qsTr("Бразилия"), "pt-PT": qsTr("Португалия"), "zh-Hans": qsTr("упрощённый"), "zh-Hant": qsTr("традиционный"), "zh-CN": qsTr("упрощённый"), "zh-TW": qsTr("традиционный"), "fr-CA": qsTr("Канада") };
export function language(code) { const name = TONGUES[String(code).split("-")[0]]; return name ? name + (LANDS[code] ? " (" + LANDS[code] + ")" : "") : String(code || qsTr("Обычная")) }
/// One entry for a language: written by a person rather than made; Russian and English first.
export function languages(texts) {
    const out = [];
    for (const one of texts) { const n = out.findIndex(had => had.code === one.code); if (n < 0) out.push(one); else if (out[n].made && !one.made) out[n] = one; }
    const rank = one => /^ru/.test(one.code) ? 0 : /^en/.test(one.code) ? 1 : 2;
    return out.map((one, n) => ({ one: one, n: n })).sort((a, b) => rank(a.one) - rank(b.one) || a.n - b.n).map(one => one.one);
}

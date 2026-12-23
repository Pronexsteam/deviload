// From Deviload's music-daylist-model.js by port.mjs.
import { Set, Map } from "./fast.mjs";
const pairs = list => { const out = {}; for (const pair of list) out[pair[0]] = pair[1]; return out; };
// Daylist: a playlist that follows the time of day and names itself, like Spotify's daylist. Everything comes from
// this device: the listening history, likes, the listener's own playlist names and the tempos DJ mix has measured.
// No genre is guessed from the sound. A genre word appears only when the listener's playlists or the song titles
// say it; otherwise the title carries a mood from the time of day and the songs' tempo.
const HOUR = 3600000,
  DAY = 24 * HOUR;
export const DAYLIST = {
  size: 40,
  // Fewer songs than this make no daylist: the card waits until there is enough history.
  minimum: 10,
  perArtist: 3,
  // A song played in the last few hours comes up less, so each daylist feels new.
  fresh: 3 * HOUR,
  // The listening clock keeps this many songs and artists per part of the day.
  keptSongs: 160,
  keptArtists: 60,
};
export const DAYLIST_CLOCK_KEY = "deviload-music-daylist-clock-v1";

// Morning 5–11, afternoon 11–17, evening 17–22, night 22–5. A night after midnight still belongs to the day
// before: at 1 a.m. on Saturday it is Friday night.
export const SLOTS = ["morning", "afternoon", "evening", "night"];
const STARTS = { morning: 5, afternoon: 11, evening: 17, night: 22 };
export function slotOf(hour) {
  if (hour >= 5 && hour < 11) return "morning";
  if (hour >= 11 && hour < 17) return "afternoon";
  if (hour >= 17 && hour < 22) return "evening";
  return "night";
}

/** The part of the day [time] falls in: its key (one daylist per key), the day it names and when it changes. */
export function daylistSlot(time = Date.now()) {
  const date = new Date(time),
    hour = date.getHours(),
    slot = slotOf(hour),
    day = new Date(date);
  if (hour < 5) day.setDate(day.getDate() - 1);
  const weekday = day.getDay(),
    weekend = weekday === 0 || weekday === 6,
    next = new Date(day);
  const order = SLOTS.indexOf(slot);
  if (order === SLOTS.length - 1) {
    next.setDate(next.getDate() + 1);
    next.setHours(STARTS.morning, 0, 0, 0);
  } else next.setHours(STARTS[SLOTS[order + 1]], 0, 0, 0);
  const stamp = `${day.getFullYear()}-${String(day.getMonth() + 1).padStart(2, "0")}-${String(day.getDate()).padStart(2, "0")}`;
  return { key: `${stamp}:${slot}`, slot, weekday, weekend, bucket: bucketOf(slot, weekend), next: next.getTime() };
}
const bucketOf = (slot, weekend) => `${slot}:${weekend ? "weekend" : "weekday"}`;
/** The listening clock's bucket for a moment: the part of the day and whether it is a weekend. */
export function bucketAt(time) {
  const slot = daylistSlot(time);
  return slot.bucket;
}

const finite = value => (Number.isFinite(Number(value)) ? Number(value) : 0);
const object = value => value !== null && typeof value === "object" && !Array.isArray(value);
const keyOf = name =>
  String(name || "")
    .normalize("NFKC")
    .trim()
    .toLocaleLowerCase();
const songOf = item => (item && typeof item.id === "string" && item.id && item.title ? item : null);

/** A listening clock read from storage, bounded and with anything unexpected dropped. */
export function readDaylistClock(value) {
  const clock = { buckets: {} };
  if (!object(value) || !object(value.buckets)) return clock;
  for (const slot of SLOTS)
    for (const kind of ["weekday", "weekend"]) {
      const key = `${slot}:${kind}`,
        row = value.buckets[key];
      if (!object(row)) continue;
      const pick = (table, limit, valid) =>
        pairs(
          Object.entries(object(table) ? table : {})
            .filter(([name, count]) => valid(name) && finite(count) > 0)
            .sort((a, b) => b[1] - a[1])
            .slice(0, limit)
            .map(([name, count]) => [name, Math.min(10000, finite(count))]),
        );
      clock.buckets[key] = {
        songs: pick(row.songs, DAYLIST.keptSongs, name => /^[-\w:.]{1,80}$/.test(name)),
        artists: pick(row.artists, DAYLIST.keptArtists, name => name.length > 0 && name.length <= 60),
      };
    }
  return clock;
}

/** Counts one heard song in its part of the day. Returns the clock (changed in place). */
export function recordDaylistPlay(clock, item, time = Date.now()) {
  const song = songOf(item);
  if (!song || !object(clock?.buckets)) return clock;
  const key = bucketAt(time),
    row = (clock.buckets[key] = clock.buckets[key] || { songs: {}, artists: {} });
  row.songs[song.id] = (row.songs[song.id] || 0) + 1;
  for (const name of (Array.isArray(song.artists) ? song.artists : []).slice(0, 2)) {
    const artist = keyOf(name).slice(0, 60);
    if (artist) row.artists[artist] = (row.artists[artist] || 0) + 1;
  }
  const trim = (table, limit) => {
    const entries = Object.entries(table);
    if (entries.length <= limit) return table;
    return pairs(entries.sort((a, b) => b[1] - a[1]).slice(0, limit));
  };
  row.songs = trim(row.songs, DAYLIST.keptSongs);
  row.artists = trim(row.artists, DAYLIST.keptArtists);
  return clock;
}

// A number in [0, 1) from text, the same every time: a daylist stays put within its part of the day.
export function stableNoise(text) {
  let hash = 2166136261;
  for (const char of String(text)) {
    hash ^= char.codePointAt(0);
    hash = Math.imul(hash, 16777619) >>> 0;
  }
  return hash / 4294967296;
}

const word = source => new RegExp(`(?:^|[^a-zа-яёà-ÿ0-9])(?:${source})(?![a-zа-яёà-ÿ0-9])`, "i");
// Genre words in the listener's playlist names and in song titles (English, Spanish and Russian spellings).
export const GENRES = [
  ["k-pop", word("k-pop|kpop|\u043a\u0435\u0439-\u043f\u043e\u043f|\u043a-\u043f\u043e\u043f")],
  ["hip-hop", word("hip-hop|hip hop|hiphop|\u0445\u0438\u043f-\u0445\u043e\u043f|\u0445\u0438\u043f\u0445\u043e\u043f")],
  ["drum and bass", word("drum and bass|drum & bass|drum'n'bass|dnb|d&b|\u0434\u0440\u0430\u043c-\u043d-\u0431\u0435\u0439\u0441")],
  ["lo-fi", word("lo-fi|lofi|\u043b\u043e\u0443-\u0444\u0430\u0439|\u043b\u043e\u0444\u0430\u0439")],
  ["synthwave", word("synthwave|retrowave|\u0441\u0438\u043d\u0442\u0432\u0435\u0439\u0432")],
  ["indie", word("indie|\u0438\u043d\u0434\u0438")],
  ["rock", word("rock|\u0440\u043e\u043a")],
  ["pop", word("pop|\u043f\u043e\u043f")],
  ["rap", word("rap|\u0440\u044d\u043f|\u0440\u0435\u043f")],
  ["trap", word("trap|\u0442\u0440\u044d\u043f")],
  ["jazz", word("jazz|\u0434\u0436\u0430\u0437")],
  ["electronic", word(qsTr("electronic|electronica|electro|electrónica|\u044d\u043b\u0435\u043a\u0442\u0440\u043e\u043d[a-zа-яёà-ÿ]*|\u044d\u043b\u0435\u043a\u0442\u0440\u043e"))],
  ["house", word("house|\u0445\u0430\u0443\u0441")],
  ["techno", word("techno|\u0442\u0435\u0445\u043d\u043e")],
  ["metal", word("metal|metalcore|\u043c\u0435\u0442\u0430\u043b\u043b?")],
  ["punk", word("punk|\u043f\u0430\u043d\u043a")],
  ["r&b", word("r&b|rnb|r'n'b|\u0440\u043d\u0431")],
  ["soul", word("soul|\u0441\u043e\u0443\u043b")],
  ["folk", word("folk|\u0444\u043e\u043b\u043a")],
  ["country", word("country|\u043a\u0430\u043d\u0442\u0440\u0438")],
  ["latin", word("latin|latino|reggaeton|\u043b\u0430\u0442\u0438\u043d\u043e|\u0440\u0435\u0433\u0433\u0435\u0442\u043e\u043d")],
  ["phonk", word("phonk|\u0444\u043e\u043d\u043a")],
  ["ambient", word("ambient|\u044d\u043c\u0431\u0438\u0435\u043d\u0442")],
  ["disco", word("disco|\u0434\u0438\u0441\u043a\u043e")],
  ["funk", word("funk|\u0444\u0430\u043d\u043a")],
  ["blues", word("blues|\u0431\u043b\u044e\u0437")],
  ["edm", word("edm")],
];
// Moods a song's own title can show: an acoustic or live version, a remix, a sad or a love song.
const TITLE_MOODS = [
  ["acoustic", word(qsTr("acoustic|unplugged|acústic[oa]|\u0430\u043a\u0443\u0441\u0442\u0438\u043a[a-zа-яёà-ÿ]*"))],
  // "Live" alone names many studio songs ("Live Forever"); a live version says so in brackets or with "live at".
  ["live", word("\\(live\\)|\\[live\\]|- live|live at|live from|live in|live session|en vivo|en directo|\u0432\u0436\u0438\u0432\u0443\u044e")],
  ["danceable", word(qsTr("remix|dance|club mix|extended mix|\u0440\u0435\u043c\u0438\u043a\u0441|\u0442\u0430\u043d\u0446[a-zа-яёà-ÿ]*"))],
  ["mellow", word("slowed|reverb|piano|\u043f\u0438\u0430\u043d\u0438\u043d\u043e|\u0444\u043e\u0440\u0442\u0435\u043f\u0438\u0430\u043d\u043e")],
  ["melancholic", word(qsTr("sad|tears|triste|\u0433\u0440\u0443\u0441\u0442\u043d[a-zа-яёà-ÿ]*|\u043f\u0435\u0447\u0430\u043b[a-zа-яёà-ÿ]*"))],
  ["romantic", word(qsTr("love|amor|\u043b\u044e\u0431\u043e\u0432[a-zа-яёà-ÿ]*|\u043b\u044e\u0431\u043b\u044e"))],
  ["energetic", word("sped up|nightcore|hardstyle")],
];
export const MOODS = [
  "chill",
  "upbeat",
  "energetic",
  "mellow",
  "dreamy",
  "nostalgic",
  "fresh",
  "acoustic",
  "live",
  "danceable",
  "melancholic",
  "romantic",
];
// When the songs say nothing, the mood comes from the time of day; the weekday picks one of two.
const SLOT_MOODS = {
  morning: { weekday: ["upbeat", "fresh"], weekend: ["mellow", "dreamy"] },
  afternoon: { weekday: ["upbeat", "energetic"], weekend: ["upbeat", "chill"] },
  evening: { weekday: ["chill", "dreamy"], weekend: ["upbeat", "danceable"] },
  night: { weekday: ["mellow", "dreamy"], weekend: ["dreamy", "melancholic"] },
};

export function genresIn(text) {
  const found = [];
  for (const [genre, pattern] of GENRES)
    if (pattern.test(String(text || "")) && !found.includes(genre)) found.push(genre);
  // "Hip-hop" also reads as "hop"; "k-pop" also as "pop". The longer name wins.
  if (found.includes("k-pop")) return found.filter(genre => genre !== "pop");
  return found;
}

/**
 * The daylist for [time]: { key, slot, weekday, weekend, next, items, mood, genre } or null when there is too
 * little history. [entries] is the taste profile's history, [favorites] the liked songs, [playlists] the
 * listener's own (their names can carry genre words), [tempoOf] a song's tempo when DJ mix measured it.
 */
export function buildDaylist({
  entries = {},
  favorites = [],
  recent = [],
  playlists = [],
  clock = { buckets: {} },
  tempoOf = () => 0,
  hidden = new Set(),
  time = Date.now(),
} = {}) {
  const slot = daylistSlot(time),
    bucket = clock?.buckets?.[slot.bucket] || { songs: {}, artists: {} },
    // The same part of the day on the other kind of day still says something, half as much.
    sibling = clock?.buckets?.[bucketOf(slot.slot, !slot.weekend)] || { songs: {}, artists: {} };
  const candidates = new Map();
  const add = (item, entry = null, liked = false) => {
    const song = songOf(item);
    if (!song || hidden.has?.(song.id)) return;
    const known = candidates.get(song.id) || { item: song, entry: null, liked: false };
    known.entry = known.entry || entry;
    known.liked = known.liked || liked;
    candidates.set(song.id, known);
  };
  for (const entry of Object.values(object(entries) ? entries : {}))
    if (entry?.item?.kind === "song" || (entry?.item && !entry.item.kind)) add(entry.item, entry);
  for (const item of Array.isArray(favorites) ? favorites.slice(0, 1000) : []) add(item, null, true);
  for (const item of Array.isArray(recent) ? recent.slice(0, 200) : []) add(item);
  const scored = [];
  for (const [id, { item, entry, liked }] of candidates) {
    const score = finite(entry?.score),
      plays = finite(entry?.plays);
    // A song the listener keeps skipping never makes their daylist.
    if (score < 0) continue;
    let value = Math.max(0, score) * 0.6 + Math.log1p(plays) + (liked ? 2 : 0) + 0.3;
    const artists = (Array.isArray(item.artists) ? item.artists : []).map(keyOf).filter(Boolean);
    const artistFit = Math.max(0, ...artists.map(name => finite(bucket.artists?.[name]))),
      siblingFit = Math.max(0, ...artists.map(name => finite(sibling.artists?.[name])));
    // How much this song and its artist belong to this part of the day.
    let fit =
      Math.log1p(finite(bucket.songs?.[id])) * 1.6 +
      Math.log1p(artistFit) +
      0.5 * (Math.log1p(finite(sibling.songs?.[id])) + Math.log1p(siblingFit) * 0.6);
    const last = finite(entry?.lastPlayed);
    if (last > 0) {
      const then = daylistSlot(last);
      if (then.slot === slot.slot) fit += then.weekend === slot.weekend ? 1.2 : 0.6;
    }
    value *= 1 + fit;
    if (last > 0 && time - last < DAYLIST.fresh) value *= 0.3;
    // A small, steady shuffle: a different daylist for every part of every day, the same one within it.
    value *= 0.7 + 0.6 * stableNoise(`${slot.key}:${id}`);
    scored.push({ item, value, entry, liked, artists });
  }
  scored.sort((a, b) => b.value - a.value);
  const perArtist = new Map(),
    chosen = [];
  for (const row of scored) {
    const lead = row.artists[0] || row.item.id;
    if ((perArtist.get(lead) || 0) >= DAYLIST.perArtist) continue;
    perArtist.set(lead, (perArtist.get(lead) || 0) + 1);
    chosen.push(row);
    if (chosen.length >= DAYLIST.size) break;
  }
  if (chosen.length < DAYLIST.minimum) return null;
  const items = spread(chosen).map(row => row.item);
  const { mood, genre } = describe(chosen, { slot, playlists, tempoOf, time });
  return Object.assign({}, slot, { items, mood, genre });
}

// The same artist twice in a row is moved apart where it can be.
function spread(rows) {
  const result = [],
    rest = [...rows];
  while (rest.length) {
    const last = result[result.length - 1]?.artists[0];
    let index = rest.findIndex(row => !last || row.artists[0] !== last);
    if (index < 0) index = 0;
    result.push(...rest.splice(index, 1));
  }
  return result;
}

/** The words of the title: a mood, and a genre when the listener's own names or the titles give one. */
export function describe(rows, { slot, playlists = [], tempoOf = () => 0, time = Date.now() } = {}) {
  const ids = new Set(rows.map(row => row.item.id)),
    genres = new Map(),
    moods = new Map();
  const count = (map, key, weight = 1) => map.set(key, (map.get(key) || 0) + weight);
  for (const list of Array.isArray(playlists) ? playlists.slice(0, 200) : []) {
    const named = genresIn(list?.name);
    if (!named.length) continue;
    for (const item of Array.isArray(list.items) ? list.items : [])
      if (ids.has(item?.id)) for (const genre of named) count(genres, genre);
  }
  for (const { item } of rows) {
    for (const genre of genresIn(`${item.title} ${item.album || ""}`)) count(genres, genre);
    for (const [mood, pattern] of TITLE_MOODS) if (pattern.test(item.title)) count(moods, mood);
  }
  const share = Math.max(3, rows.length * 0.25);
  const top = map => [...map].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))[0];
  const genreTop = top(genres),
    genre = genreTop && genreTop[1] >= share ? genreTop[0] : "";
  let mood = "";
  const moodTop = top(moods);
  if (moodTop && moodTop[1] >= share) mood = moodTop[0];
  if (!mood) {
    const tempos = rows
      .map(row => finite(tempoOf(row.item.id)))
      .filter(value => value > 0)
      .sort((a, b) => a - b);
    if (tempos.length >= 5) {
      const middle = tempos[Math.floor(tempos.length / 2)];
      mood = middle >= 124 ? "energetic" : middle >= 110 ? "upbeat" : middle <= 92 ? "mellow" : "";
    }
  }
  if (!mood) {
    // Mostly old loves come back: nostalgic. Mostly songs first heard this week: fresh.
    const old = rows.filter(row => finite(row.entry?.lastPlayed) && time - row.entry.lastPlayed > 30 * DAY).length,
      young = rows.filter(row => !row.entry || finite(row.entry.plays) <= 1).length;
    if (old >= rows.length * 0.4) mood = "nostalgic";
    else if (young >= rows.length * 0.4) mood = "fresh";
  }
  if (!mood) {
    const choices = SLOT_MOODS[slot.slot][slot.weekend ? "weekend" : "weekday"];
    mood = choices[Math.floor(stableNoise(slot.key) * choices.length)];
  }
  return { mood, genre };
}

/** The daylist's title in the interface language: day, part of the day, mood and genre, like "Friday evening chill indie". */
export function daylistTitle({ weekday, slot, mood, genre }, t) {
  const moods = {
    chill: t("chill"),
    upbeat: t("upbeat"),
    energetic: t("energetic"),
    mellow: t("mellow"),
    dreamy: t("dreamy"),
    nostalgic: t("nostalgic"),
    fresh: t("fresh"),
    acoustic: t("acoustic"),
    live: t("live"),
    danceable: t("danceable"),
    melancholic: t("melancholic"),
    romantic: t("romantic"),
  };
  const genres = {
    "k-pop": t("K-pop"),
    "hip-hop": t("hip-hop"),
    "drum and bass": t("drum and bass"),
    "lo-fi": t("lo-fi"),
    synthwave: t("synthwave"),
    indie: t("indie"),
    rock: t("rock"),
    pop: t("pop"),
    rap: t("rap"),
    trap: t("trap"),
    jazz: t("jazz"),
    electronic: t("electronic"),
    house: t("house"),
    techno: t("techno"),
    metal: t("metal"),
    punk: t("punk"),
    "r&b": t("R&B"),
    soul: t("soul"),
    folk: t("folk"),
    country: t("country"),
    latin: t("latin"),
    phonk: t("phonk"),
    ambient: t("ambient"),
    disco: t("disco"),
    funk: t("funk"),
    blues: t("blues"),
    edm: t("EDM"),
  };
  const feeling = moods[mood] || moods.chill,
    words = genres[genre] ? t("{mood} {genre}", { mood: feeling, genre: genres[genre] }) : t("{mood} mix", { mood: feeling });
  // Whole phrases per day and part of the day: languages order and inflect these words differently.
  const phrases = [
    [t("Sunday morning {words}", { words }), t("Sunday afternoon {words}", { words }), t("Sunday evening {words}", { words }), t("Sunday night {words}", { words })],
    [t("Monday morning {words}", { words }), t("Monday afternoon {words}", { words }), t("Monday evening {words}", { words }), t("Monday night {words}", { words })],
    [t("Tuesday morning {words}", { words }), t("Tuesday afternoon {words}", { words }), t("Tuesday evening {words}", { words }), t("Tuesday night {words}", { words })],
    [t("Wednesday morning {words}", { words }), t("Wednesday afternoon {words}", { words }), t("Wednesday evening {words}", { words }), t("Wednesday night {words}", { words })],
    [t("Thursday morning {words}", { words }), t("Thursday afternoon {words}", { words }), t("Thursday evening {words}", { words }), t("Thursday night {words}", { words })],
    [t("Friday morning {words}", { words }), t("Friday afternoon {words}", { words }), t("Friday evening {words}", { words }), t("Friday night {words}", { words })],
    [t("Saturday morning {words}", { words }), t("Saturday afternoon {words}", { words }), t("Saturday evening {words}", { words }), t("Saturday night {words}", { words })],
  ];
  const text = phrases[((weekday % 7) + 7) % 7][Math.max(0, SLOTS.indexOf(slot))];
  return text ? text[0].toLocaleUpperCase() + text.slice(1) : "";
}

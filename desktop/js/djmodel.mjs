// From Deviload's music-voice-dj-model.js by port.mjs.
// The voice DJ's choices, apart from any sound or page: whether to speak at this change of song and which
// pre-rendered line fits it. A line is never repeated within a listening session, the DJ speaks at most every
// few songs (the listener's frequency), and a few moments always get a line: the first song of a session, the
// start of a daylist, the sleep timer. At night the quiet lines come first and the excited
// ones are left out.
export const DJ_KEY = "deviload-music-voice-dj";
// Songs between lines (the gap is picked in this range each time).
export const DJ_FREQUENCIES = { rare: [4, 6], sometimes: [2, 3], often: [1, 2] };
export const DJ_DEFAULTS = { enabled: false, frequency: "sometimes", volume: 0.9 };
// Music under the voice: -10 dB.
export const DJ_DUCK = 10 ** (-10 / 20);
// A pause longer than this ends a listening session: the next song is the first of a new one.
export const DJ_SESSION_GAP = 45 * 60000;
const DAY = 86400000;

export function readVoiceDj(value) {
  const source = value && typeof value === "object" ? value : {};
  const volume = Number(source.volume);
  return {
    enabled: source.enabled === true,
    frequency: DJ_FREQUENCIES[source.frequency] ? source.frequency : DJ_DEFAULTS.frequency,
    volume: Number.isFinite(volume) ? Math.min(1, Math.max(0.1, volume)) : DJ_DEFAULTS.volume,
  };
}

/** Songs to wait before the next ordinary line, drawn from the frequency's range. */
export function nextGap(frequency, random = Math.random) {
  const [low, high] = DJ_FREQUENCIES[frequency] || DJ_FREQUENCIES.sometimes;
  return low + Math.floor(Math.min(0.999, Math.max(0, random())) * (high - low + 1));
}

// The parts of the day as the lines were written: morning 5–12, day 12–18, evening 18–23, night 23–5.
export function djSlot(hour) {
  if (hour >= 5 && hour < 12) return "morning";
  if (hour >= 12 && hour < 18) return "afternoon";
  if (hour >= 18 && hour < 23) return "evening";
  return "night";
}
/** The moment as the lines see it: part of the day, and the day (a night after midnight belongs to the day before). */
export function djMoment(time = Date.now()) {
  const date = new Date(time),
    hour = date.getHours(),
    day = new Date(date);
  if (hour < 5) day.setDate(day.getDate() - 1);
  return { slot: djSlot(hour), day: day.getDay(), night: djSlot(hour) === "night" };
}

/** Why the DJ keeps quiet right now, or "" when it may speak. */
export function quietReason({
  enabled = false,
  focus = false,
  yielded = false,
  otherAudio = false,
  casting = false,
  guest = false,
  muted = false,
  speaking = false,
} = {}) {
  if (!enabled) return "off";
  if (speaking) return "speaking";
  if (focus) return "focus";
  if (yielded || otherAudio) return "other-audio";
  if (casting) return "casting";
  if (guest) return "room";
  if (muted) return "muted";
  return "";
}

// What a song is to this listener, from what the device knows (all optional).
export function trackFacts(item, { entries = {}, favorites = [], topSong = "", topArtist = "", releases = [], lastYear = new Set(), now = Date.now() } = {}) {
  if (!item?.id) return {};
  const entry = entries?.[item.id] || null,
    plays = Number(entry?.plays) || 0,
    score = Number(entry?.score) || 0,
    last = Number(entry?.lastPlayed) || 0,
    since = last ? (now - last) / DAY : Infinity,
    likedAt = favorites.findIndex(value => value?.id === item.id),
    key = name => String(name || "").normalize("NFKC").trim().toLocaleLowerCase(),
    artists = (Array.isArray(item.artists) ? item.artists : []).map(key),
    title = key(item.title),
    album = key(item.album);
  const fresh = releases.some(
    release =>
      release?.id === item.id ||
      ((release?.artists || []).some(name => artists.includes(key(name))) &&
        [title, album].filter(Boolean).includes(key(release?.title))),
  );
  return {
    top: !!topSong && topSong === item.id,
    topArtist: !!topArtist && artists.includes(key(topArtist)),
    fresh,
    // Favourites are kept newest first: the latest few likes, not yet played much.
    liked: likedAt >= 0 && likedAt < 10 && plays <= 3,
    forgotten: (likedAt >= 0 || score >= 3) && last > 0 && since >= 21,
    throwback: plays >= 3 && since >= 60,
    lastYear: lastYear.has?.(item.id) === true,
    discovery: !entry && likedAt < 0,
  };
}

/** The change of energy between two songs with DJ mix on, from their tempos: "up", "down", "mix" or "". */
export function energyChange({ dj = false, mixed = false, from = 0, to = 0 } = {}) {
  if (!dj) return "";
  if (from > 0 && to > 0) {
    if (to >= from * 1.08) return "up";
    if (to <= from * 0.92) return "down";
  }
  return mixed ? "mix" : "";
}

const fits = (line, moment) =>
  (!line.slots || line.slots.includes(moment.slot)) && (!line.days || line.days.includes(moment.day));

/**
 * The line for this change of song, or null. [context]:
 *  time, first (first song of a session), songsSince (songs since the last line), gap (songs to wait),
 *  sessionMinutes, skipStreak, track (trackFacts), energy, moodChange, tempo, sleep ("on" | "ending"),
 *  daylist ("start" | "changed"), focusStart (first song of the Focus mood).
 * [used] holds the ids already spoken this session; [random] picks among the lines that fit.
 */
export function chooseLine(lines, context = {}, { used = new Set(), random = Math.random } = {}) {
  const moment = djMoment(context.time ?? Date.now());
  const pool = kind => lines.filter(line => line.kind === kind && !used.has(line.id) && fits(line, moment));
  const pick = candidates => {
    if (!candidates.length) return null;
    let choice = candidates;
    if (moment.night) {
      choice = choice.filter(line => !line.loud);
      const soft = choice.filter(line => line.soft);
      if (soft.length) choice = soft;
    }
    if (!choice.length) return null;
    return choice[Math.floor(Math.min(0.999, Math.max(0, random())) * choice.length)];
  };
  const first = (...groups) => {
    for (const group of groups) {
      const line = pick(group());
      if (line) return line;
    }
    return null;
  };
  // Moments that always get a line, whatever the frequency.
  const event = first(
    () => (context.sleep ? pool("sleep").filter(line => line.sleep === context.sleep) : []),
    () => (context.daylist ? pool("daylist").filter(line => line.daylist === context.daylist) : []),
    () => (context.focusStart ? pool("focus") : []),
    () => {
      if (!context.first) return [];
      // The day has its own lines (Monday, Friday night, the weekend); half the time they open the session.
      const day = pool("day").filter(line => !line.first || context.first);
      return day.length && random() < 0.5 ? day : pool("time");
    },
    () => (context.first ? pool("time") : []),
    () => ((context.skipStreak || 0) >= 3 ? pool("skip") : []),
  );
  if (event) return event;
  if ((context.songsSince ?? Infinity) < (context.gap ?? 0)) return null;
  const track = context.track || {},
    tempo = Number(context.tempo) || 0;
  return first(
    // The longest listening reached so far, once.
    () => {
      const reached = pool("session").filter(line => (context.sessionMinutes || 0) >= line.minutes);
      const longest = Math.max(0, ...reached.map(line => line.minutes));
      return reached.filter(line => line.minutes === longest);
    },
    () => (track.top ? pool("top") : []),
    () => (track.topArtist ? pool("top-artist") : []),
    () => (track.fresh ? pool("new") : []),
    () => (track.liked ? pool("liked") : []),
    () => (track.forgotten ? pool("forgotten") : []),
    () => (track.throwback || track.lastYear ? pool("throwback").filter(line => !line.lastYear || track.lastYear) : []),
    () => (track.discovery ? pool("discover") : []),
    () => (context.energy === "up" ? pool("energy-up") : []),
    () => (context.energy === "down" ? pool("energy-down") : []),
    () => (context.energy === "mix" ? pool("mix") : []),
    () => (context.moodChange ? pool("mood") : []),
    () => (tempo >= 128 ? pool("workout") : []),
    () => (tempo >= 112 && ["morning", "afternoon"].includes(moment.slot) ? pool("drive") : []),
    () => (tempo > 0 && tempo <= 92 && ["evening", "night"].includes(moment.slot) ? pool("rain") : []),
    () => pool("generic"),
  );
}

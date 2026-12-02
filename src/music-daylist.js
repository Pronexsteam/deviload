// The daylist on the Devil Music home (music-daylist-model.js builds it): a card with a cover made from the
// songs' covers, the title the daylist gives itself, Play and Save as playlist. It changes four times a day, at
// the start of the morning, afternoon, evening and night, and stays the same within each part of the day.
import { t, onLanguageChange, locale } from "./i18n.js";
import {
  buildDaylist,
  daylistTitle,
  daylistSlot,
  readDaylistClock,
  recordDaylistPlay,
  DAYLIST_CLOCK_KEY,
} from "./music-daylist-model.js";
import { playlistArtwork } from "./music-playlist-art.js";

export const DAYLIST_ID = "smart:daylist";

export function createDaylist({
  storage = globalThis.localStorage,
  getData,
  tempoOf = () => 0,
  button,
  cover,
  onPlay = () => {},
  onOpen = () => {},
  onSave = () => {},
  onSlotChange = () => {},
  now = Date.now,
  schedule = setInterval,
}) {
  let clock = readDaylistClock(null);
  try {
    clock = readDaylistClock(JSON.parse(storage?.getItem(DAYLIST_CLOCK_KEY) || "null"));
  } catch {
    /* A fresh clock: the daylist leans on the history alone until it fills. */
  }
  let cached = null,
    saveTimer = 0,
    slotKey = daylistSlot(now()).key;
  function persist() {
    clearTimeout(saveTimer);
    saveTimer = setTimeout(() => {
      try {
        storage?.setItem(DAYLIST_CLOCK_KEY, JSON.stringify(clock));
      } catch {
        /* Kept for this session. */
      }
    }, 1000);
  }
  // One daylist per part of the day. Too little history is asked again a few minutes later, so the card can
  // appear the same day the listener starts.
  function current() {
    const time = now(),
      key = daylistSlot(time).key;
    if (cached && cached.key === key && (cached.list || time - cached.at < 5 * 60000)) return cached.list;
    const list = buildDaylist({ ...getData(), clock, tempoOf, time });
    cached = { key, at: time, list };
    return list;
  }
  const clockTime = value =>
    new Intl.DateTimeFormat(locale(), { hour: "numeric", minute: "2-digit" }).format(new Date(value));
  function playlist() {
    const list = current();
    if (!list) return null;
    return {
      id: DAYLIST_ID,
      name: daylistTitle(list, t),
      description: t("Changes with your day: the next one comes at {time}.", { time: clockTime(list.next) }),
      smart: true,
      daylist: true,
      slot: list.slot,
      key: list.key,
      items: list.items,
    };
  }
  function card() {
    const list = playlist();
    if (!list) return null;
    const node = document.createElement("section"),
      copy = document.createElement("div"),
      eyebrow = document.createElement("span"),
      title = document.createElement("strong"),
      meta = document.createElement("span"),
      actions = document.createElement("div");
    node.className = "music-daylist-card";
    node.dataset.slot = list.slot;
    const art = button(list.name, null, () => onOpen(list), "music-daylist-art");
    art.replaceChildren(playlistArtwork(list, cover, 160));
    copy.className = "music-daylist-copy";
    eyebrow.className = "music-eyebrow";
    eyebrow.textContent = t("DAYLIST");
    title.textContent = list.name;
    title.setAttribute("translate", "no");
    meta.className = "music-daylist-meta";
    meta.textContent = `${t("{count} tracks", { count: list.items.length })} · ${list.description}`;
    copy.append(eyebrow, title, meta);
    actions.className = "music-daylist-actions";
    actions.append(
      button(t("Play"), "play", () => onPlay(list), "music-primary music-text-button"),
      button(t("Save as playlist"), null, () => onSave(list), "outline small"),
    );
    node.append(art, copy, actions);
    return node;
  }
  // The part of the day is checked every minute: a new one makes a new daylist.
  schedule(() => {
    const key = daylistSlot(now()).key;
    if (key === slotKey) return;
    const before = slotKey;
    slotKey = key;
    cached = null;
    onSlotChange(before, key);
  }, 60000);
  onLanguageChange(() => {
    if (cached?.list) onSlotChange(slotKey, slotKey);
  });
  return {
    playlist,
    card,
    current,
    /** A song heard long enough to count, remembered in its part of the day. */
    record(item) {
      recordDaylistPlay(clock, item, now());
      if (cached && !cached.list) cached = null;
      persist();
    },
  };
}

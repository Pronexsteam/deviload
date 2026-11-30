// The state of smart shuffle for one listening: which songs in the queue are its recommendations, how many
// playlist songs have played since the last one, how many in a row were skipped, and the recommendations
// waiting their turn. Its switch and its "familiar to new" share live in this device's storage.
import { SMART, clampShare, recommendationDue } from "./music-smart-shuffle-model.js";

export const SMART_SWITCH = "deviload-music-smart-shuffle";
export const SMART_SHARE = "deviload-music-smart-share";

export function createSmartShuffle({ storage = globalThis.localStorage } = {}) {
  const read = key => {
    try {
      return storage?.getItem(key) ?? null;
    } catch {
      return null;
    }
  };
  const write = (key, value) => {
    try {
      storage?.setItem(key, value);
    } catch {
      /* This session only. */
    }
  };
  const ids = new Set();
  let since = 0,
    missed = 0,
    pending = null,
    pool = [];

  return {
    /** Whether the shuffle button offers the smart step at all (Settings). On unless turned off. */
    get enabled() {
      return read(SMART_SWITCH) !== "off";
    },
    setEnabled(on) {
      write(SMART_SWITCH, on ? "on" : "off");
    },
    /** The share of new songs, 0 to 0.5. */
    get share() {
      const value = read(SMART_SHARE);
      return value === null ? SMART.share : clampShare(value);
    },
    setShare(value) {
      write(SMART_SHARE, String(clampShare(value)));
    },
    has: id => ids.has(id),
    get pending() {
      return pending;
    },
    get missed() {
      return missed;
    },

    /** A song started. True when a recommendation should follow it. */
    started(id, playlistSize) {
      if (ids.has(id)) {
        if (pending === id) pending = null;
        since = 0;
        return false;
      }
      since++;
      return !pending && recommendationDue({ playlistSize, since, share: this.share, missed });
    },
    /** A song ended or was skipped: skipped recommendations in a row space the next ones out. */
    finished(id, skipped) {
      if (ids.has(id)) missed = skipped ? missed + 1 : 0;
    },
    /** Recommendations fetched for this playlist, best first. */
    offer(items) {
      const known = new Set(pool.map(item => item.id));
      pool = [...pool, ...items.filter(item => item?.id && !known.has(item.id) && !ids.has(item.id))].slice(
        0,
        30,
      );
    },
    /** The next waiting recommendation not already in the queue, marked as on its way. */
    take(inQueue = () => false) {
      while (pool.length) {
        const item = pool.shift();
        if (inQueue(item.id) || ids.has(item.id)) continue;
        ids.add(item.id);
        pending = item.id;
        return item;
      }
      return null;
    },
    get waiting() {
      return pool.length;
    },
    /** A recommendation kept with + or turned down with −: it is no longer one. */
    forget(id) {
      ids.delete(id);
      if (pending === id) pending = null;
    },
    /** A new playlist, or smart shuffle switched off: start over. Returns the recommendations to take out. */
    reset() {
      const taken = [...ids];
      ids.clear();
      since = 0;
      missed = 0;
      pending = null;
      pool = [];
      return taken;
    },
  };
}

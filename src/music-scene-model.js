// Where the songs hang on the stage of the Devil Music home, and whose faces its taste map door shows. The page around
// them is music-scene.js.
/** How many songs hang on each side of the moon. */
export const SIDE = 3;

/**
 * Places the songs around the one in the middle: what was before it in the queue on the left, what comes next on the
 * right. Free places are filled from [others]; a song never hangs twice. Returns [{ item, slot }] from left to right.
 */
export function arrangeScene({ item, queue = [], others = [], side = SIDE } = {}) {
  if (!item?.id) return [];
  const used = new Set([item.id]),
    at = queue.findIndex(song => song.id === item.id);
  const take = (list, count) => {
    const picked = [];
    for (const song of list) {
      if (picked.length >= count) break;
      if (!song?.id || !song.image || used.has(song.id)) continue;
      used.add(song.id);
      picked.push(song);
    }
    return picked;
  };
  const right = take(at < 0 ? queue : queue.slice(at + 1), side),
    left = take(at < 0 ? [] : queue.slice(0, at).reverse(), side);
  right.push(...take(others, side - right.length));
  left.push(...take(others, side - left.length));
  return [
    ...left.map((song, index) => ({ item: song, slot: -1 - index })).reverse(),
    { item, slot: 0 },
    ...right.map((song, index) => ({ item: song, slot: index + 1 })),
  ];
}

/** One cover per artist, the most recent first. */
export function artistFaces(items, count = 5) {
  const seen = new Set(),
    faces = [];
  for (const item of items) {
    const name = String(item?.artists?.[0] || "").toLowerCase();
    if (!name || !item.image || seen.has(name)) continue;
    seen.add(name);
    faces.push(item);
    if (faces.length >= count) break;
  }
  return faces;
}

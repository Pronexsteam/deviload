// More shelves for the music home, all from what this device already knows: no request goes out for them.
// Songs played most lately, songs liked lately, favourites not heard for weeks, the artists followed and the
// albums and playlists saved. A song already on an earlier shelf is not repeated on a later one.
const DAY = 86400000;

const songOf = entry => (entry?.item?.kind === "song" && entry.item.id ? entry.item : null);

/** The extra shelves in home order, each { key, items }; empty ones are left out. */
export function personalShelves({
  entries = {},
  favorites = [],
  collections = [],
  shown = new Set(),
  now = Date.now(),
  limit = 24,
  minimum = 4,
} = {}) {
  const used = new Set(shown);
  const take = items => {
    const result = [];
    for (const item of items) {
      if (!item?.id || used.has(item.id)) continue;
      used.add(item.id);
      result.push(item);
      if (result.length >= limit) break;
    }
    // A shelf too short to show gives its songs back to the shelves after it.
    if (result.length < minimum) for (const item of result) used.delete(item.id);
    return result;
  };
  const rows = Object.values(entries && typeof entries === "object" ? entries : {}).filter(songOf);
  const age = row => (now - (Number(row.lastPlayed) || 0)) / DAY;

  // Listen again: played several times in the last two months, most played first, a little toward recent.
  const again = take(
    rows
      .filter(row => (Number(row.plays) || 0) >= 2 && age(row) <= 60 && (Number(row.score) || 0) > 0)
      .sort((a, b) => b.plays / (1 + age(b) / 30) - a.plays / (1 + age(a) / 30))
      .map(songOf),
  );
  const liked = take(favorites.filter(item => item?.kind === "song" || !item?.kind));
  // Forgotten favourites: songs that were loved and have not played for three weeks.
  const forgotten = take(
    rows
      .filter(row => (Number(row.score) || 0) >= 3 && age(row) >= 21)
      .sort((a, b) => b.score - a.score)
      .map(songOf),
  );
  const artists = take(collections.filter(item => item?.kind === "artist"));
  const saved = take(collections.filter(item => item?.kind === "album" || item?.kind === "playlist"));
  return [
    { key: "again", items: again },
    { key: "liked", items: liked },
    { key: "forgotten", items: forgotten },
    { key: "artists", items: artists },
    { key: "saved", items: saved },
    // A shelf of one or two cards looks empty: it waits until it has a few.
  ].filter(shelf => shelf.items.length >= minimum);
}

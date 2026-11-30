// The catalog half of the music home: YouTube Music's own shelves and a few made from public pages, shown below
// the listener's shelves. They are only displayed: nothing here enters recommendations or listening history.
//
// Signed in to YouTube (and not in a private session): the listener's YouTube Music home, as served, every shelf.
// As a guest: the guest home, the international charts and one genre chart, artists similar to a favourite,
// live performances and covers, plus mixes that start a radio from each favourite artist (no request at all).
// At most REQUEST_LIMIT requests per refresh; results are kept for half an hour in memory and six hours on disk.
const KEY = "deviload-music-home-catalog";
// The daily chart of music videos the charts page lists first among the hits (the page shows the US charts).
const HITS = "VLPL4fGSI1pDJn61unMfmrUSz68RT8IFFnks";
const FRESH = 30 * 60000;
const STORED = 6 * 3600000;
const DAY = 86400000;
export const REQUEST_LIMIT = 8;
const SHELF_ITEMS = 18;
const KEPT_ITEMS = 30;
const RETRY = 5 * 60000;
const MINIMUM = 4;
/** The order the catalog shelves keep on the page, whatever order their requests finish in. */
export const SLOTS = ["home", "charts", "trending", "similar", "genre", "live", "covers"];
// When the requests do not all fit, the slots named first keep theirs.
const PRIORITY = ["home", "charts", "genre", "similar", "live", "trending", "covers"];
// Pop, hip-hop, dance, rock and Latin: the genre charts most listeners expect when nothing says otherwise.
const POPULAR_GENRES = [
  "VLPL4fGSI1pDJn77aK7sAW2AT0oOzo5inWY8",
  "VLPL4fGSI1pDJn4fmCoF1vKHLtivI0f9yHiF",
  "VLPL4fGSI1pDJn4rBU0RHnR6-b1_uE20CzRH",
  "VLPL4fGSI1pDJn5LOptOQixqnzXNGjNXAgYY",
  "VLPL4fGSI1pDJn5O8siDeZuI_4hbk6JWtTX1",
];
const KINDS = new Set(["song", "album", "artist", "playlist", "mix", "radio", "category"]);

const nameKey = value =>
  String(value || "")
    .normalize("NFKC")
    .trim()
    .toLocaleLowerCase();
const word = source => new RegExp(`(?<![\\p{L}\\p{N}])(?:${source})(?![\\p{L}\\p{N}])`, "iu");
const LIVE = word(
  "live|concert|unplugged|tiny desk|en vivo|en directo|concierto|\u043a\u043e\u043d\u0446\u0435\u0440\u0442|\u0432\u0436\u0438\u0432\u0443\u044e|\u0436\u0438\u0432\u043e\u0435 \u0432\u044b\u0441\u0442\u0443\u043f\u043b\u0435\u043d\u0438\u0435|\u0436\u0438\u0432\u043e\u0439 \u0437\u0432\u0443\u043a",
);
const COVERS = word(
  "cover|covers|covered|remix|remixed|rework|bootleg|mashup|mash-up|sped up|slowed|nightcore|\u043a\u0430\u0432\u0435\u0440|\u043a\u0430\u0432\u0435\u0440\u044b|\u0440\u0435\u043c\u0438\u043a\u0441|versión|remezcla",
);

/** Songs and videos whose own title says what they are: a live performance, or a cover or remix. */
export function titled(items, kind) {
  const test = kind === "live" ? LIVE : COVERS;
  return (items || []).filter(item => item?.kind === "song" && test.test(String(item.title || "")));
}

/**
 * The listener's favourite artists, best first: { name, id, seed }. `seed` is their best-loved song here (it
 * starts their mix); `id` is known only for a followed artist. Followed artists never played come last.
 */
export function topArtists(entries, collections = [], { now = Date.now(), limit = 6 } = {}) {
  const table = new Map();
  for (const row of Object.values(entries && typeof entries === "object" ? entries : {})) {
    const item = row?.item,
      name = item?.artists?.[0],
      score = Number(row.score) || 0;
    if (item?.kind !== "song" || !item.id || typeof name !== "string" || !name.trim() || score <= 0) continue;
    const age = Math.max(0, (now - (Number(row.lastPlayed) || 0)) / DAY),
      weight = score / (1 + age / 60),
      key = nameKey(name),
      known = table.get(key) || { name: name.trim(), id: "", seed: null, score: 0, best: -Infinity };
    known.score += weight;
    if (weight > known.best) {
      known.best = weight;
      known.seed = item;
    }
    table.set(key, known);
  }
  const followed = (collections || []).filter(item => item?.kind === "artist" && item.id && item.title);
  for (const artist of followed) {
    const key = nameKey(artist.title),
      known = table.get(key);
    if (known) known.id = artist.id;
    else table.set(key, { name: artist.title, id: artist.id, seed: null, score: 0, best: 0 });
  }
  return [...table.values()]
    .sort((a, b) => b.score - a.score)
    .slice(0, limit)
    .map(({ name, id, seed }) => ({ name, id, seed }));
}

/** One card per favourite artist that starts a radio from their best-loved song. */
export function mixCards(artists) {
  return (artists || [])
    .filter(artist => artist?.seed?.id)
    .map(artist => ({
      kind: "radio",
      id: artist.seed.id,
      title: artist.name,
      subtitle: artist.seed.title || "",
      artists: [],
      image: artist.seed.image || "",
    }));
}

/** The genre chart for today: a popular genre, a different one each day. */
export function pickGenre(charts, day = Math.floor(Date.now() / DAY)) {
  const list = (charts || []).filter(item => item?.kind === "playlist" && item.id && item.title);
  const popular = POPULAR_GENRES.map(id => list.find(item => item.id === id)).filter(Boolean);
  const from = popular.length ? popular : list;
  return from.length ? from[((day % from.length) + from.length) % from.length] : null;
}

const sentence = text => {
  const lower = String(text || "")
    .trim()
    .toLocaleLowerCase();
  return lower ? lower[0].toLocaleUpperCase() + lower.slice(1) : "";
};
const cleanItem = item => {
  if (!item || !KINDS.has(item.kind) || typeof item.id !== "string" || !item.id || !item.title) return null;
  const result = {
    kind: item.kind,
    id: item.id,
    title: String(item.title),
    subtitle: String(item.subtitle || ""),
    artists: Array.isArray(item.artists) ? item.artists.filter(name => typeof name === "string") : [],
    image: typeof item.image === "string" ? item.image : "",
  };
  if (Number.isFinite(item.duration)) result.duration = item.duration;
  if (typeof item.video === "string") result.video = item.video;
  return result;
};

/**
 * Shelves as YouTube Music served them, ready for the home: each keeps its own title (the small line above a
 * title, such as "SIMILAR TO", is joined to it) and its "more" page. Mood and genre buttons are not a shelf.
 */
export function servedShelves(sections, { prefix = "" } = {}) {
  const result = [];
  for (const section of sections || []) {
    const items = (section?.items || []).map(cleanItem).filter(item => item && item.kind !== "category");
    if (!items.length) continue;
    const own = String(section.title || "").trim(),
      line = sentence(section.strapline),
      title = [prefix, line && own ? `${line}: ${own}` : own || line].filter(Boolean).join(": ");
    if (!title) continue;
    const shelf = { title, items };
    if (section.more?.id)
      shelf.more = { id: String(section.more.id), params: String(section.more.params || "") };
    result.push(shelf);
  }
  return result;
}

// The country the charts page is set to (see global_chart in music.rs), as chart titles name it in each language.
const COUNTRY_ALONE = /\s*\((?:\u0421\u0428\u0410|United States|Estados Unidos)\)/gu,
  COUNTRY_FIRST = /^(?:\u0421\u0428\u0410|United States|Estados Unidos)\s*[\u2013-]?\s*/u,
  COUNTRY_LAST = /\s*(?:[\u2013-]|\b(?:in|en|de))?\s*(?:\u0421\u0428\u0410|United States|Estados Unidos)$/u;

/** A chart's title without the country: "Daily Top Music Videos - United States" reads "Daily Top Music Videos". */
export function chartTitle(title) {
  const plain = String(title || "")
    .replace(COUNTRY_ALONE, "")
    .replace(COUNTRY_FIRST, "")
    .replace(COUNTRY_LAST, "")
    .trim();
  return plain ? plain[0].toLocaleUpperCase() + plain.slice(1) : String(title || "");
}
const withoutCountry = shelves =>
  shelves.map(shelf => ({
    ...shelf,
    items: shelf.items.map(item => (item.kind === "playlist" ? { ...item, title: chartTitle(item.title) } : item)),
  }));

/**
 * New albums and new clips that YouTube Music gives a guest are always those of the country the connection comes
 * from, so the home leaves them out: the international charts stand in for them.
 */
export function worldwide(shelves) {
  return (shelves || []).filter(shelf => !String(shelf?.more?.id || "").startsWith("FEmusic_new_releases"));
}

/**
 * The songs a guest's YouTube Music home recommends are the popular ones of the connection's country too (a guest
 * has no history to go on): only its playlists and mixes stay, and the international charts give the songs.
 */
export function guestHome(shelves) {
  return worldwide(shelves).filter(shelf => !shelf.items.some(item => item.kind === "song"));
}

/**
 * The catalog shelves in page order. `slots` maps a slot name to its shelves, or is missing while that slot is
 * still loading: only the settled slots before the first loading one are shown, so a late answer never pushes
 * shelves already on the page. A guest's shelves repeat no card and no title and need four cards each; the
 * listener's own YouTube Music home (`signedIn`) is shown exactly as served.
 */
export function assembleShelves(
  slots,
  { signedIn = false, order = SLOTS, minimum = MINIMUM, limit = SHELF_ITEMS } = {},
) {
  const result = [],
    titles = new Set(),
    shown = new Set();
  for (const name of order) {
    const shelves = slots?.[name];
    if (!Array.isArray(shelves)) break;
    for (const shelf of shelves) {
      const title = String(shelf?.title || "").trim();
      if (!title) continue;
      let items = (shelf.items || []).filter(item => item?.id);
      if (!signedIn) {
        if (titles.has(nameKey(title))) continue;
        items = items.filter(item => !shown.has(`${item.kind}:${item.id}`));
        if (items.length < (shelf.minimum || minimum)) continue;
      } else if (!items.length) continue;
      items = items.slice(0, limit);
      titles.add(nameKey(title));
      for (const item of items) shown.add(`${item.kind}:${item.id}`);
      const entry = { title, items, catalog: true };
      if (shelf.more) entry.more = shelf.more;
      if (signedIn) entry.account = true;
      result.push(entry);
    }
  }
  return result;
}

/**
 * @param invoke the Tauri command caller
 * @param loadArtist the app's artist page loader (music-artist-catalog.js)
 * @param t the translator for the shelves named here
 * @param allowed whether catalog requests may go out now (online, not saving data)
 * @param onUpdate called when more shelves are ready to show
 */
export function createHomeCatalog({
  invoke,
  loadArtist,
  t = text => text,
  storage = globalThis.localStorage,
  now = Date.now,
  allowed = () => true,
  onUpdate = () => {},
} = {}) {
  // key -> { at, slots, signedIn }
  const pages = new Map();
  const loading = new Map();
  let generation = 0;

  const keyOf = ({ language, account }) => `${language}|${account ? "account" : "guest"}`;
  function stored(key) {
    try {
      const value = JSON.parse(storage?.getItem(KEY) || "null");
      if (!value || value.key !== key || !value.slots || typeof value.slots !== "object") return null;
      const slots = {};
      for (const name of SLOTS)
        if (Array.isArray(value.slots[name])) {
          slots[name] = [];
          for (const shelf of value.slots[name]) {
            const items = (shelf?.items || []).map(cleanItem).filter(Boolean);
            if (!shelf?.title || !items.length) continue;
            const entry = { title: String(shelf.title), items };
            if (shelf.more?.id)
              entry.more = { id: String(shelf.more.id), params: String(shelf.more.params || "") };
            if (shelf.minimum) entry.minimum = Number(shelf.minimum) || MINIMUM;
            slots[name].push(entry);
          }
        }
      return { at: Number(value.at) || 0, slots, signedIn: value.signedIn === true };
    } catch {
      return null;
    }
  }
  function page(key) {
    if (!pages.has(key)) {
      const saved = stored(key);
      if (saved) pages.set(key, saved);
    }
    return pages.get(key) || null;
  }
  function keep(key, entry) {
    pages.set(key, entry);
    try {
      storage?.setItem(
        KEY,
        JSON.stringify({ key, at: entry.at, slots: entry.slots, signedIn: entry.signedIn }),
      );
    } catch {
      /* The shelves stay for this session only. */
    }
  }

  /** The shelves to show now for this listener: favourite-artist mixes first, then whatever has arrived. */
  function shelves({ language, account = false, artists = [] } = {}) {
    const key = keyOf({ language, account }),
      // A refresh fills in behind the shelves already shown and replaces them only when it is complete.
      entry = page(key) || loading.get(key),
      signedIn = entry?.signedIn === true,
      result = [];
    // YouTube Music's own home already has its mixes; ours are for the guest home.
    const mixes = signedIn ? [] : mixCards(artists);
    if (mixes.length >= 3)
      result.push({ title: t("Mixes for you"), items: mixes.slice(0, 6), catalog: true, mixes: true });
    if (entry) result.push(...assembleShelves(entry.slots, { signedIn }));
    return result;
  }

  const search = (value, filter, language) =>
    invoke("music_catalog", { kind: "search", value, filter, language });
  const browse = (value, language, params = "") =>
    invoke("music_catalog", { kind: "browse", value, params, language });
  const itemsOf = result => (result?.sections || []).flatMap(section => section.items || []);

  async function load(key, { language, account, artists }) {
    const entry = { at: now(), slots: {}, signedIn: false },
      mine = generation;
    loading.set(key, entry);
    const favourite = artists.find(artist => artist.seed) || artists[0] || null;
    // Requests are handed out before anything is sent, so the count never depends on what answers first.
    const cost = { home: 1, charts: 1, genre: 1, trending: 1 };
    if (favourite) Object.assign(cost, { similar: favourite.id ? 1 : 2, live: 1, covers: 1 });
    let budget = REQUEST_LIMIT;
    const granted = new Set(
      PRIORITY.filter(name => cost[name] && budget >= cost[name] && ((budget -= cost[name]), true)),
    );
    const settle = (name, value) => {
      // Kept shelves hold a few more cards than are shown, not whole charts.
      entry.slots[name] = (Array.isArray(value) ? value : []).map(shelf => ({
        ...shelf,
        items: shelf.items.slice(0, KEPT_ITEMS),
      }));
      if (mine === generation) onUpdate();
    };
    // A slot that fails is simply empty: the rest of the home does not wait for it or fail with it.
    const slot = async (name, ready, work) => {
      let value = [];
      try {
        if (granted.has(name) && ready()) value = await work();
      } catch {
        value = [];
      }
      settle(name, value);
      return value;
    };
    const always = () => true;
    try {
      // The home goes first: the listener's own home needs nothing else, and has several pages of its own.
      let home = null;
      try {
        home = await invoke("music_home_feed", { language, account });
      } catch {
        // YouTube Music's home did not answer: the other shelves still show, and the home is asked again soon.
        home = null;
        entry.at = now() - FRESH + RETRY;
      }
      entry.signedIn = home?.signedIn === true;
      settle("home", entry.signedIn ? servedShelves(home?.sections) : guestHome(servedShelves(home?.sections)));
      if (entry.signedIn) {
        for (const name of SLOTS) if (!entry.slots[name]) entry.slots[name] = [];
      } else {
        let genres = [],
          chart = null;
        // The charts page, set to the international charts (see global_chart in music.rs): its video charts and
        // its genre charts. YouTube Music's new releases and genre pages are left out: for a guest they are always
        // those of the country the connection comes from.
        const charts = slot("charts", always, async () => {
          const result = await browse("FEmusic_charts", language);
          const lists = itemsOf(result).filter(item => item.kind === "playlist");
          chart = lists.find(item => item.id === HITS) || lists[0] || null;
          const shelves = (result.sections || []).filter(
            section => section.items?.length && section.items.every(item => item.kind === "playlist"),
          );
          genres = shelves[1]?.items || [];
          return withoutCountry(servedShelves(result.sections));
        });
        const similar = slot("similar", always, async () => {
          let artist = favourite.id ? { kind: "artist", id: favourite.id, title: favourite.name } : null;
          if (!artist) {
            const found = itemsOf(await search(favourite.name, "artists", language));
            artist = found.find(
              item => item.kind === "artist" && nameKey(item.title) === nameKey(favourite.name),
            );
          }
          if (!artist) return [];
          const result = await loadArtist(artist, language),
            related = (result.sections || []).find(
              section => section.items?.length && section.items.every(item => item.kind === "artist"),
            );
          const items = (related?.items || []).filter(item => item.id !== artist.id).map(cleanItem);
          return [
            { title: t("Similar to: {artist}", { artist: artist.title }), items: items.filter(Boolean) },
          ];
        });
        const live = slot("live", always, async () => {
          const found = titled(itemsOf(await search(`${favourite.name} live`, "videos", language)), "live");
          return [{ title: t("Live performances"), items: found.map(cleanItem).filter(Boolean) }];
        });
        const covers = slot("covers", always, async () => {
          const query = `${favourite.seed?.title || ""} ${favourite.name} cover remix`.trim();
          const found = titled(itemsOf(await search(query, "videos", language)), "covers");
          return [{ title: t("Covers and remixes"), items: found.map(cleanItem).filter(Boolean) }];
        });
        // These two need the charts page read above: the genre charts and the daily chart.
        const genre = charts.then(() =>
          slot(
            "genre",
            () => !!pickGenre(genres),
            async () => {
              const chosen = pickGenre(genres),
                songs = itemsOf(await browse(chosen.id, language)).filter(item => item.kind === "song");
              return [{ title: chartTitle(chosen.title), items: songs.map(cleanItem).filter(Boolean) }];
            },
          ),
        );
        const trending = charts.then(() =>
          slot(
            "trending",
            () => !!chart,
            async () => {
              const songs = itemsOf(await browse(chart.id, language)).filter(item => item.kind === "song");
              return [{ title: t("Top hits"), items: songs.map(cleanItem).filter(Boolean) }];
            },
          ),
        );
        await Promise.all([charts, similar, live, covers, genre, trending]);
      }
      // Nothing at all arrived (offline, or YouTube refusing): keep what was shown before and try again later.
      const empty = !SLOTS.some(name => entry.slots[name]?.length);
      if (mine === generation && !empty)
        keep(key, { at: entry.at, slots: entry.slots, signedIn: entry.signedIn, memory: true });
    } finally {
      if (loading.get(key) === entry) loading.delete(key);
      if (mine === generation) onUpdate();
    }
  }

  /** Fetches the catalog shelves unless fresh ones are already kept; never more than one fetch at a time. */
  function refresh({ language, account = false, artists = [], force = false } = {}) {
    const key = keyOf({ language, account });
    if (!invoke || loading.has(key)) return false;
    const known = page(key),
      age = known ? now() - known.at : Infinity;
    // Fetched in this session: good for half an hour. Read back from disk after a restart: good for six hours.
    if (!force && age >= 0 && age < (known?.memory ? FRESH : STORED)) return false;
    if (!allowed()) return false;
    load(key, { language, account, artists }).catch(() => {});
    return true;
  }

  /** Forgets everything kept, on disk too: the sign-in changed, or the listener asked for a fresh home. */
  function clear() {
    generation++;
    pages.clear();
    loading.clear();
    try {
      storage?.removeItem(KEY);
    } catch {
      /* Nothing was kept. */
    }
  }

  return { shelves, refresh, clear };
}

import test from "node:test";
import assert from "node:assert/strict";
import {
  REQUEST_LIMIT,
  assembleShelves,
  createHomeCatalog,
  mixCards,
  pickGenre,
  servedShelves,
  worldwide,
  chartTitle,
  guestHome,
  titled,
  topArtists,
} from "../src/music-home-catalog.js";

const DAY = 86400000;
const now = Date.UTC(2026, 11, 1);
const song = (id, title = id, artist = "Artist") => ({
  kind: "song",
  id,
  title,
  artists: [artist],
  image: "",
});
const album = id => ({ kind: "album", id, title: id });
const songs = (prefix, count) => Array.from({ length: count }, (_, index) => song(`${prefix}${index}`));
const entry = (item, score, daysAgo = 1) => ({ item, score, plays: score, lastPlayed: now - daysAgo * DAY });

test("live performances and covers are recognised by whole words in any of the three languages", () => {
  const items = [
    song("1", "Yellow (Live at Glastonbury)"),
    song("2", "Alive"),
    song("3", "Olive Tree"),
    song("4", "Yellow - Cover"),
    song("5", "Discover"),
    song("6", "Yellow (Remix)"),
    song("7", "\u041a\u043e\u043d\u0446\u0435\u0440\u0442 \u0432 \u041c\u043e\u0441\u043a\u0432\u0435"),
    song("8", "\u041a\u0430\u0432\u0435\u0440 \u043d\u0430 Yellow"),
    song("9", "Yellow en vivo"),
    { kind: "album", id: "MPRE1", title: "Live album" },
  ];
  assert.deepEqual(
    titled(items, "live").map(item => item.id),
    ["1", "7", "9"],
  );
  assert.deepEqual(
    titled(items, "covers").map(item => item.id),
    ["4", "6", "8"],
  );
});

test("favourite artists come from loved songs, recent first, and a followed artist brings its page id", () => {
  const artists = topArtists(
    {
      a: entry(song("a1", "A one", "Alpha"), 5),
      b: entry(song("a2", "A two", "Alpha"), 9),
      c: entry(song("b1", "B one", "Beta"), 20, 400),
      d: entry(song("c1", "C one", "Gamma"), -4),
      e: { item: { kind: "album", id: "MPRE1", title: "X", artists: ["Delta"] }, score: 50, lastPlayed: now },
    },
    [
      { kind: "artist", id: "UCalpha", title: "alpha" },
      { kind: "artist", id: "UCnew", title: "Never played" },
      { kind: "album", id: "MPRE2", title: "Beta" },
    ],
    { now },
  );
  assert.deepEqual(
    artists.map(artist => [artist.name, artist.id, artist.seed?.id || null]),
    [
      ["Alpha", "UCalpha", "a2"],
      ["Beta", "", "b1"],
      ["Never played", "UCnew", null],
    ],
  );
  const cards = mixCards(artists);
  assert.deepEqual(
    cards.map(card => [card.kind, card.id, card.title]),
    [
      ["radio", "a2", "Alpha"],
      ["radio", "b1", "Beta"],
    ],
  );
  assert.deepEqual(topArtists(null), []);
});

test("served shelves keep their own titles, the line above them and their more page", () => {
  const shelves = servedShelves([
    {
      title: "New releases",
      items: [album("MPRE1")],
      more: { id: "FEmusic_new_releases_albums", params: "p" },
    },
    { title: "Artist", strapline: "SIMILAR TO", items: [{ kind: "artist", id: "UC1", title: "Other" }] },
    { title: "Moods", items: [{ kind: "category", id: "ggMP1", title: "Pop" }] },
    { title: "", items: [album("MPRE2")] },
    {
      title: "Broken",
      items: [
        { kind: "unknown", id: "x", title: "x" },
        { kind: "song", id: "", title: "x" },
      ],
    },
  ]);
  assert.deepEqual(
    shelves.map(shelf => shelf.title),
    ["New releases", "Similar to: Artist"],
  );
  assert.deepEqual(shelves[0].more, { id: "FEmusic_new_releases_albums", params: "p" });
  assert.equal(shelves[1].more, undefined);
  // The country's own new releases leave the home: the international charts stand in for them.
  assert.deepEqual(
    worldwide(shelves).map(shelf => shelf.title),
    ["Similar to: Artist"],
  );
  // A guest's own home keeps its playlists; its song picks are the country's too and leave.
  assert.deepEqual(
    guestHome([
      { title: "Quick picks", items: [song("q")] },
      { title: "Calm", items: [{ kind: "playlist", id: "VL1", title: "P" }] },
    ]).map(shelf => shelf.title),
    ["Calm"],
  );
  assert.equal(
    servedShelves([{ title: "Tracks", items: [song("s")] }], { prefix: "Pop" })[0].title,
    "Pop: Tracks",
  );
});

test("a guest's shelves appear in page order, only up to the first slot still loading, without repeats", () => {
  const slots = {
    home: [{ title: "Calm", items: songs("h", 5) }],
    charts: [
      { title: "New albums", items: [...songs("h", 5), ...songs("e", 2)] },
      { title: "calm", items: songs("x", 6) },
      { title: "New clips", items: songs("v", 30) },
    ],
    // trending is still loading
    similar: [{ title: "Similar to: A", items: songs("s", 6) }],
  };
  const shown = assembleShelves(slots);
  assert.deepEqual(
    shown.map(shelf => [shelf.title, shelf.items.length]),
    [
      ["Calm", 5],
      ["New clips", 18],
    ],
    "cards already shown are not repeated, a shelf left with fewer than four is dropped, and so is a repeated title",
  );
  assert.ok(shown.every(shelf => shelf.catalog === true));
  const later = assembleShelves({ ...slots, trending: [] });
  assert.deepEqual(
    later.map(shelf => shelf.title),
    ["Calm", "New clips", "Similar to: A"],
    "an empty slot is settled: the ones after it may show",
  );
  assert.deepEqual(assembleShelves(null), []);
});

test("the signed-in YouTube Music home is shown exactly as served", () => {
  const repeated = songs("r", 2);
  const shown = assembleShelves(
    {
      home: [
        { title: "Listen again", items: repeated },
        { title: "Quick picks", items: [...repeated, song("q")], more: { id: "VL1", params: "" } },
        { title: "Celebrating a soundtrack", items: [album("MPREgame")] },
        { title: "Listen again", items: [song("z")] },
      ],
    },
    { signedIn: true },
  );
  assert.deepEqual(
    shown.map(shelf => [shelf.title, shelf.items.length]),
    [
      ["Listen again", 2],
      ["Quick picks", 3],
      ["Celebrating a soundtrack", 1],
      ["Listen again", 1],
    ],
    "nothing is dropped: short shelves, seasonal shelves and repeats all stay",
  );
  assert.deepEqual(shown[1].more, { id: "VL1", params: "" });
});

test("the daily genre is a popular one and changes from day to day", () => {
  const categories = [
    { kind: "playlist", id: "VLPL4fGSI1pDJn7Wkr6Ll6ds1AhA42rT8uaU", title: "Relax" },
    { kind: "playlist", id: "VLPL4fGSI1pDJn5LOptOQixqnzXNGjNXAgYY", title: "Rock" },
    { kind: "playlist", id: "VLPL4fGSI1pDJn77aK7sAW2AT0oOzo5inWY8", title: "Pop" },
  ];
  assert.equal(pickGenre(categories, 0).title, "Pop");
  assert.equal(pickGenre(categories, 1).title, "Rock");
  assert.equal(pickGenre(categories, 2).title, "Pop");
  assert.equal(pickGenre([categories[0]], 5).title, "Relax", "an unknown list still gives a genre");
  assert.equal(pickGenre([], 1), null);
});

function memory() {
  const table = new Map();
  return {
    getItem: key => (table.has(key) ? table.get(key) : null),
    setItem: (key, value) => table.set(key, String(value)),
    removeItem: key => table.delete(key),
  };
}
function catalogFixture({
  signedIn = false,
  clock = { at: now },
  storage = memory(),
  allowed = () => true,
} = {}) {
  const calls = [];
  const invoke = async (command, args) => {
    calls.push({ command, ...args });
    if (command === "music_home_feed")
      return {
        signedIn: signedIn && args.account === true,
        sections:
          signedIn && args.account
            ? [
                { title: "Listen again", items: songs("mine", 2) },
                {
                  title: "Mixed for you",
                  items: [{ kind: "mix", id: "RDTMAK5uy_supermix01", title: "Supermix" }],
                },
              ]
            : [
                { title: "Quick picks", items: songs("pick", 6) },
                {
                  title: "Calm",
                  items: Array.from({ length: 6 }, (_, i) => ({ kind: "playlist", id: `VLcalm${i}`, title: `Calm ${i}` })),
                },
              ],
      };
    if (args.kind === "search") {
      if (args.filter === "artists")
        return {
          sections: [{ items: [{ kind: "artist", id: "UCfound", title: args.value.toLowerCase() }] }],
        };
      return {
        sections: [
          {
            items: Array.from({ length: 6 }, (_, index) =>
              song(
                `${args.value.includes("cover") ? "cover" : "live"}${index}`,
                `Take ${index} (Live) (Cover)`,
              ),
            ),
          },
        ],
      };
    }
    if (args.value === "FEmusic_charts")
      return {
        sections: [
          { title: "Video charts", items: [{ kind: "playlist", id: "VLchart", title: "Daily" }] },
          { title: "Genres", items: [{ kind: "playlist", id: "VLPL4fGSI1pDJn77aK7sAW2AT0oOzo5inWY8", title: "Pop" }] },
          {
            title: "Top artists",
            items: Array.from({ length: 5 }, (_, index) => ({
              kind: "artist",
              id: `UCtop${index}`,
              title: `Top ${index}`,
            })),
          },
        ],
      };
    if (args.value === "VLPL4fGSI1pDJn77aK7sAW2AT0oOzo5inWY8")
      return { sections: [{ title: "", items: songs("pop", 6) }] };
    if (args.value === "VLchart") return { sections: [{ title: "", items: songs("chart", 8) }] };
    throw new Error("unexpected request");
  };
  const artistPages = [];
  const loadArtist = async artist => {
    artistPages.push(artist.id);
    return {
      sections: [
        { title: "Songs", items: songs("as", 3) },
        {
          title: "Fans also like",
          items: Array.from({ length: 5 }, (_, index) => ({
            kind: "artist",
            id: `UCsim${index}`,
            title: `Sim ${index}`,
          })),
        },
      ],
    };
  };
  let updates = 0;
  const catalog = createHomeCatalog({
    invoke,
    loadArtist,
    t: (text, values = {}) => text.replace(/\{(\w+)\}/g, (_, name) => values[name] ?? ""),
    storage,
    now: () => clock.at,
    allowed,
    onUpdate: () => updates++,
  });
  return { catalog, calls, artistPages, storage, clock, updates: () => updates };
}
const settled = () => new Promise(resolve => setTimeout(resolve, 10));
const favourites = [
  { name: "Alpha", id: "UCalpha", seed: song("a1", "Yellow", "Alpha") },
  { name: "Beta", id: "", seed: song("b1", "Blue", "Beta") },
  { name: "Gamma", id: "", seed: song("c1", "Red", "Gamma") },
];

test("a guest's home is built from public pages within the request limit and then kept", async () => {
  const f = catalogFixture(),
    request = { language: "en", account: false, artists: favourites };
  assert.deepEqual(
    f.catalog.shelves(request).map(shelf => shelf.title),
    ["Mixes for you"],
    "the mixes need no request",
  );
  assert.equal(f.catalog.refresh(request), true);
  assert.equal(f.catalog.refresh(request), false, "one fetch at a time");
  await settled();
  assert.deepEqual(
    f.catalog.shelves(request).map(shelf => shelf.title),
    [
      "Mixes for you",
      "Calm",
      "Top artists",
      "Top hits",
      "Similar to: Alpha",
      "Pop",
      "Live performances",
      "Covers and remixes",
    ],
  );
  // Every shelf fits: home, charts, genre chart, daily chart, one artist page, live and covers.
  assert.equal(f.calls.length + f.artistPages.length, 7);
  assert.ok(7 <= REQUEST_LIMIT);
  assert.deepEqual(f.artistPages, ["UCalpha"]);
  assert.ok(f.updates() > 0);
  // Fresh for half an hour: opening the home again asks for nothing.
  f.clock.at += 29 * 60000;
  assert.equal(f.catalog.refresh(request), false);
  f.clock.at += 2 * 60000;
  assert.equal(f.catalog.refresh(request), true);
  await settled();
  // A restart reads the shelves back from disk and trusts them for six hours.
  const again = catalogFixture({ storage: f.storage, clock: f.clock });
  assert.equal(again.catalog.shelves(request).length, 8);
  f.clock.at += 5 * 3600000;
  assert.equal(again.catalog.refresh(request), false);
  f.clock.at += 2 * 3600000;
  assert.equal(again.catalog.refresh(request), true);
  await settled();
  assert.equal(again.catalog.refresh({ ...request, force: true }), true, "a manual refresh always fetches");
  await settled();
});

test("an artist known only by name costs a search and still fits the request limit", async () => {
  const f = catalogFixture(),
    request = { language: "en", account: false, artists: favourites.slice(1) };
  f.catalog.refresh(request);
  await settled();
  assert.ok(f.calls.length + f.artistPages.length <= REQUEST_LIMIT);
  assert.deepEqual(f.artistPages, ["UCfound"]);
  const titles = f.catalog.shelves(request).map(shelf => shelf.title);
  assert.ok(
    titles.includes("Similar to: beta") &&
      titles.includes("Top hits") &&
      titles.includes("Live performances"),
  );
  assert.ok(titles.includes("Covers and remixes"));
});

test("a new listener gets the public shelves with no searches about anyone", async () => {
  const f = catalogFixture(),
    request = { language: "en", account: false, artists: [] };
  f.catalog.refresh(request);
  await settled();
  assert.equal(f.calls.filter(call => call.kind === "search").length + f.artistPages.length, 0);
  assert.deepEqual(
    f.catalog.shelves(request).map(shelf => shelf.title),
    ["Calm", "Top artists", "Top hits", "Pop"],
  );
});

test("signed in, the listener's own YouTube Music home is the whole catalog part, in one call", async () => {
  const f = catalogFixture({ signedIn: true }),
    request = { language: "en", account: true, artists: favourites };
  f.catalog.refresh(request);
  await settled();
  assert.deepEqual(
    f.calls.map(call => call.command),
    ["music_home_feed"],
  );
  assert.equal(f.calls[0].account, true);
  const shelves = f.catalog.shelves(request);
  assert.deepEqual(
    shelves.map(shelf => [shelf.title, shelf.items.length]),
    [
      ["Listen again", 2],
      ["Mixed for you", 1],
    ],
    "YouTube Music's shelves as served, without our own mixes beside its own",
  );
  assert.equal(shelves[1].items[0].kind, "mix");
  // A private session asks as a guest and is kept apart from the signed-in shelves.
  const guest = { ...request, account: false };
  assert.deepEqual(
    f.catalog.shelves(guest).map(shelf => shelf.title),
    ["Mixes for you"],
  );
  f.catalog.refresh(guest);
  await settled();
  assert.equal(
    f.calls.find(call => call.command === "music_home_feed" && call.account === false) !== undefined,
    true,
  );
  assert.ok(f.catalog.shelves(guest).some(shelf => shelf.title === "Calm"));
});

test("offline or saving data nothing is requested, and clearing forgets the kept shelves", async () => {
  let online = false;
  const f = catalogFixture({ allowed: () => online }),
    request = { language: "en", account: false, artists: [] };
  assert.equal(f.catalog.refresh(request), false);
  await settled();
  assert.equal(f.calls.length, 0);
  online = true;
  f.catalog.refresh(request);
  await settled();
  assert.ok(f.catalog.shelves(request).length > 0);
  online = false;
  f.clock.at += 7 * 3600000;
  assert.equal(f.catalog.refresh(request), false);
  assert.ok(f.catalog.shelves(request).length > 0, "old shelves stay on the page while offline");
  f.catalog.clear();
  assert.deepEqual(f.catalog.shelves(request), []);
  assert.equal(f.storage.getItem("deviload-music-home-catalog"), null);
});

test("chart titles leave out the country the charts are taken from", () => {
  assert.equal(chartTitle("Daily Top Music Videos - United States"), "Daily Top Music Videos");
  assert.equal(chartTitle("Trending 20 United States"), "Trending 20");
  assert.equal(chartTitle("Las 20 tendencias en Estados Unidos"), "Las 20 tendencias");
  assert.equal(chartTitle("\u0421\u0428\u0410 \u2013 \u0442\u043e\u043f-50"), "\u0422\u043e\u043f-50");
  assert.equal(chartTitle("Top 100 (\u0421\u0428\u0410)"), "Top 100");
  assert.equal(chartTitle("United States"), "United States", "a title that is only the country stays");
  assert.equal(chartTitle("Daily Top"), "Daily Top");
});

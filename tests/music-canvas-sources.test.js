import test from "node:test";
import assert from "node:assert/strict";
import {
  sameSong,
  canvasAddress,
  spotifyTracks,
  appleToken,
  appleArtwork,
  lightestVariant,
  wholeFile,
  createLookup,
} from "../src-tauri/canvas-sources.mjs";

const song = { title: "Levitating", artists: ["Dua Lipa"], duration: 203 };

test("only the same recording of the song counts", () => {
  assert.ok(sameSong({ title: "Levitating", artists: ["Dua Lipa"], duration: 204 }, song));
  assert.ok(sameSong({ title: "LEVITATING", artists: ["Dua Lipa", "DaBaby"], duration: 0 }, song));
  // Another take, another artist, another length, another song.
  assert.equal(sameSong({ title: "Levitating (Live)", artists: ["Dua Lipa"], duration: 203 }, song), false);
  assert.equal(
    sameSong({ title: "Levitating (The Blessed Madonna Remix)", artists: ["Dua Lipa"] }, song),
    false,
  );
  assert.equal(sameSong({ title: "Levitating", artists: ["Cover Band"], duration: 203 }, song), false);
  assert.equal(sameSong({ title: "Levitating", artists: ["Dua Lipa"], duration: 250 }, song), false);
  assert.equal(sameSong({ title: "Physical", artists: ["Dua Lipa"], duration: 203 }, song), false);
  // A song that is itself the live take matches its own kind.
  assert.ok(
    sameSong({ title: "Levitating (Live)", artists: ["Dua Lipa"] }, { ...song, title: "Levitating (Live)" }),
  );
  // An artist's name must match whole, not as part of another name.
  assert.equal(sameSong({ title: "Levitating", artists: ["Dua Lipatov"] }, song), false);
});

test("a Canvas is a video file on Spotify's Canvas host and nothing else", () => {
  const good = "https://canvaz.scdn.co/upload/artist/6M2wZ9GZgrQXHCFfjv46we/video/4ef7ce9a.cnvs.mp4";
  assert.equal(canvasAddress(good), good);
  for (const bad of [
    "https://canvaz.scdn.co/upload/licensor/x/image/a.jpg",
    "http://canvaz.scdn.co/a.mp4",
    "https://canvaz.scdn.co.evil.example/a.mp4",
    "https://example.com/a.mp4",
    "https://canvaz.scdn.co/a.mp4?next=https://example.com",
    null,
    42,
  ])
    assert.equal(canvasAddress(bad), "");
});

test("search results become plain tracks and odd rows are dropped", () => {
  const row = (uri, name) => ({
    item: {
      data: {
        uri,
        name,
        artists: { items: [{ profile: { name: "Dua Lipa" } }] },
        duration: { totalMilliseconds: 203807 },
      },
    },
  });
  const result = {
    data: {
      searchV2: {
        tracksV2: {
          items: [
            row("spotify:track:39LLxExYz6ewLAcYrzQQyP", "Levitating"),
            row("spotify:episode:abc", "Talk"),
            {},
          ],
        },
      },
    },
  };
  assert.deepEqual(spotifyTracks(result), [
    {
      uri: "spotify:track:39LLxExYz6ewLAcYrzQQyP",
      title: "Levitating",
      artists: ["Dua Lipa"],
      duration: 203.807,
    },
  ]);
  assert.deepEqual(spotifyTracks({}), []);
});

const jwt = (header, claims) =>
  [header, claims, { sig: "x".repeat(30) }]
    .map(part => Buffer.from(JSON.stringify(part)).toString("base64url"))
    .join(".");
const later = Math.floor(Date.now() / 1000) + 86400 * 30;

test("the web player's own token is the one picked out of its script, and only while it is valid", () => {
  const player = jwt({ typ: "JWT", alg: "ES256", kid: "WebPlayKid" }, { iss: "AMPWebPlay", exp: later });
  const other = jwt({ typ: "JWT", alg: "ES256", kid: "SomethingElse" }, { iss: "Other", exp: later });
  const expired = jwt({ typ: "JWT", alg: "ES256", kid: "WebPlayKid" }, { iss: "AMPWebPlay", exp: 1000 });
  assert.deepEqual(appleToken(`a="${other}";b="${expired}";c="${player}"`), {
    token: player,
    expires: later,
  });
  assert.equal(appleToken(`a="${other}";b="${expired}"`), null);
  assert.equal(appleToken("no tokens here"), null);
});

test("animated artwork comes from the album of the matching song", () => {
  const entry = (name, artist, ms, video) => ({
    attributes: { name, artistName: artist, durationInMillis: ms },
    relationships: {
      albums: { data: [{ attributes: { name: "Album", ...(video ? { editorialVideo: video } : {}) } }] },
    },
  });
  const square = "https://mvod.itunes.apple.com/itunes-assets/HLSVideo/v4/a/b/c/P1_default.m3u8";
  const tall = "https://mvod.itunes.apple.com/itunes-assets/HLSVideo/v4/a/b/c/P2_default.m3u8";
  const results = rows => ({ results: { songs: { data: rows } } });
  // A remix with artwork is passed over; the song's own single has none; its album has it.
  const found = appleArtwork(
    results([
      entry("Levitating (Remix)", "Dua Lipa", 203000, { motionDetailSquare: { video: tall } }),
      entry("Levitating", "Dua Lipa", 203000),
      entry("Levitating", "Dua Lipa", 203800, {
        motionDetailSquare: { video: square },
        motionDetailTall: { video: tall },
      }),
    ]),
    song,
  );
  assert.equal(found, square);
  assert.equal(
    appleArtwork(
      results([entry("Levitating", "Dua Lipa", 203000, { motionDetailTall: { video: tall } })]),
      song,
    ),
    tall,
  );
  // Another host is never followed.
  assert.equal(
    appleArtwork(
      results([
        entry("Levitating", "Dua Lipa", 203000, {
          motionDetailSquare: { video: "https://example.com/a.m3u8" },
        }),
      ]),
      song,
    ),
    "",
  );
  assert.equal(appleArtwork({}, song), "");
});

const MASTER = `#EXTM3U
#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=3000000,BANDWIDTH=3891954,CODECS="avc1.64001f",RESOLUTION=960x960
P1_960_high.m3u8
#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=2000000,BANDWIDTH=2876870,CODECS="avc1.64001f",RESOLUTION=960x960
P1_960.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=286700,CODECS="hvc1.2.20000000.L123.B0",RESOLUTION=360x360
P1_360_hevc.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=900000,CODECS="avc1.64001f",RESOLUTION=240x240
P1_240.m3u8
`;
const BASE = "https://mvod.itunes.apple.com/itunes-assets/HLSMusic/v4/a/b/c/P1_default.m3u8";

test("the lightest H.264 rendition worth showing is chosen", () => {
  assert.equal(
    lightestVariant(MASTER, BASE),
    "https://mvod.itunes.apple.com/itunes-assets/HLSMusic/v4/a/b/c/P1_960.m3u8",
  );
  assert.equal(lightestVariant("#EXTM3U\n", BASE), "");
});

test("a rendition is taken only as one whole file of a sensible size", () => {
  const list = (file, second = file, last = "305662@5008473") => `#EXTM3U
#EXT-X-MAP:URI="${file}",BYTERANGE="896@0"
#EXTINF:4.5,
#EXT-X-BYTERANGE:1383327@896
${file}
#EXTINF:2.6,
#EXT-X-BYTERANGE:${last}
${second}
#EXT-X-ENDLIST
`;
  const variant = "https://mvod.itunes.apple.com/itunes-assets/HLSMusic/v4/a/b/c/P1_960.m3u8";
  assert.equal(
    wholeFile(list("P1_video-.mp4"), variant),
    "https://mvod.itunes.apple.com/itunes-assets/HLSMusic/v4/a/b/c/P1_video-.mp4",
  );
  // Pieces in different files, another host, a huge file, or no file at all.
  assert.equal(wholeFile(list("P1_video-.mp4", "P1_other-.mp4"), variant), "");
  assert.equal(wholeFile(list("https://example.com/P1_video-.mp4"), variant), "");
  assert.equal(wholeFile(list("P1_video-.mp4", "P1_video-.mp4", "305662@50084730"), variant), "");
  assert.equal(wholeFile("#EXTM3U\n", variant), "");
});

// A pretend web: Spotify's and Apple's players, recording who was asked what and with which credentials.
function pretendWeb({ canvas = null, signedIn = true } = {}) {
  const seen = [];
  const body = (text, headers = {}) => new Response(text, { status: 200, headers });
  const config = Buffer.from(JSON.stringify({ clientVersion: "1.2.3" })).toString("base64");
  const script = "https://open.spotifycdn.com/cdn/build/web-player/web-player.abcdef12.js";
  const player = jwt({ typ: "JWT", alg: "ES256", kid: "WebPlayKid" }, { iss: "AMPWebPlay", exp: later });
  const fetcher = async (address, init = {}) => {
    const url = new URL(address),
      headers = init.headers || {};
    seen.push({
      host: url.hostname,
      path: url.pathname,
      cookie: headers.cookie || "",
      bearer: headers.authorization || "",
      query: url.searchParams.get("operationName") || "",
    });
    if (url.href === "https://open.spotify.com/")
      return body(
        `<script id="appServerConfig" type="text/plain">${config}</script><script src="${script}"></script>`,
        { date: new Date().toUTCString() },
      );
    if (url.hostname === "code.thetadev.de")
      return body(JSON.stringify({ 5: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10] }));
    if (url.pathname === "/api/token") {
      const own = !!headers.cookie;
      return body(
        JSON.stringify({
          accessToken: own ? "own-token" : "guest-token",
          clientId: "client",
          isAnonymous: !(own && signedIn),
          accessTokenExpirationTimestampMs: Date.now() + 3600000,
        }),
      );
    }
    if (url.hostname === "clienttoken.spotify.com")
      return body(
        JSON.stringify({
          response_type: "RESPONSE_GRANTED_TOKEN_RESPONSE",
          granted_token: { token: "client-token", refresh_after_seconds: 3600 },
        }),
      );
    if (url.href === script)
      return body(`x("searchDesktop","query","${"a".repeat(64)}");y("canvas","query","${"b".repeat(64)}")`);
    if (url.hostname === "api-partner.spotify.com") {
      if (url.searchParams.get("operationName") === "searchDesktop")
        return body(
          JSON.stringify({
            data: {
              searchV2: {
                tracksV2: {
                  items: [
                    {
                      item: {
                        data: {
                          uri: "spotify:track:39LLxExYz6ewLAcYrzQQyP",
                          name: "Levitating",
                          artists: { items: [{ profile: { name: "Dua Lipa" } }] },
                          duration: { totalMilliseconds: 203807 },
                        },
                      },
                    },
                  ],
                },
              },
            },
          }),
        );
      return body(JSON.stringify({ data: { trackUnion: { canvas: canvas ? { url: canvas } : null } } }));
    }
    if (url.hostname === "music.apple.com" && url.pathname === "/us/new")
      return body('<script src="/assets/index~abc.js"></script>');
    if (url.hostname === "music.apple.com") return body(`token="${player}"`);
    if (url.hostname === "amp-api.music.apple.com")
      return body(
        JSON.stringify({
          results: {
            songs: {
              data: [
                {
                  attributes: { name: "Levitating", artistName: "Dua Lipa", durationInMillis: 203800 },
                  relationships: {
                    albums: {
                      data: [{ attributes: { editorialVideo: { motionDetailSquare: { video: BASE } } } }],
                    },
                  },
                },
              ],
            },
          },
        }),
      );
    if (url.href === BASE) return body(MASTER);
    if (url.hostname === "mvod.itunes.apple.com")
      return body(
        '#EXTM3U\n#EXT-X-MAP:URI="P1_video-.mp4",BYTERANGE="896@0"\n#EXT-X-BYTERANGE:1000@896\nP1_video-.mp4\n',
      );
    return new Response("", { status: 404 });
  };
  return { fetcher, seen };
}
const COOKIE = "AQB_" + "x".repeat(60);
const CANVAS = "https://canvaz.scdn.co/upload/artist/abc/video/canvas-1.cnvs.mp4";
const APPLE = "https://mvod.itunes.apple.com/itunes-assets/HLSMusic/v4/a/b/c/P1_video-.mp4";

test("signed in to Spotify: the Canvas comes first, and the sign-in is used only where it must be", async () => {
  const web = pretendWeb({ canvas: CANVAS }),
    state = {};
  const result = await createLookup({ fetcher: web.fetcher, state, cookie: COOKIE })(song);
  assert.deepEqual(result, {
    found: [
      { kind: "spotify", url: CANVAS },
      { kind: "apple", url: APPLE },
    ],
    failed: false,
    signedOut: false,
  });
  // The cookie went to open.spotify.com's token address and nowhere else.
  const withCookie = web.seen.filter(request => request.cookie);
  assert.ok(withCookie.length >= 1);
  assert.ok(
    withCookie.every(
      request =>
        request.host === "open.spotify.com" &&
        request.path === "/api/token" &&
        request.cookie === "sp_dc=" + COOKIE,
    ),
  );
  // The song was searched for anonymously; only the Canvas of the track found used the person's token.
  const queries = web.seen.filter(request => request.host === "api-partner.spotify.com");
  assert.deepEqual(
    queries.map(request => [request.query, request.bearer]),
    [
      ["searchDesktop", "Bearer guest-token"],
      ["canvas", "Bearer own-token"],
    ],
  );
  // Apple never saw anything of Spotify's.
  assert.ok(
    web.seen
      .filter(request => /apple\.com$/.test(request.host))
      .every(request => !request.cookie && !/own-token|guest-token/.test(request.bearer)),
  );
  // The next song reuses the session: no front pages, scripts or tokens again.
  const before = web.seen.length;
  await createLookup({ fetcher: web.fetcher, state, cookie: COOKIE })(song);
  const again = web.seen.slice(before);
  assert.deepEqual(again.map(request => request.host).sort(), [
    "amp-api.music.apple.com",
    "api-partner.spotify.com",
    "api-partner.spotify.com",
    "mvod.itunes.apple.com",
    "mvod.itunes.apple.com",
  ]);
});

test("not signed in: Spotify is not asked at all and Apple's artwork is the answer", async () => {
  const web = pretendWeb({ canvas: CANVAS });
  const result = await createLookup({ fetcher: web.fetcher, state: {}, cookie: "" })(song);
  assert.deepEqual(result, { found: [{ kind: "apple", url: APPLE }], failed: false, signedOut: false });
  assert.equal(
    web.seen.some(request => /spotify|thetadev/.test(request.host)),
    false,
  );
});

test("a sign-in that no longer works asks nothing about the song and says so", async () => {
  const web = pretendWeb({ canvas: CANVAS, signedIn: false });
  const result = await createLookup({ fetcher: web.fetcher, state: {}, cookie: COOKIE })(song);
  assert.deepEqual(result, { found: [{ kind: "apple", url: APPLE }], failed: false, signedOut: true });
  assert.equal(
    web.seen.some(request => request.host === "api-partner.spotify.com"),
    false,
  );
});

test("a service that cannot be reached is a failure, not a song without a loop", async () => {
  const web = pretendWeb();
  const down = async address =>
    new URL(address).hostname.endsWith("apple.com")
      ? new Response("", { status: 503 })
      : web.fetcher(address);
  const result = await createLookup({ fetcher: down, state: {}, cookie: "" })(song);
  assert.deepEqual(result, { found: [], failed: true, signedOut: false });
  // A song Spotify has no Canvas for is simply not found.
  const none = await createLookup({ fetcher: pretendWeb().fetcher, state: {}, cookie: COOKIE })({
    ...song,
    title: "Unknown Song",
  });
  assert.deepEqual(none, { found: [], failed: false, signedOut: false });
});

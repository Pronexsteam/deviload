// Looks one song up in two places that publish a short looping video for it: Spotify Canvas and Apple Music's
// animated album artwork. Answers with addresses only; the app downloads the file itself. Nothing is written
// anywhere and no remote code is run.
//
// Spotify shows a Canvas only to a signed-in listener, so that source applies only when the person signed in to
// Spotify in Deviload. The song is searched for with an anonymous token; the person's own token is used for the one
// request that needs it, the Canvas of the track found. Apple's artwork is public: its web player's own token.
import { totp, scriptCandidates } from './spotify-import.mjs';

const AGENT = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36';
const HOSTS = ['open.spotify.com', 'open.spotifycdn.com', 'clienttoken.spotify.com', 'api-partner.spotify.com', 'code.thetadev.de', 'music.apple.com', 'amp-api.music.apple.com', 'mvod.itunes.apple.com'];
// The same recording may differ by a few seconds between catalogs (silence, a fade).
const LENGTH_SLACK = 4;

const plain = value => String(value || '').normalize('NFKC').toLocaleLowerCase().replace(/\([^)]*\)|\[[^\]]*\]/g, ' ').replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
// The song itself, not another take of it: the same title once brackets are set aside, one of its artists, and
// about the same length when both lengths are known. A bracket the song does not have (Live, Remix) rules it out.
export function sameSong(candidate, song) {
  const title = plain(song.title), other = plain(candidate.title);
  if (!title || title !== other) return false;
  const marks = text => (String(text || '').toLocaleLowerCase().match(/[(\[][^)\]]*[)\]]/g) || []).filter(mark => /live|remix|acoustic|instrumental|karaoke|sped|slowed|mixed|version|edit|demo/.test(mark)).length;
  if (marks(candidate.title) > marks(song.title)) return false;
  const artists = (song.artists || []).map(plain).filter(Boolean), names = plain((candidate.artists || []).join(' '));
  if (!artists.length || !artists.some(name => (' ' + names + ' ').includes(' ' + name + ' '))) return false;
  const a = Number(song.duration) || 0, b = Number(candidate.duration) || 0;
  return !a || !b || Math.abs(a - b) <= LENGTH_SLACK;
}

// A Canvas address is a video file on Spotify's Canvas host; anything else (a still image, another host) is no Canvas.
export const canvasAddress = value => (typeof value === 'string' && /^https:\/\/canvaz\.scdn\.co\/[A-Za-z0-9_\-./]{1,300}\.mp4$/.test(value) ? value : '');
export function spotifyTracks(result) {
  const rows = result?.data?.searchV2?.tracksV2?.items;
  return (Array.isArray(rows) ? rows : []).slice(0, 20).map(row => row?.item?.data).filter(data => /^spotify:track:[A-Za-z0-9]{22}$/.test(data?.uri || '')).map(data => ({
    uri: data.uri, title: data.name, artists: (data.artists?.items || []).map(artist => artist?.profile?.name).filter(Boolean), duration: (Number(data.duration?.totalMilliseconds) || 0) / 1000,
  }));
}

// Apple's web player carries a public token of its own in its script; the one meant for the player is named so.
export function appleToken(script) {
  for (const [token] of script.matchAll(/eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}/g)) {
    try {
      const part = index => JSON.parse(Buffer.from(token.split('.')[index], 'base64url').toString('utf8'));
      if (part(0).kid !== 'WebPlayKid') continue;
      const expires = Number(part(1).exp) || 0;
      if (expires * 1000 > Date.now() + 3600000) return { token, expires };
    } catch { /* not a token */ }
  }
  return null;
}
// The album of the matching song that has animated artwork: its square video, or else the tall one.
export function appleArtwork(result, song) {
  for (const row of (result?.results?.songs?.data || []).slice(0, 10)) {
    const about = row?.attributes;
    if (!about || !sameSong({ title: about.name, artists: [about.artistName], duration: (Number(about.durationInMillis) || 0) / 1000 }, song)) continue;
    const video = row.relationships?.albums?.data?.[0]?.attributes?.editorialVideo;
    const address = video?.motionDetailSquare?.video || video?.motionSquareVideo1x1?.video || video?.motionDetailTall?.video || video?.motionTallVideo3x4?.video;
    if (typeof address === 'string' && /^https:\/\/mvod\.itunes\.apple\.com\/[^\s"<>]{1,600}\.m3u8$/.test(address)) return address;
  }
  return '';
}
// The lightest H.264 rendition of an HLS master list (the picture sits dimmed behind the player).
export function lightestVariant(master, base) {
  const lines = String(master).split(/\r?\n/), found = [];
  for (let i = 0; i < lines.length - 1; i++) {
    if (!lines[i].startsWith('#EXT-X-STREAM-INF') || !/CODECS="[^"]*avc1/.test(lines[i])) continue;
    const rate = Number(lines[i].match(/[:,]BANDWIDTH=(\d+)/)?.[1]) || 0, height = Number(lines[i].match(/RESOLUTION=\d+x(\d+)/)?.[1]) || 0;
    if (rate > 0 && height >= 480 && lines[i + 1] && !lines[i + 1].startsWith('#')) found.push({ rate, address: new URL(lines[i + 1].trim(), base).href });
  }
  return found.sort((a, b) => a.rate - b.rate)[0]?.address || '';
}
// Apple cuts one video file into byte ranges. The file is taken whole, so every range must name that one file.
export function wholeFile(list, base) {
  const lines = String(list).split(/\r?\n/), map = lines.find(line => line.startsWith('#EXT-X-MAP'))?.match(/URI="([^"]+)"/)?.[1];
  const parts = lines.map(line => line.trim()).filter(line => line && !line.startsWith('#'));
  if (!map || !parts.length || parts.some(part => part !== map)) return '';
  let size = 0;
  for (const line of lines) {
    const range = line.match(/BYTERANGE[:=]"?(\d+)@(\d+)/);
    if (range) size = Math.max(size, Number(range[1]) + Number(range[2]));
  }
  const address = new URL(map, base);
  return address.protocol === 'https:' && address.hostname === 'mvod.itunes.apple.com' && address.pathname.endsWith('.mp4') && size > 0 && size <= 24 * 1024 * 1024 ? address.href : '';
}

export function createLookup({ fetcher = fetch, state = {}, cookie = '', signal = AbortSignal.timeout(35000) } = {}) {
  let requests = 0;
  async function get(address, init = {}, limit = 2 * 1024 * 1024, wait = 12000) {
    const url = new URL(address);
    if (url.protocol !== 'https:' || !HOSTS.includes(url.hostname) || url.username || url.password || url.port || ++requests > 60) throw Error('Unavailable');
    const response = await fetcher(address, { ...init, redirect: 'error', signal: AbortSignal.any([signal, AbortSignal.timeout(wait)]), headers: { 'user-agent': AGENT, ...init.headers } });
    if (!response.ok) { await response.body?.cancel(); throw Object.assign(Error('HTTP ' + response.status), { status: response.status }); }
    const reader = response.body.getReader(), parts = []; let length = 0;
    try { while (true) { const { value, done } = await reader.read(); if (done) break; length += value.length; if (length > limit) throw Error('Unavailable'); parts.push(value); } } finally { await reader.cancel().catch(() => {}); }
    return { text: Buffer.concat(parts).toString('utf8'), headers: response.headers };
  }
  const fresh = (entry, margin = 120000) => !!entry?.token && Number(entry.expires) > Date.now() + margin;

  // Spotify's web player: a token (anonymous, or the person's own with their cookie), a client token, and the two
  // query names' hashes. All of it is kept between songs, so a later song costs two requests.
  const spotify = (state.spotify ||= {});
  async function spotifyToken(own) {
    const kept = own ? spotify.own : spotify.guest;
    if (fresh(kept)) return kept.token;
    const home = await get('https://open.spotify.com/', {}, 4 * 1024 * 1024);
    const encoded = home.text.match(/<script[^>]*id="appServerConfig"[^>]*>([^<]+)<\/script>/)?.[1];
    const script = [...home.text.matchAll(/<script[^>]+src="([^"]+)"/g)].map(match => match[1]).find(src => /^https:\/\/open\.spotifycdn\.com\/cdn\/build\/web-player\/web-player\.[a-f0-9]+\.js$/.test(src));
    const config = JSON.parse(Buffer.from(encoded || '', 'base64').toString('utf8') || '{}');
    if (!script || typeof config.clientVersion !== 'string') throw Error('Unavailable');
    if (spotify.script !== script) { spotify.script = script; spotify.hashes = {}; }
    spotify.version = config.clientVersion;
    if (!spotify.secrets || Date.now() - (spotify.secretsAt || 0) > 3600000) {
      spotify.secrets = JSON.parse((await get('https://code.thetadev.de/ThetaDev/spotify-secrets/raw/branch/main/secrets/secretDict.json', {}, 1024 * 1024, 30000)).text);
      spotify.secretsAt = Date.now();
    }
    const version = Object.keys(spotify.secrets).filter(name => /^\d{1,6}$/.test(name)).map(Number).sort((a, b) => b - a)[0];
    const served = Date.parse(home.headers.get('date') || ''), code = totp(spotify.secrets[version], Number.isFinite(served) ? served / 1000 : Date.now() / 1000);
    // The sign-in cookie goes to open.spotify.com only, the host that issued it, and only for the person's own token.
    const auth = JSON.parse((await get('https://open.spotify.com/api/token?' + new URLSearchParams({ reason: 'init', productType: 'web-player', totp: code, totpVer: String(version), totpServer: code }), own ? { headers: { cookie: 'sp_dc=' + cookie } } : {}, 1024 * 1024)).text);
    if (typeof auth.accessToken !== 'string' || typeof auth.clientId !== 'string') throw Error('Unavailable');
    // The cookie no longer signs anyone in: the Canvas source does not apply until they sign in again.
    if (own && auth.isAnonymous !== false) throw Object.assign(Error('Signed out'), { signedOut: true });
    const entry = { token: auth.accessToken, expires: Number(auth.accessTokenExpirationTimestampMs) || Date.now() + 600000 };
    if (own) spotify.own = entry; else spotify.guest = entry;
    spotify.clientId = auth.clientId;
    return entry.token;
  }
  async function clientToken() {
    if (fresh(spotify.client)) return spotify.client.token;
    const answer = JSON.parse((await get('https://clienttoken.spotify.com/v1/clienttoken', { method: 'POST', headers: { 'content-type': 'application/json', accept: 'application/json' },
      body: JSON.stringify({ client_data: { client_version: spotify.version, client_id: spotify.clientId, js_sdk_data: { device_brand: 'unknown', device_model: 'unknown', os: 'windows', os_version: 'NT 10.0', device_id: crypto.randomUUID().replaceAll('-', ''), device_type: 'computer' } } }) }, 1024 * 1024)).text);
    if (answer.response_type !== 'RESPONSE_GRANTED_TOKEN_RESPONSE' || typeof answer.granted_token?.token !== 'string') throw Error('Unavailable');
    spotify.client = { token: answer.granted_token.token, expires: Date.now() + Math.min(86400, Number(answer.granted_token.refresh_after_seconds) || 3600) * 1000 };
    return spotify.client.token;
  }
  // The hash of a query is read out of the web player's script as text; that script is never run.
  async function hash(name) {
    spotify.hashes ||= {};
    if (/^[a-f0-9]{64}$/.test(spotify.hashes[name] || '')) return spotify.hashes[name];
    const pattern = new RegExp('"' + name + '","query","([a-f0-9]{64})"');
    const main = (await get(spotify.script, {}, 16 * 1024 * 1024, 20000)).text;
    let found = main.match(pattern)?.[1];
    const files = scriptCandidates(main);
    for (let at = 0; !found && at < files.length; at += 5) {
      const texts = await Promise.all(files.slice(at, at + 5).map(file => get('https://open.spotifycdn.com/cdn/build/web-player/' + file, {}, 16 * 1024 * 1024, 20000).then(answer => answer.text, () => '')));
      for (const text of texts) { found = text.match(pattern)?.[1]; if (found) break; }
    }
    if (!found) throw Error('Unavailable');
    return (spotify.hashes[name] = found);
  }
  async function query(name, variables, own) {
    const token = await spotifyToken(own), client = await clientToken();
    const params = new URLSearchParams({ operationName: name, variables: JSON.stringify(variables), extensions: JSON.stringify({ persistedQuery: { version: 1, sha256Hash: await hash(name) } }) });
    return JSON.parse((await get('https://api-partner.spotify.com/pathfinder/v1/query?' + params, { method: 'POST', headers: { authorization: 'Bearer ' + token, 'client-token': client, 'spotify-app-version': spotify.version, 'content-type': 'application/json;charset=UTF-8', accept: 'application/json', 'app-platform': 'WebPlayer' } }, 4 * 1024 * 1024)).text);
  }
  async function spotifyCanvas(song) {
    if (!/^[A-Za-z0-9_-]{20,2048}$/.test(cookie)) return '';
    // Checked first: with a cookie that no longer signs in, nothing about the song is asked at all.
    await spotifyToken(true);
    const term = [song.artists?.[0] || '', song.title].join(' ').trim().slice(0, 120);
    const result = await query('searchDesktop', { searchTerm: term, offset: 0, limit: 10, numberOfTopResults: 5, includeAudiobooks: false, includePreReleases: false, includeArtistHasConcertsField: false, includeLocalConcertsField: false, includeAuthors: false }, false);
    const track = spotifyTracks(result).find(candidate => sameSong(candidate, song));
    if (!track) return '';
    const answer = await query('canvas', { uri: track.uri, trackUri: track.uri }, true);
    return canvasAddress(answer?.data?.trackUnion?.canvas?.url);
  }

  const apple = (state.apple ||= {});
  async function applePlayerToken() {
    if (fresh(apple, 3600000)) return apple.token;
    // The player's front page has moved before; a redirect is never followed, the next known address is tried.
    let page = '';
    for (const path of ['/us/new', '/us/browse', '/us/home']) {
      page = await get('https://music.apple.com' + path, {}, 4 * 1024 * 1024).then(answer => answer.text, () => '');
      if (page) break;
    }
    for (const path of [...new Set([...page.matchAll(/(?:src|href)="(\/assets\/index[^"]{1,80}\.js)"/g)].map(match => match[1]))].slice(0, 4)) {
      const found = appleToken((await get('https://music.apple.com' + path, {}, 12 * 1024 * 1024, 20000)).text);
      if (found) { apple.token = found.token; apple.expires = found.expires * 1000; return found.token; }
    }
    throw Error('Unavailable');
  }
  async function appleMotion(song) {
    const term = [song.artists?.[0] || '', song.title].join(' ').trim().slice(0, 120), token = await applePlayerToken();
    const result = JSON.parse((await get('https://amp-api.music.apple.com/v1/catalog/us/search?' + new URLSearchParams({ term, types: 'songs', limit: '10', 'include[songs]': 'albums', 'extend[albums]': 'editorialVideo' }),
      { headers: { authorization: 'Bearer ' + token, origin: 'https://music.apple.com' } }, 4 * 1024 * 1024).catch(error => { if (error?.status === 401 || error?.status === 403) apple.token = ''; throw error; })).text);
    const master = appleArtwork(result, song);
    if (!master) return '';
    const variant = lightestVariant((await get(master, {}, 512 * 1024)).text, master);
    if (!variant || new URL(variant).hostname !== 'mvod.itunes.apple.com') return '';
    return wholeFile((await get(variant, {}, 512 * 1024)).text, variant);
  }

  // Both are asked at once; the answer lists what was found, Spotify's first. failed: a source could not be asked
  // (no connection, a change on their side), so "nothing found" must not be remembered for this song.
  return async function lookup(song) {
    const found = [], notes = { failed: false, signedOut: false };
    const [canvas, motion] = await Promise.all([
      spotifyCanvas(song).catch(error => { if (error?.signedOut) notes.signedOut = true; else notes.failed = true; return ''; }),
      appleMotion(song).catch(() => { notes.failed = true; return ''; }),
    ]);
    if (canvas) found.push({ kind: 'spotify', url: canvas });
    if (motion) found.push({ kind: 'apple', url: motion });
    return { found, ...notes };
  };
}

if (import.meta.main) {
  let state = {};
  try {
    // The sign-in cookie and the tokens kept between songs arrive in the environment, never on the command line.
    try { state = JSON.parse(Deno.env.get('DEVILOAD_CANVAS_STATE') || '{}') || {}; } catch { state = {}; }
    const asked = JSON.parse(Deno.env.get('DEVILOAD_CANVAS_QUERY') || '{}');
    const song = { title: String(asked.title || '').slice(0, 300), artists: (Array.isArray(asked.artists) ? asked.artists : []).map(name => String(name).slice(0, 150)).slice(0, 10), duration: Number(asked.duration) || 0 };
    const result = await createLookup({ state, cookie: Deno.env.get('DEVILOAD_SPOTIFY_SESSION') || '' })(song);
    console.log(JSON.stringify({ ...result, state: JSON.stringify(state) }));
  } catch {
    console.log(JSON.stringify({ found: [], failed: true, signedOut: false, state: JSON.stringify(state) }));
  }
}

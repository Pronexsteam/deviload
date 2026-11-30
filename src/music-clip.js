import { isLocalMusicId } from "./music-track-id.js";
import { markDecorative } from "./music-motion.js";

const plain = value =>
  String(value || "")
    .normalize("NFKC")
    .toLocaleLowerCase()
    .replace(/\([^)]*\)|\[[^\]]*\]/g, " ")
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim();
const compact = value => plain(value).replace(/ /g, "");
const phrase = words => new RegExp("(?<![\p{L}\p{N}])(" + words.join("|") + ")(?![\p{L}\p{N}])", "iu");
// Uploads that are never the song's video, whoever posts them.
const NOT_VIDEO = phrase([
  "lyrics?",
  "letras?",
  "paroles",
  "testo",
  "\u043f\u0435\u0440\u0435\u0432\u043e\u0434",
  "\u0442\u0435\u043a\u0441\u0442",
  "karaoke",
  "instrumental",
  "reaction",
  "tutorial",
  "lesson",
  "slowed",
  "sped up",
  "speed up",
  "nightcore",
  "8d",
  "fan ?made",
  "remix",
  "mashup",
  "parody",
  "ai cover",
  "official audio",
  "audio only",
  "audio oficial",
  "bass ?boosted",
  "boosted",
  "reverb",
  "daycore",
  "1 hour",
  "10 hours",
  "loop",
  "\d+ ?hz",
]);
// Another performance of the song: fine only when the song is that performance itself.
const OTHER_TAKE = phrase([
  "cover",
  "acoustic",
  "unplugged",
  "live",
  "en vivo",
  "ao vivo",
  "concert",
  "session",
]);
// The picture follows the song's own clock, so the video must be the same recording: an end card may add a
// little, but a much longer video has an intro or another edit and would run out of step.
const LONGER_BY = 20,
  SHORTER_BY = 5,
  QUALITY_KEY = "deviload-music-clip-quality",
  USED_KEY = "deviload-music-clip-used";
const FOUND_KEY = "deviload-music-clip-ids",
  FOUND_LIMIT = 300,
  CLIP_ID = /^[A-Za-z0-9_-]{11}$/;
// On a slow link the picture starts at this height and gives way to the chosen one once that has loaded.
export const CLIP_QUICK = 360;
// Megabits a second a height needs to start without a wait: about twice what its stream carries.
const needs = height => (height >= 1080 ? 6 : height >= 720 ? 3 : 1.5);
// The height a video opens at. speed: the link's measured bytes a second, 0 while it is not known yet. buffered:
// the chosen height is already open for this song, so starting lower would gain nothing.
export function clipOpeningHeight(wanted, { speed = 0, buffered = false } = {}) {
  if (buffered || !(wanted > CLIP_QUICK) || !(speed > 0)) return wanted;
  return (speed * 8) / 1e6 < needs(wanted) ? CLIP_QUICK : wanted;
}
// How long the steps of showing a video took, newest last: the id lookup, the stream's opening (with the engine's
// own steps), the file's head, the first frame at the song's moment, the picture on screen. For the console
// (globalThis.__clipTimings) and for whoever wants to show it; nothing here names a song.
const TIMINGS = 20;
const timings = (globalThis.__clipTimings ??= []);
// A song's video is opened ahead only once the song has played this long, so skipping through songs opens none.
const PREOPEN_DELAY = 1200,
  RECENT_WATCH = 30 * 60000;
const channelOf = name =>
  compact(name)
    .replace(/(vevo|official|oficial|officiel|music|tv|channel)$/, "")
    .replace(/^official/, "");
const secondsIn = text => {
  const m = String(text || "").match(/(?:^|\D)(?:(\d+):)?(\d{1,2}):(\d{2})(?:\D|$)/);
  return m ? Number(m[1] || 0) * 3600 + Number(m[2]) * 60 + Number(m[3]) : 0;
};

// The song's music video from a video search: the artist's own upload of exactly this song, or none at all.
export function pickClip(song, items) {
  const title = compact(song?.title),
    artists = (song?.artists || []).map(compact).filter(Boolean),
    songWords = String(song?.title || "");
  if (!title || !artists.length) return null;
  const length = Number(song?.duration) || 0;
  const marked = (pattern, text) => pattern.test(text) && !pattern.test(songWords);
  return (
    items.find(item => {
      if (!item?.id || item.kind !== "song") return false;
      const words = String(item.title || "");
      if (marked(NOT_VIDEO, words) || marked(OTHER_TAKE, words)) return false;
      const channels = [
        ...(item.artists || []),
        String(item.subtitle || "").split(/\s+[\u2022\u00b7|-]\s+/)[0],
      ]
        .map(channelOf)
        .filter(Boolean);
      if (!channels.some(channel => artists.includes(channel))) return false;
      let core = compact(words);
      for (const name of [...artists, ...channels]) core = core.split(name).join("");
      if (
        core.replace(
          /^(official|musicvideo|video)+|(officialmusicvideo|officialvideo|musicvideo|video|official|hd|4k)+$/g,
          "",
        ) !== title
      )
        return false;
      const seconds = Number(item.duration) || secondsIn(item.subtitle);
      return !length || !seconds || (seconds - length <= LONGER_BY && length - seconds <= SHORTER_BY);
    }) || null
  );
}

// Plays the song's music video, muted, and keeps it in step with the audio.
export function createMusicClip({
  invoke,
  language,
  getLatency = () => 0,
  getItem = () => null,
  getHost,
  isVisible,
  getAudio,
  audios = [],
  onState = () => {},
  onBuffering = () => {},
  storage = globalThis.localStorage,
  // Seconds from the song's clock to this video's: a video with a longer intro runs later than the song.
  getOffset = () => 0,
  // The video chosen for the song, so its own timing can be measured.
  onClip = () => {},
  // Which place shows this video. Each has its own stream in the engine ("clip" beside the player, "mini" in the
  // mini player), so one never ends another's.
  slot = "clip",
  // Each video shown, with how long its steps took (see timings above).
  onTiming = () => {},
}) {
  let enabled = false,
    quality = 720;
  // When videos were last watched. Songs get their video opened ahead only within half an hour of that: each
  // opening is a request to YouTube, and asking for every song of a long evening invites its limits.
  let watchedAt = 0;
  try {
    quality = Number(storage?.getItem(QUALITY_KEY)) || 720;
    watchedAt = Number(storage?.getItem(USED_KEY)) || 0;
  } catch {}
  const recent = () => enabled || (watchedAt > 0 && Date.now() - watchedAt < RECENT_WATCH);
  const watched = () => {
    watchedAt = Date.now();
    try {
      storage?.setItem(USED_KEY, String(watchedAt));
    } catch {}
  };
  // Someone who watched music videos lately gets the engine's video session ready shortly after start.
  if (recent()) setTimeout(() => invoke("music_clip_stream", { id: null, warm: true }).catch(() => {}), 5000);
  let track = null,
    clipId = "",
    key = "",
    serial = 0,
    video = null,
    ready = false,
    loading = false,
    settled = "",
    retried = "";
  let offer = { height: 0, heights: [] },
    jumpAt = 0,
    cost = 0.6,
    shown = false,
    warmTimer = 0,
    warmAt = -Infinity,
    warmFor = "";
  // The engine streams this place holds. The second of the pair carries the chosen height while a quick low
  // picture still plays from the first; whichever shows the picture is the active one.
  const slots = [slot, slot + "-b"],
    held = new Set();
  let active = 0,
    reserved = false,
    // The link's measured speed, as the engine last reported it.
    speed = 0,
    // The video already opened at the chosen height: before its song was watched, or for the song after this one.
    preopened = null,
    aheadFor = null,
    // The quick low picture on screen while the chosen height loads beside it.
    rising = null,
    upgrades = 0,
    timing = null;
  const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
  const since = from => Math.round(performance.now() - from);
  // The moment of the song the picture has to show now.
  const position = id => {
    const audio = getAudio?.();
    return Math.max(
      0,
      (Number(audio?.currentTime) || 0) - (Number(getLatency()) || 0) + (Number(getOffset(id)) || 0),
    );
  };
  const note = result => {
    if (Number(result?.speed) > 0) speed = Number(result.speed);
  };
  function record(entry) {
    const { started, ...steps } = entry;
    timings.push({ at: Date.now(), slot, ...steps });
    while (timings.length > TIMINGS) timings.shift();
    console.debug?.("[clip timing]", JSON.stringify(timings.at(-1)));
    onTiming(timings.at(-1));
  }
  // Waiting for picture that should be moving: the stage shows its buffering ring meanwhile. Not while a quick
  // picture plays and a sharper one loads behind it.
  let buffering = false;
  function pulse() {
    const audio = getAudio(),
      busy =
        enabled &&
        (loading ||
          (!!video && !rising && (!shown || (!audio?.paused && (video.seeking || video.readyState < 3)))));
    if (busy !== buffering) {
      buffering = busy;
      onBuffering(busy);
    }
  }
  const report = state => {
    if (state.missing || state.failed) dropOutgoing();
    onState({ ...state, quality, offer });
    pulse();
  };
  const found = new Map();
  // The music engine streams the video like the audio; the video player's source is the reserve. Once the
  // engine's stream of this video broke, the retry goes straight to the reserve: the engine would only hand
  // back the same stream, which YouTube had just stopped (it does while it checks a session's token).
  // The engine opens the stream at the song's moment (at), so the first frame it delivers is the one to show.
  async function source(id, token, height, name) {
    if (retried !== key)
      try {
        const result = await invoke("music_clip_stream", { id, height, at: position(id), slot: name });
        if (result?.url) {
          held.add(name);
          note(result);
          return { ...result, engine: true };
        }
      } catch {}
    if (token !== serial) return null;
    // The picture only: the clip plays muted, and YouTube serves the silent format for label videos too.
    const reserve = () => invoke("cinema_stream", { id, quality: height, silent: true, lane: slot });
    const result = await reserve().catch(async () => {
      await pause(1500);
      return token === serial ? reserve() : null;
    });
    if (result) reserved = true;
    return result && { url: result.url, height: result.height, heights: result.qualities };
  }
  function stopSlot(name) {
    if (held.delete(name)) invoke("music_clip_stream", { id: null, slot: name }).catch(() => {});
  }
  function stop() {
    preopened = null;
    for (const name of [...held]) stopSlot(name);
    if (reserved) {
      reserved = false;
      invoke("cinema_cancel", { lane: slot }).catch(() => {});
    }
  }
  // The picture being replaced either fades to the cover (another song) or holds its last frame until the
  // new one is in place (another quality of the same video).
  let outgoing = null;
  function release(node) {
    node.pause();
    node.removeAttribute("src");
    node.load();
    node.remove();
  }
  function dropOutgoing() {
    if (outgoing) {
      release(outgoing);
      outgoing = null;
    }
  }
  function handOver() {
    if (!outgoing) return;
    const old = outgoing,
      from = rising;
    outgoing = null;
    rising = null;
    old.classList.add("is-leaving");
    // The quick picture fades out of what it already holds; its stream is no longer needed.
    if (from) stopSlot(from.slot);
    setTimeout(() => release(old), 700);
  }
  // The sharper picture did not come: the quick one on screen simply stays.
  function settleBack() {
    const from = rising,
      failed = video;
    rising = null;
    video = outgoing;
    outgoing = null;
    if (failed) release(failed);
    stopSlot(slots[active]);
    active = slots.indexOf(from.slot);
    offer = from.offer;
    ready = shown = true;
    jumpAt = 0;
    report({ enabled, ready: true, loading: false });
  }
  function clear(mode) {
    ready = false;
    loading = false;
    jumpAt = 0;
    shown = false;
    timing = null;
    if (rising) {
      // A sharper picture was still loading beside the one on screen: it is dropped, and the one on screen
      // leaves the way any picture does.
      const from = rising;
      rising = null;
      if (video) release(video);
      video = outgoing;
      outgoing = null;
      stopSlot(slots[active]);
      active = slots.indexOf(from.slot);
    }
    if (video) {
      const node = video;
      video = null;
      dropOutgoing();
      if (mode && enabled && node.classList.contains("is-ready")) {
        node.pause();
        outgoing = node;
        if (mode === "fade") handOver();
      } else release(node);
    } else if (!mode) dropOutgoing();
    report({ enabled, ready: false, loading: false });
  }
  // Fill the stage when the shapes are close; otherwise show the whole picture.
  function fit() {
    const host = getHost(),
      shape = video?.videoWidth / video?.videoHeight,
      room = host?.clientWidth / host?.clientHeight;
    if (shape > 0 && room > 0)
      video.style.objectFit = Math.abs(Math.log(shape / room)) < 0.3 ? "cover" : "contain";
  }
  addEventListener("resize", () => {
    if (video && ready) fit();
  });
  // A jump lands a little ahead of the song, by about as long as the last jump took to load.
  const loaded = (node, at) => {
    for (let i = 0; i < node.buffered.length; i++)
      if (node.buffered.start(i) <= at && at < node.buffered.end(i) - 1) return true;
    return false;
  };
  const lead = rate => Math.min(3, Math.max(0.25, cost)) * rate;
  function jump(to) {
    jumpAt = performance.now();
    video.currentTime = Math.max(0, Math.min(to, (video.duration || to) - 0.05));
  }
  function align(force = false) {
    try {
      follow(force);
    } finally {
      pulse();
    }
  }
  function follow(force) {
    // A lookup that could not start (hidden stage, no track yet) starts once the video has somewhere to show.
    if (enabled && !video && !loading && key && settled !== key && isVisible()) {
      update(track);
      return;
    }
    const audio = getAudio();
    // The quick picture keeps playing with the song while the sharper one loads; it is on screen for a moment only,
    // so it is not steered any finer than that.
    if (rising && outgoing) {
      if (!audio || audio.paused || !isVisible() || document.hidden) {
        if (!outgoing.paused) outgoing.pause();
      } else if (outgoing.paused) outgoing.play().catch(() => {});
    }
    if (!video || !ready || !audio) return;
    const host = getHost();
    if (!host.contains(video)) host.append(video);
    if (!isVisible() || document.hidden) {
      if (!video.paused) video.pause();
      return;
    }
    // The picture shows at once while sound reaches the speakers later, so it follows what is heard.
    const heard = Math.max(0, audio.currentTime - getLatency() + (Number(getOffset(clipId)) || 0));
    const rate = audio.playbackRate || 1,
      target = Math.min(heard, Math.max(0, (video.duration || heard) - 0.05)),
      drift = video.currentTime - target;
    // While the picture loads after a jump it is left alone; jumping again would only restart the load.
    if (!force && (video.seeking || (jumpAt && video.readyState < 3))) return;
    // The cover stays until the picture is actually there and in step, so no frozen frame shows while it loads.
    if (!shown && !force && video.readyState >= 3 && Math.abs(drift) < 0.35) {
      shown = true;
      video.classList.add("is-ready");
      handOver();
      report({ enabled, ready: true, loading: false });
      if (timing) {
        const entry = { ...timing, shown: since(timing.started) };
        timing = null;
        record(entry);
        // A quick low picture is on screen: the chosen height now loads beside it.
        if (entry.quick) upgrade(serial);
      }
    }
    if (audio.paused) {
      if (!video.paused) video.pause();
      if (force) jump(target);
      return;
    }
    if (force || drift < -0.6 || drift > 4) {
      jump(target + (loaded(video, target) ? 0 : lead(rate)));
      return;
    }
    // Slightly ahead: the picture waits for the song. Close: it runs a touch faster or slower until they meet.
    if (drift > 0.6) {
      if (!video.paused) video.pause();
      return;
    }
    video.playbackRate = Math.abs(drift) > 0.06 ? rate * (drift > 0 ? 0.95 : 1.05) : rate;
    if (video.paused) video.play().catch(() => {});
  }
  // Found videos are shared with the mini player's window and kept across restarts; misses stay in this window only.
  const shared = () => {
    try {
      const value = JSON.parse(storage?.getItem(FOUND_KEY) || "{}");
      return value && typeof value === "object" && !Array.isArray(value) ? value : {};
    } catch {
      return {};
    }
  };
  function remember(song, id) {
    if (!CLIP_ID.test(id || "")) return;
    try {
      const map = shared();
      delete map[song];
      map[song] = id;
      const keys = Object.keys(map);
      for (const key of keys.slice(0, Math.max(0, keys.length - FOUND_LIMIT))) delete map[key];
      storage?.setItem(FOUND_KEY, JSON.stringify(map));
    } catch {}
  }
  async function lookup(item) {
    if (found.has(item.id)) return found.get(item.id);
    const known = shared()[item.id];
    if (CLIP_ID.test(known || "")) {
      found.set(item.id, known);
      return known;
    }
    // YouTube Music itself paired the song with its official video (see counterpart_video in music.rs): no search.
    if (CLIP_ID.test(item.video || "")) {
      found.set(item.id, item.video);
      remember(item.id, item.video);
      return item.video;
    }
    const query = [item.artists?.[0] || "", item.title].join(" ").trim();
    const result = await invoke("music_catalog", {
      kind: "search",
      value: query,
      filter: "videos",
      language: language(),
    });
    const id =
      pickClip(
        item,
        (result?.sections || []).flatMap(section => section.items || []),
      )?.id || null;
    found.set(item.id, id);
    if (found.size > 100) found.delete(found.keys().next().value);
    remember(item.id, id);
    return id;
  }
  // The video of a song not being watched yet is opened in the engine ahead of the click: found, its stream
  // looked up and the stretch at the song's moment fetched, and then nothing more until someone watches.
  function preopen(item, delay) {
    if (enabled || !item?.id || isLocalMusicId(item.id)) return;
    // At a song's start once per song; under a resting pointer again, so the stream moves to where the song is now.
    if (delay ? warmFor === item.id : Date.now() - warmAt < 2000) return;
    clearTimeout(warmTimer);
    const run = () => {
      warmFor = item.id;
      warmAt = Date.now();
      lookup(item)
        .then(id => {
          if (!id || enabled || warmFor !== item.id) return;
          const height = quality;
          return invoke("music_clip_stream", {
            id,
            height,
            at: position(id),
            slot: slots[active],
            warm: true,
          }).then(result => {
            if (!result?.url) return;
            note(result);
            // A newer song took over meanwhile: its own opening replaces this one in the engine.
            if (warmFor !== item.id) return;
            held.add(slots[active]);
            preopened = { id, height };
          });
        })
        .catch(() => {});
    };
    if (delay) warmTimer = setTimeout(run, delay);
    else run();
  }
  function mount(stream, steps) {
    offer = {
      height: Number(stream.height) || 0,
      heights: (stream.heights || []).map(Number).filter(Boolean),
    };
    timing = steps;
    const node = markDecorative(document.createElement("video"));
    node.className = "music-clip-video";
    node.muted = true;
    node.playsInline = true;
    node.preload = "auto";
    node.setAttribute("aria-hidden", "true");
    // Straight to the song's moment as soon as the file's index is read: the stream was opened there, so the
    // first frame loaded is already the one to show, not the video's opening shot.
    let aimed = false;
    node.addEventListener("loadedmetadata", () => {
      if (video !== node) return;
      if (timing === steps) steps.metadata = since(steps.started);
      const audio = getAudio(),
        target = position(clipId);
      if (!(target > 1) || !audio) return;
      aimed = true;
      jumpAt = performance.now();
      const to = target + (audio.paused ? 0 : lead(audio.playbackRate || 1));
      node.currentTime = Math.max(0, Math.min(to, (node.duration || to) - 0.05));
    });
    node.addEventListener("loadeddata", () => {
      if (video !== node) return;
      if (timing === steps) steps.frame = since(steps.started);
      ready = true;
      fit();
      align(!aimed);
    });
    for (const name of ["waiting", "playing", "seeking"])
      node.addEventListener(name, () => {
        if (video === node) pulse();
      });
    node.addEventListener("canplay", () => {
      if (video !== node || !jumpAt) return;
      cost = cost * 0.5 + (performance.now() - jumpAt) / 2000;
      jumpAt = 0;
      align();
    });
    // A broken stream is tried once more before the stage says so; the video itself is still the right one.
    node.addEventListener("error", () => {
      if (video !== node) return;
      if (rising) {
        settleBack();
        return;
      }
      stop();
      clear();
      if (retried !== key) {
        retried = key;
        settled = "";
        update(track);
        return;
      }
      settled = key;
      report({ enabled, ready: false, loading: false, failed: true });
    });
    video = node;
    node.src = stream.url;
    getHost().append(node);
  }
  // The quick low picture is on screen: the chosen height opens on the pair's other stream at the song's moment
  // and takes the picture over once it is in step, the same way another quality does.
  async function upgrade(token) {
    const id = clipId,
      name = slots[1 - active],
      run = ++upgrades;
    let stream = null;
    try {
      stream = await invoke("music_clip_stream", { id, height: quality, at: position(id), slot: name });
    } catch {}
    if (stream?.url) {
      held.add(name);
      note(stream);
    }
    // Nothing taller came, or the song, the quality or the switch changed meanwhile: the quick picture stays.
    if (token !== serial || !enabled || !video || rising || !(Number(stream?.height) > offer.height)) {
      // The stream just opened is let go, unless a newer attempt already took its place.
      if (stream?.url && run === upgrades) stopSlot(name);
      return;
    }
    dropOutgoing();
    rising = { slot: slots[active], offer };
    outgoing = video;
    video = null;
    ready = shown = false;
    jumpAt = 0;
    active = 1 - active;
    mount(stream, {
      started: performance.now(),
      route: "engine",
      upgrade: true,
      height: Number(stream.height),
    });
    pulse();
  }
  async function update(item) {
    track = item;
    const next = item?.id || "";
    if (next !== key) {
      key = next;
      serial++;
      clear("fade");
    }
    if (!enabled || !item || isLocalMusicId(item.id)) {
      serial++;
      clear();
      if (enabled || item?.id !== warmFor) stop();
      if (recent() && item) preopen(item, PREOPEN_DELAY);
      return;
    }
    if (video) {
      align();
      return;
    }
    if (loading || !isVisible()) return;
    const token = ++serial;
    loading = true;
    report({ enabled, ready: false, loading: true });
    const steps = { started: performance.now() };
    try {
      const id = await lookup(item);
      if (token !== serial) return;
      if (!id) {
        settled = key;
        loading = false;
        report({ enabled, ready: false, loading: false, missing: true });
        return;
      }
      steps.lookup = since(steps.started);
      clipId = id;
      onClip(id);
      // On a slow link the picture starts low and the chosen height follows, unless that one is already open.
      const ahead = [preopened, aheadFor].some(known => known?.id === id && known.height === quality);
      const first = clipOpeningHeight(quality, { speed, buffered: ahead });
      const stream = await source(id, token, first, slots[active]);
      if (token !== serial || !enabled || !stream) return;
      Object.assign(steps, {
        open: since(steps.started),
        route: stream.engine ? "engine" : "reserve",
        height: Number(stream.height) || 0,
        ...(stream.engine
          ? {
              client: stream.client,
              reused: !!stream.reused,
              buffered: !!stream.buffered,
              engine: stream.timing,
            }
          : {}),
        quick: !!stream.engine && first < quality,
      });
      settled = key;
      loading = false;
      mount(stream, steps);
    } catch {
      if (token === serial) {
        settled = key;
        loading = false;
        report({ enabled, ready: false, loading: false, missing: true });
      }
    }
  }
  for (const audio of audios)
    for (const name of ["play", "pause", "seeked", "ratechange", "timeupdate"])
      audio.addEventListener(name, event => {
        if (event.target === getAudio()) align(name === "seeked");
      });
  document.addEventListener("visibilitychange", () => align());
  return {
    get enabled() {
      return enabled;
    },
    update,
    align,
    toggle() {
      enabled = !enabled;
      watched();
      if (!enabled) {
        serial++;
        clear();
        stop();
      } else {
        settled = "";
        update(getItem() || track);
      }
      report({ enabled, ready, loading });
    },
    // The song's video id, for Canvas: found once and shared with the clip.
    find(item) {
      return item?.id && !isLocalMusicId(item.id) ? lookup(item) : Promise.resolve(null);
    },
    // A hand on the switch: find the video and have the engine open it at the song's moment, so a click shows it
    // at once. Only the opening is fetched until someone watches.
    prepare(item = getItem()) {
      preopen(item, 0);
    },
    // The song after this one, while a video is being watched: its video is opened beside the current one, so the
    // picture is there as the song begins. One song ahead at most; a new choice replaces the old.
    prepareNext(item) {
      if (!enabled || !item?.id || isLocalMusicId(item.id) || item.id === key) return;
      const height = quality;
      lookup(item)
        .then(id => {
          if (!id || !enabled || (aheadFor?.id === id && aheadFor.height === height)) return;
          return invoke("music_clip_stream", { id, height, at: 0, slot, ahead: true }).then(() => {
            aheadFor = { id, height };
          });
        })
        .catch(() => {});
    },
    // The last videos shown and how long each step took.
    timings: () => timings.filter(entry => entry.slot === slot),
    // Another quality reloads the same video at the song's position.
    setQuality(height) {
      if (!Number.isFinite(height) || height === quality) return;
      quality = height;
      try {
        storage?.setItem(QUALITY_KEY, String(height));
      } catch {}
      if (enabled && track) {
        serial++;
        clear("hold");
        stop();
        settled = "";
        retried = "";
        update(track);
      }
    },
  };
}

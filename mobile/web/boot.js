// Devil Music on iPhone: the replacement for src/main.js. It starts only the music page, the way main.js does,
// with a native layer that implements a subset of the desktop commands. Every other command the shared music
// code can ask for is answered here with whatever its caller already treats as "not available", so nothing
// on the page breaks; the controls for those features are hidden by mobile.css.
import "./ui-motion.js";
import { keepPresses } from "./press-capture.js";
import { createMusic } from "./devil-music.js";
import { initializeMusic } from "./music-profile-startup.js";
import { applyTheme } from "./appearance.js";
import { LENS_KEY } from "./liquid-lens.js";
import { translateDom, setLanguage, onLanguageChange, language, languageNames } from "./i18n.js";
import { wirePhoneShell } from "./phone-shell.js";

const root = document.documentElement;
root.classList.add("is-phone", "music-only");
root.dataset.platform = "ios";

// Real glass bends the backdrop through SVG displacement maps; WebKit cannot draw it and an A12 could not
// afford it, so it stays off whatever a restored desktop profile says.
try {
  localStorage.setItem(LENS_KEY, "off");
  // Only Devil Music exists here.
  localStorage.setItem("deviload-app-mode", "music");
  // The tab bar replaces the library drawer, which a restored desktop profile may have left open.
  localStorage.setItem("deviload-music-library-panel", "closed");
} catch {
  /* Storage may be unavailable; the defaults are the same. */
}

// ---- native commands --------------------------------------------------------------------------------------
const core = window.__TAURI__?.core;
const nativeInvoke = typeof core?.invoke === "function" ? core.invoke.bind(core) : null;

// Implemented by the iPhone app with the desktop names and arguments.
const NATIVE = new Set([
  "music_catalog",
  "music_home_feed",
  "music_suggestions",
  "music_discovery",
  "music_lyrics",
  "music_word_lyrics",
  "music_translate_lyrics",
  "music_pinyin",
  "music_skip_segments",
  "music_ai_artists",
  "music_backup_save",
  "music_backup_list",
  "music_backup_read",
  "scrobble_status",
  "scrobble_connect_listenbrainz",
  "scrobble_lastfm_finish",
  "scrobble_disconnect",
  "scrobble_now_playing",
  "scrobble_listen",
  "music_prepare",
  "music_stream",
  "music_cancel_stream",
  "music_recovery_allowed",
  "music_loudness",
  "music_cache",
  "music_diagnostics",
  // Accounts: the sign-in opens in a window over the app, and the library sync reads YouTube Music and
  // Spotify directly (accounts.rs, youtube_library.rs, spotify_library.rs).
  "youtube_login_status",
  "spotify_account_status",
  "open_youtube",
  "youtube_sign_out",
  "spotify_sign_in",
  "spotify_sign_out",
  "music_youtube_liked",
  "music_import_youtube_account",
  "music_import_spotify_account",
  "music_import_spotify_playlist",
  // Offline music: songs saved on the phone, played without the internet (offline.rs).
  "music_downloaded",
  "music_offline_source",
  "mobile_offline_save",
  "mobile_offline_remove",
  "mobile_offline_list",
  "mobile_offline_status",
]);
// Used when the native app has them, answered here when it does not.
const OPTIONAL_NATIVE = new Set(["scrobble_lastfm_begin", "scrobble_open_help"]);

export const UNAVAILABLE_MESSAGE = "Unavailable on iPhone";
const unavailable = command => {
  const error = new Error(UNAVAILABLE_MESSAGE);
  error.command = command;
  error.code = "unavailable";
  return error;
};
const reject = command => Promise.reject(unavailable(command));
const value = result => () => result;
const nothing = value(null);

// iOS hands files over through the share sheet; it needs the tap that asked for it, which these callers
// still have when they get here.
async function shareFile(command, name, type, parts) {
  const file = new File(parts, name, { type });
  if (typeof navigator.share !== "function" || !navigator.canShare?.({ files: [file] }))
    throw unavailable(command);
  try {
    await navigator.share({ files: [file] });
    return true;
  } catch (error) {
    // Closing the share sheet is not an error: the callers say nothing when they get false.
    if (error?.name === "AbortError") return false;
    throw unavailable(command);
  }
}
const bytes = base64 => Uint8Array.from(atob(String(base64 || "")), char => char.charCodeAt(0));
const withExtension = (name, extension) =>
  String(name || "Devil Music").replace(/\.[a-z0-9]{2,4}$/i, "") + "." + extension;

// The iOS document picker, answered the way the desktop read_music_import answers: [{ name, text }].
// Cancelling resolves an empty list, which the import dialog ignores.
function pickImportFiles() {
  return new Promise((resolve, reject) => {
    const input = document.createElement("input");
    input.type = "file";
    input.accept = ".json,.csv,application/json,text/csv";
    input.multiple = true;
    // Kept rendered: some WebKit versions ignore click() on a display:none file input.
    input.setAttribute("aria-hidden", "true");
    input.tabIndex = -1;
    input.style.cssText = "position:fixed;left:0;top:0;width:1px;height:1px;opacity:0;pointer-events:none";
    let settled = false;
    const finish = files => {
      if (settled) return;
      settled = true;
      input.remove();
      window.removeEventListener("blur", blurred);
      window.removeEventListener("focus", refocus);
      if (!files.length) return resolve([]);
      if (files.some(file => !/\.(json|csv)$/i.test(file.name)))
        return reject(new Error("Choose JSON or CSV files here."));
      if (files.reduce((sum, file) => sum + file.size, 0) > 50 * 1048576)
        return reject(new Error("Choose music exports up to 50 MB in total."));
      Promise.all(files.map(async file => ({ name: file.name, text: await file.text() }))).then(
        resolve,
        reject,
      );
    };
    // Older WebKit sends no cancel event: the page getting its focus back from the picker without a change
    // means cancel. Armed only once the picker has taken the focus, so a stray focus cannot end it early.
    const refocus = () => setTimeout(() => finish([...(input.files || [])]), 1000);
    const blurred = () => window.addEventListener("focus", refocus, { once: true });
    input.addEventListener("change", () => finish([...input.files]));
    input.addEventListener("cancel", () => finish([]));
    document.body.append(input);
    window.addEventListener("blur", blurred, { once: true });
    input.click();
  });
}

// What each command the iPhone app does not implement answers. `reject` makes it fail with
// "Unavailable on iPhone" where the caller shows errors for something the person asked for; a value is used
// where the caller asks on its own (status checks, background updates) and treats that value as "off".
const FALLBACKS = {
  // Desktop windows, tray and system integration.
  window_action: nothing,
  window_background: nothing, // ui-motion.js matches the native window to the theme; the web view fills it.
  set_music_controls: nothing, // WKWebView drives the lock screen through the Media Session API itself.
  other_audio_watch: nothing,
  music_presence: value(false), // Discord: "not configured in this build".
  music_mini_update: reject,
  music_mini_open: reject,
  lyrics_overlay_open: reject,
  lyrics_overlay_close: nothing,
  lyrics_overlay_action: nothing,
  lyrics_line_update: nothing,
  // Music videos and animated covers: no video engine on the phone, so the cover stays.
  music_clip_stream: nothing,
  cinema_stream: nothing,
  cinema_prepare: nothing,
  cinema_cancel: nothing,
  music_canvas_source: nothing,
  music_motion: nothing,
  music_beat_grid: nothing, // DJ mix falls back to crossfades without a beat grid.
  // Downloads and files on this device: none on the phone.
  music_downloaded: value([]),
  music_offline_source: nothing,
  reveal_download: reject,
  music_local_list: value({ items: [], total: 0, generation: 0, scanning: false, scanned: 0, failed: 0 }),
  music_local_choose: reject,
  music_local_scan: reject,
  music_local_exact: reject,
  music_local_equivalent: nothing,
  music_local_lyrics: nothing,
  // Song recognition. music_recognize also aligns lyrics in the background: null means "unknown recording",
  // which that code remembers, so it does not listen again for every song.
  music_recognize: nothing,
  music_recognize_file: reject,
  music_capture_output: reject,
  // Listening rooms, phone remote, control API, casting, lighting.
  music_room_create: reject,
  music_room_poll: reject,
  music_room_update: reject,
  music_room_stop: nothing,
  music_remote_start: reject,
  music_remote_update: nothing,
  music_remote_stop: nothing,
  music_control_api_status: reject, // The row keeps its "off" state.
  music_control_api_set: reject,
  music_cast_devices: value([]),
  music_cast_status: nothing,
  music_cast_start: reject,
  music_cast_load: reject,
  music_cast_control: nothing,
  music_lighting_start: nothing,
  music_lighting_set: value(false),
  music_lighting_stop: nothing,
  music_lighting_get_openrgb: nothing,
  music_lighting_choose_openrgb: nothing,
  open_music_import_help: reject,
  search_media: value({ hits: [], total: 0 }),
  // Files in and out through iOS.
  read_music_import: () => pickImportFiles(),
  export_music_profile: (command, args) =>
    shareFile(command, "devil-music-profile.json", "application/json", [String(args?.text ?? "")]),
  export_music_library: (command, args) => {
    const format = ["csv", "m3u", "json"].includes(args?.format) ? args.format : "json";
    const type = { csv: "text/csv", m3u: "audio/x-mpegurl", json: "application/json" }[format];
    return shareFile(command, `devil-music-library.${format}`, type, [String(args?.text ?? "")]);
  },
  save_lyric_card: (command, args) =>
    shareFile(command, withExtension(args?.name, "png"), "image/png", [bytes(args?.png)]),
  save_lyric_story: (command, args) => {
    const data = bytes(args?.video);
    const webm = data[0] === 0x1a && data[1] === 0x45 && data[2] === 0xdf && data[3] === 0xa3;
    return shareFile(
      command,
      withExtension(args?.name, webm ? "webm" : "mp4"),
      webm ? "video/webm" : "video/mp4",
      [data],
    );
  },
  copy_lyric_card: async (command, args) => {
    if (typeof ClipboardItem !== "function" || !navigator.clipboard?.write) throw unavailable(command);
    const blob = new Blob([bytes(args?.png)], { type: "image/png" });
    await navigator.clipboard.write([new ClipboardItem({ "image/png": blob })]);
    return null;
  },
  // Engine and diagnostics files of the desktop app.
  music_engine_update: reject,
  export_music_diagnostics: reject,
  // Last.fm sign-in goes through the browser on the desktop.
  scrobble_lastfm_begin: reject,
  scrobble_open_help: reject,
};

function fallback(command, args) {
  const answer = FALLBACKS[command];
  if (answer === undefined) {
    console.warn(`[Devil Music] "${command}" is not available on iPhone`);
    return reject(command);
  }
  try {
    return Promise.resolve(answer(command, args));
  } catch (error) {
    return Promise.reject(error);
  }
}
const missingCommand = error => /\bcommand\b.*\bnot found\b|unknown command|not allowed/i.test(String(error));

export function phoneInvoke(command, args, options) {
  // Tauri's own plugin calls are never filtered.
  if (typeof command === "string" && command.startsWith("plugin:"))
    return nativeInvoke ? nativeInvoke(command, args, options) : reject(command);
  if (NATIVE.has(command)) return nativeInvoke ? nativeInvoke(command, args, options) : reject(command);
  if (OPTIONAL_NATIVE.has(command) && nativeInvoke)
    return nativeInvoke(command, args, options).catch(error =>
      missingCommand(error) ? fallback(command, args) : Promise.reject(error),
    );
  return fallback(command, args);
}

// Shared code that reads window.__TAURI__.core.invoke directly gets the same answers.
if (core) {
  try {
    core.invoke = phoneInvoke;
  } catch {
    /* A frozen core keeps its own invoke; the music code is handed phoneInvoke below anyway. */
  }
}

// ---- the page ---------------------------------------------------------------------------------------------
keepPresses();
const $ = id => document.getElementById(id);
// One search field in the header, as on the desktop; mobile.css shows it on the Search tab.
document.querySelector(".workspace-breadcrumb").after($("music-search"));

// No theme menu: the phone follows the system's light or dark appearance (phone-init.js picked it before the
// first paint), and mobile.css paints both in the same flat look.
const lightScheme = matchMedia("(prefers-color-scheme: light)");
const followScheme = () => applyTheme(lightScheme.matches ? "glass-light" : "ambient", { persist: true });
followScheme();
lightScheme.addEventListener("change", followScheme);

// Interface language, from the header.
function syncLanguage() {
  const current = $("lang-current");
  if (current) current.textContent = language().toUpperCase();
  for (const option of document.querySelectorAll("[data-lang]"))
    option.setAttribute("aria-checked", String(option.dataset.lang === language()));
}
for (const option of document.querySelectorAll("[data-lang]")) {
  option.textContent = languageNames[option.dataset.lang];
  option.addEventListener("click", () => {
    option.closest("details").open = false;
    setLanguage(option.dataset.lang);
  });
}
onLanguageChange(syncLanguage);
syncLanguage();

const devilMusic = initializeMusic({
  createMusic,
  invoke: phoneInvoke,
  // Download buttons save songs on the phone for listening offline.
  onDownload: item => saveOffline(item),
});

// Offline music (offline.rs). The dock badge follows tasks shaped like the desktop downloader's.
let offlineJobId = 0;
const offlineJobs = new Map();
const publishOfflineJobs = () => devilMusic.downloads?.([...offlineJobs.values()]);
const patchOfflineJob = (id, patch) => {
  const job = offlineJobs.get(id);
  if (job) Object.assign(job, patch);
};
window.__TAURI__?.event?.listen("mobile-offline-progress", ({ payload }) => {
  const { id, received, total } = payload || {};
  patchOfflineJob(id, { status: "running", percent: total ? Math.floor((received / total) * 100) : 0 });
  publishOfflineJobs();
});
window.__TAURI__?.event?.listen("mobile-offline-done", ({ payload }) => {
  const { id, error } = payload || {};
  patchOfflineJob(id, error ? { status: "error", percent: 0, error } : { status: "done", percent: 100 });
  publishOfflineJobs();
});
async function saveOffline(item) {
  const songs = (Array.isArray(item) ? item : [item]).filter(song => song?.kind === "song" && /^[\w-]{11}$/.test(song.id));
  if (!songs.length) throw new Error("Invalid music request");
  const fresh = [];
  for (const song of songs) {
    const added = await phoneInvoke("mobile_offline_save", {
      id: song.id,
      title: song.title || "",
      artists: Array.isArray(song.artists) ? song.artists : [],
      artist: song.subtitle || "",
      album: song.album || "",
      artwork: song.image || "",
      duration: Number.isFinite(song.duration) ? song.duration : null,
    });
    if (added) fresh.push(song.id);
  }
  // Published after onDownload returns: the badge follows tasks newer than the ones it has already seen.
  setTimeout(() => {
    for (const id of fresh) {
      offlineJobs.delete(id);
      offlineJobs.set(id, { id: ++offlineJobId, url: `https://www.youtube.com/watch?v=${id}`, status: "queued", percent: 0, file: "" });
    }
    while (offlineJobs.size > 300) offlineJobs.delete(offlineJobs.keys().next().value);
    publishOfflineJobs();
  }, 0);
  return fresh.length;
}
$("music-tab").addEventListener("click", () => devilMusic.open(false));
devilMusic.open(true);
// Tab bar, mini player and full player (phone-shell.js).
wirePhoneShell();

// The library opens as a drawer over the page: a tap on the dimmed page beside it closes it.
const workspace = $("devil-music");
workspace.addEventListener("click", event => {
  if (event.target !== workspace || !workspace.classList.contains("library-panel-open")) return;
  document.querySelector(".music-library-panel-toggle")?.click();
});

translateDom();
document.title = "Devil Music";

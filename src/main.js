import "./ui-motion.js";
import { keepPresses } from "./press-capture.js";
import { wireAppMode } from "./app-mode.js";
import { orderDownloads, orderLibrary } from "./download-order.js";
import { createCinema } from "./cinema-player.js";
import { wireCinemaControls } from "./cinema-controls.js";
import { wireCinemaHome } from "./cinema-home.js";
import { CompletionScene } from "./completion-scene.js";
const completionScene = new CompletionScene();
import { MediaPulse } from "./media-pulse.js";
import { wireDownloadProfiles } from "./download-profiles.js";
import { wireQueueSelection } from "./queue-selection.js";
import { wireSettingsBackup } from "./settings-backup.js";
import { DevilMascot } from "./devil-mascot.js";
import { FireAnimation } from "./fire-animation.js";
import { wireTour } from "./tour.js";
import { createCutHome } from "./devil-cut.js";
import { pop, wireMotion } from "./motion.js";
import { hydrateMascots, mascotSpot, setPose } from "./mascot-spot.js";
import {
  labels,
  actions,
  counts,
  orbState,
  pollDelay,
  mediaPreview,
  visibleJobs,
  playlistSelection,
  diagnoseError,
  signInSite,
  isVideoJob,
  isAudioQuality,
  isLibraryAudio,
  inLibrary,
  mediaIdentity,
  isProcessing,
  hostCooldown,
} from "./view-model.js";
import {
  t,
  tn,
  errorText,
  translateMessage,
  translateDom,
  setLanguage,
  onLanguageChange,
  language,
  locale,
  languageNames,
} from "./i18n.js";
import { createEngineUpdater } from "./engine-update.js";
import {
  createAppUpdateScheduler,
  isAppUpdateDismissed,
  dismissAppUpdate,
  clearAppUpdateDismissal,
  updateDownloadProgress,
} from "./app-update-prompt.js";
import { createMusic } from "./devil-music.js";
import { initializeMusic } from "./music-profile-startup.js";
import { wireReleaseNotes } from "./app-release-notes.js";
import { wireSupporters } from "./supporters.js";
import { wireAppearance, applyTheme } from "./appearance.js";
import {
  playEclipseIntro,
  wireEclipseSky,
  wireBrandMarks,
  wireLivingSwitch,
  currentBass,
} from "./theme-eclipse.js";
import { createSkyClock } from "./eclipse-clock.js";
import { createEclipseLiving } from "./theme-eclipse-living.js";
import { wireEclipseCycle, wireEclipseRims } from "./theme-eclipse-cycle.js";
import { wireCustomTheme } from "./custom-theme.js";
import { downloadAuthView } from "./account-status.js";
import { wireGalleryDownloads } from "./gallery-download.js";
import { createLibraryCovers, wireLibraryCard } from "./library-card.js";
import { downloadMusic } from "./music-download.js";
import { wireDownloadDetails, inspectionKey, sourceEstimate } from "./download-options.js";
import { wireAppGlass } from "./app-glass.js";
import { readUiScale, applyUiScale, saveUiScale } from "./ui-scale.js";
import {
  lensSupported,
  lensEnabled,
  setLensEnabled,
  createLiquidLens,
  BLOCKS,
  DIALOGS,
  CONTROLS,
  wantsGlass,
} from "./liquid-lens.js";
// A press near the edge of a shrinking player button still counts (see press-capture.js).
keepPresses();

const $ = id => document.getElementById(id);
// The close button hides Deviload to the tray unless the person turned that off: downloads, watched channels
// and music keep going, and Quit in the tray menu ends the app.
const closesToTray = () => localStorage.getItem("deviload-tray") !== "false";
const invoke = window.__TAURI__?.core?.invoke;
const convertFileSrc = window.__TAURI__?.core?.convertFileSrc;
const heroOrb = new MediaPulse($("queue-orb"));
const brandMascot = new DevilMascot($("brand-scene"));
hydrateMascots();
const liveFire = new FireAnimation($("live-download"));
const taskOrbs = new Map();
const stateNames = {
  idle: "Ready to download",
  running: "Downloading",
  queued: "Tasks in the queue",
  done: "All done",
  error: "There are errors",
  interrupted: "Can be resumed",
  cancelling: "Stopping…",
  pausing: "Pausing…",
  paused: "The queue is paused",
};
const filters = {
  all: ["all-tab", "All tasks"],
  active: ["active-tab", "Current tasks"],
  scheduled: ["scheduled-tab", "Scheduled"],
  issues: ["issues-tab", "Problems"],
};
const pageTabs = {
  downloads: "downloads-tab",
  library: "library-tab",
  cinema: "cinema-tab",
  editor: "devilcut-tab",
  music: "music-tab",
};
const pageTitles = {
  downloads: "Downloads",
  library: "Devil Library",
  cinema: "Devil Cinema",
  editor: "Devil Cut",
  music: "Devil Music",
};
const devilMusic = initializeMusic({
  createMusic,
  invoke,
  onDownload: async item => {
    const count = await downloadMusic(invoke, item, {
      folder: $("folder").value.trim(),
      cookiesMode: $("cookies-mode").value,
      cookies: $("cookies").value.trim(),
      signedInPath,
      sponsorblock: $("sponsorblock").checked,
      archive: $("archive").checked,
      rateMbps: Number($("rate").value),
      folderRule: $("folder-rule").value,
      nameRule: $("name-rule").value,
      parallel: Number($("parallel").value),
      autoRetry: $("auto-retry").checked,
    });
    refresh().catch(error => message(errorText(error), true));
    return count;
  },
});
$("music-tab").addEventListener("click", () => navigate("music"));
let quality = "1080",
  currentFilter = "all",
  search = "",
  mediaFilter = "all",
  mediaSearch = "",
  jobs = [],
  currentAudioId = null;
let rateLimits = [];
let cinemaIds = [];
let cinemaPositions = {},
  libraryMeta = {};
// Tasks hidden while their Undo is on screen, each with the timer that removes it for real.
const REMOVE_DELAY = 6000;
const pendingRemovals = new Map();
const storeTimers = {};
function persistSection(section, value) {
  if (!invoke) return;
  clearTimeout(storeTimers[section]);
  storeTimers[section] = setTimeout(
    () => invoke("save_ui_store", { section, value }).catch(error => message(errorText(error), true)),
    section === "positions" ? 1500 : 150,
  );
}
// Earlier versions kept these in WebView storage; move them once.
async function loadStore() {
  const legacy = {
    library: "deviload-library-v1",
    projects: "deviload-studio-projects-v1",
    positions: "deviload-cinema-positions-v1",
  };
  const store = await invoke("ui_store");
  for (const [section, key] of Object.entries(legacy)) {
    let old = null;
    try {
      old = JSON.parse(localStorage.getItem(key) || "null");
    } catch {
      old = null;
    }
    if (!store[section] && old && typeof old === "object") {
      store[section] = old;
      await invoke("save_ui_store", { section, value: old });
    }
    try {
      localStorage.removeItem(key);
    } catch {
      /* storage unavailable */
    }
  }
  libraryMeta = store.library || {};
  $("proxy").value = store.network?.proxy || "";
  devilCut.setProjects(store.projects || {});
  cinemaPositions = store.positions || {};
  await downloadProfiles.load(store.downloadProfiles);
}
let folderPaths = {};
let missingComponents = null;
// The tray icon gets a small dot while downloading and when something failed.
let trayShown = "",
  trayArgs = ["", 0],
  trayMusic = "";
// The tray tooltip names the song playing when nothing is downloading.
document.addEventListener("deviload:now-playing", event => {
  trayMusic = String(event.detail || "").slice(0, 100);
  syncTray(...trayArgs);
});
function syncTray(state, running) {
  if (!invoke) return;
  trayArgs = [state, running];
  const look = running ? "working" : state === "error" ? "error" : "idle";
  const tooltip = running
    ? tn("Deviload · {count} download", "Deviload · {count} downloads", running)
    : look === "error"
      ? t("Deviload · a download failed")
      : trayMusic
        ? `Deviload · ♪ ${trayMusic}`
        : "Deviload";
  if (trayShown === look + tooltip) return;
  trayShown = look + tooltip;
  invoke("set_tray_state", { state: look, tooltip }).catch(() => {});
}
function processingLabel(job) {
  const stages = {
    merging: "Merging streams",
    remuxing: "Changing container",
    converting: "Converting media",
    saving: "Saving file",
  };
  return t(stages[job.stage] || "Processing the file");
}
function statusLabel(status) {
  return labels[status] ? t(labels[status]) : status;
}
function speedText(value) {
  return /^\d+(?:\.\d+)?$/.test(value || "") ? t("{speed} MB/s", { speed: value }) : value || "";
}
// How long a download still needs, as yt-dlp estimates it; nothing when it does not know.
function etaText(seconds) {
  const value = Math.round(Number(seconds) || 0);
  if (value <= 0) return "";
  if (value < 60) return t("{seconds} s left", { seconds: value });
  if (value < 3600) return t("{minutes} min left", { minutes: Math.round(value / 60) });
  return t("{hours} h {minutes} min left", {
    hours: Math.floor(value / 3600),
    minutes: Math.round((value % 3600) / 60),
  });
}
function bigSizeText(bytes) {
  return bytes >= 1073741824 ? t("{size} GB", { size: (bytes / 1073741824).toFixed(1) }) : sizeText(bytes);
}
function lengthText(seconds) {
  const whole = Math.round(seconds),
    hours = Math.floor(whole / 3600),
    minutes = Math.floor((whole % 3600) / 60),
    rest = String(whole % 60).padStart(2, "0");
  return hours ? `${hours}:${String(minutes).padStart(2, "0")}:${rest}` : `${minutes}:${rest}`;
}
// A live recording: how long it has been going, its limit and its size so far.
function recordingText(job) {
  if (job.stopRequested) return t("Saving the recording…");
  const elapsed = job.liveSince ? Math.max(0, Date.now() / 1000 - job.liveSince) : 0;
  return [
    t("Recording"),
    lengthText(elapsed) + (job.liveLimit ? " / " + lengthText(job.liveLimit) : ""),
    job.bytes > 0 ? bigSizeText(job.bytes) : "",
  ]
    .filter(Boolean)
    .join(" · ");
}
const recordingLimits = [0, 900, 1800, 3600, 7200, 10800, 14400, 21600, 43200, 86400];
function durationText(seconds) {
  return seconds < 3600
    ? t("{count} min", { count: seconds / 60 })
    : t("{count} h", { count: seconds / 3600 });
}
// The length a live stream is recorded for, picked before it starts.
function fillRecordLength() {
  const select = $("record-length"),
    value = select.value || "0";
  select.replaceChildren(
    new Option(t("Until stopped"), "0"),
    ...recordingLimits.slice(1).map(seconds => new Option(durationText(seconds), String(seconds))),
  );
  select.value = value;
}
function recordingLimitText(seconds) {
  if (!seconds) return t("No limit");
  return t("Limit: {time}", { time: durationText(seconds) });
}
function sizeText(bytes) {
  return bytes < 1048576
    ? t("{size} KB", { size: Math.max(1, Math.ceil(bytes / 1024)) })
    : t("{size} MB", { size: (bytes / 1048576).toFixed(1) });
}
function renderEngines() {
  if (missingComponents === null) return;
  $("engines").textContent = missingComponents.length
    ? t("Missing: {names}", { names: missingComponents.join(", ") })
    : t("Components ready");
}
// Whether the window itself is scrolled, kept from its scroll events: asking scrollTo to go to the top when it is
// already there still lays the whole page out in the middle of switching pages.
let windowScrolled = false;
addEventListener("scroll", () => (windowScrolled = scrollY > 0), { passive: true });
function navigate(page, focus = false) {
  // "Only Devil Music" keeps every route on the music page.
  if (document.documentElement.classList.contains("music-only")) page = "music";
  if (!pageTabs[page]) return;
  const entering = document.querySelector("main").dataset.page !== page;
  document.querySelector("main").dataset.page = page;
  // A class, not body:has(main[data-page]): a :has() on the body makes every text change restyle the page.
  document.body.classList.toggle("music-page", page === "music");
  setMusicFocus(page === "music");
  if (page === "music") devilMusic.open(entering);
  syncTitle();
  for (const [name, id] of Object.entries(pageTabs)) {
    const active = name === page;
    $(id).classList.toggle("active", active);
    if (active) $(id).setAttribute("aria-current", "page");
    else $(id).removeAttribute("aria-current");
  }
  if (windowScrolled) window.scrollTo({ top: 0, behavior: "instant" });
  if (focus)
    (page === "cinema" ? $("cinema-home-url") : page === "downloads" ? $("urls") : null)?.focus({
      preventScroll: true,
    });
}
function syncTitle() {
  document.title = "Deviload — " + t(pageTitles[document.querySelector("main").dataset.page] || "Downloads");
  $("workspace-title").textContent = t(
    pageTitles[document.querySelector("main").dataset.page] || "Downloads",
  );
  $("workspace-location").textContent = $("workspace-title").textContent;
}
function showDownloads(focus = false) {
  if (currentFilter === "all") navigate("downloads", focus);
  else {
    $("all-tab").click();
    if (focus) $("urls").focus({ preventScroll: true });
  }
}
let selectedFormat = null,
  inspectedAddress = "";
function clearSelectedFormat(clearAudio = true) {
  if (clearAudio) downloadDetails.clearStream();
  if (!selectedFormat) return;
  selectedFormat = null;
  document.querySelectorAll(".inspect-format").forEach(button => button.classList.remove("selected"));
  $("format-hint").textContent = t("Stream choice cleared. The quality selected above will be used.");
}
const downloadDetails = wireDownloadDetails({
  t,
  onChange: () => {
    const details = downloadDetails.read();
    if (selectedFormat?.hasAudio && (details.audioFormatId || details.audioLanguage))
      clearSelectedFormat(false);
    $("profile").value = "custom";
    $("preflight-status").hidden = true;
    if (inspectedInfo && inspectedAddress) renderInspect(inspectedInfo, inspectedAddress);
  },
});
let notices = [],
  unreadNotices = 0,
  knownJobStates = new Map(),
  noticeReady = false,
  reactionTimer = 0;
function renderNotices() {
  const list = $("notice-list");
  list.replaceChildren();
  if (!notices.length) {
    list.append(node("p", "notice-empty", t("No events yet.")));
    return;
  }
  for (const notice of [...notices].reverse()) {
    const row = node("article", "notice-item");
    row.append(
      node("strong", "", notice.title),
      node("p", "", notice.detail),
      node("small", "", notice.time),
    );
    list.append(row);
  }
}
function addNotice(title, detail) {
  notices.push({
    title,
    detail,
    time: new Date().toLocaleTimeString(locale(), { hour: "2-digit", minute: "2-digit" }),
  });
  if (notices.length > 50) notices.shift();
  if ($("notice-dialog").open) renderNotices();
  else unreadNotices++;
  $("notice-count").textContent = String(unreadNotices);
  $("notice-count").hidden = unreadNotices === 0;
}
$("notice-button").addEventListener("click", () => {
  unreadNotices = 0;
  $("notice-count").hidden = true;
  renderNotices();
  $("notice-dialog").showModal();
});
$("notice-close").addEventListener("click", () => $("notice-dialog").close());
$("notice-clear").addEventListener("click", () => {
  notices = [];
  unreadNotices = 0;
  $("notice-count").hidden = true;
  renderNotices();
});
wireAppearance();
wireCustomTheme({ invoke, convertFileSrc, applyTheme });
// The Eclipse theme's moon and corona, and the 2.20 intro, once, when its video ships with the app.
wireEclipseSky();
{
  // The eclipse cycle moves while "Living background" is on (the default; slow enough for reduced motion too).
  let living = null;
  const motion = window.matchMedia?.("(prefers-reduced-motion: reduce)");
  // Only in its own theme: running unseen behind the others it made the page draw on every display refresh.
  const cycle = wireEclipseCycle({
    moving: () => document.documentElement.dataset.variant === "eclipse" && (living?.living ?? true),
  });
  document.addEventListener("deviload-theme-change", () => cycle?.sync());
  // The star layer's frames move the sky; the timer does while that layer rests.
  const clock = createSkyClock({ cycling: () => living?.living ?? true });
  living = createEclipseLiving({
    bass: currentBass,
    phase: () => cycle?.phase() ?? 0.45,
    onFrame: () => clock.step(),
  });
  setInterval(() => clock.step(), 120);
  wireLivingSwitch({ living, onChange: () => cycle?.sync() });
  motion?.addEventListener?.("change", () => cycle?.sync());
  document.addEventListener("visibilitychange", () => !document.hidden && cycle?.sync());
  wireEclipseRims({ cycle, selectors: [".sidebar", ".music-dock", "#devil-music .music-toolbar"] });
}
// The mark in the sidebar, the page of downloads, the Devil Music hero and About (its loops play only when seen).
wireBrandMarks();
playEclipseIntro().catch(() => {});
function syncSwitch(id, on) {
  $(id).setAttribute("aria-checked", String(on));
}
function syncSystemPreferences() {
  syncSwitch("tray-toggle", closesToTray());
  syncSwitch("os-notify-toggle", localStorage.getItem("deviload-os-notify") === "true");
}
syncSystemPreferences();
// Settings keep one category visible; keyboard focus follows the selected category.
let settingsGroups = [];
const settingsNav = node("nav", "settings-nav");
settingsNav.setAttribute("aria-label", t("Settings"));
function selectSettings(index) {
  settingsGroups.forEach((group, i) => {
    group.hidden = i !== index;
  });
  [...settingsNav.children].forEach((button, i) => button.setAttribute("aria-pressed", String(i === index)));
}
function rebuildSettingsNavigation() {
  const current = settingsGroups.find(group => !group.hidden);
  settingsGroups = [...document.querySelectorAll("#app-settings-dialog > .settings-group")];
  settingsNav.replaceChildren();
  settingsGroups.forEach((group, index) => {
    const button = node("button", "quiet small", group.querySelector("h3").textContent);
    button.type = "button";
    button.addEventListener("click", () => selectSettings(index));
    settingsNav.append(button);
  });
  selectSettings(Math.max(0, settingsGroups.indexOf(current)));
}
$("app-settings-dialog").querySelector(".dialog-head").after(settingsNav);
rebuildSettingsNavigation();
onLanguageChange(rebuildSettingsNavigation);
function showSettingsFor(id) {
  const index = settingsGroups.findIndex(group => group.contains($(id)));
  if (index >= 0) selectSettings(index);
  if (!$("app-settings-dialog").open) $("app-settings-dialog").showModal();
}
const musicNavigation = document.createElement("button");
musicNavigation.type = "button";
musicNavigation.className = "music-navigation-toggle";
musicNavigation.hidden = true;
const appNavigation = document.querySelector(".sidebar");
appNavigation.id = "deviload-navigation";
musicNavigation.setAttribute("aria-controls", appNavigation.id);
document.querySelector(".workspace-breadcrumb").prepend(musicNavigation);
// Keep a single search form and its listeners when switching app sections.
document.querySelector(".workspace-breadcrumb").after($("music-search"));
function labelMusicNavigation() {
  musicNavigation.textContent = "";
  musicNavigation.title = musicNavigation.ariaLabel = t("Deviload sections");
}
function setMusicFocus(enabled) {
  document.body.classList.toggle("music-focus", enabled);
  musicNavigation.hidden = document.querySelector("main").dataset.page !== "music";
  document.body.classList.toggle("music-navigation-layout", !musicNavigation.hidden);
  appNavigation.inert = enabled;
  appNavigation.setAttribute("aria-hidden", String(enabled));
  musicNavigation.setAttribute("aria-expanded", String(!enabled));
  labelMusicNavigation();
}
musicNavigation.addEventListener("click", () =>
  setMusicFocus(!document.body.classList.contains("music-focus")),
);
onLanguageChange(labelMusicNavigation);
wireReleaseNotes(document.querySelector("main"));
wireAppGlass();
// Interface size from Settings, applied to this window at start and to every open window when it changes.
{
  const scale = readUiScale();
  $("ui-scale").value = String(scale);
  if (scale !== 1) applyUiScale(scale, invoke);
  $("ui-scale").addEventListener("change", () => {
    const value = Number($("ui-scale").value);
    if (saveUiScale(value)) applyUiScale(value, invoke);
  });
}
// Real glass (liquid-lens.js) only runs where the web view can bend the backdrop, so only there does the
// theme menu offer its switch.
if (lensSupported()) {
  const glassItem = document.createElement("button");
  glassItem.type = "button";
  glassItem.className = "quick-theme-glass";
  glassItem.setAttribute("role", "menuitemcheckbox");
  glassItem.tabIndex = -1;
  const glassLabel = document.createElement("span");
  const glassSwitch = document.createElement("span");
  glassSwitch.className = "quick-theme-switch";
  glassSwitch.setAttribute("aria-hidden", "true");
  glassSwitch.append(document.createElement("span"));
  glassItem.append(glassLabel, glassSwitch);
  $("quick-theme-status").before(glassItem);
  const labelGlass = () => {
    glassLabel.textContent = t("Real glass");
    glassItem.title = t("Panels and buttons bend what passes beneath them, like thick glass.");
  };
  labelGlass();
  onLanguageChange(labelGlass);
  glassItem.setAttribute("aria-checked", String(lensEnabled()));
  glassItem.addEventListener("click", () => {
    const on = !lensEnabled();
    setLensEnabled(on);
    glassItem.setAttribute("aria-checked", String(on));
  });
}
// Panels, cards, windows, and every button, field and tab with a face of its own are glass too: windows bend
// the page, buttons and cards are frosted (see liquid-lens.js for why).
createLiquidLens().watch(BLOCKS, { kind: "block", rim: false, refract: false, frost: 2 });
createLiquidLens().watch(".quick-theme-menu", {
  bezel: 18,
  strength: 70,
  frost: 7,
  tint: "rgb(16 17 22 / 0.5)",
});
// Windows open over a page that is already dimmed and blurred, where a bend cannot be seen but would cost
// every frame of their opening, so they are glass without one.
createLiquidLens().watch(DIALOGS, { kind: "window", rim: false, refract: false });
createLiquidLens().watch(CONTROLS, { kind: "control", rim: false, refract: false, frost: 2 }, element =>
  wantsGlass(element),
);
// The sidebar folds down to its icons for more room on small screens; the choice is remembered. Folded, each
// section is named by its tooltip.
const SIDEBAR_KEY = "deviload-sidebar-collapsed";
function setSidebarCollapsed(collapsed) {
  document.body.classList.toggle("sidebar-collapsed", collapsed);
  const toggle = $("sidebar-collapse");
  const label = collapsed ? t("Expand the sidebar") : t("Collapse the sidebar");
  toggle.title = label;
  toggle.setAttribute("aria-label", label);
  toggle.setAttribute("aria-expanded", String(!collapsed));
  for (const button of document.querySelectorAll(".sidebar .nav")) {
    const name = button.querySelector("span:not(.icon)")?.textContent.trim() || "";
    if (collapsed) {
      if (!button.dataset.titleBefore) button.dataset.titleBefore = button.getAttribute("title") || "-";
      button.title = name;
    } else if (button.dataset.titleBefore) {
      if (button.dataset.titleBefore === "-") button.removeAttribute("title");
      else button.title = button.dataset.titleBefore;
      delete button.dataset.titleBefore;
    }
  }
}
try {
  setSidebarCollapsed(localStorage.getItem(SIDEBAR_KEY) === "1");
} catch {
  setSidebarCollapsed(false);
}
// While it folds or unfolds, the page's columns change at once and the panel's own frame and labels ease into place
// (app-glass.css, .sidebar-folding): animating the columns would lay out the whole page on every frame.
let sidebarFolding = 0;
$("sidebar-collapse").addEventListener("click", () => {
  const collapsed = !document.body.classList.contains("sidebar-collapsed");
  document.body.classList.add("sidebar-folding");
  clearTimeout(sidebarFolding);
  sidebarFolding = setTimeout(() => document.body.classList.remove("sidebar-folding"), 480);
  setSidebarCollapsed(collapsed);
  try {
    localStorage.setItem(SIDEBAR_KEY, collapsed ? "1" : "0");
  } catch {
    /* Folded for this session only. */
  }
});
onLanguageChange(() => setSidebarCollapsed(document.body.classList.contains("sidebar-collapsed")));
const toolbar = document.querySelector(".topbar-actions");
const overflowControls = [
  document.querySelector(".lang-menu"),
  $("open-youtube-view"),
  $("notice-button"),
  $("open-folder"),
];
const narrowToolbar = matchMedia("(max-width: 1100px)");
function arrangeToolbar() {
  const narrow = narrowToolbar.matches;
  $("toolbar-more").hidden = !narrow;
  $("toolbar-more").open = false;
  for (const control of overflowControls) {
    if (narrow) $("toolbar-overflow").append(control);
    else toolbar.insertBefore(control, $("phone-open"));
  }
}
narrowToolbar.addEventListener("change", arrangeToolbar);
arrangeToolbar();
document.querySelector(".queue-tools-menu").addEventListener("click", event => {
  if (event.target.closest("button")) event.currentTarget.open = false;
});
document.addEventListener("pointerdown", event => {
  const menu = document.querySelector(".queue-tools-menu");
  if (!menu.contains(event.target)) menu.open = false;
});
function labelNavigation() {
  for (const button of document.querySelectorAll(".sidebar .nav")) {
    button.title = button.querySelector("span:nth-child(2)")?.textContent || "";
    button.setAttribute("aria-label", button.title);
  }
}
onLanguageChange(labelNavigation);
document.addEventListener("pointerdown", event => {
  if (!$("toolbar-more").contains(event.target)) $("toolbar-more").open = false;
});
document.addEventListener("keydown", event => {
  if (event.key === "Escape") $("toolbar-more").open = false;
});
$("settings-open").addEventListener("click", () => {
  setMusicFocus(false);
  $("app-settings-dialog").showModal();
});
$("settings-close").addEventListener("click", () => $("app-settings-dialog").close());
$("tray-toggle").addEventListener("click", async () => {
  if (!invoke) return;
  const enabled = !closesToTray();
  try {
    await invoke("set_close_to_tray", { enabled });
    localStorage.setItem("deviload-tray", String(enabled));
    syncSystemPreferences();
    message(
      enabled
        ? t(
            "The close button now hides the window to the tray. To quit, choose “Quit Deviload” in the tray icon menu.",
          )
        : t("The close button quits the app again."),
    );
  } catch (error) {
    message(errorText(error), true);
  }
});
$("os-notify-toggle").addEventListener("click", async () => {
  const notification = window.__TAURI__?.notification;
  if (!notification) {
    message(t("OS notifications are available in the installed app."), true);
    return;
  }
  const enabled = localStorage.getItem("deviload-os-notify") !== "true";
  try {
    if (enabled && !(await notification.isPermissionGranted())) {
      if ((await notification.requestPermission()) !== "granted")
        throw new Error(t("The system did not allow notifications."));
    }
    localStorage.setItem("deviload-os-notify", String(enabled));
    syncSystemPreferences();
    message(
      enabled
        ? t("Notifications about finished and failed downloads are on.")
        : t("OS notifications are off."),
    );
  } catch (error) {
    message(errorText(error), true);
  }
});
const STALE_DAYS = 14;
let ytdlpVersion = "";
let engineUpdateBusy = false;
let engineUpdateError = "";
const engineButtonContents = new Map();
const runEngineUpdate = createEngineUpdater(
  command => invoke(command),
  busy => {
    engineUpdateBusy = busy;
    if (busy) engineUpdateError = "";
    for (const button of [$("engine-update"), $("update-ytdlp")]) {
      button.disabled = busy;
      button.classList.toggle("is-busy", busy);
      button.setAttribute("aria-busy", String(busy));
      if (busy) {
        engineButtonContents.set(button, button.innerHTML);
        button.textContent = t("Updating…");
      } else if (engineButtonContents.has(button)) {
        button.innerHTML = engineButtonContents.get(button);
        engineButtonContents.delete(button);
      }
    }
    renderEngineInfo();
  },
);
function ytdlpAgeDays(version) {
  const match = /^(\d{4})\.(\d{2})\.(\d{2})/.exec(version || "");
  if (!match) return null;
  return Math.max(0, Math.floor((Date.now() - Date.UTC(+match[1], +match[2] - 1, +match[3])) / 86400000));
}
function renderEngineInfo() {
  const days = ytdlpAgeDays(ytdlpVersion);
  const age = days === null ? "" : tn("{count} day", "{count} days", days);
  $("ytdlp-version").textContent = ytdlpVersion ? "yt-dlp " + ytdlpVersion : "yt-dlp";
  $("ytdlp-age").textContent =
    days === null
      ? t("YouTube changes often; a fresh yt-dlp fixes most failed downloads.")
      : days === 0
        ? t("Built today.")
        : t("Built {days} ago.", { days: age });
  let snoozed = false;
  try {
    snoozed = Number(localStorage.getItem("deviload-engine-later") || 0) > Date.now();
  } catch {
    snoozed = false;
  }
  const stale = days !== null && days >= STALE_DAYS;
  $("engine-notice").hidden = !stale || snoozed;
  $("engine-notice-text").textContent = engineUpdateBusy
    ? t("Checking and updating yt-dlp. Please wait…")
    : engineUpdateError ||
      (stale
        ? t(
            "This yt-dlp was built {days} ago. YouTube changes often, and an old yt-dlp is the most common reason downloads fail.",
            { days: age },
          )
        : "");
}
async function refreshEngineInfo() {
  try {
    ytdlpVersion = await invoke("ytdlp_info");
  } catch {
    ytdlpVersion = "";
  }
  renderEngineInfo();
}
// yt-dlp follows YouTube's changes almost daily, so it updates itself quietly.
function ytdlpAuto() {
  try {
    return localStorage.getItem("deviload-ytdlp-auto") !== "false";
  } catch {
    return true;
  }
}
$("ytdlp-auto-toggle").setAttribute("aria-checked", String(ytdlpAuto()));
$("ytdlp-auto-toggle").addEventListener("click", () => {
  const next = !ytdlpAuto();
  try {
    localStorage.setItem("deviload-ytdlp-auto", String(next));
  } catch {
    /* storage unavailable */
  }
  $("ytdlp-auto-toggle").setAttribute("aria-checked", String(next));
});
async function autoUpdateYtdlp() {
  if (!invoke || !ytdlpAuto() || jobs.some(job => ["running", "queued"].includes(job.status))) return;
  try {
    if (Number(localStorage.getItem("deviload-ytdlp-auto-at") || 0) > Date.now() - 86400000) return;
    localStorage.setItem("deviload-ytdlp-auto-at", String(Date.now()));
  } catch {
    return;
  }
  try {
    const result = await runEngineUpdate();
    ytdlpVersion = result.after;
    renderEngineInfo();
    if (result.after !== result.before)
      message(t("yt-dlp updated: {before} → {after}", { before: result.before, after: result.after }));
  } catch {
    /* the manual button and the stale notice still work */
  }
}
async function updateYtdlp(button) {
  if (!invoke) {
    message(t("Updates are available in the installed app."), true);
    return;
  }
  button.disabled = true;
  button.classList.add("is-busy");
  message(t("Updating yt-dlp to the nightly build…"));
  try {
    const result = await runEngineUpdate();
    ytdlpVersion = result.after;
    try {
      localStorage.removeItem("deviload-engine-later");
    } catch {
      /* storage unavailable */
    }
    renderEngineInfo();
    message(
      result.after === result.before
        ? t("yt-dlp is up to date: {version}", { version: result.after })
        : t("yt-dlp updated: {before} → {after}", { before: result.before, after: result.after }),
    );
  } catch (error) {
    engineUpdateError = errorText(error);
    renderEngineInfo();
    message(engineUpdateError, true);
  } finally {
    button.disabled = false;
    button.classList.remove("is-busy");
  }
}
$("update-ytdlp").addEventListener("click", () => updateYtdlp($("update-ytdlp")));
$("engine-update").addEventListener("click", () => updateYtdlp($("engine-update")));
$("engine-later").addEventListener("click", () => {
  try {
    localStorage.setItem("deviload-engine-later", String(Date.now() + 86400000));
  } catch {
    /* storage unavailable */
  }
  renderEngineInfo();
});
async function saveProxy() {
  if (!invoke) return;
  try {
    const proxy = await invoke("set_proxy", { proxy: $("proxy").value });
    $("proxy").value = proxy;
    message(t(proxy ? "Proxy saved" : "Proxy turned off"));
  } catch (error) {
    message(errorText(error), true);
  }
}
$("proxy-save").addEventListener("click", saveProxy);
$("proxy").addEventListener("keydown", event => {
  if (event.key === "Enter") {
    event.preventDefault();
    saveProxy();
  }
});
function openProxySettings() {
  showSettingsFor("proxy");
  $("proxy").focus();
}
// Deviload 1.x kept its data next to its own files.
let legacyFolder = "";
function legacyDone() {
  try {
    localStorage.setItem("deviload-legacy-done", "1");
  } catch {
    /* storage unavailable */
  }
  $("legacy-notice").hidden = true;
}
async function importLegacy(folder) {
  try {
    const result = await invoke("import_legacy", { folder });
    legacyDone();
    const data = await invoke("snapshot"),
      options = data.options;
    $("folder").value = options.folder;
    $("rate").value = options.rateMbps;
    $("parallel").value = data.parallel;
    for (const key of ["playlist", "subtitles", "sponsorblock", "archive"]) $(key).checked = options[key];
    $("split-chapters").checked = !!options.splitChapters;
    setQuality(options.quality);
    syncPlaylist();
    syncOptionsSummary();
    render(data);
    if (result.language && result.language !== language()) setLanguage(result.language);
    message(
      result.files
        ? tn(
            "Moved {count} file from the previous Deviload",
            "Moved {count} files from the previous Deviload",
            result.files,
          )
        : t("Settings moved from the previous Deviload"),
    );
    brandMascot.celebrate();
  } catch (error) {
    message(errorText(error), true);
  }
}
async function checkLegacy() {
  try {
    if (localStorage.getItem("deviload-legacy-done")) return;
  } catch {
    return;
  }
  legacyFolder = (await invoke("find_legacy").catch(() => null)) || "";
  if (!legacyFolder) return;
  $("legacy-notice-text").textContent = t(
    "Deviload 1.x is in {folder}. Move its history, settings and the list of downloaded videos here?",
    { folder: legacyFolder },
  );
  $("legacy-notice").hidden = false;
}
$("legacy-move").addEventListener("click", () => importLegacy(legacyFolder));
$("legacy-dismiss").addEventListener("click", legacyDone);
$("legacy-import").addEventListener("click", async () => {
  const open = window.__TAURI__?.dialog?.open;
  if (!open) return;
  try {
    const folder = await open({ multiple: false, directory: true, title: t("Folder of Deviload 1.x") });
    if (typeof folder === "string" && folder) {
      $("app-settings-dialog").close();
      await importLegacy(folder);
    }
  } catch (error) {
    message(errorText(error), true);
  }
});
// A new Deviload: the installed copy updates itself, the portable one opens the releases page.
let appUpdate = null,
  appVersion = "";
let updateStorage = null;
try {
  updateStorage = localStorage;
} catch {
  /* Storage can be disabled. */
}
const appUpdateScheduler = createAppUpdateScheduler({
  check: () => invoke("check_app_update"),
  onUpdate: update => {
    appUpdate = update;
    showAppUpdate();
  },
  onState: state => {
    $("check-updates").disabled = state.checking || state.installing;
    $("check-updates").classList.toggle("is-busy", state.checking);
    $("app-update-install").disabled = state.checking || state.installing;
    $("app-update-later").disabled = state.installing;
  },
});
// The Windows installer, the Mac app and the AppImage update themselves; the portable
// zip and the .deb package show where to download the new version.
const onMac = navigator.userAgent.includes("Mac");
const onLinux = navigator.userAgent.includes("Linux");
function showAppUpdate() {
  const installing = appUpdateScheduler.state.installing;
  const snoozed = isAppUpdateDismissed(updateStorage, appUpdate?.version);
  $("app-update-notice").hidden = !appUpdate || (!installing && snoozed);
  if (!appUpdate || installing) return;
  $("app-update-title").textContent = t("Deviload {version} is out", { version: appUpdate.version });
  $("app-update-text").textContent = appUpdate.installable
    ? t("The update takes a few seconds, then Deviload restarts. Active downloads can be resumed afterwards.")
    : onMac
      ? t(
          "Download the new Mac zip from the releases page and replace Deviload in Applications, the same way as the first time.",
        )
      : onLinux
        ? t("Download the new .deb from the releases page and install it over the old one.")
        : t(
            "This is the portable version: download the new zip from the releases page and unpack it over the old one.",
          );
  $("app-update-install-label").textContent = t(appUpdate.installable ? "Update" : "Download");
}
async function checkAppUpdate(manual = false) {
  if (!invoke) {
    if (manual) message(t("Update checks are available in the app."), true);
    return;
  }
  if (appUpdateScheduler.state.installing) return;
  try {
    await appUpdateScheduler.check({ manual });
    if (manual) {
      clearAppUpdateDismissal(updateStorage);
      if (!appUpdate) message(t("You have the latest version: {version}", { version: appVersion }));
      else $("app-settings-dialog").close();
    }
    showAppUpdate();
  } catch (error) {
    if (manual) message(errorText(error), true);
  }
}
function openSupport() {
  if (invoke) invoke("open_support").catch(error => message(errorText(error), true));
}
$("open-support").addEventListener("click", openSupport);
$("support-float").addEventListener("click", openSupport);
wireSupporters({ onSupport: openSupport });
$("check-updates").addEventListener("click", async () => {
  const button = $("check-updates");
  button.disabled = true;
  button.classList.add("is-busy");
  try {
    await checkAppUpdate(true);
  } finally {
    button.disabled = false;
    button.classList.remove("is-busy");
  }
});
$("app-update-later").addEventListener("click", () => {
  dismissAppUpdate(updateStorage, appUpdate?.version);
  showAppUpdate();
});
$("app-update-install").addEventListener("click", async () => {
  if (!appUpdate) return;
  if (!appUpdate.installable) {
    invoke("open_releases").catch(error => message(errorText(error), true));
    return;
  }
  if (!(await appUpdateScheduler.holdInstall())) return;
  let started = false,
    failed = false;
  try {
    if (!appUpdate?.installable) return;
    const ask = window.__TAURI__?.dialog?.ask;
    const active = jobs.some(job => job.status === "running");
    if (
      active &&
      ask &&
      !(await ask(t("Downloads in progress will stop. You can resume them after the update. Update now?"), {
        title: "Deviload",
        kind: "warning",
      }))
    )
      return;
    $("app-update-progress").hidden = false;
    $("app-update-progress").querySelector("span").style.width = "0%";
    $("app-update-progress").setAttribute("aria-valuenow", "0");
    $("app-update-text").textContent = t("Downloading the update…");
    started = true;
    await invoke("install_app_update");
  } catch (error) {
    failed = true;
    message(errorText(error), true);
  } finally {
    if (!started || failed) {
      if (failed) {
        appUpdate = null;
        $("app-update-progress").hidden = true;
      }
      appUpdateScheduler.releaseInstall({ recheck: failed });
      if (failed) {
        try {
          await appUpdateScheduler.check({ manual: true });
        } catch {
          /* The installation error is already shown. */
        }
      }
      showAppUpdate();
    }
  }
});
window.__TAURI__?.event?.listen?.("app-update-progress", event => {
  const { percent, phase } = updateDownloadProgress(event.payload);
  $("app-update-progress").querySelector("span").style.width = percent + "%";
  $("app-update-progress").setAttribute("aria-valuenow", String(percent));
  if (phase === "installing") $("app-update-text").textContent = t("Installing the update…");
});
onLanguageChange(showAppUpdate);
function systemNotice(title, detail) {
  if (localStorage.getItem("deviload-os-notify") !== "true") return;
  const notification = window.__TAURI__?.notification;
  if (!notification) return;
  Promise.resolve(notification.sendNotification({ title, body: detail.slice(0, 180) })).catch(() => {});
}

document.addEventListener("keydown", event => {
  if (event.defaultPrevented) return;
  const modifier = event.ctrlKey || event.metaKey;
  if (modifier && event.key.toLowerCase() === "l") {
    event.preventDefault();
    showDownloads(true);
    return;
  }
  if (modifier && event.key.toLowerCase() === "k") {
    if (document.querySelector("dialog[open]")) return;
    event.preventDefault();
    showDownloads();
    $("job-search").focus();
    return;
  }
  if (modifier && event.key === "Enter" && !$("add").disabled) {
    event.preventDefault();
    showDownloads();
    $("add").click();
    return;
  }
  if (event.key === "Escape") {
    for (const dialog of document.querySelectorAll("dialog[open]")) dialog.close();
  }
});
function hasLinkData(event) {
  const types = [...(event.dataTransfer?.types || [])];
  return types.includes("text/uri-list") || types.includes("text/plain") || types.includes("Files");
}
let dragDepth = 0;
document.addEventListener("dragenter", event => {
  if (!hasLinkData(event) || document.querySelector("dialog[open]")) return;
  dragDepth++;
  $("drop-overlay").hidden = false;
});
document.addEventListener("dragleave", () => {
  if (dragDepth && --dragDepth === 0) $("drop-overlay").hidden = true;
});
document.addEventListener("dragover", event => {
  if (hasLinkData(event) && !document.querySelector("dialog[open]")) event.preventDefault();
});
document.addEventListener("drop", async event => {
  dragDepth = 0;
  $("drop-overlay").hidden = true;
  if (!hasLinkData(event) || document.querySelector("dialog[open]")) return;
  event.preventDefault();
  let value = event.dataTransfer.getData("text/uri-list") || event.dataTransfer.getData("text/plain");
  if (!value && event.dataTransfer.files.length) {
    const file = event.dataTransfer.files[0];
    if (/\.(txt|url)$/i.test(file.name) && file.size <= 131072) value = await file.text();
  }
  // Windows .url shortcuts keep the address on a URL= line.
  const links = value
    .split(/\r?\n/)
    .map(line => line.replace(/^URL=/i, "").trim())
    .filter(line => line && !line.startsWith("#") && !line.startsWith("["));
  if (!links.length) {
    message(t("Drop a link or a small .txt/.url file with links."), true);
    return;
  }
  addLinks(links.join(" "));
  message(t("Links added by drag and drop."));
});
wireMotion(heroOrb);

function node(tag, className, value) {
  const el = document.createElement(tag);
  if (className) el.className = className;
  if (value !== undefined) el.textContent = value;
  return el;
}
function dismissToast(toast) {
  clearTimeout(Number(toast.dataset.timer));
  toast.classList.add("leaving");
  setTimeout(() => toast.remove(), 220);
}
function message(value, error = false, action = null) {
  if (!value) return;
  const box = $("toasts");
  const same = [...box.children].find(
    toast => toast.dataset.text === value && !toast.classList.contains("leaving"),
  );
  if (same) same.remove();
  const toast = node("div", "toast" + (error ? " error" : ""));
  toast.dataset.text = value;
  toast.setAttribute("role", error ? "alert" : "status");
  const icon = node("span", "icon");
  icon.dataset.icon = error ? "warning-circle" : "check-circle";
  icon.setAttribute("aria-hidden", "true");
  const close = node("button", "toast-close");
  close.type = "button";
  close.setAttribute("aria-label", t("Close"));
  close.innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M7 7l10 10M17 7 7 17"/></svg>';
  close.addEventListener("click", () => dismissToast(toast));
  toast.append(icon, node("p", "", value));
  if (action) {
    const button = node("button", "toast-action", action.label);
    button.type = "button";
    button.addEventListener("click", () => {
      action.run();
      dismissToast(toast);
    });
    toast.append(button);
  }
  toast.append(close);
  box.append(toast);
  while (box.children.length > 4) box.firstElementChild.remove();
  // The strip lives in the top layer; showing it again puts it above a dialog opened since.
  if (box.showPopover) {
    if (box.matches(":popover-open")) box.hidePopover();
    box.showPopover();
  }
  toast.dataset.timer = String(
    setTimeout(() => dismissToast(toast), action ? REMOVE_DELAY : error ? 9000 : 4500),
  );
}
function clearToasts() {
  $("toasts").replaceChildren();
}
function setQuality(value) {
  quality = value;
  $("quality-select").value = value;
  document.querySelectorAll("[data-quality]").forEach(button => {
    const selected = button.dataset.quality === value;
    button.classList.toggle("selected", selected);
    button.setAttribute("aria-pressed", String(selected));
  });
  syncFormatHint();
  pop($("format-hint"), 5);
  syncModeButtons();
  heroOrb.bump();
}
function syncFormatHint() {
  $("format-hint").textContent = selectedFormat
    ? t("Stream {id} selected for this link.", { id: selectedFormat.id })
    : isAudioQuality(quality)
      ? quality === "opus"
        ? t("Opus is saved exactly as the site sends it when the site has it, without converting.")
        : t("Audio extraction. FLAC and WAV cannot restore quality the source never had.")
      : $("profile").value === "mobile"
        ? t("For phone: the result is an MP4, re-encoded when needed.")
        : $("container-select").value === "mp4"
          ? t("MP4 plays everywhere: H.264 and AAC are taken when the site has them.")
          : $("container-select").value === "webm"
            ? t("WebM is the open format of browsers. Streams that do not fit it are saved as MKV.")
            : t("Video is merged into MKV without re-encoding.");
  $("container-field").hidden = isAudioQuality(quality);
}
function syncModeButtons() {
  const audio = isAudioQuality(quality);
  for (const [id, selected] of [
    ["mode-video", !audio],
    ["mode-audio", audio],
    ["mode-playlist", $("playlist").checked],
    ["mode-subtitles", $("subtitles").checked],
  ]) {
    const button = $(id);
    button.classList.toggle("selected", selected);
    button.setAttribute("aria-pressed", String(selected));
  }
}
$("mode-video").addEventListener("click", () => {
  clearSelectedFormat();
  $("profile").value = "custom";
  setQuality("1080");
});
$("mode-audio").addEventListener("click", () => {
  clearSelectedFormat();
  $("profile").value = "custom";
  setQuality("mp3");
});
$("mode-playlist").addEventListener("click", () => {
  $("playlist").click();
  syncModeButtons();
});
$("mode-subtitles").addEventListener("click", () => {
  $("subtitles").click();
  syncModeButtons();
});
$("playlist").addEventListener("change", syncModeButtons);
$("subtitles").addEventListener("change", syncModeButtons);
const linkField = $("urls");
function syncLinkTools() {
  const filled = Boolean(linkField.value.trim());
  $("quick-clear").hidden = !filled;
  $("paste").hidden = filled;
}
function addLinks(text) {
  const links = linkField.value.trim().split(/\s+/).filter(Boolean);
  for (const link of text.trim().split(/\s+/)) if (link && !links.includes(link)) links.push(link);
  linkField.value = links.join(" ");
  linkField.dispatchEvent(new Event("input"));
  showDownloads();
  linkField.focus({ preventScroll: true });
  pop(linkField.closest(".quick-link"), 6);
}
linkField.addEventListener("keydown", event => {
  if (event.key === "Enter") {
    event.preventDefault();
    $("add").click();
  }
});
$("quick-clear").addEventListener("click", () => {
  linkField.value = "";
  linkField.dispatchEvent(new Event("input"));
  linkField.focus();
});
let clipboardCandidate = "",
  dismissedClipboard = "";
function clipboardEnabled() {
  return localStorage.getItem("deviload-clipboard") !== "false";
}
function syncClipboardToggle() {
  syncSwitch("clipboard-toggle", clipboardEnabled());
}
syncClipboardToggle();
async function scanClipboard() {
  if (
    !clipboardEnabled() ||
    document.documentElement.classList.contains("music-only") ||
    document.visibilityState !== "visible" ||
    !document.hasFocus()
  )
    return;
  const api = window.__TAURI__?.clipboardManager;
  if (!api?.readText) return;
  try {
    const text = ((await api.readText()) || "").trim();
    const url = text.length <= 2048 && !/\s/.test(text) ? new URL(text) : null;
    if (
      !url ||
      !["http:", "https:"].includes(url.protocol) ||
      !url.hostname ||
      url.username ||
      url.password ||
      text === dismissedClipboard ||
      linkField.value.includes(text)
    ) {
      $("clipboard-suggestion").hidden = true;
      return;
    }
    clipboardCandidate = text;
    $("clipboard-host").textContent = url.hostname.replace(/^www\./, "");
    $("clipboard-suggestion").hidden = false;
  } catch {
    $("clipboard-suggestion").hidden = true;
  }
}
$("clipboard-toggle").addEventListener("click", () => {
  const enabled = !clipboardEnabled();
  localStorage.setItem("deviload-clipboard", String(enabled));
  syncClipboardToggle();
  if (enabled) scanClipboard();
  else {
    clipboardCandidate = "";
    $("clipboard-suggestion").hidden = true;
  }
});
$("clipboard-use").addEventListener("click", () => {
  if (!clipboardCandidate) return;
  dismissedClipboard = clipboardCandidate;
  $("clipboard-suggestion").hidden = true;
  addLinks(clipboardCandidate);
});
$("clipboard-dismiss").addEventListener("click", () => {
  dismissedClipboard = clipboardCandidate;
  $("clipboard-suggestion").hidden = true;
});
window.addEventListener("focus", scanClipboard);
document.addEventListener("visibilitychange", scanClipboard);
setInterval(scanClipboard, 3500);
$("cinema-tab").addEventListener("click", () => navigate("cinema", true));
$("downloads-tab").addEventListener("click", () => showDownloads());
function syncPlaylist() {
  const enabled = $("playlist").checked;
  $("playlist-items").disabled = !enabled;
  $("playlist-browse").disabled = !enabled;
  $("playlist-items").closest(".playlist-count").classList.toggle("disabled", !enabled);
}
$("playlist").addEventListener("change", syncPlaylist);
syncPlaylist();
function parsePlaylistSelection(spec, entries) {
  const all = entries.map(item => item.index);
  if (!spec) return new Set(all);
  if (/^\d+$/.test(spec)) return new Set(all.filter(index => index <= Number(spec)));
  const selected = new Set();
  for (const part of spec.split(",")) {
    const [first, last] = part.split("-").map(Number);
    for (const index of all) if (index >= first && index <= (last || first)) selected.add(index);
  }
  return selected;
}
$("playlist-browse").addEventListener("click", async () => {
  if (!invoke) {
    message(t("The track list is available in the installed app."), true);
    return;
  }
  const address = $("urls").value.trim().split(/\s+/)[0];
  if (!address) {
    $("urls").focus();
    message(t("Paste a playlist link first."), true);
    return;
  }
  const dialog = $("playlist-dialog");
  dialog.showModal();
  $("playlist-list").replaceChildren();
  $("playlist-status").textContent = t("Reading the playlist…");
  try {
    const info = await invoke("playlist_entries", { address, options: buildDownloadRequest().options });
    const selected = parsePlaylistSelection($("playlist-items").value.trim(), info.entries);
    const playlistTitle = info.title || t("Playlist");
    $("playlist-status").textContent =
      info.total && info.total > info.entries.length
        ? t("{title} · showing {shown} of {total} (first 100)", {
            title: playlistTitle,
            shown: info.entries.length,
            total: info.total,
          })
        : t("{title} · showing {shown}", { title: playlistTitle, shown: info.entries.length });
    for (const item of info.entries) {
      const label = node("label", "playlist-entry");
      const input = node("input");
      input.type = "checkbox";
      input.value = item.index;
      input.checked = selected.has(item.index);
      label.append(input, node("span", "", item.index + ". " + (item.title || t("Untitled"))));
      if (item.duration)
        label.append(
          node(
            "small",
            "",
            Math.floor(item.duration / 60) + ":" + String(Math.round(item.duration % 60)).padStart(2, "0"),
          ),
        );
      $("playlist-list").append(label);
    }
    if (!info.entries.length) $("playlist-status").textContent = t("The playlist has no available items.");
  } catch (error) {
    $("playlist-status").textContent = errorText(error);
  }
});
$("playlist-close").addEventListener("click", () => $("playlist-dialog").close());
$("playlist-all").addEventListener("click", () =>
  $("playlist-list")
    .querySelectorAll("input")
    .forEach(input => {
      input.checked = true;
    }),
);
$("playlist-none").addEventListener("click", () =>
  $("playlist-list")
    .querySelectorAll("input")
    .forEach(input => {
      input.checked = false;
    }),
);
$("playlist-apply").addEventListener("click", () => {
  const indices = [...$("playlist-list").querySelectorAll("input:checked")].map(input => Number(input.value));
  if (!indices.length) {
    $("playlist-status").textContent = t("Select at least one track.");
    return;
  }
  const spec = playlistSelection(indices);
  if (spec.length > 80) {
    $("playlist-status").textContent = t("Too many scattered tracks; select fewer groups.");
    return;
  }
  $("playlist-items").value = spec;
  $("playlist-dialog").close();
  message(t("Tracks selected: {count}. Range: {range}", { count: indices.length, range: spec }));
});
let signedInPath = null;
let savedAuthSource = { mode: "account", path: "" };
function syncSavedAuthSource(options) {
  const next = {
    mode:
      options.cookiesAccount || (options.cookies && options.cookies === signedInPath)
        ? "account"
        : options.cookiesBrowser || (options.cookies ? "file" : "none"),
    path: options.cookies || "",
  };
  if (next.mode === savedAuthSource.mode && next.path === savedAuthSource.path) return;
  savedAuthSource = next;
  renderAccount();
}
function accountView() {
  return downloadAuthView({
    mode: $("cookies-mode").value,
    cookiePath: $("cookies").value,
    savedMode: savedAuthSource.mode,
    savedPath: savedAuthSource.path,
    hasEmbeddedSession: Boolean(signedInPath),
  });
}
if (!navigator.userAgent.includes("Mac")) {
  // Chromium browsers on Windows encrypt cookies so yt-dlp cannot read them.
  document.querySelectorAll('#cookies-mode option[data-os="mac"]').forEach(option => option.remove());
}
function syncAuth() {
  const mode = $("cookies-mode").value;
  $("cookies-file-wrap").hidden = mode !== "file";
  $("auth-hint").textContent =
    mode === "account"
      ? signedInPath
        ? t("Downloads use your Deviload sign-in.")
        : t("Sign in above; until then downloads run without an account.")
      : mode === "file"
        ? t("Pick a Netscape cookies.txt file. It stays on your computer only.")
        : mode === "none"
          ? t("Downloads run without an account. Private and age-restricted videos will fail.")
          : t("Sign in to YouTube in the selected browser. yt-dlp reads its cookies only while downloading.");
  $("account-hint").textContent = !["account", "none"].includes(mode)
    ? t("Downloads use the selected cookies source. A separate Deviload sign-in is not needed.")
    : signedInPath
      ? t("Signed in. Links from {site} use this session.", { site: "YouTube" })
      : t("Not signed in. Needed for age-restricted, private and members-only videos.");
}
function renderAccount() {
  const signed = Boolean(signedInPath);
  const view = accountView();
  const button = $("open-youtube-view");
  button.classList.toggle("signed-in", view.kind === "account" && signed);
  button.dataset.authAction = view.action;
  $("youtube-label").textContent = t(view.label);
  button.title = t(view.title, view.params);
  button.setAttribute("aria-label", button.title);
  // One row per site in the Accounts group, YouTube first.
  $("account-state").textContent = "YouTube";
  $("account-action").textContent = signed ? t("Sign out") : t("Sign in");
  $("account-action").className = signed ? "outline small" : "primary small";
  syncAuth();
}
async function refreshAccount() {
  signedInPath = invoke ? await invoke("youtube_login_status").catch(() => null) : null;
  renderAccount();
}
async function signIn() {
  if (!invoke) {
    message(t("The YouTube window is available in the Deviload app."), true);
    return;
  }
  if (onLinux) {
    showSettingsFor("cookies-mode");
    if (["none", "account"].includes($("cookies-mode").value)) {
      $("cookies-mode").value = "firefox";
      $("cookies-mode").dispatchEvent(new Event("change"));
    }
    try {
      await invoke("open_site_browser", { site: "youtube" });
    } catch (error) {
      message(errorText(error), true);
      return;
    }
    message(
      t(
        "On Linux, sign in in Firefox and select Firefox cookies here, or import a cookies.txt file. Opening the browser alone does not import a session.",
      ),
    );
    return;
  }
  try {
    await invoke("open_youtube", { signIn: true });
    message(
      t("Sign in to your Google account in the window that opened. Deviload saves the sign-in by itself."),
    );
  } catch (error) {
    message(errorText(error), true);
  }
}
$("cookies-mode").addEventListener("change", () => {
  $("cookies-status").textContent = t("Not saved yet. Press Apply cookies to use this source.");
  renderAccount();
});
$("cookies").addEventListener("input", () => {
  $("cookies-status").textContent = t("Not saved yet. Press Apply cookies to use this source.");
  renderAccount();
});
$("apply-cookies").addEventListener("click", async () => {
  if (!invoke) return;
  const mode = $("cookies-mode").value,
    path = $("cookies").value.trim();
  const controls = ["apply-cookies", "cookies-mode", "cookies", "browse-cookies"].map($);
  controls.forEach(control => {
    control.disabled = true;
  });
  $("cookies-status").textContent = t("Checking cookies…");
  try {
    const count = await invoke("apply_download_auth", { mode, path });
    savedAuthSource = { mode, path: mode === "file" ? path : "" };
    try {
      localStorage.setItem("deviload-cookies-mode", mode);
    } catch {
      /* storage unavailable */
    }
    $("cookies-status").textContent =
      mode === "file"
        ? t("Saved: {count} unexpired cookies. Site access is checked when downloading.", { count })
        : t("Cookies source saved for new downloads.");
    renderAccount();
  } catch (error) {
    $("cookies-status").textContent = errorText(error);
  } finally {
    controls.forEach(control => {
      control.disabled = false;
    });
  }
});
$("account-action").addEventListener("click", async () => {
  if (!signedInPath) {
    signIn();
    return;
  }
  const ask = window.__TAURI__?.dialog?.ask;
  if (
    ask &&
    !(await ask(t("Sign out of YouTube? The saved session will be deleted from this computer."), {
      title: "Deviload",
      kind: "warning",
    }))
  )
    return;
  const button = $("account-action");
  button.disabled = true;
  try {
    await invoke("youtube_sign_out");
    signedInPath = null;
    renderAccount();
    message(t("Signed out of YouTube. The saved session was deleted."));
  } catch (error) {
    message(errorText(error), true);
  } finally {
    button.disabled = false;
  }
});
$("browse-cookies").addEventListener("click", async () => {
  const open = window.__TAURI__?.dialog?.open;
  if (!open) return;
  try {
    const path = await open({
      multiple: false,
      directory: false,
      filters: [{ name: "cookies.txt", extensions: ["txt"] }],
    });
    if (typeof path === "string" && path) {
      $("cookies").value = path;
      $("cookies").dispatchEvent(new Event("input"));
    }
  } catch (error) {
    message(errorText(error), true);
  }
});
window.__TAURI__?.event?.listen?.("youtube-session", async event => {
  const before = Boolean(signedInPath);
  await refreshAccount();
  if (event.payload && signedInPath && !before) {
    if ($("cookies-mode").value === "none") {
      $("cookies-mode").value = "account";
      renderAccount();
    }
    message(t("Signed in to YouTube. Downloads now use your account."));
    brandMascot.celebrate();
  }
});
// Instagram, TikTok and X: each keeps its own sign-in, and a link uses the one of its own site.
const SIGN_IN_SITES = [
  ["instagram", "Instagram"],
  ["tiktok", "TikTok"],
  ["x", "X"],
];
let siteSessions = [];
function siteName(key) {
  return SIGN_IN_SITES.find(([id]) => id === key)?.[1] || key;
}
function renderSites() {
  $("site-accounts").replaceChildren(
    ...SIGN_IN_SITES.map(([key, name]) => {
      const signed = siteSessions.includes(key);
      const row = node("div", "setting-row"),
        text = node("div");
      text.append(
        node("strong", "", name),
        node(
          "p",
          "",
          signed ? t("Signed in. Links from {site} use this session.", { site: name }) : t("Not signed in"),
        ),
      );
      const button = node(
        "button",
        signed ? "outline small" : "primary small",
        signed ? t("Sign out") : t("Sign in"),
      );
      button.type = "button";
      button.addEventListener("click", () => (signed ? siteSignOut(key) : siteSignIn(key)));
      row.append(text, button);
      return row;
    }),
  );
}
async function refreshSites() {
  siteSessions = invoke ? await invoke("site_sessions").catch(() => []) : [];
  renderSites();
}
const pendingAccountJobs = new Map();
async function siteSignIn(key, jobId = null) {
  if (jobId !== null) pendingAccountJobs.set(key, jobId);
  if (!invoke) {
    message(t("The sign-in window is available in the Deviload app."), true);
    return;
  }
  try {
    await invoke("site_sign_in", { site: key });
    message(
      t("Sign in to {site} in the window that opened. Deviload saves the sign-in by itself.", {
        site: siteName(key),
      }),
    );
  } catch (error) {
    message(errorText(error), true);
  }
}
async function siteSignOut(key) {
  const ask = window.__TAURI__?.dialog?.ask;
  if (
    ask &&
    !(await ask(
      t("Sign out of {site}? The saved session will be deleted from this computer.", { site: siteName(key) }),
      { title: "Deviload", kind: "warning" },
    ))
  )
    return;
  try {
    await invoke("site_sign_out", { site: key });
    await refreshSites();
    message(t("Signed out of {site}. The saved session was deleted.", { site: siteName(key) }));
  } catch (error) {
    message(errorText(error), true);
  }
}
window.__TAURI__?.event?.listen?.("site-session", async event => {
  await refreshSites();
  if (!event.payload) return;
  const jobId = pendingAccountJobs.get(event.payload);
  if (jobId !== undefined) {
    try {
      await invoke("change_job", { id: jobId, action: "use-account" });
    } catch (error) {
      message(errorText(error), true);
    }
    pendingAccountJobs.delete(event.payload);
  }
  $("cookies-mode").value = "account";
  try {
    localStorage.setItem("deviload-cookies-mode", "account");
  } catch {
    /* Storage unavailable. */
  }
  renderAccount();
  message(
    t("Signed in to {site}. Links from it now download with your account.", {
      site: siteName(event.payload),
    }),
  );
  brandMascot.celebrate();
});
refreshSites();
onLanguageChange(renderSites);
renderAccount();
syncAuth();
for (const button of document.querySelectorAll("[data-folder]")) {
  button.addEventListener("click", () => {
    const path = folderPaths[button.dataset.folder];
    if (!path) {
      message(t("This system folder is not available on this computer."), true);
      return;
    }
    $("folder").value = path;
    syncOptionsSummary();
    document
      .querySelectorAll("[data-folder]")
      .forEach(item => item.classList.toggle("active", item === button));
    message(t("Save folder: {path}", { path }));
  });
}
function showDefaultFolder(folder) {
  $("default-folder-text").textContent = folder || t("The folder of the last download.");
  $("default-folder-text").title = folder || "";
  $("default-folder-reset").hidden = !folder;
}
// After the download folder changes, files saved straight into the old one can follow it in one click.
// Files in subfolders (by channel, for a media server) keep their layout and stay where they are.
const sameFolder = (a, b) => a.replace(/[\/]+$/, "").toLowerCase() === b.replace(/[\/]+$/, "").toLowerCase();
function offerMoveDownloads(previous, saved) {
  if (!previous || !saved || sameFolder(previous, saved)) return;
  const ids = jobs
    .filter(
      job => inLibrary(job) && !libraryMissing.has(job.id) && sameFolder(fileFolder(job.file), previous),
    )
    .map(job => job.id);
  if (!ids.length) return;
  message(
    tn(
      "{count} downloaded file is still in the old folder.",
      "{count} downloaded files are still in the old folder.",
      ids.length,
    ),
    false,
    { label: t("Move them here"), run: () => moveDownloadsTo(ids, saved) },
  );
}
async function setDefaultFolder(folder) {
  const previous = $("default-folder-text").title || "";
  try {
    const saved = await invoke("set_default_folder", { folder });
    showDefaultFolder(saved);
    offerMoveDownloads(previous, saved);
    if (saved) {
      $("folder").value = saved;
      $("folder").dispatchEvent(new Event("input", { bubbles: true }));
    }
    message(
      saved
        ? t("New downloads go to {path} by default.", { path: saved })
        : t("Downloads go to the folder of the last download again."),
    );
  } catch (error) {
    message(errorText(error), true);
  }
}
$("default-folder-pick").addEventListener("click", async () => {
  const open = window.__TAURI__?.dialog?.open;
  if (!open) {
    message(t("Folder selection is available in the Deviload app."), true);
    return;
  }
  const path = await open({
    directory: true,
    multiple: false,
    defaultPath: $("folder").value.trim() || undefined,
    title: t("Choose the default save folder"),
  }).catch(() => null);
  if (typeof path === "string" && path) await setDefaultFolder(path);
});
$("default-folder-reset").addEventListener("click", () => setDefaultFolder(""));
$("folder").addEventListener("input", () => {
  document.querySelectorAll("[data-folder]").forEach(item => item.classList.remove("active"));
  syncOptionsSummary();
});
$("browse-folder").addEventListener("click", async () => {
  const open = window.__TAURI__?.dialog?.open;
  if (!open) {
    message(t("Folder selection is available in the Deviload app."), true);
    return;
  }
  const button = $("browse-folder");
  button.disabled = true;
  try {
    const path = await open({
      directory: true,
      multiple: false,
      defaultPath: $("folder").value.trim() || undefined,
      title: t("Choose a folder for downloads"),
    });
    if (typeof path === "string" && path) {
      $("folder").value = path;
      $("folder").dispatchEvent(new Event("input", { bubbles: true }));
      message(t("Save folder: {path}", { path }));
    }
  } catch (error) {
    message(t("Could not choose the folder: {error}", { error: errorText(error) }), true);
  } finally {
    button.disabled = false;
  }
});
$("profile").addEventListener("change", () => {
  const profile = $("profile").value;
  if (profile === "custom") return;
  if (profile === "music") {
    setQuality("mp3");
    if (folderPaths.music) $("folder").value = folderPaths.music;
    $("subtitles").checked = false;
    $("sponsorblock").checked = false;
  } else if (profile === "archive") {
    $("container-select").value = "mkv";
    setQuality("best");
    $("subtitles").checked = true;
    $("sponsorblock").checked = false;
  } else if (profile === "mobile") {
    $("container-select").value = "mp4";
    setQuality("720");
    $("subtitles").checked = false;
    $("sponsorblock").checked = false;
  } else if (profile === "maximum") {
    $("container-select").value = "mkv";
    setQuality("best");
    $("subtitles").checked = false;
    $("sponsorblock").checked = false;
  }
  $("archive").checked = true;
  const description = {
    music: "MP3 with cover art and tags",
    archive: "Best source and subtitles",
    mobile: "720p and a final MP4",
    maximum: "Best available quality",
  }[profile];
  message(t("Profile: {description}.", { description: t(description) }));
});
const downloadProfiles = wireDownloadProfiles({
  invoke,
  notify: message,
  read: () => ({
    quality,
    profile: $("profile").value,
    container: $("container-select").value,
    folderRule: $("folder-rule").value,
    nameRule: $("name-rule").value,
    playlist: $("playlist").checked,
    splitChapters: $("split-chapters").checked,
    subtitles: $("subtitles").checked,
    sponsorblock: $("sponsorblock").checked,
    archive: $("archive").checked,
    autoRetry: $("auto-retry").checked,
    parallel: Number($("parallel").value),
    rateMbps: Number($("rate").value),
    ...downloadDetails.read(),
  }),
  apply: options => {
    clearSelectedFormat();
    for (const [key, id] of Object.entries({
      profile: "profile",
      container: "container-select",
      folderRule: "folder-rule",
      nameRule: "name-rule",
      parallel: "parallel",
      rateMbps: "rate",
    }))
      $(id).value = String(options[key]);
    for (const [key, id] of Object.entries({
      playlist: "playlist",
      splitChapters: "split-chapters",
      subtitles: "subtitles",
      sponsorblock: "sponsorblock",
      archive: "archive",
      autoRetry: "auto-retry",
    }))
      $(id).checked = options[key];
    $("playlist-items").value = "";
    $("clip-enabled").checked = false;
    downloadDetails.load(options);
    setQuality(options.quality);
    syncPlaylist();
    syncClip();
    syncModeButtons();
    syncOptionsSummary();
  },
});
wireSettingsBackup({
  invoke,
  notify: message,
  read: () => ({
    parallel: Number($("parallel").value),
    options: {
      folder: $("folder").value.trim(),
      quality,
      profile: $("profile").value,
      container: $("container-select").value,
      playlist: $("playlist").checked,
      splitChapters: $("split-chapters").checked,
      subtitles: $("subtitles").checked,
      sponsorblock: $("sponsorblock").checked,
      archive: $("archive").checked,
      rateMbps: Number($("rate").value),
      folderRule: $("folder-rule").value,
      nameRule: $("name-rule").value,
      ...downloadDetails.read(),
    },
  }),
});
rebuildSettingsNavigation();
function setDrawer(open) {
  $("download-drawer").hidden = !open;
  $("options-toggle").setAttribute("aria-expanded", String(open));
  try {
    localStorage.setItem("deviload-drawer", open ? "open" : "closed");
  } catch {
    /* storage unavailable */
  }
}
function syncOptionsSummary() {
  const folder = $("folder").value.trim();
  $("destination-quick").title = folder;
  $("destination-name").textContent = folder.split(/[\\/]/).filter(Boolean).pop() || t("Save folder");
  const name = folder.split(/[\\/]/).filter(Boolean).pop() || folder;
  $("options-summary").textContent = [name, t("{count} at a time", { count: $("parallel").value })]
    .filter(Boolean)
    .join(" · ");
}
$("destination-quick").addEventListener("click", () => $("browse-folder").click());
$("options-toggle").addEventListener("click", () => setDrawer($("download-drawer").hidden));
$("download-drawer").addEventListener("change", event => {
  if (event.target.closest(".saved-profiles")) return;
  if (event.target.id === "playlist" && $("playlist").checked) downloadDetails.clearStream();
  if (event.target.id === "profile") {
    clearSelectedFormat();
    return;
  }
  if (["folder", "parallel"].includes(event.target.id)) {
    syncOptionsSummary();
    return;
  }
  $("profile").value = "custom";
  setQuality(quality);
});
$("container-select").addEventListener("change", () => {
  $("profile").value = "custom";
  syncFormatHint();
});
$("quality-select").addEventListener("change", event => {
  clearSelectedFormat();
  $("profile").value = "custom";
  setQuality(event.target.value);
});
for (const button of document.querySelectorAll("[data-quality]")) {
  button.addEventListener("click", () => {
    clearSelectedFormat();
    $("profile").value = "custom";
    setQuality(button.dataset.quality);
  });
}
function parseClipTime(value) {
  const parts = value.trim().split(":");
  if (parts.length < 1 || parts.length > 3 || parts.some(part => !/^\d+(?:\.\d+)?$/.test(part))) return NaN;
  const numbers = parts.map(Number);
  if (numbers.length > 1 && numbers.slice(1).some(number => number >= 60)) return NaN;
  return numbers.reduce((total, number) => total * 60 + number, 0);
}
function syncClip() {
  const enabled = $("clip-enabled").checked;
  for (const id of ["clip-start", "clip-end", "clip-output"]) $(id).disabled = !enabled;
  if (enabled && $("playlist").checked) {
    $("playlist").checked = false;
    syncPlaylist();
    syncModeButtons();
  }
}
$("clip-enabled").addEventListener("change", syncClip);
$("playlist").addEventListener("change", () => {
  if ($("playlist").checked && $("clip-enabled").checked) {
    $("clip-enabled").checked = false;
    syncClip();
  }
});
function isAudioJob(job) {
  return job.status === "done" && /\.(mp3|flac|wav)$/i.test(job.file || "");
}
function audioStatus(value, error = false) {
  $("audio-status").textContent = value;
  $("audio-status").classList.toggle("error", error);
}
async function openAudioTools(id) {
  if (!invoke) {
    message(t("Audio tools are available in the Deviload app."), true);
    return;
  }
  const job = jobs.find(item => item.id === id && isAudioJob(item));
  if (!job) return;
  currentAudioId = id;
  const dialog = $("audio-dialog");
  if (!dialog.open) dialog.showModal();
  $("audio-file").textContent = job.file.split(/[\\/]/).pop();
  $("audio-save").disabled = true;
  $("audio-normalize").disabled = true;
  audioStatus(t("Reading tags…"));
  try {
    const info = await invoke("audio_info", { id });
    if (!dialog.open || currentAudioId !== id) return;
    for (const field of ["title", "artist", "album", "track"]) $("audio-" + field).value = info[field] || "";
    audioStatus(
      info.duration
        ? t("Duration: {seconds} s", { seconds: info.duration.toFixed(1) })
        : t("Duration: unknown"),
    );
    $("audio-save").disabled = false;
    $("audio-normalize").disabled = false;
  } catch (error) {
    audioStatus(errorText(error), true);
  }
}
$("audio-close").addEventListener("click", () => $("audio-dialog").close());
$("audio-dialog").addEventListener("close", () => {
  currentAudioId = null;
});
$("audio-save").addEventListener("click", async () => {
  if (currentAudioId === null) return;
  const id = currentAudioId;
  $("audio-save").disabled = true;
  audioStatus(t("Saving a new tagged copy…"));
  const tags = Object.fromEntries(
    ["title", "artist", "album", "track"].map(key => [key, $("audio-" + key).value]),
  );
  try {
    const file = await invoke("audio_save_tags", { id, tags });
    if (currentAudioId === id)
      audioStatus(t("Done: {file} · next to the original", { file: file.split(/[\\/]/).pop() }));
    addNotice(t("Tags saved"), file.split(/[\\/]/).pop());
  } catch (error) {
    if (currentAudioId === id) audioStatus(errorText(error), true);
  } finally {
    if (currentAudioId === id) $("audio-save").disabled = false;
  }
});
$("audio-normalize").addEventListener("click", async () => {
  if (currentAudioId === null) return;
  const id = currentAudioId;
  $("audio-normalize").disabled = true;
  audioStatus(t("FFmpeg is normalizing the loudness…"));
  try {
    const file = await invoke("audio_normalize", { id });
    if (currentAudioId === id)
      audioStatus(t("Done: {file} · next to the original", { file: file.split(/[\\/]/).pop() }));
    addNotice(t("Loudness normalized"), file.split(/[\\/]/).pop());
  } catch (error) {
    if (currentAudioId === id) audioStatus(errorText(error), true);
  } finally {
    if (currentAudioId === id) $("audio-normalize").disabled = false;
  }
});
const cinema = createCinema({
  invoke,
  convertFileSrc,
  t,
  errorText,
  getJobs: () => jobs,
  getIds: () => cinemaIds,
  getPositions: () => cinemaPositions,
  persistPositions: () => persistSection("positions", cinemaPositions),
  onCut: id => devilCut.open(id),
  onShare: id => startShare(id),
  onSearch: value => cinemaHome.search(value),
  onCurrent: item => cinemaHome.current(item),
  onClose: () => cinemaHome.close(),
  onActivity: active => {
    brandMascot.setActivity(active ? "cinema" : $("share-dialog").open ? "share" : "idle");
    if (active) brandMascot.reactCinema();
  },
});
function openPlayer(id) {
  cinema.openLocal(id);
}
wireCinemaControls({
  dialog: $("player-dialog"),
  video: $("player-video"),
  audio: $("player-audio"),
  invoke,
  t,
  onLanguageChange,
});
$("cinema-open").addEventListener("click", () => cinema.open());
const cinemaHome = wireCinemaHome({
  invoke,
  t,
  errorText,
  player: cinema,
  onLibrary: () => navigate("library"),
  onHome: () => navigate("cinema"),
});
// Devil Cut opens in its own window; this page lists its projects.
const devilCut = createCutHome({
  t,
  tn,
  locale,
  node,
  getJobs: () => jobs,
  isVideoJob,
  openEditor: request =>
    invoke
      ? invoke("open_devil_cut", request).catch(error => message(errorText(error), true))
      : message(t("Devil Cut works in the installed Deviload app."), true),
  deleteProject: id => invoke("save_ui_project", { id, project: null }),
});
$("open-editor").addEventListener("click", () => devilCut.open());
window.__TAURI__?.event?.listen?.("devilcut-projects", async () => {
  try {
    devilCut.setProjects((await invoke("ui_store")).projects || {});
  } catch {
    /* keep the current list */
  }
});
$("devilcut-tab").addEventListener("click", () => navigate("editor"));
function openConverter(files = []) {
  if (!invoke) {
    message(t("The converter works in the Deviload app."), true);
    return;
  }
  invoke("open_converter", { files }).catch(error => message(errorText(error), true));
}
$("converter-tab").addEventListener("click", () => openConverter());
// "More" menus open upwards near the bottom of the window, and close on a click elsewhere or when another opens.
document.addEventListener(
  "toggle",
  event => {
    const menu = event.target;
    if (!menu.classList?.contains("library-more") || !menu.open) return;
    document.querySelectorAll(".library-more[open]").forEach(other => {
      if (other !== menu) other.open = false;
    });
    const list = menu.querySelector(".library-more-actions");
    menu.classList.remove("up");
    if (list && list.getBoundingClientRect().bottom > innerHeight - 8) menu.classList.add("up");
  },
  true,
);
document.addEventListener("pointerdown", event => {
  document.querySelectorAll(".library-more[open]").forEach(menu => {
    if (!menu.contains(event.target)) menu.open = false;
  });
});
// The Jellyfin / Plex layout names files itself, so the file name choice does not apply.
function syncNameRule() {
  const server = $("folder-rule").value === "server";
  $("name-rule").disabled = server;
  $("name-rule").title = server
    ? t("Jellyfin and Plex need the channel, the date and the title in the name")
    : "";
}
$("folder-rule").addEventListener("change", syncNameRule);
function showMediaServer(server = {}) {
  $("server-kind").value = server.kind || "";
  $("server-url").value = server.url || "";
  $("server-token").value = server.token || "";
  for (const id of ["server-url", "server-token"]) $(id).disabled = !$("server-kind").value;
}
$("server-kind").addEventListener("change", () => {
  for (const id of ["server-url", "server-token"]) $(id).disabled = !$("server-kind").value;
});
$("server-save").addEventListener("click", async () => {
  const button = $("server-save");
  const server = {
    kind: $("server-kind").value,
    url: $("server-url").value.trim(),
    token: $("server-token").value.trim(),
  };
  button.disabled = true;
  try {
    await invoke("set_media_server", { server });
    if (!server.kind) {
      message(t("The media server is off."));
      return;
    }
    await invoke("check_media_server");
    message(t("Connected: the server is looking for new files."));
  } catch (error) {
    message(errorText(error), true);
  } finally {
    button.disabled = false;
  }
});
// Sleep or shut down after the downloads: Rust waits for the queue and counts down a minute.
$("after-downloads").addEventListener("change", async () => {
  const action = $("after-downloads").value;
  try {
    await invoke("set_after_downloads", { action });
    const busy = jobs.some(job => ["running", "queued"].includes(job.status));
    if (action !== "none")
      message(
        t(
          action === "sleep"
            ? busy
              ? "The computer goes to sleep when the current downloads finish."
              : "The computer goes to sleep after the next downloads."
            : busy
              ? "The computer shuts down when the current downloads finish."
              : "The computer shuts down after the next downloads.",
        ),
      );
  } catch (error) {
    $("after-downloads").value = "none";
    message(errorText(error), true);
  }
});
let powerTimer = 0;
function closePower() {
  clearInterval(powerTimer);
  $("after-downloads").value = "none";
  if ($("power-dialog").open) $("power-dialog").close();
}
window.__TAURI__?.event?.listen?.("power-countdown", event => {
  const { action, seconds } = event.payload;
  let left = seconds;
  const text = () =>
    t(
      action === "sleep"
        ? "The computer goes to sleep in {seconds} s."
        : "The computer shuts down in {seconds} s.",
      { seconds: left },
    );
  $("power-text").textContent = text();
  clearInterval(powerTimer);
  powerTimer = setInterval(() => {
    left = Math.max(0, left - 1);
    $("power-text").textContent = text();
  }, 1000);
  if (!$("power-dialog").open) $("power-dialog").showModal();
});
window.__TAURI__?.event?.listen?.("power-cancelled", () => {
  closePower();
  message(t("Cancelled. The computer stays on."));
});
window.__TAURI__?.event?.listen?.("power-simulated", () => {
  closePower();
  message(t("Test copy: the computer was not turned off."));
});
window.__TAURI__?.event?.listen?.("power-failed", event => {
  closePower();
  message(errorText(event.payload), true);
});
$("power-cancel").addEventListener("click", () => invoke("cancel_power").catch(() => {}));
$("power-dialog").addEventListener("cancel", event => {
  event.preventDefault();
  invoke("cancel_power").catch(() => {});
});
let inspectTimer = 0,
  inspectSerial = 0,
  inspectedInfo = null,
  inspectedOptionsKey = "",
  inspectedAt = 0,
  inspectPending = Promise.resolve(),
  pendingInspectAddress = "",
  pendingInspectKey = "";
function linksIn(text) {
  return text
    .trim()
    .split(/\s+/)
    .filter(item => /^(https?:\/\/)?[\w-]+(\.[\w-]+)+(\/\S*)?$/i.test(item));
}
function renderLinkCount(count) {
  const card = $("inspect-card");
  const body = node("div", "inspect-body");
  body.append(
    node("strong", "", t("{count} links ready", { count })),
    node("span", "", t("They go to the queue with the format selected above.")),
  );
  const icon = node("span", "inspect-glyph icon");
  icon.dataset.icon = "list";
  card.replaceChildren(icon, body);
  card.dataset.state = "ready";
  card.hidden = false;
}
function renderInspect(info, address) {
  const card = $("inspect-card");
  card.replaceChildren();
  card.dataset.state = "ready";
  if (info.thumbnail) {
    const picture = node("img", "inspect-cover");
    picture.src = info.thumbnail;
    picture.alt = "";
    picture.referrerPolicy = "no-referrer";
    card.append(picture);
  }
  const body = node("div", "inspect-body");
  body.append(node("strong", "", info.title || t("Untitled")));
  const parts = [info.channel];
  if (info.duration) {
    const seconds = Math.round(info.duration);
    parts.push(Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0"));
  }
  if (info.itemCount) parts.push(t("Items: {count}", { count: info.itemCount }));
  if (info.chapterCount) parts.push(t("Chapters: {count}", { count: info.chapterCount }));
  body.append(node("span", "", parts.filter(Boolean).join(" · ")));
  const identity = mediaIdentity(address);
  const downloaded =
    !info.isList && identity && jobs.find(job => inLibrary(job) && mediaIdentity(job.url) === identity);
  if (downloaded) {
    const prior = node("div", "inspect-existing");
    prior.append(node("span", "", t("Already in your library")));
    const reveal = node("button", "outline small", t("Show in folder"));
    reveal.type = "button";
    reveal.onclick = async () => {
      try {
        await invoke("reveal_download", { id: downloaded.id });
      } catch (error) {
        message(errorText(error), true);
      }
    };
    prior.append(reveal);
    body.append(prior);
  }
  card.append(body);
  if (info.isList) {
    const follow = node("button", "outline small inspect-watch", t("Watch for new videos"));
    follow.type = "button";
    follow.addEventListener("click", () => addWatch(address, follow));
    card.append(follow);
  }
  if (info.formats?.length) {
    const formats = node("details", "inspect-formats");
    formats.open = false;
    formats.append(node("summary", "", t("Pick an exact stream ({count})", { count: info.formats.length })));
    formats.append(
      node(
        "p",
        "",
        t("Pick a video stream here. Choose its audio track and subtitles in Download settings."),
      ),
    );
    const list = node("div", "inspect-format-list");
    for (const format of info.formats) {
      const button = node("button", "inspect-format" + (selectedFormat?.id === format.id ? " selected" : ""));
      button.type = "button";
      const audioChoice = downloadDetails.read();
      button.disabled = !!(
        format.hasVideo &&
        format.hasAudio &&
        (audioChoice.audioLanguage || audioChoice.audioFormatId)
      );
      const resolution = format.hasVideo ? (format.height ? format.height + "p" : t("Video")) : t("Audio");
      const codecs = [
        format.videoCodec !== "none" ? format.videoCodec.split(".")[0] : "",
        format.audioCodec !== "none" ? format.audioCodec.split(".")[0] : "",
      ]
        .filter(Boolean)
        .join(" + ");
      const size = format.bytes ? " · " + (format.approximate ? "≈" : "") + sizeText(format.bytes) : "";
      button.textContent =
        resolution +
        (format.fps ? " · " + Math.round(format.fps) + " FPS" : "") +
        " · " +
        format.extension.toUpperCase() +
        " · " +
        codecs +
        (format.language ? " · " + format.language : "") +
        size;
      button.title = t("Stream {id}", { id: format.id });
      button.addEventListener("click", () => {
        selectedFormat = {
          url: address,
          id: format.id,
          hasAudio: format.hasAudio,
          hasVideo: format.hasVideo,
          bytes: format.bytes,
        };
        if (!format.hasVideo) {
          downloadDetails.selectStream(format);
          setQuality("mp3");
        } else if (isAudioQuality(quality)) setQuality("best");
        document
          .querySelectorAll(".inspect-format")
          .forEach(peer => peer.classList.toggle("selected", peer === button));
        syncFormatHint();
      });
      list.append(button);
    }
    formats.append(list);
    card.append(formats);
  }
  card.hidden = false;
}
async function inspectLink(address) {
  if (!invoke) return;
  let requestedKey;
  try {
    requestedKey = inspectionKey(buildDownloadRequest().options);
  } catch {
    return;
  }
  if (pendingInspectAddress === address && pendingInspectKey === requestedKey) return inspectPending;
  const serial = ++inspectSerial;
  pendingInspectAddress = address;
  pendingInspectKey = requestedKey;
  const work = inspectPending
    .catch(() => {})
    .then(async () => {
      if (serial !== inspectSerial) return;
      const card = $("inspect-card"),
        loading = node("div", "inspect-loading");
      const indicator = node("span", "download-loading-indicator");
      indicator.setAttribute("aria-hidden", "true");
      loading.append(indicator, node("span", "", t("Loading the preview…")));
      card.replaceChildren(loading);
      card.dataset.state = "loading";
      card.hidden = false;
      try {
        const options = buildDownloadRequest().options,
          key = inspectionKey(options);
        const info = await invoke("inspect_media", { address, options });
        if (serial !== inspectSerial) return;
        inspectedAddress = address;
        inspectedInfo = info;
        inspectedOptionsKey = key;
        inspectedAt = Date.now();
        downloadDetails.update(info, address);
        renderInspect(info, address);
      } catch (error) {
        if (serial !== inspectSerial) return;
        inspectedOptionsKey = "";
        inspectedInfo = null;
        card.dataset.state = "error";
        card.replaceChildren(
          node("p", "inspect-error", t("No preview for this link: {error}", { error: errorText(error) })),
        );
      }
    });
  const nextPending = work.finally(() => {
    if (inspectPending === nextPending) {
      pendingInspectAddress = "";
      pendingInspectKey = "";
    }
  });
  inspectPending = nextPending;
  return nextPending;
}
linkField.addEventListener("input", () => {
  syncLinkTools();
  clearTimeout(inspectTimer);
  const links = linksIn(linkField.value);
  if (links.length !== 1 || links[0] !== inspectedAddress) {
    downloadDetails.clearLink();
    inspectedOptionsKey = "";
    inspectedInfo = null;
    inspectedAddress = "";
    pendingInspectAddress = "";
    pendingInspectKey = "";
  }
  if (selectedFormat && (links.length !== 1 || links[0] !== selectedFormat.url)) {
    selectedFormat = null;
    syncFormatHint();
  }
  const card = $("inspect-card");
  if (!links.length) {
    inspectSerial++;
    inspectedAddress = "";
    inspectedInfo = null;
    card.hidden = true;
    card.replaceChildren();
    return;
  }
  if (links.length > 1) {
    inspectSerial++;
    inspectedAddress = "";
    inspectedInfo = null;
    renderLinkCount(links.length);
    return;
  }
  if (links[0] === inspectedAddress) return;
  inspectTimer = setTimeout(() => inspectLink(links[0]), 450);
});
syncLinkTools();
$("paste").addEventListener("click", async () => {
  try {
    const readText =
      window.__TAURI__?.clipboardManager?.readText ||
      navigator.clipboard?.readText?.bind(navigator.clipboard);
    if (!readText) throw new Error(t("The clipboard is unavailable"));
    const text = ((await readText()) || "").trim();
    if (!text) {
      message(t("The clipboard is empty."));
      return;
    }
    addLinks(text);
  } catch {
    message(t("Could not read the clipboard. Paste the link with Ctrl+V / ⌘V."), true);
  }
});
$("open-youtube-view").addEventListener("click", async () => {
  if (accountView().action === "accounts") {
    showSettingsFor("cookies-mode");
    $("cookies-mode").focus();
    return;
  }
  if (!signedInPath) {
    signIn();
    return;
  }
  try {
    await invoke("open_youtube", { signIn: false });
  } catch (error) {
    message(errorText(error), true);
  }
});
$("open-folder").addEventListener("click", async () => {
  if (!invoke) {
    message(t("The folder opens in the installed Deviload app."), true);
    return;
  }
  try {
    await invoke("open_downloads", { folder: $("folder").value.trim() || null });
  } catch (error) {
    message(errorText(error), true);
  }
});
function changeStatus(row, status) {
  const previous = row.dataset.status;
  if (previous === status) return;
  row.dataset.status = status;
  if (previous) {
    pop(row, status === "done" ? 10 : 4);
    if (status === "done" || status === "error") heroOrb.bump();
  }
}
const queueSelection = wireQueueSelection({
  root: $("queue-title").closest("section"),
  rows: $("jobs"),
  t,
  getJobs: () => jobs,
  execute: async (job, action) => {
    if (!invoke) throw new Error(t("Open Deviload to manage downloads."));
    if (action === "phone") await invoke("phone_send", { id: job.id, page: phonePageText() });
    else await invoke("change_job", { id: job.id, action, auth: action === "retry" ? retryAuth(job) : null });
  },
  refresh,
  report: error => message(errorText(error), true),
  afterPhone: () => openPhone(),
});
function retryAuth(job) {
  const mode = $("cookies-mode").value;
  return {
    ...job.options,
    cookiesAccount: mode === "account",
    cookies: mode === "file" ? $("cookies").value.trim() : "",
    cookiesBrowser: ["chrome", "edge", "firefox", "brave", "safari"].includes(mode) ? mode : "",
  };
}
function createCard(job) {
  const row = node("article", "job");
  row.dataset.id = job.id;
  const cover = node("div", "media-cover");
  const preview = mediaPreview(job.url);
  if (preview) {
    cover.classList.add("has-preview");
    const img = node("img");
    img.src = preview;
    img.alt = "";
    img.loading = "lazy";
    img.referrerPolicy = "no-referrer";
    img.addEventListener("error", () => {
      cover.classList.remove("has-preview");
      cover.classList.add("no-preview");
    });
    cover.append(img);
  } else cover.classList.add("no-preview");
  const icon = node("div", "cover-orb media-pulse");
  icon.setAttribute("aria-hidden", "true");
  cover.append(icon, node("span", "media-badge"));
  taskOrbs.set(job.id, new MediaPulse(icon, job.status));
  const content = node("div", "job-content");
  const body = node("div", "job-body");
  const statusRow = node("div", "job-status-row");
  statusRow.append(node("div", "job-meta"));
  body.append(node("h3", "job-title"), node("p", "job-source"), statusRow, node("p", "job-help"));
  content.append(body, node("div", "job-controls"));
  row.append(cover, content);
  pop(row, 12);
  return row;
}
function addAction(controls, label, className, handler, title = "", iconName = "") {
  const button = node("button", className, label);
  if (iconName) {
    const icon = node("span", "icon");
    icon.dataset.icon = iconName;
    icon.setAttribute("aria-hidden", "true");
    button.prepend(icon);
  }
  button.type = "button";
  if (title) button.title = title;
  button.addEventListener("click", handler);
  controls.append(button);
  return button;
}
function addJobAction(controls, job, action) {
  const title = {
    retry: "Retry",
    cancel: "Cancel",
    pause: "Pause",
    resume: "Resume",
    stop: "Stop recording",
  }[action];
  const icon = { retry: "arrow-clockwise", cancel: "x-circle", pause: "pause", resume: "play", stop: "stop" }[
    action
  ];
  addAction(
    controls,
    t(title),
    "quiet",
    async event => {
      const button = event.currentTarget;
      button.disabled = true;
      try {
        const auth = action === "retry" ? retryAuth(job) : null;
        await invoke("change_job", { id: job.id, action, auth });
        await refresh();
      } catch (error) {
        message(errorText(error), true);
      } finally {
        button.disabled = false;
      }
    },
    "",
    icon,
  );
}
function recordingLimitSelect(job) {
  const limit = node("select", "recording-limit");
  limit.setAttribute("aria-label", t("Recording limit"));
  limit.title = t("Recording limit");
  for (const seconds of recordingLimits) limit.add(new Option(recordingLimitText(seconds), String(seconds)));
  limit.value = String(job.liveLimit || 0);
  limit.addEventListener("change", async () => {
    try {
      await invoke("set_recording_limit", { id: job.id, seconds: Number(limit.value) });
      await refresh();
    } catch (error) {
      message(errorText(error), true);
    }
  });
  return limit;
}
function syncRecordingLimit(controls, job) {
  const limit = controls.querySelector(".recording-limit");
  if (limit && document.activeElement !== limit) limit.value = String(job.liveLimit || 0);
}
function showJobLog(id) {
  logJobId = id;
  $("log-content").textContent =
    jobs.find(item => item.id === id)?.log.join("\n") || t("The log is empty so far");
  $("log-dialog").showModal();
}
function showReaction(kind, detail, jobId) {
  const overlay = $("reaction-overlay");
  clearTimeout(reactionTimer);
  overlay.hidden = false;
  overlay.dataset.kind = kind;
  if (kind === "success") {
    requestAnimationFrame(() => {
      const row = document.querySelector('[data-id="' + jobId + '"]');
      const live = $("live-download");
      const target = live.dataset.complete === "true" ? live : row;
      completionScene.play(target);
    });
  } else completionScene.stop();
  $("reaction-title").textContent = kind === "success" ? t("Download ready") : t("DOWNLOAD FAILED");
  $("reaction-detail").textContent = detail;
  document.body.dataset.reaction = kind;
  overlay.classList.remove("reaction-appear");
  void overlay.offsetWidth;
  overlay.classList.add("reaction-appear");
  reactionTimer = setTimeout(() => {
    overlay.hidden = true;
    delete document.body.dataset.reaction;
  }, 3200);
}

function render(data) {
  rateLimits = data.rateLimits || [];
  // Enqueue and restored profiles also persist the source, independently of
  // Apply cookies. Read the actual saved options rather than a stale UI flag.
  if (data.options) syncSavedAuthSource(data.options);
  // A task being removed is hidden at once; it is really removed only once its Undo is gone.
  jobs = (data.jobs || []).filter(job => !pendingRemovals.has(job.id));
  devilMusic.downloads(jobs);
  if (noticeReady)
    for (const job of jobs) {
      const old = knownJobStates.get(job.id);
      if (old && old !== job.status && job.status === "running") {
        brandMascot.setSource(job.url);
        brandMascot.reactStart();
      }
      if (old !== job.status && ["done", "error"].includes(job.status)) {
        const detail =
          job.status === "error"
            ? t(
                diagnoseError(
                  job.log,
                  signInSite(job.url)
                    ? siteSessions.includes(signInSite(job.url).key)
                    : Boolean(signedInPath),
                  job.url,
                ).title,
              )
            : job.file.split(/[\\/]/).pop() || job.url;
        const title = t(job.status === "done" ? "Download ready" : "Download failed");
        addNotice(title, detail);
        systemNotice("Deviload · " + title, detail);
        brandMascot.setSource(job.url);
        if (job.status === "done") {
          brandMascot.celebrate();
          if (liveFire.jobId === job.id) {
            liveFire.complete(job.id);
            $("live-percent").textContent = "100%";
            $("live-more").textContent = t("Download ready");
            $("live-download").querySelector(".track").setAttribute("aria-valuetext", t("Download ready"));
          }
        } else brandMascot.fail();
        showReaction(job.status === "done" ? "success" : "error", detail, job.id);
      }
    }
  knownJobStates = new Map(jobs.map(job => [job.id, job.status]));
  noticeReady = true;
  const state = orbState(jobs);
  syncTray(state, jobs.filter(job => job.status === "running").length);
  heroOrb.setState(state);
  brandMascot.setState(state);
  const runningJobs = jobs.filter(job => job.status === "running");
  brandMascot.setSource(runningJobs[0]?.url || null);
  renderLiveDownload(runningJobs);
  $("orb-label").textContent = t(stateNames[state]);
  $("queue-orb").setAttribute("aria-label", t(stateNames[state]));
  const totals = counts(jobs);
  $("total").textContent = totals.total;
  $("active-count").textContent = visibleJobs(jobs, "active", "").length;
  $("scheduled-count").textContent = visibleJobs(jobs, "scheduled", "").length;
  // The library keeps files the queue has already let go of.
  $("library-count").textContent = jobs.filter(inLibrary).length;
  $("issue-count").textContent = visibleJobs(jobs, "issues", "").length;
  $("stat-total").textContent = totals.total;
  $("stat-active").textContent = jobs.filter(job =>
    ["queued", "running", "cancelling", "pausing"].includes(job.status),
  ).length;
  $("stat-done").textContent = totals.done;
  $("counts").textContent = t("{active} active · {done} finished", {
    active: totals.active,
    done: totals.done,
  });
  $("queue-title").textContent = t(filters[currentFilter][1]);
  const visible = orderDownloads(visibleJobs(jobs, currentFilter, search));
  $("empty").hidden = visible.length > 0;
  const emptyTitle = search
    ? "Nothing found"
    : currentFilter === "active"
      ? "No current tasks"
      : currentFilter === "scheduled"
        ? "No scheduled tasks"
        : currentFilter === "issues"
          ? "Everything is on track"
          : "Your media will appear here";
  $("empty").querySelector("h3").textContent = t(emptyTitle);
  setPose($("empty-mascot"), search ? "look" : currentFilter === "issues" ? "victory" : "front");
  $("empty").querySelector("p").textContent = t(
    search
      ? "Try a different search query."
      : currentFilter === "all"
        ? "Add a link above and the first card appears here."
        : "Cards appear here when task states change.",
  );
  const existing = new Map([...$("jobs").children].map(row => [Number(row.dataset.id), row]));
  let slot = 0;
  for (const job of visible) {
    let row = existing.get(job.id);
    if (!row) row = createCard(job);
    // Move a card only when its place changed: moving it on every refresh swallows a click in progress.
    const here = $("jobs").children[slot];
    if (here !== row) $("jobs").insertBefore(row, here || null);
    slot++;
    existing.delete(job.id);
    taskOrbs.get(job.id)?.setState(job.status);
    taskOrbs.get(job.id)?.setProgress(job.percent);
    changeStatus(row, job.status);
    const recording = job.status === "running" && job.live;
    row.querySelector(".media-badge").textContent = recording ? t("Recording") : statusLabel(job.status);
    // A recording is named after its file from the start.
    const shown = job.file || job.recording;
    const name = shown ? shown.split(/[\\/]/).pop() : job.url;
    const title = row.querySelector(".job-title");
    title.textContent = name;
    title.title = shown || job.url;
    try {
      row.querySelector(".job-source").textContent =
        new URL(job.url).hostname.replace(/^www\./, "") + " · " + job.url;
    } catch {
      row.querySelector(".job-source").textContent = job.url;
    }
    const meta = row.querySelector(".job-meta");
    const nextRun =
      job.status === "queued" && job.scheduledAt && job.scheduledAt * 1000 > Date.now()
        ? t(job.retryAttempts ? "Retry {attempt}/2 · {time}" : "Starts · {time}", {
            attempt: job.retryAttempts,
            time: new Date(job.scheduledAt * 1000).toLocaleString(locale(), {
              day: "2-digit",
              month: "2-digit",
              hour: "2-digit",
              minute: "2-digit",
            }),
          })
        : null;
    const repeatText = nextRun && job.repeatAt ? " · " + t("every day") : "";
    const cooldown = hostCooldown(job, rateLimits);
    const wait = cooldown
      ? t("Waiting for {site} · retry in {minutes} min", { site: cooldown.host, minutes: cooldown.minutes })
      : "";
    meta.replaceChildren(
      node(
        "span",
        "",
        job.options.downloadEngine === "gallery-dl" ? t("Gallery") : job.options.quality.toUpperCase(),
      ),
      node(
        "span",
        recording && !job.stopRequested ? "recording" : "",
        (nextRun && nextRun + repeatText) ||
          wait ||
          (recording && recordingText(job)) ||
          (job.status === "running"
            ? isProcessing(job)
              ? processingLabel(job)
              : [Math.round(job.percent) + "%", speedText(job.speed), etaText(job.eta)]
                  .filter(Boolean)
                  .join(" · ")
            : statusLabel(job.status)),
      ),
    );
    let reveal = row.querySelector(".job-reveal");
    if (job.status === "done" && job.file) {
      if (!reveal) {
        reveal = addAction(
          row.querySelector(".job-status-row"),
          t("Show in folder"),
          "quiet small job-reveal",
          async () => {
            try {
              await invoke("reveal_download", { id: job.id });
            } catch (error) {
              message(errorText(error), true);
            }
          },
          "",
          "folder-open",
        );
      }
      reveal.title = job.file;
    } else reveal?.remove();
    const issue =
      job.status === "error"
        ? diagnoseError(
            job.log,
            signInSite(job.url) ? siteSessions.includes(signInSite(job.url).key) : Boolean(signedInPath),
            job.url,
          )
        : null;
    // yt-dlp skips what the download archive lists, even when the file was deleted since.
    const skipped = ["done", "skipped"].includes(job.status) && job.archived > 0 ? job.archived : 0;
    // After a failure Deviload may be trying a fix by itself.
    const healing = ["queued", "running"].includes(job.status) && job.healed?.length ? job.healed.at(-1) : "";
    const help = row.querySelector(".job-help");
    const helpKey = issue
      ? issue.title + issue.message + language()
      : skipped
        ? "archived" + skipped + (job.file ? "+" : "") + language()
        : healing
          ? "healing" + healing + language()
          : "";
    if (help.dataset.key !== helpKey) {
      help.dataset.key = helpKey;
      const text = node("div", "job-help-text");
      if (issue)
        text.append(node("strong", "", t(issue.title)), node("span", "", t(issue.message, issue.params)));
      else if (skipped)
        text.append(
          node(
            "strong",
            "",
            t(job.file ? "Some items were downloaded before" : "Nothing new: downloaded before"),
          ),
          node(
            "span",
            "",
            tn(
              "{count} item was skipped because it was downloaded before, even if its file was deleted since. “Download again” brings back what is missing.",
              "{count} items were skipped because they were downloaded before, even if their files were deleted since. “Download again” brings back what is missing.",
              skipped,
            ),
          ),
        );
      else if (healing)
        text.append(
          node("strong", "", t("Deviload is fixing it")),
          node(
            "span",
            "",
            t(
              {
                "sign-in": "YouTube asked to sign in, so the download runs again with your account.",
                format:
                  "The chosen stream is gone, so the download runs again with the usual quality choice.",
                update:
                  "yt-dlp looked outdated. Deviload updates it when the current downloads finish, then tries again.",
                wait: "The site asked to slow down. The download tries again in 10 minutes.",
              }[healing] || "The download runs again.",
            ),
          ),
        );
      help.replaceChildren(
        ...(issue
          ? [mascotSpot("error", "help-mascot"), text]
          : skipped || healing
            ? [mascotSpot(healing ? "working" : "look", "help-mascot"), text]
            : []),
      );
    }
    help.hidden = !issue && !skipped && !healing;
    const controls = row.querySelector(".job-controls");
    // A live recording has one way to end: stop and keep what was recorded.
    const jobActions = recording ? (job.stopRequested ? [] : ["stop"]) : actions(job.status);
    const key =
      jobActions.join(",") +
      (skipped ? "|again" : "") +
      (issue?.action || "") +
      (isVideoJob(job) ? "|video" : job.status === "done" && job.file ? "|file" : "");
    if (controls.dataset.actions !== key) {
      controls.dataset.actions = key;
      controls.replaceChildren();
      // A fixed set of visible buttons per state keeps the rows in even columns; the rest goes under "More".
      const more = node("details", "library-more job-more");
      const menu = node("div", "library-more-actions");
      more.append(node("summary", "", t("More")), menu);
      for (const action of jobActions) addJobAction(controls, job, action);
      if (jobActions.includes("stop")) controls.append(recordingLimitSelect(job));
      if (["queued", "paused"].includes(job.status)) {
        for (const [direction, title, icon] of [
          ["up", "Move up", "arrow-up"],
          ["down", "Move down", "arrow-down"],
        ]) {
          addAction(
            menu,
            t(title),
            "quiet",
            async event => {
              const button = event.currentTarget;
              button.disabled = true;
              try {
                await invoke("move_job", { id: job.id, direction });
                await refresh();
              } catch (error) {
                message(errorText(error), true);
              } finally {
                button.disabled = false;
              }
            },
            "",
            icon,
          );
        }
      }
      if (issue?.action === "login")
        addAction(
          controls,
          t(signedInPath ? "Sign in again" : "Sign in to YouTube"),
          "quiet fix-action",
          signIn,
          "",
          "play",
        );
      if (issue?.action === "update")
        addAction(
          controls,
          t("Update yt-dlp"),
          "quiet fix-action",
          event => updateYtdlp(event.currentTarget),
          "",
          "arrow-clockwise",
        );
      if (issue?.action === "proxy")
        addAction(controls, t("Proxy settings"), "quiet fix-action", openProxySettings, "", "gear");
      if (issue?.action === "cookies")
        addAction(
          controls,
          t("Cookies settings"),
          "quiet fix-action",
          () => {
            showSettingsFor("cookies-mode");
            $("cookies-mode").scrollIntoView({ block: "center" });
            $("cookies-mode").focus();
          },
          "",
          "gear",
        );
      if (issue?.action === "site-login")
        addAction(
          controls,
          t("Sign in to {site}", issue.params),
          "quiet fix-action",
          () => siteSignIn(issue.site, job.id),
          "",
          "play",
        );
      if (job.status === "done" && job.file) {
        addAction(
          controls,
          t("Watch"),
          "quiet",
          () => openPlayer(job.id),
          t("Play the finished file in Deviload."),
          "play",
        );
        // Round, with its label sliding out on hover: the text goes in its own span for that.
        const phone = addAction(
          controls,
          "",
          "transfer-button",
          () => startShare(job.id),
          t("Send this file to a phone with a QR code."),
          "phone-qr",
        );
        phone.setAttribute("aria-label", t("To phone"));
        phone.append(node("span", "transfer-label", t("To phone")));
        if (isAudioJob(job))
          addAction(
            menu,
            t("Audio"),
            "quiet",
            () => openAudioTools(job.id),
            t("Edit tags or normalize loudness."),
            "music-notes",
          );
        if (isVideoJob(job))
          addAction(
            menu,
            "Devil Cut",
            "quiet",
            () => devilCut.open(job.id),
            t("Trim the video or make a GIF locally."),
            "scissors",
          );
      }
      if (skipped) {
        addAction(
          controls,
          t("Download again"),
          "quiet",
          async event => {
            event.currentTarget.disabled = true;
            try {
              await invoke("change_job", { id: job.id, action: "again" });
              await refresh();
            } catch (error) {
              message(errorText(error), true);
            }
          },
          t("Download without the archive check; files still on the disk are not downloaded twice."),
          "arrow-clockwise",
        );
      }
      if (["done", "skipped", "error", "cancelled", "interrupted"].includes(job.status)) {
        // Tidying a finished file is occasional; a failed or cancelled task is mostly there to be removed.
        addAction(
          job.status === "done" ? menu : controls,
          t("Remove"),
          "quiet",
          () => {
            if (job.status === "done" && job.file) askRemove(job, "queue");
            else removeLater(job.id, "queue", false);
          },
          t("Remove from the queue."),
          "x-circle",
        );
      }
      addAction(menu, t("Log"), "quiet", () => showJobLog(job.id), "", "list");
      controls.append(more);
    }
    syncRecordingLimit(controls, job);
  }
  existing.forEach((row, id) => {
    taskOrbs.get(id)?.destroy();
    taskOrbs.delete(id);
    row.remove();
  });
  queueSelection.update(visible);
  renderMediaLibrary();
  devilCut.refresh();
  if (data.warning) message(translateMessage(data.warning), true);
}
// The taskbar icon shows how far the running downloads are, so it can be watched with the window minimized.
// Live recordings have no end and do not count. The value goes to the system only when it changes.
let taskbarValue;
function syncTaskbar(runningJobs) {
  if (!invoke) return;
  const counted = runningJobs.filter(job => !job.live);
  const value = counted.length
    ? Math.round(counted.reduce((sum, job) => sum + (Number(job.percent) || 0), 0) / counted.length)
    : null;
  if (value === taskbarValue) return;
  taskbarValue = value;
  invoke("set_taskbar_progress", { progress: value }).catch(() => {});
}
function renderLiveDownload(runningJobs) {
  syncTaskbar(runningJobs);
  const current = runningJobs[0];
  if (current && current.id !== liveFire.jobId) completionScene.stop();
  liveFire.setActive(Boolean(current), current?.id);
  // A recording can be stopped or limited from the top panel, without scrolling to its card.
  const controls = $("live-controls");
  const recording = Boolean(current?.live && !current.stopRequested);
  const controlsKey = recording ? String(current.id) : "";
  if (controls.dataset.job !== controlsKey) {
    controls.dataset.job = controlsKey;
    controls.replaceChildren();
    if (recording) {
      addJobAction(controls, current, "stop");
      controls.append(recordingLimitSelect(current));
      addAction(controls, t("Log"), "quiet", () => showJobLog(current.id), "", "list");
    }
  }
  controls.hidden = !recording;
  if (recording) syncRecordingLimit(controls, current);
  if (!current) return;
  const shown = current.file || current.recording;
  const name = shown ? shown.split(/[\\/]/).pop() : current.url;
  const percent = Math.max(0, Math.min(100, Number(current.percent) || 0));
  $("live-name").textContent = name;
  $("live-name").title = shown || current.url;
  const track = $("live-download").querySelector(".track");
  if (current.live) {
    // A recording has no percent: the time recorded, its size and, with a limit, how much of it is done.
    const elapsed = current.liveSince ? Math.max(0, Date.now() / 1000 - current.liveSince) : 0;
    $("live-more").textContent = current.stopRequested
      ? t("Saving the recording…")
      : [lengthText(elapsed), current.bytes > 0 ? bigSizeText(current.bytes) : ""]
          .filter(Boolean)
          .join(" · ");
    $("live-percent").textContent = t("REC");
    track.setAttribute("aria-valuetext", t("Recording"));
    liveFire.setProgress(current.liveLimit ? (100 * elapsed) / current.liveLimit : 0);
    return;
  }
  const finalizing = isProcessing(current);
  const recentLog = (current.log || []).slice(-12).join("\n");
  const phase = current.stage
    ? processingLabel(current)
    : t(
        /Creating a GIF/i.test(recentLog)
          ? "Creating a GIF"
          : /\[Merger\]/i.test(recentLog)
            ? "Merging video and audio"
            : /\[ExtractAudio\]/i.test(recentLog)
              ? "Creating the audio file"
              : /\[VideoConvertor\]/i.test(recentLog)
                ? "Converting the video"
                : /\[(?:EmbedThumbnail|Metadata|EmbedSubtitle|MoveFiles)\]/i.test(recentLog)
                  ? "Saving metadata"
                  : "Finishing the file",
      );
  $("live-more").textContent = finalizing
    ? phase
    : runningJobs.length > 1
      ? t("+{count} more", { count: runningJobs.length - 1 })
      : [speedText(current.speed), etaText(current.eta)].filter(Boolean).join(" · ");
  $("live-percent").textContent = finalizing ? t("PROCESSING") : Math.round(percent) + "%";
  if (finalizing) track.setAttribute("aria-valuetext", phase);
  else track.removeAttribute("aria-valuetext");
  liveFire.setProgress(finalizing ? 100 : percent);
}
let libraryEditingId = null;
function saveLibraryMeta() {
  persistSection("library", libraryMeta);
}
// The watched channels and playlists; the library reads the collections they fill.
let watches = [];
// A file nobody has organised yet belongs to the collection chosen when it was downloaded.
function libraryEntry(job) {
  return libraryMeta[job.file] || { favorite: false, collection: job.options?.collection || "", tags: [] };
}
// Every collection in use: by files, by downloads on their way and by linked playlists.
function collectionNames() {
  return [
    ...new Set(
      [
        ...Object.values(libraryMeta).map(item => item.collection),
        ...jobs.filter(job => !libraryMeta[job.file]).map(job => job.options?.collection),
        ...watches.map(watch => watch.collection),
      ].filter(Boolean),
    ),
  ].sort((a, b) => a.localeCompare(b));
}
function refreshCollections() {
  const select = $("library-collection"),
    current = select.value;
  const names = collectionNames();
  $("collection-names").replaceChildren(...names.map(name => new Option(name, name)));
  select.replaceChildren(new Option(t("All collections"), ""));
  for (const name of names) select.add(new Option(name, name));
  select.value = names.includes(current) ? current : "";
  renderCollectionSync();
}
// The chosen collection's playlist: one press fetches what is missing; without one, a playlist can be linked.
function renderCollectionSync() {
  const name = $("library-collection").value,
    linked = watches.filter(watch => watch.collection === name && watch.syncs),
    button = $("collection-sync");
  button.hidden = !name;
  if (!name) return;
  const icon = node("span", "icon");
  icon.dataset.icon = linked.length ? "arrow-clockwise" : "link-simple";
  icon.setAttribute("aria-hidden", "true");
  button.replaceChildren(icon, linked.length ? t("Sync") : t("Link a playlist"));
  button.title = linked.length
    ? t("Download what is missing from {title}", { title: linked.map(watch => watch.title).join(", ") })
    : t("New songs of the playlist will download into this collection");
}
async function syncWatches(list, button) {
  button.disabled = true;
  try {
    let added = 0;
    for (const watch of list) if (await invoke("watch_sync", { id: watch.id })) added++;
    message(
      added
        ? t("Checking the playlist. Only what is missing will download.")
        : t("This playlist is already in the queue."),
    );
    await refresh();
  } catch (error) {
    message(errorText(error), true);
  } finally {
    button.disabled = false;
  }
}
$("collection-sync").addEventListener("click", () => {
  const name = $("library-collection").value,
    linked = watches.filter(watch => watch.collection === name && watch.syncs);
  if (linked.length) return syncWatches(linked, $("collection-sync"));
  setWatchMode("list");
  $("watch-collection").value = name;
  $("watch-dialog").showModal();
  $("watch-url").focus();
});
// The collections and tags already in use, offered as one-click choices in Organize. The web view's own
// "saved info" suggestions are turned off for these fields, so the list comes from the library.
function libraryNames() {
  const entries = Object.values(libraryMeta);
  const collections = collectionNames();
  const uses = new Map();
  for (const item of entries) for (const tag of item.tags || []) uses.set(tag, (uses.get(tag) || 0) + 1);
  const tags = [...uses.keys()].sort((a, b) => uses.get(b) - uses.get(a) || a.localeCompare(b)).slice(0, 24);
  return { collections, tags };
}
const editTags = () =>
  $("library-edit-tags")
    .value.split(",")
    .map(value => value.trim())
    .filter(Boolean);
function syncLibraryChips() {
  const collection = $("library-edit-collection").value.trim(),
    tags = new Set(editTags().map(tag => tag.toLocaleLowerCase()));
  for (const chip of $("library-edit-collection-chips").children)
    chip.setAttribute("aria-pressed", String(chip.dataset.value === collection));
  for (const chip of $("library-edit-tag-chips").children)
    chip.setAttribute("aria-pressed", String(tags.has(chip.dataset.value.toLocaleLowerCase())));
}
function libraryChips(host, values, choose) {
  host.replaceChildren(
    ...values.map(value => {
      const chip = node("button", "library-edit-chip", value);
      chip.type = "button";
      chip.dataset.value = value;
      chip.addEventListener("click", event => {
        event.preventDefault();
        choose(value);
        syncLibraryChips();
      });
      return chip;
    }),
  );
  host.hidden = !values.length;
}
function fillLibrarySuggestions() {
  const { collections, tags } = libraryNames();
  $("library-edit-collections").replaceChildren(...collections.map(name => new Option(name, name)));
  libraryChips($("library-edit-collection-chips"), collections.slice(0, 12), name => {
    const field = $("library-edit-collection");
    field.value = field.value.trim() === name ? "" : name;
  });
  libraryChips($("library-edit-tag-chips"), tags, tag => {
    const current = editTags(),
      same = item => item.toLocaleLowerCase() === tag.toLocaleLowerCase();
    $("library-edit-tags").value = (
      current.some(same) ? current.filter(item => !same(item)) : [...current, tag]
    ).join(", ");
  });
}
$("library-edit-collection").addEventListener("input", syncLibraryChips);
$("library-edit-tags").addEventListener("input", syncLibraryChips);
function openLibraryEdit(job) {
  libraryEditingId = job.id;
  const entry = libraryEntry(job);
  $("library-edit-file").textContent = job.file.split(/[\\/]/).pop();
  $("library-edit-collection").value = entry.collection || "";
  $("library-edit-tags").value = (entry.tags || []).join(", ");
  $("library-edit-favorite").checked = !!entry.favorite;
  fillLibrarySuggestions();
  syncLibraryChips();
  $("library-edit-dialog").showModal();
}
// Collections, tags and favorites belong to the file's path, so they follow a file that moves.
function moveLibraryMeta(from, to) {
  if (!from || !to || from === to || !libraryMeta[from]) return;
  libraryMeta[to] = libraryMeta[from];
  delete libraryMeta[from];
  saveLibraryMeta();
}
// Files that are no longer where they were saved: id → whether they can be fetched again on their own.
// Checked when the library opens, when the app comes back into focus and after the list changes.
let libraryMissing = new Map(),
  missingTimer = 0;
async function checkLibraryMissing() {
  if (!invoke) return;
  try {
    const found = new Map((await invoke("library_missing")).map(item => [item.id, item.refetch]));
    const changed =
      found.size !== libraryMissing.size ||
      [...found].some(([id, refetch]) => libraryMissing.get(id) !== refetch);
    libraryMissing = found;
    if (changed) renderMediaLibrary();
  } catch {
    /* The library still works without the check. */
  }
}
function scheduleMissingCheck(delay = 600) {
  clearTimeout(missingTimer);
  missingTimer = setTimeout(checkLibraryMissing, delay);
}
addEventListener("focus", () => {
  if (document.querySelector("main")?.dataset.page === "library") scheduleMissingCheck(200);
});
const fileFolder = file => file.replace(/[\\/][^\\/]*$/, "");
async function locateLibraryFile(job) {
  const open = window.__TAURI__?.dialog?.open;
  if (!open) return;
  const name = job.file.split(/[\\/]/).pop();
  const path = await open({
    multiple: false,
    directory: false,
    title: t("Where is {name} now?", { name }),
    defaultPath: fileFolder(job.file) || undefined,
  }).catch(() => null);
  if (typeof path !== "string" || !path) return;
  try {
    const saved = await invoke("library_locate", { id: job.id, path });
    moveLibraryMeta(job.file, saved);
    message(t("Found. The library now uses the file at its new place."));
    await refresh();
    scheduleMissingCheck(0);
  } catch (error) {
    message(errorText(error), true);
  }
}
async function refetchLibraryFile(job) {
  try {
    await invoke("library_refetch", { id: job.id });
    message(t("Downloading it again. It appears in the library when it finishes."));
    await refresh();
    scheduleMissingCheck(0);
  } catch (error) {
    message(errorText(error), true);
  }
}
// Moves finished files to another folder; the library keeps them, with their collections and tags.
async function moveDownloadsTo(ids, folder) {
  try {
    const report = await invoke("move_downloads", { ids, folder });
    for (const item of report.moved) moveLibraryMeta(item.from, item.to);
    if (report.moved.length)
      message(
        tn("Moved {count} file to {folder}.", "Moved {count} files to {folder}.", report.moved.length, {
          folder,
        }),
      );
    if (report.failed.length)
      message(
        tn(
          "{count} file was not moved: {reason}",
          "{count} files were not moved: {reason}",
          report.failed.length,
          {
            reason: errorText(report.failed[0].error),
          },
        ),
        true,
      );
    if (!report.moved.length && !report.failed.length) message(t("The file is already in that folder."));
    await refresh();
    scheduleMissingCheck(0);
  } catch (error) {
    message(errorText(error), true);
  }
}
async function moveLibraryFile(job) {
  const open = window.__TAURI__?.dialog?.open;
  if (!open) {
    message(t("Folder selection is available in the Deviload app."), true);
    return;
  }
  const folder = await open({
    directory: true,
    multiple: false,
    title: t("Move to which folder?"),
    defaultPath: fileFolder(job.file) || undefined,
  }).catch(() => null);
  if (typeof folder === "string" && folder) await moveDownloadsTo([job.id], folder);
}
$("library-clean-missing").addEventListener("click", async () => {
  const ids = jobs.filter(job => inLibrary(job) && libraryMissing.has(job.id)).map(job => job.id);
  let removed = 0;
  for (const id of ids) {
    try {
      await invoke("remove_from_library", { id, deleteFile: false });
      removed++;
    } catch {
      /* One entry that cannot be removed does not stop the others. */
    }
  }
  if (removed)
    message(
      tn(
        "Removed {count} entry whose file was gone.",
        "Removed {count} entries whose files were gone.",
        removed,
      ),
    );
  await refresh();
  scheduleMissingCheck(0);
});
$("library-edit-close").addEventListener("click", () => $("library-edit-dialog").close());
$("library-edit-save").addEventListener("click", () => {
  const job = jobs.find(item => item.id === libraryEditingId);
  if (!job) return;
  libraryMeta[job.file] = {
    favorite: $("library-edit-favorite").checked,
    collection: $("library-edit-collection").value.trim().slice(0, 40),
    tags: [
      ...new Set(
        $("library-edit-tags")
          .value.split(",")
          .map(value => value.trim().slice(0, 30))
          .filter(Boolean),
      ),
    ].slice(0, 10),
  };
  saveLibraryMeta();
  $("library-edit-dialog").close();
  refreshCollections();
  renderMediaLibrary();
});
$("library-collection").addEventListener("change", () => {
  renderCollectionSync();
  renderMediaLibrary();
});
try {
  $("library-sort").value = localStorage.getItem("deviload-library-sort") || "new";
} catch {
  /* storage unavailable */
}
// Large tiles, small tiles or a list: the same cards, laid out by CSS.
function setLibraryView(view) {
  $("media-library-grid").dataset.view = view;
  for (const button of document.querySelectorAll("[data-library-view]")) {
    button.classList.toggle("selected", button.dataset.libraryView === view);
    button.setAttribute("aria-pressed", String(button.dataset.libraryView === view));
  }
}
try {
  setLibraryView(
    ["large", "small", "list"].includes(localStorage.getItem("deviload-library-view"))
      ? localStorage.getItem("deviload-library-view")
      : "large",
  );
} catch {
  setLibraryView("large");
}
for (const button of document.querySelectorAll("[data-library-view]")) {
  button.addEventListener("click", () => {
    setLibraryView(button.dataset.libraryView);
    try {
      localStorage.setItem("deviload-library-view", button.dataset.libraryView);
    } catch {
      /* storage unavailable */
    }
  });
}
$("library-sort").addEventListener("change", () => {
  try {
    localStorage.setItem("deviload-library-sort", $("library-sort").value);
  } catch {
    /* storage unavailable */
  }
  renderMediaLibrary();
});
// Files finished before sizes were recorded get measured once, the first time the library opens.
let libraryMeasured = false;
$("library-tab").addEventListener("click", async () => {
  scheduleMissingCheck(0);
  if (libraryMeasured || !invoke) return;
  libraryMeasured = true;
  try {
    if (await invoke("measure_library")) await refresh();
  } catch {
    libraryMeasured = false;
  }
});
refreshCollections();
const libraryCovers = createLibraryCovers((...args) => invoke(...args)),
  openLibraryCard = wireLibraryCard({
    invoke: (...args) => invoke(...args),
    node,
    lengthText,
    sizeText: bigSizeText,
    actions(host, job, close) {
      const go = action => () => {
        close();
        action();
      };
      addAction(
        host,
        t("Watch"),
        "primary small",
        go(() => openPlayer(job.id)),
        "",
        "play",
      );
      addAction(
        host,
        t("Organize"),
        "outline small",
        go(() => openLibraryEdit(job)),
        "",
        "pencil-simple",
      );
      addAction(
        host,
        t("Show in folder"),
        "outline small",
        () => invoke("reveal_download", { id: job.id }).catch(error => message(errorText(error), true)),
        "",
        "folder-open",
      );
    },
  });
let libraryKey = "",
  libraryFiles = "";
function renderMediaLibrary() {
  const done = jobs.filter(inLibrary);
  $("media-library-total").textContent = String(done.length);
  $("clear-library").hidden = !done.length;
  // A new or changed file list is checked for files that are gone, a moment after it settles.
  const files = done.map(job => `${job.id}:${job.file}`).join("|");
  if (files !== libraryFiles) {
    libraryFiles = files;
    scheduleMissingCheck();
  }
  const missingCount = done.filter(job => libraryMissing.has(job.id)).length;
  $("library-clean-missing").hidden = !missingCount;
  $("library-clean-missing-text").textContent = tn(
    "Remove {count} missing file",
    "Remove {count} missing files",
    missingCount,
  );
  let visible = done.filter(job => {
    if (mediaFilter === "audio" && !isLibraryAudio(job)) return false;
    if (mediaFilter === "video" && isLibraryAudio(job)) return false;
    const entry = libraryEntry(job);
    if (mediaFilter === "favorite" && !entry.favorite) return false;
    if ($("library-collection").value && entry.collection !== $("library-collection").value) return false;
    return [job.file, job.url, entry.collection, ...(entry.tags || [])]
      .join(" ")
      .toLocaleLowerCase()
      .includes(mediaSearch);
  });
  const order = $("library-sort").value;
  const name = job => job.file.split(/[\\/]/).pop().toLocaleLowerCase();
  // Grouped by channel: channels A to Z, files without one last, newest first inside a channel.
  const channelOf = job => (job.channel || "").trim();
  const byChannel = (a, b) =>
    !channelOf(a) - !channelOf(b) || channelOf(a).localeCompare(channelOf(b)) || b.id - a.id;
  const compare =
    {
      new: (a, b) => b.id - a.id,
      old: (a, b) => a.id - b.id,
      size: (a, b) => (b.bytes || 0) - (a.bytes || 0),
      length: (a, b) => (b.duration || 0) - (a.duration || 0),
      playlist: (a, b) => (b.libraryParent || b.id) - (a.libraryParent || a.id) || a.id - b.id,
      name: (a, b) => name(a).localeCompare(name(b)),
      channel: byChannel,
    }[order] || ((a, b) => b.id - a.id);
  visible = ["new", "playlist"].includes(order) ? orderLibrary(visible, jobs, order) : visible.sort(compare);
  const total = done.reduce((sum, job) => sum + (job.bytes > 1 ? job.bytes : 0), 0);
  $("media-library-size").textContent = total ? t("Takes {size}.", { size: bigSizeText(total) }) : "";
  cinemaIds = visible.map(job => job.id);
  // The queue is polled every second; rebuilding unchanged cards resets hover and closes open menus.
  const key = JSON.stringify([
    t("More"),
    done.length,
    order,
    visible.map(job => [
      job.id,
      job.file,
      job.url,
      job.bytes,
      job.duration,
      job.channel,
      libraryEntry(job),
      libraryMissing.get(job.id),
    ]),
  ]);
  if (key === libraryKey) return;
  libraryKey = key;
  refreshCollections();
  libraryCovers.reset();
  const grid = $("media-library-grid");
  grid.replaceChildren();
  $("media-library-empty").hidden = visible.length > 0;
  $("media-library-empty-text").textContent = done.length
    ? t("Nothing matches your search.")
    : t("Files appear here once downloads finish.");
  setPose($("library-mascot"), done.length ? "look" : "front");
  let group = null,
    groupNumber = 0,
    destination = grid;
  for (const job of visible) {
    if (
      ["channel", "playlist"].includes(order) &&
      (order === "playlist" ? String(job.libraryParent || job.id) : channelOf(job)) !== group
    ) {
      group = order === "playlist" ? String(job.libraryParent || job.id) : channelOf(job);
      const count = visible.filter(
        item => (order === "playlist" ? String(item.libraryParent || item.id) : channelOf(item)) === group,
      ).length;
      const heading = node(
        order === "playlist" ? "summary" : "h3",
        "library-group",
        order === "playlist" ? t("Download group {id}", { id: ++groupNumber }) : group || t("No channel"),
      );
      heading.append(node("span", "", String(count)));
      if (order === "playlist") {
        const section = node("details", "library-playlist");
        section.open = true;
        destination = node("div", "library-playlist-files");
        section.append(heading, destination);
        grid.append(section);
      } else {
        destination = grid;
        grid.append(heading);
      }
    }
    const missing = libraryMissing.has(job.id);
    const card = node("article", "media-library-item" + (missing ? " is-missing" : ""));
    const art = node("div", "media-library-art");
    const fallback = node("span", "media-art-symbol", isLibraryAudio(job) ? "♫" : "▶");
    fallback.setAttribute("aria-hidden", "true");
    art.append(fallback);
    const preview = mediaPreview(job.url);
    if (preview) {
      const image = node("img");
      image.src = preview;
      image.alt = "";
      image.loading = "lazy";
      image.referrerPolicy = "no-referrer";
      image.addEventListener("error", () => image.remove());
      art.append(image);
    }
    if (!missing) {
      libraryCovers.add(art, job, !!preview);
      art.tabIndex = 0;
      art.setAttribute("role", "button");
      art.title = art.ariaLabel = t("File details");
      art.addEventListener("click", () => openLibraryCard(job));
      art.addEventListener("keydown", event => {
        if (event.key !== "Enter" && event.key !== " ") return;
        event.preventDefault();
        openLibraryCard(job);
      });
    }
    const type = node(
      "span",
      "media-library-type",
      isLibraryAudio(job) ? t("AUDIO") : /\.gif$/i.test(job.file) ? "GIF" : t("VIDEO"),
    );
    art.append(type);
    if (missing) art.append(node("span", "media-library-missing", t("File not found")));
    const info = node("div", "media-library-info");
    const name = node("h3", "", job.file.split(/[\\/]/).pop());
    name.title = job.file;
    let source = job.url;
    try {
      source = new URL(job.url).hostname.replace(/^www\./, "");
    } catch {
      /* Keep original source. */
    }
    const facts = [
      job.duration > 0 ? lengthText(job.duration) : "",
      job.bytes > 1 ? bigSizeText(job.bytes) : "",
    ].filter(Boolean);
    info.append(name, node("p", "", [source, ...facts].filter(Boolean).join(" · ")));
    const entry = libraryEntry(job);
    const tags = [entry.favorite ? "★" : "", entry.collection, ...(entry.tags || [])].filter(Boolean);
    if (tags.length) info.append(node("p", "library-tags", tags.join(" · ")));
    const buttons = node("div", "media-library-actions");
    // A file that is gone offers to find it again instead of playing it.
    if (missing)
      addAction(
        buttons,
        t("Locate file"),
        "quiet library-watch",
        () => locateLibraryFile(job),
        t("Point to where the file is now"),
        "magnifying-glass",
      );
    else addAction(buttons, t("Watch"), "quiet library-watch", () => openPlayer(job.id), "", "play");
    const more = node("details", "library-more");
    const moreActions = node("div", "library-more-actions");
    more.append(node("summary", "", t("More")), moreActions);
    more.addEventListener("keydown", event => {
      if (event.key === "Escape") {
        event.stopPropagation();
        more.open = false;
        more.querySelector("summary").focus();
      }
    });
    if (missing && libraryMissing.get(job.id))
      addAction(
        moreActions,
        t("Download again"),
        "quiet",
        () => refetchLibraryFile(job),
        t("Fetch this file again into the folder it was saved to"),
        "download-simple",
      );
    if (!missing)
      addAction(
        moreActions,
        t("To phone · QR"),
        "quiet",
        () => startShare(job.id),
        t("Open a QR code to send this file to a phone"),
        "phone-qr",
      );
    addAction(moreActions, t("Organize"), "quiet", () => openLibraryEdit(job), "", "pencil-simple");
    if (!missing) addAction(moreActions, t("File details"), "quiet", () => openLibraryCard(job), "", "files");
    if (!missing)
      addAction(
        moreActions,
        t("Move to…"),
        "quiet",
        () => moveLibraryFile(job),
        t("Move the file to another folder and keep it in the library"),
        "folder-open",
      );
    if (!missing) {
      addAction(
        moreActions,
        t("Show in folder"),
        "quiet",
        async () => {
          try {
            await invoke("reveal_download", { id: job.id });
          } catch (error) {
            message(errorText(error), true);
          }
        },
        "",
        "folder-open",
      );
      addAction(
        moreActions,
        t("Convert"),
        "quiet",
        () => openConverter([job.file]),
        t("MP4, MP3, GIF or a smaller file"),
        "arrows-left-right",
      );
      if (isAudioJob(job))
        addAction(moreActions, t("Audio"), "quiet", () => openAudioTools(job.id), "", "music-notes");
      else if (isVideoJob(job))
        addAction(moreActions, "Devil Cut", "quiet", () => devilCut.open(job.id), "", "scissors");
    }
    addAction(moreActions, t("Remove from library"), "quiet", () => askRemove(job, "library"), "", "trash");
    buttons.append(more);
    info.append(buttons);
    card.append(art, info);
    destination.append(card);
  }
}
// Removing a finished file asks once whether it leaves the disk too. The task disappears at once
// and can be brought back for a few seconds; only then is it removed and its file sent to the trash.
function jobFileCount(job) {
  return new Set([job.file, ...(job.downloads || []).map(([, file]) => file)].filter(Boolean)).size;
}
function askRemove(job, from) {
  document.querySelectorAll(".library-more[open]").forEach(menu => {
    menu.open = false;
  });
  const dialog = $("remove-dialog");
  $("remove-title").textContent = t(
    from === "library" ? "Remove from the library?" : "Remove from the queue?",
  );
  $("remove-file").textContent = job.file.split(/[\\/]/).pop();
  $("remove-disk-label").textContent = tn(
    "Also delete the file from the disk",
    "Also delete {count} files from the disk",
    from === "library" ? 1 : jobFileCount(job),
  );
  $("remove-disk").checked = false;
  dialog.dataset.jobId = String(job.id);
  dialog.dataset.from = from;
  dialog.showModal();
}
$("remove-cancel").addEventListener("click", () => $("remove-dialog").close());
$("remove-confirm").addEventListener("click", () => {
  const dialog = $("remove-dialog");
  dialog.close();
  removeLater(Number(dialog.dataset.jobId), dialog.dataset.from, $("remove-disk").checked);
});
function removeLater(id, from, deleteFile) {
  if (pendingRemovals.has(id)) return;
  pendingRemovals.set(
    id,
    setTimeout(async () => {
      pendingRemovals.delete(id);
      try {
        await invoke(from === "library" ? "remove_from_library" : "remove_job", { id, deleteFile });
      } catch (error) {
        message(errorText(error), true);
      }
      await refresh();
    }, REMOVE_DELAY),
  );
  render({ jobs });
  const text = deleteFile
    ? t("Removed. The file goes to the trash.")
    : from === "library"
      ? t("Removed from the library. The file stays on the disk.")
      : t("Removed from the queue.");
  message(text, false, {
    label: t("Undo"),
    run: () => {
      clearTimeout(pendingRemovals.get(id));
      pendingRemovals.delete(id);
      refresh();
    },
  });
}
$("clear-library").addEventListener("click", async () => {
  const ask = window.__TAURI__?.dialog?.ask;
  if (
    ask &&
    !(await ask(t("Clear the library? The files stay on the disk, only the list is emptied."), {
      title: "Deviload",
      kind: "warning",
    }))
  )
    return;
  try {
    await invoke("clear_library");
    await refresh();
    message(t("The library is empty. The files stay on the disk."));
  } catch (error) {
    message(errorText(error), true);
  }
});
$("find-duplicates").addEventListener("click", async () => {
  if (!invoke) return;
  const button = $("find-duplicates"),
    results = $("duplicate-results");
  button.disabled = true;
  results.hidden = false;
  results.replaceChildren(node("p", "", t("Comparing finished files byte by byte…")));
  try {
    const groups = await invoke("find_duplicates");
    results.replaceChildren();
    if (!groups.length) {
      results.append(node("p", "", t("The library has no identical files.")));
      return;
    }
    results.append(
      node("strong", "", t("Duplicate groups: {count}. No files are deleted.", { count: groups.length })),
    );
    for (const group of groups) {
      const article = node("div", "duplicate-group");
      article.append(
        node(
          "p",
          "",
          t("{count} files · {size} MB each", {
            count: group.files.length,
            size: (group.bytes / 1048576).toFixed(1),
          }),
        ),
      );
      const list = node("ul");
      for (const file of group.files) list.append(node("li", "", file));
      article.append(list);
      results.append(article);
    }
  } catch (error) {
    results.replaceChildren(node("p", "", errorText(error)));
  } finally {
    button.disabled = false;
  }
});
function openMediaLibrary() {
  navigate("library");
  pop($("media-library-title"));
}
$("library-tab").addEventListener("click", openMediaLibrary);
$("media-library-search").addEventListener("input", event => {
  mediaSearch = event.target.value.toLocaleLowerCase().trim();
  renderMediaLibrary();
});
for (const button of document.querySelectorAll("[data-media-filter]")) {
  button.addEventListener("click", () => {
    mediaFilter = button.dataset.mediaFilter;
    for (const peer of document.querySelectorAll("[data-media-filter]")) {
      peer.classList.toggle("selected", peer === button);
      peer.setAttribute("aria-pressed", String(peer === button));
    }
    renderMediaLibrary();
  });
}
window.addEventListener(
  "scroll",
  () => document.documentElement.classList.toggle("is-scrolled", scrollY > 4),
  { passive: true },
);
// Windows draws its own window buttons; on macOS the system buttons sit over the page. Both move
// the window by the strip on top.
const macWindow = Boolean(invoke) && navigator.userAgent.includes("Mac OS X");
if (invoke && (navigator.userAgent.includes("Windows") || macWindow)) {
  document.documentElement.classList.add("custom-window");
  if (macWindow) document.documentElement.classList.add("mac-window");
  else {
    $("window-chrome").hidden = false;
    const controls = {
      "window-minimize": "minimize",
      "window-maximize": "toggle_maximize",
      "window-close": "close",
    };
    for (const [id, action] of Object.entries(controls)) {
      $(id).addEventListener("click", () =>
        invoke("window_action", { action }).catch(error => message(errorText(error), true)),
      );
    }
  }
  // Moving the window must not start a text selection: on macOS the page never sees the button
  // go up again, and the selection then runs over the whole page.
  // The second press of a double click maximizes or restores here: once the first press has handed the mouse to
  // the system for moving the window, the page never hears a double click of its own. macOS zooms by itself.
  const dragWindow = event => {
    if (event.button !== 0) return;
    event.preventDefault();
    if (event.detail === 2) {
      if (!macWindow) invoke("window_action", { action: "toggle_maximize" }).catch(() => {});
      return;
    }
    invoke("window_action", { action: "start_dragging" }).catch(() => {});
  };
  document.querySelector(".window-drag-strip")?.addEventListener("mousedown", dragWindow);
  // Any empty part of the top bar moves the window, not just the bar element itself.
  // Controls, the search field and menus that open from the bar keep their own clicks.
  const topbar = document.querySelector(".topbar");
  const interactive =
    "button,a,input,select,textarea,label,summary,form,[role=button],[role=menu],[role=menuitem],[role=menuitemradio],[popover],dialog,[contenteditable]";
  const draggable = event => topbar.contains(event.target) && !event.target.closest(interactive);
  topbar.addEventListener("mousedown", event => {
    if (draggable(event)) dragWindow(event);
  });
  // An open dialog covers the top bar; its header moves the window (the dimmed area around it: below).
  document.addEventListener("mousedown", event => {
    const dialog = event.button === 0 ? event.target.closest?.("dialog[open]") : null;
    if (!dialog) return;
    const header =
      event.target.closest(".dialog-head, .music-stage-header") &&
      !event.target.closest("button, input, select, textarea, a, summary, label");
    if (header) dragWindow(event);
  });
}
// A click on the dimmed area around a window closes it, as Escape does: a long settings page scrolls its close
// button away. Pressed and moved instead, the area still moves the app's window where the app draws its own frame.
document.addEventListener("mousedown", event => {
  const dialog = event.target;
  if (event.button !== 0 || !(dialog instanceof HTMLDialogElement) || !dialog.open) return;
  const box = dialog.getBoundingClientRect();
  if (
    event.clientX >= box.left &&
    event.clientX <= box.right &&
    event.clientY >= box.top &&
    event.clientY <= box.bottom
  )
    return;
  event.preventDefault();
  const start = { x: event.clientX, y: event.clientY };
  const stop = () => {
    removeEventListener("mousemove", move, true);
    removeEventListener("mouseup", up, true);
  };
  const move = moved => {
    if (Math.hypot(moved.clientX - start.x, moved.clientY - start.y) < 5) return;
    stop();
    if (invoke && (navigator.userAgent.includes("Windows") || macWindow))
      invoke("window_action", { action: "start_dragging" }).catch(() => {});
  };
  const up = () => {
    stop();
    if (dialog.open && dialog.dispatchEvent(new Event("cancel", { cancelable: true }))) dialog.close();
  };
  addEventListener("mousemove", move, true);
  addEventListener("mouseup", up, true);
});
async function refresh() {
  if (!invoke) return;
  try {
    render(await invoke("snapshot"));
  } catch (error) {
    message(errorText(error), true);
  }
}
$("job-search").addEventListener("input", event => {
  search = event.target.value;
  render({ jobs });
});
for (const [filter, [id]] of Object.entries(filters)) {
  $(id).addEventListener("click", () => {
    navigate("downloads");
    if (currentFilter === filter) {
      heroOrb.bump();
      return;
    }
    currentFilter = filter;
    for (const [name, [buttonId]] of Object.entries(filters)) {
      $(buttonId).classList.toggle("selected", name === filter);
      $(buttonId).setAttribute("aria-pressed", String(name === filter));
    }
    taskOrbs.forEach(orb => orb.destroy());
    taskOrbs.clear();
    $("jobs").replaceChildren();
    render({ jobs });
    pop($("queue-title"));
    if (!$("empty").hidden) pop($("empty"), 12);
  });
}
function buildDownloadRequest() {
  const mode = $("cookies-mode").value;
  const clipEnabled = $("clip-enabled").checked;
  const clipStart = clipEnabled ? parseClipTime($("clip-start").value) : null;
  const clipEnd = clipEnabled ? parseClipTime($("clip-end").value) : null;
  if (
    clipEnabled &&
    (!Number.isFinite(clipStart) || !Number.isFinite(clipEnd) || clipEnd - clipStart < 0.1 || clipStart < 0)
  )
    throw new Error(t("Enter valid clip boundaries, for example from 00:30 to 01:15."));
  if (
    clipEnabled &&
    $("clip-output").value === "gif" &&
    (clipEnd - clipStart > 60 || isAudioQuality(quality))
  )
    throw new Error(t("GIF: pick video and a clip of up to 60 seconds."));
  const inputUrls = $("urls").value.trim().split(/\s+/).filter(Boolean);
  if (
    (selectedFormat || downloadDetails.read().audioFormatId) &&
    (inputUrls.length !== 1 || inputUrls[0] !== (selectedFormat?.url || inspectedAddress))
  ) {
    throw new Error(
      t("The selected stream belongs to one checked link. Check the link again or clear the choice."),
    );
  }
  const options = {
    folder: $("folder").value.trim(),
    quality,
    profile: $("profile").value,
    playlist: $("playlist").checked,
    container: $("container-select").value,
    playlistItems: $("playlist").checked ? $("playlist-items").value.trim() : "",
    splitChapters: $("split-chapters").checked,
    subtitles: $("subtitles").checked,
    sponsorblock: $("sponsorblock").checked,
    archive: $("archive").checked,
    cookies: mode === "file" ? $("cookies").value.trim() : mode === "account" ? signedInPath || "" : "",
    cookiesAccount: mode === "account",
    cookiesBrowser: ["chrome", "edge", "firefox", "brave", "safari"].includes(mode) ? mode : "",
    rateMbps: Number($("rate").value),
    clipStart,
    clipEnd,
    clipFormat: clipEnabled ? $("clip-output").value : "source",
    folderRule: $("folder-rule").value,
    nameRule: $("name-rule").value,
    formatId: selectedFormat?.id || "",
    formatHasAudio: !!selectedFormat?.hasAudio,
    collection: $("download-collection").value.trim().slice(0, 40),
    ...downloadDetails.read(),
  };
  options.sourceSize =
    inputUrls.length === 1 && inputUrls[0] === inspectedAddress && Date.now() - inspectedAt < 600000
      ? sourceEstimate(inspectedInfo, options, inspectedAddress, inspectedOptionsKey)
      : null;
  const startValue = $("start-at").value;
  const scheduledAt = startValue ? Math.floor(new Date(startValue).getTime() / 1000) : null;
  if (startValue && (!Number.isFinite(scheduledAt) || scheduledAt <= Date.now() / 1000)) {
    throw new Error(t("Pick a time in the future."));
  }
  const liveLimit = Number($("record-length").value),
    repeatDaily = $("repeat-daily").checked;
  if (repeatDaily && !liveLimit) throw new Error(t("A daily recording needs a recording length"));
  return {
    text: $("urls").value,
    options,
    parallel: Number($("parallel").value),
    scheduledAt,
    autoRetry: $("auto-retry").checked,
    liveLimit,
    repeatDaily,
    estimatedBytes: null,
  };
}
function showPreflight(report) {
  const panel = $("preflight-status");
  panel.replaceChildren();
  panel.hidden = false;
  panel.classList.toggle("blocked", !report.ready);
  const free =
    report.availableBytes === null
      ? t("unknown")
      : t("{size} GB", { size: (report.availableBytes / 1073741824).toFixed(1) });
  panel.append(
    node("strong", "", report.ready ? t("Ready to download · {free} free", { free }) : t("Needs fixes")),
  );
  if (report.estimatedBytes)
    panel.append(
      node(
        "p",
        "",
        t("Source download: {size}", {
          size: (report.approximate ? "≈" : "") + sizeText(report.estimatedBytes),
        }),
      ),
    );
  if (report.queueBytes)
    panel.append(
      node("p", "", t("Existing queue on this disk: {size}", { size: "≈" + sizeText(report.queueBytes) })),
    );
  if (report.estimatedBytes || report.queueBytes)
    panel.append(
      node(
        "p",
        "",
        t("Working disk budget for known sizes: {size}", { size: "≈" + sizeText(report.requiredBytes) }),
      ),
    );
  if (report.unknownItems)
    panel.append(
      node("p", "", t("Items or playlists with unknown size: {count}", { count: report.unknownItems })),
    );
  for (const item of [...report.blockers, ...report.warnings])
    panel.append(node("p", "", translateMessage(item)));
}
async function preflightRequest(request) {
  const links = linksIn(request.text);
  if (
    links.length === 1 &&
    !request.options.playlist &&
    (links[0] !== inspectedAddress ||
      inspectionKey(request.options) !== inspectedOptionsKey ||
      Date.now() - inspectedAt >= 600000)
  )
    await inspectLink(links[0]);
  if (
    links.length === 1 &&
    links[0] === inspectedAddress &&
    inspectionKey(request.options) === inspectedOptionsKey &&
    inspectedInfo &&
    !inspectedInfo.isList
  ) {
    if (
      request.options.audioFormatId &&
      !inspectedInfo.formats.some(format => format.id === request.options.audioFormatId)
    )
      throw Error(t("Stream {id} is unavailable in this preview", { id: request.options.audioFormatId }));
    if (
      request.options.audioLanguage &&
      !request.options.audioFormatId &&
      inspectedInfo.formats.length &&
      !inspectedInfo.formats.some(
        format =>
          format.hasAudio &&
          (format.language === request.options.audioLanguage ||
            format.language?.startsWith(request.options.audioLanguage + "-")),
      )
    )
      throw Error(
        t(
          "This preview has no audio track in the preferred language. Choose another language before downloading.",
        ),
      );
  }
  request.options.sourceSize =
    links.length === 1 && links[0] === inspectedAddress
      ? sourceEstimate(inspectedInfo, request.options, links[0], inspectedOptionsKey)
      : null;
  const report = await invoke("preflight_download", {
    text: request.text,
    options: request.options,
    estimatedBytes: request.estimatedBytes,
  });
  showPreflight(report);
  return report;
}
$("preflight").addEventListener("click", async () => {
  if (!invoke) {
    message(t("The check is available in the app."), true);
    return;
  }
  const button = $("preflight");
  button.disabled = true;
  try {
    const report = await preflightRequest(buildDownloadRequest());
    message(
      report.ready ? t("Check passed.") : report.blockers.map(translateMessage).join(" "),
      !report.ready,
    );
  } catch (error) {
    $("preflight-status").hidden = true;
    message(errorText(error), true);
  } finally {
    button.disabled = false;
  }
});
$("add").addEventListener("click", async () => {
  if (!invoke) {
    message(t("Open the installed Deviload app to download."), true);
    return;
  }
  if (!linkField.value.trim()) {
    linkField.focus();
    message(t("Paste a link first."), true);
    return;
  }
  showDownloads();
  const button = $("add");
  button.disabled = true;
  button.classList.add("is-busy");
  try {
    const request = buildDownloadRequest();
    const report = await preflightRequest(request);
    if (!report.ready) {
      setDrawer(true);
      throw new Error(report.blockers.map(translateMessage).join(" "));
    }
    const count = await invoke("enqueue", {
      text: request.text,
      options: request.options,
      parallel: request.parallel,
      scheduledAt: request.scheduledAt,
      autoRetry: request.autoRetry,
      liveLimit: request.liveLimit,
      repeatDaily: request.repeatDaily,
    });
    message(count ? t("Tasks added: {count}", { count }) : t("These links are already in the queue."));
    if (count) {
      setDrawer(false);
      $("start-at").value = "";
      selectedFormat = null;
      $("preflight-status").hidden = true;
      $("record-length").value = "0";
      $("repeat-daily").checked = false;
      $("download-collection").value = "";
      linkField.value = "";
      linkField.dispatchEvent(new Event("input"));
    }
    await refresh();
  } catch (error) {
    message(errorText(error), true);
  } finally {
    button.disabled = false;
    button.classList.remove("is-busy");
  }
});
$("clear").addEventListener("click", async () => {
  if (!invoke) return;
  try {
    await invoke("clear_finished");
    await refresh();
    message(t("Finished and cancelled tasks left the queue. Finished files stay in the library."));
  } catch (error) {
    message(errorText(error), true);
  }
});
$("close-log").addEventListener("click", () => $("log-dialog").close());
// Log tools: the log itself and the exact yt-dlp call, for bug reports.
let logJobId = null;
async function copyText(text, done) {
  try {
    const writeText =
      window.__TAURI__?.clipboardManager?.writeText ||
      navigator.clipboard?.writeText?.bind(navigator.clipboard);
    if (!writeText) throw new Error(t("The clipboard is unavailable"));
    await writeText(text);
    message(done);
  } catch (error) {
    message(errorText(error), true);
  }
}
$("copy-log").addEventListener("click", () => copyText($("log-content").textContent, t("Log copied")));
$("copy-command").addEventListener("click", async () => {
  if (!invoke || logJobId === null) return;
  try {
    await copyText(await invoke("job_command", { id: logJobId }), t("yt-dlp command copied"));
  } catch (error) {
    message(errorText(error), true);
  }
});
// A text file with links, for example a list saved from a browser.
$("load-links").addEventListener("click", async () => {
  const open = window.__TAURI__?.dialog?.open;
  if (!open || !invoke) return;
  try {
    const path = await open({
      multiple: false,
      directory: false,
      filters: [{ name: t("Text files"), extensions: ["txt", "csv", "m3u", "m3u8"] }],
    });
    if (typeof path !== "string" || !path) return;
    const text = await invoke("read_link_list", { path });
    const found = [...new Set(text.match(/https?:\/\/[^\s"'<>,;]+/gi) || [])].slice(0, 500);
    if (!found.length) {
      message(t("No links found in the file"), true);
      return;
    }
    addLinks(found.join(" "));
    message(tn("Loaded {count} link", "Loaded {count} links", found.length));
  } catch (error) {
    message(errorText(error), true);
  }
});
// Start with the system, in the tray. The switch is named the way each system names it.
function syncAutostartLabel() {
  const label = navigator.userAgent.includes("Mac OS X")
    ? t("Open at login")
    : navigator.userAgent.includes("Windows")
      ? t("Start with Windows")
      : t("Start at login");
  $("autostart-label").textContent = label;
  $("autostart-toggle").setAttribute("aria-label", label);
}
syncAutostartLabel();
onLanguageChange(syncAutostartLabel);
async function syncAutostart() {
  if (!invoke) return;
  try {
    $("autostart-toggle").setAttribute("aria-checked", String(await invoke("autostart_status")));
  } catch {
    /* not available */
  }
}
$("autostart-toggle").addEventListener("click", async () => {
  const next = $("autostart-toggle").getAttribute("aria-checked") !== "true";
  try {
    const enabled = await invoke("set_autostart", { enabled: next });
    $("autostart-toggle").setAttribute("aria-checked", String(enabled));
    if (enabled) {
      // In the tray, closing the window keeps Deviload running.
      if ($("tray-toggle").getAttribute("aria-checked") !== "true") $("tray-toggle").click();
    }
  } catch (error) {
    message(errorText(error), true);
  }
});
syncAutostart();
// Watched channels and playlists
function agoText(seconds) {
  const minutes = Math.round((Date.now() / 1000 - seconds) / 60);
  const format = new Intl.RelativeTimeFormat(locale(), { numeric: "auto" });
  if (minutes < 60) return format.format(-Math.max(0, minutes), "minute");
  if (minutes < 48 * 60) return format.format(-Math.round(minutes / 60), "hour");
  return format.format(-Math.round(minutes / 1440), "day");
}
function renderWatches() {
  $("watch-count").textContent = String(watches.length);
  $("watch-count").hidden = !watches.length;
  const list = $("watch-list");
  list.replaceChildren(
    ...watches.map(watch => {
      const row = node("div", "watch-item" + (watch.error ? " has-error" : ""));
      const text = node("div");
      text.append(node("strong", "", watch.title));
      text.title = watch.url;
      const quality = labelFor(watch.quality);
      const artist = watch.kind === "artist";
      const meta = [
        watch.collection ? t("Collection: {name}", { name: watch.collection }) : "",
        artist ? t("Artist") + " · " + quality : quality,
        watch.checkedAt ? t("checked {time}", { time: agoText(watch.checkedAt) }) : t("not checked yet"),
        artist
          ? tn("{count} album in the queue", "{count} albums in the queue", watch.queued)
          : tn("{count} new video downloaded", "{count} new videos downloaded", watch.queued),
      ];
      text.append(node("small", "", meta.filter(Boolean).join(" · ")));
      if (watch.error) text.append(node("small", "watch-error", translateMessage(watch.error)));
      const check = node("button", "quiet small", t("Check now"));
      check.type = "button";
      check.addEventListener("click", async () => {
        check.disabled = true;
        check.classList.add("is-busy");
        try {
          setPose($("watch-mascot"), "working");
          const count = await invoke("watch_check", { id: watch.id });
          setPose($("watch-mascot"), count ? "victory" : "look", count ? "look" : null);
          if (artist)
            message(
              count ? tn("Queued {count} new album", "Queued {count} new albums", count) : t("No new albums"),
            );
          else
            message(
              count ? tn("Queued {count} new video", "Queued {count} new videos", count) : t("No new videos"),
            );
        } catch (error) {
          message(errorText(error), true);
        } finally {
          check.disabled = false;
          check.classList.remove("is-busy");
        }
      });
      const remove = node("button", "quiet small icon-only");
      remove.type = "button";
      remove.setAttribute("aria-label", t("Stop watching"));
      remove.title = t("Stop watching");
      const icon = node("span", "icon");
      icon.dataset.icon = "trash";
      remove.append(icon);
      remove.addEventListener("click", () =>
        invoke("watch_remove", { id: watch.id }).catch(error => message(errorText(error), true)),
      );
      row.append(text);
      if (watch.syncs) {
        const sync = node("button", "quiet small", t("Sync"));
        sync.type = "button";
        sync.title = t("Download what is missing from {title}", { title: watch.title });
        sync.addEventListener("click", () => syncWatches([watch], sync));
        row.append(sync);
      }
      row.append(check, remove);
      return row;
    }),
  );
}
async function refreshWatches() {
  if (!invoke) return;
  try {
    watches = await invoke("watch_list");
  } catch {
    watches = [];
  }
  renderWatches();
  refreshCollections();
}
function labelFor(value) {
  return (
    { best: t("Best quality"), mp3: "MP3", opus: "Opus", flac: "FLAC", wav: "WAV" }[value] || value + "p"
  );
}
let watchMode = "list";
function setWatchMode(mode) {
  watchMode = mode;
  for (const button of document.querySelectorAll("[data-watch-mode]")) {
    button.classList.toggle("selected", button.dataset.watchMode === mode);
    button.setAttribute("aria-pressed", String(button.dataset.watchMode === mode));
  }
  const artist = mode === "artist";
  $("watch-help-list").hidden = artist;
  $("watch-help-artist").hidden = !artist;
  $("watch-backfill-row").hidden = !artist;
  const label = t(artist ? "Artist channel link" : "Channel or playlist link");
  $("watch-url").placeholder = label;
  $("watch-url").setAttribute("aria-label", label);
}
for (const button of document.querySelectorAll("[data-watch-mode]"))
  button.addEventListener("click", () => setWatchMode(button.dataset.watchMode));
onLanguageChange(() => setWatchMode(watchMode));
async function addWatch(address, button, artist = false) {
  if (!invoke) return;
  let options;
  try {
    options = buildDownloadRequest().options;
    if ($("watch-dialog").open) options.collection = $("watch-collection").value.trim().slice(0, 40);
  } catch (error) {
    message(errorText(error), true);
    return;
  }
  button.disabled = true;
  button.classList.add("is-busy");
  try {
    const watch = await invoke("watch_add", {
      url: address,
      options,
      artist,
      backfill: artist && $("watch-backfill").checked,
    });
    if (artist)
      message(
        watch.queued
          ? tn(
              "Following {title}: {count} album is in the queue.",
              "Following {title}: {count} albums are in the queue.",
              watch.queued,
              { title: watch.title },
            )
          : t("Following {title}. New albums will download by themselves.", { title: watch.title }),
      );
    else message(t("Watching “{title}”. New videos will download by themselves.", { title: watch.title }));
    await refreshWatches();
    return watch;
  } catch (error) {
    message(errorText(error), true);
  } finally {
    button.disabled = false;
    button.classList.remove("is-busy");
  }
}
$("watch-open").addEventListener("click", () => {
  refreshWatches();
  $("watch-dialog").showModal();
});
$("watch-close").addEventListener("click", () => $("watch-dialog").close());
$("watch-add").addEventListener("click", async () => {
  const address = $("watch-url").value.trim();
  if (!address) {
    $("watch-url").focus();
    return;
  }
  if (await addWatch(address, $("watch-add"), watchMode === "artist"))
    $("watch-url").value = $("watch-collection").value = "";
});
$("watch-url").addEventListener("keydown", event => {
  if (event.key === "Enter") {
    event.preventDefault();
    $("watch-add").click();
  }
});
window.__TAURI__?.event?.listen?.("watches-changed", refreshWatches);
window.__TAURI__?.event?.listen?.("watch-found", event => {
  const { title, count, artist } = event.payload || {};
  const text = artist
    ? tn(
        "{count} new album by {title} is in the queue",
        "{count} new albums by {title} are in the queue",
        count,
        { title },
      )
    : tn(
        "{count} new video from “{title}” is in the queue",
        "{count} new videos from “{title}” are in the queue",
        count,
        { title },
      );
  message(text);
  systemNotice(t(artist ? "New albums" : "New videos"), text);
  brandMascot.celebrate();
  setPose($("watch-mascot"), "victory", "look");
});
onLanguageChange(renderWatches);
setQuality("1080");
async function init() {
  if (!invoke) {
    $("engines").textContent = "";
    $("add").disabled = true;
    await downloadProfiles.load();
    return;
  }
  try {
    const data = await invoke("snapshot"),
      options = data.options;
    $("folder").value = data.defaultFolder || options.folder;
    showDefaultFolder(data.defaultFolder);
    $("profile").value = options.profile || "custom";
    $("container-select").value = ["mkv", "webm"].includes(options.container) ? options.container : "mp4";
    signedInPath = await invoke("youtube_login_status");
    const modes = [...$("cookies-mode").options].map(option => option.value);
    let savedMode = null;
    try {
      savedMode = localStorage.getItem("deviload-cookies-mode");
    } catch {
      savedMode = null;
    }
    $("cookies-mode").value = modes.includes(savedMode)
      ? savedMode
      : options.cookiesBrowser && modes.includes(options.cookiesBrowser)
        ? options.cookiesBrowser
        : options.cookies && options.cookies !== signedInPath
          ? "file"
          : "account";
    $("cookies").value = options.cookies && options.cookies !== signedInPath ? options.cookies : "";
    syncSavedAuthSource(options);
    if ($("cookies-mode").value === "file" && $("cookies").value)
      $("cookies-status").textContent = t("Saved cookies file. Press Apply cookies to check it again.");
    $("playlist-items").value = options.playlistItems || "";
    $("split-chapters").checked = !!options.splitChapters;
    $("rate").value = options.rateMbps;
    $("parallel").value = data.parallel;
    $("folder-rule").value = options.folderRule || "manual";
    $("name-rule").value = options.nameRule === "playlist" ? "title" : options.nameRule || "title";
    syncNameRule();
    showMediaServer(data.mediaServer);
    $("clip-enabled").checked = Number.isFinite(options.clipStart) && Number.isFinite(options.clipEnd);
    if ($("clip-enabled").checked) {
      $("clip-start").value = String(options.clipStart);
      $("clip-end").value = String(options.clipEnd);
    }
    $("clip-output").value = options.clipFormat || "source";
    syncClip();
    for (const key of ["playlist", "subtitles", "sponsorblock", "archive"]) $(key).checked = options[key];
    downloadDetails.load(options);
    syncPlaylist();
    renderAccount();
    syncOptionsSummary();
    try {
      setDrawer(localStorage.getItem("deviload-drawer") === "open");
    } catch {
      setDrawer(false);
    }
    folderPaths = Object.fromEntries((await invoke("common_folders")) || []);
    await loadStore();
    refreshCollections();
    setQuality(options.quality);
    render(data);
    refreshEngineInfo();
    checkLegacy();
    refreshWatches();
    // At every start, and every 6 hours for a copy that stays open in the tray.
    appUpdateScheduler.start();
    setTimeout(autoUpdateYtdlp, 20000);
    window.__TAURI__?.app
      ?.getVersion?.()
      .then(version => {
        appVersion = version;
        $("app-version").textContent = "Deviload " + version;
      })
      .catch(() => {});
    await invoke("set_close_to_tray", { enabled: closesToTray() });
    const deps = await invoke("diagnostics");
    missingComponents = deps.filter(([, ok]) => !ok).map(([name]) => name);
    renderEngines();
    const mac = navigator.userAgent.includes("Mac");
    if (missingComponents.length)
      message(
        t(
          mac
            ? "Components are missing. On a Mac run: brew install yt-dlp ffmpeg deno"
            : "Components are missing. Put yt-dlp, ffmpeg, ffprobe and deno into the bin folder next to Deviload.",
        ),
        true,
      );
  } catch (error) {
    message(errorText(error), true);
  }
  const poll = async () => {
    await refresh();
    setTimeout(
      poll,
      pollDelay(jobs, { page: document.querySelector("main").dataset.page, hidden: document.hidden }),
    );
  };
  setTimeout(poll, 900);
}
function syncLanguageButtons() {
  $("lang-current").textContent = language().toUpperCase();
  for (const option of document.querySelectorAll("[data-lang]"))
    option.setAttribute("aria-checked", String(option.dataset.lang === language()));
}
function syncTrayLabels() {
  invoke?.("set_tray_labels", {
    open: t("Open Deviload"),
    quit: t("Quit Deviload"),
    mini: t("Mini player"),
  }).catch(() => {});
}
for (const option of document.querySelectorAll("[data-lang]"))
  option.textContent = languageNames[option.dataset.lang];
fillRecordLength();
onLanguageChange(fillRecordLength);
for (const option of document.querySelectorAll("[data-lang]"))
  option.addEventListener("click", () => {
    option.closest("details").open = false;
    setLanguage(option.dataset.lang);
  });
onLanguageChange(() => {
  syncLanguageButtons();
  syncTitle();
  syncSystemPreferences();
  syncClipboardToggle();
  syncAuth();
  syncFormatHint();
  clearToasts();
  renderAccount();
  renderEngineInfo();
  syncOptionsSummary();
  downloadDetails.translate();
  if (inspectedInfo && inspectedAddress) renderInspect(inspectedInfo, inspectedAddress);
  else if (linksIn(linkField.value).length > 1) renderLinkCount(linksIn(linkField.value).length);
  renderEngines();
  syncTrayLabels();
  if ($("notice-dialog").open) renderNotices();
  taskOrbs.forEach(orb => orb.destroy());
  taskOrbs.clear();
  $("jobs").replaceChildren();
  delete $("live-controls").dataset.job;
  render({ jobs });
  refreshCollections();
  devilCut.relabel();
});
translateDom();
labelNavigation();
syncLanguageButtons();
syncTitle();
syncTrayLabels();
init();
// Someone who has neither seen the tour nor played music is new, and is asked once how they will use the app.
const newcomer =
  !localStorage.getItem("deviload-tour-v1") && !localStorage.getItem("deviload-music-session-v1");
wireAppMode({ navigate, host: $("music-preferences"), isNewcomer: () => newcomer });
wireTour(navigate);

// Phone link: one QR code, files both ways and links into the queue.
let phoneOn = false,
  phoneUrl = "",
  phoneTimer = 0,
  phoneQrFor = "",
  phoneShown = "";
function syncPhoneButton() {
  $("phone-open").classList.toggle("is-live", phoneOn);
}
function phoneRow(title, detail, share = null) {
  const row = node("div", "phone-item");
  const text = node("div");
  text.append(node("strong", "", title), node("small", "", detail));
  if (share !== null) {
    const bar = node("div", "share-progress");
    const fill = node("span");
    fill.style.width = `${Math.round(share * 100)}%`;
    bar.append(fill);
    text.append(bar);
  }
  row.append(text);
  return row;
}
function renderPhone(status) {
  const signature = JSON.stringify(status) + language();
  if (signature === phoneShown) return;
  phoneShown = signature;
  $("share-name").textContent = !status
    ? t("The phone link is off.")
    : status.connected
      ? t("Connected: {device}", { device: status.device })
      : t("Waiting for the phone…");
  const busy =
    status &&
    (status.offers.some(offer => offer.state === "receiving") ||
      status.files.some(file => file.sent > 0 && !file.done));
  const finished =
    status && (status.offers.some(offer => offer.state === "done") || status.files.some(file => file.done));
  const phase = busy ? "sending" : finished ? "complete" : "waiting";
  if ($("share-dialog").dataset.phase !== phase) {
    $("share-dialog").dataset.phase = phase;
    if (phase === "sending") {
      brandMascot.setActivity("sending");
      brandMascot.reactSending();
    }
    if (phase === "complete") {
      brandMascot.setActivity("share");
      brandMascot.reactTransferDone();
    }
  }
  const offers = $("phone-offers");
  offers.replaceChildren();
  if (status?.offers.length) offers.append(node("h3", "", t("From the phone")));
  for (const offer of status?.offers || []) {
    const labels = {
      waiting: t("Wants to send · {size}", { size: sizeText(offer.size) }),
      accepted: t("Starting…"),
      declined: t("Declined"),
      receiving: t("Receiving · {percent}%", { percent: Math.round((offer.received / offer.size) * 100) }),
      done: t("Saved to the library"),
      failed: t("Failed"),
    };
    const row = phoneRow(
      offer.name,
      `${offer.device || t("Phone")} · ${labels[offer.state]}`,
      offer.state === "receiving" ? offer.received / offer.size : null,
    );
    if (offer.state === "waiting") {
      const accept = node("button", "primary small", t("Accept"));
      const decline = node("button", "quiet small", t("Decline"));
      accept.type = decline.type = "button";
      accept.addEventListener("click", () =>
        invoke("phone_answer", { id: offer.id, accept: true })
          .then(pollPhone)
          .catch(error => message(errorText(error), true)),
      );
      decline.addEventListener("click", () =>
        invoke("phone_answer", { id: offer.id, accept: false })
          .then(pollPhone)
          .catch(error => message(errorText(error), true)),
      );
      row.append(accept, decline);
    }
    offers.append(row);
  }
  const files = $("phone-files");
  files.replaceChildren();
  if (status?.files.length) files.append(node("h3", "", t("Sent to the phone")));
  for (const file of status?.files || []) {
    const state = file.done
      ? t("On the phone")
      : file.sent > 0
        ? t("Downloading · {percent}%", { percent: Math.round((file.sent / file.size) * 100) })
        : t("Ready on the phone page");
    files.append(
      phoneRow(
        file.name,
        `${sizeText(file.size)} · ${state}`,
        file.sent > 0 && !file.done ? file.sent / file.size : null,
      ),
    );
  }
}
async function pollPhone() {
  clearTimeout(phoneTimer);
  if (!invoke || !phoneOn) return;
  let status = null;
  try {
    status = await invoke("phone_status");
  } catch {
    status = null;
  }
  if (!status) {
    phoneOn = false;
    syncPhoneButton();
    renderPhone(null);
    return;
  }
  renderPhone(status);
  phoneTimer = setTimeout(pollPhone, $("share-dialog").open ? 700 : 4000);
}
function phonePageText() {
  return {
    lang: language(),
    strings: {
      heading: t("Phone link"),
      fromComputer: t("From the computer"),
      nothingYet: t("Nothing yet. In Deviload press “To phone” next to a file."),
      download: t("Save to phone"),
      open: t("Open"),
      toComputer: t("To the computer"),
      sendFiles: t("Send files"),
      waiting: t("Waiting for the computer to accept"),
      accepted: t("Starting…"),
      declined: t("Declined on the computer"),
      sending: t("Sending"),
      sent: t("Sent"),
      failed: t("Failed"),
      linkTitle: t("Download by link"),
      linkPlaceholder: t("Paste a video link"),
      linkButton: t("Add to downloads"),
      linkAdded: t("Added to the downloads on the computer"),
      homeHint: t("Add this page to the home screen to open it in one tap."),
      kilobytes: t("{size} KB"),
      megabytes: t("{size} MB"),
      offline: t("The computer does not answer. Deviload must be open with the phone link on."),
    },
  };
}
async function openPhone(sendId = null) {
  if (!invoke) {
    message(t("Sending to a phone is available in the Deviload app."), true);
    return;
  }
  const dialog = $("share-dialog");
  if (!dialog.open) dialog.showModal();
  brandMascot.setActivity("share");
  brandMascot.reactShare();
  if (!phoneOn) $("share-status").textContent = t("Looking for the local network…");
  try {
    const link =
      sendId === null
        ? await invoke("phone_start", { page: phonePageText() })
        : await invoke("phone_send", { id: sendId, page: phonePageText() });
    phoneOn = true;
    phoneUrl = link.url;
    syncPhoneButton();
    if (phoneQrFor !== link.url) {
      if (!window.QRCode) throw new Error(t("The QR code generator is unavailable"));
      $("share-qr").replaceChildren();
      new window.QRCode($("share-qr"), {
        text: link.url,
        width: 230,
        height: 230,
        colorDark: "#14191e",
        colorLight: "#ffffff",
        correctLevel: window.QRCode.CorrectLevel.M,
      });
      phoneQrFor = link.url;
    }
    $("share-url").textContent = link.url;
    $("share-url").href = link.url;
    $("share-status").textContent = t(
      "The link turns off by itself after 30 minutes without the phone, or when you close Deviload.",
    );
    $("share-network-warning").hidden = !link.publicNetwork;
    $("share-network-warning").textContent = link.publicNetwork
      ? t(
          "This Windows network is marked as public. The firewall may block the phone from the QR link. For a home network switch the profile to “Private” and allow Deviload on local networks.",
        )
      : "";
    $("share-network-settings").hidden = !link.publicNetwork;
    phoneShown = "";
    pollPhone();
  } catch (error) {
    $("share-status").textContent = errorText(error);
  }
}
function startShare(id) {
  return openPhone(id);
}
$("phone-open").addEventListener("click", () => openPhone());
$("share-close").addEventListener("click", () => $("share-dialog").close());
$("share-dialog").addEventListener("close", () => {
  brandMascot.setActivity($("player-dialog").open ? "cinema" : "idle");
  pollPhone();
});
$("phone-stop").addEventListener("click", async () => {
  await invoke?.("phone_stop").catch(() => {});
  phoneOn = false;
  phoneQrFor = "";
  $("share-qr").replaceChildren();
  $("share-url").textContent = "";
  $("share-status").textContent = t(
    "The phone link is off. The phone page stops working until you turn it on again.",
  );
  syncPhoneButton();
  renderPhone(null);
});
$("phone-forget").addEventListener("click", async () => {
  const ask = window.__TAURI__?.dialog?.ask;
  if (
    ask &&
    !(await ask(
      t("Make a new link? The old QR code, bookmark and home-screen icon on the phone will stop working."),
      { title: "Deviload", kind: "warning" },
    ))
  )
    return;
  try {
    await invoke("phone_forget");
    phoneOn = false;
    phoneQrFor = "";
    await openPhone();
  } catch (error) {
    message(errorText(error), true);
  }
});
window.__TAURI__?.event?.listen?.("phone-offer", event => {
  const { name = "", device = "" } = event.payload || {};
  if (!$("share-dialog").open) $("share-dialog").showModal();
  phoneShown = "";
  pollPhone();
  systemNotice(
    t("File from the phone"),
    t("{device} wants to send {name}", { device: device || t("Phone"), name }),
  );
});
window.__TAURI__?.event?.listen?.("phone-received", event => {
  message(t("Received from the phone: {name}", { name: event.payload?.name || "" }));
  refresh();
});
window.__TAURI__?.event?.listen?.("phone-stopped", () => {
  phoneOn = false;
  phoneQrFor = "";
  $("share-qr").replaceChildren();
  $("share-url").textContent = "";
  $("share-status").textContent = t("The phone link turned itself off after 30 minutes without the phone.");
  syncPhoneButton();
  renderPhone(null);
});
window.__TAURI__?.event?.listen?.("phone-link", () => {
  message(t("The phone added a link to the downloads"));
  refresh();
});
onLanguageChange(() => {
  phoneShown = "";
  if (phoneOn) {
    invoke?.("phone_start", { page: phonePageText() }).catch(() => {});
    pollPhone();
  }
});
$("share-network-settings").addEventListener("click", async () => {
  try {
    await invoke("open_network_settings");
  } catch (error) {
    $("share-status").textContent = t("Could not open the network settings: {error}", {
      error: errorText(error),
    });
  }
});
$("share-copy").addEventListener("click", async () => {
  if (!phoneUrl || !phoneOn) return;
  try {
    const writeText =
      window.__TAURI__?.clipboardManager?.writeText ||
      navigator.clipboard?.writeText?.bind(navigator.clipboard);
    if (!writeText) throw new Error(t("The clipboard is unavailable"));
    await writeText(phoneUrl);
    $("share-status").textContent = t("Link copied. It only works in your local network.");
  } catch (error) {
    $("share-status").textContent = t("Could not copy the link: {error}", { error: errorText(error) });
  }
});

wireGalleryDownloads({
  button: $("gallery-open"),
  invoke,
  getSettings: () => ({
    folder: $("folder").value.trim(),
    cookiesMode: $("cookies-mode").value,
    cookies: $("cookies").value.trim(),
    signedInPath,
    rateMbps: Number($("rate").value),
    parallel: Number($("parallel").value),
  }),
  onQueued: () => refresh().catch(error => message(errorText(error), true)),
  onMessage: message,
});

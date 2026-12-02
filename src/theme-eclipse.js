// Eclipse, the 2.20 anniversary theme (theme-eclipse.css): the corona around the full player's artwork follows the
// bass, and the 2.20 intro plays once when its video ships with the app.
import { fillBrandMarks } from "./brand-mark.js";
import { t, onLanguageChange } from "./i18n.js";

export const ECLIPSE_INTRO = "assets/brand/eclipse-intro.webm";
// The rendered corona for the background (no moon: the moon moves over it), in two sizes; without it the CSS draws one.
export const ECLIPSE_IMAGES = {
  large: "assets/themes/eclipse-corona.webp",
  small: "assets/themes/eclipse-corona-1280.webp",
};
export const ECLIPSE_INTRO_KEY = "deviload-eclipse-intro-2.20";

/**
 * The bass level for the corona around the artwork (the player bar's vinyl, or the moon of the full player), in
 * steps of 0.02 (the ring does not need finer ones, and an unchanged value writes nothing). 0 outside Eclipse.
 */
export function coronaLevel(level, { theme = "" } = {}) {
  if (theme !== "eclipse") return 0;
  const value = Number.isFinite(level) ? Math.min(1, Math.max(0, level)) : 0;
  return Math.round(value * 50) / 50;
}

// The value is kept on the artwork itself, not the root: a root variable would restyle the whole page each frame.
const shown = new WeakMap();
// The latest bass level, for the living background; it goes quiet once the levels stop (music paused).
let heard = { level: 0, at: 0 };
export function currentBass(now = globalThis.performance?.now?.() ?? Date.now()) {
  return now - heard.at < 400 ? heard.level : 0;
}
// The app's marks (sidebar, Devil Music greeting, player header) pulse with the bass in every theme. Each gets the
// value on itself, in steps of 0.05, so a step that does not change writes nothing.
let marks = [],
  marksAt = 0,
  markStep = -1;
export function pulseMarks(level, document = globalThis.document, now = Date.now()) {
  const step = Math.round(Math.min(1, Math.max(0, Number.isFinite(level) ? level : 0)) * 20) / 20;
  if (step === markStep) return step;
  markStep = step;
  // The list is found again now and then: the player header's mark comes and goes with the full player.
  if (!marks.length || Math.abs(now - marksAt) > 5000 || marks.some(node => !node.isConnected)) {
    marks = [...(document?.querySelectorAll?.(".brand-mark-ui:not(.is-missing)") || [])];
    marksAt = now;
  }
  for (const node of marks) {
    if (step) node.style.setProperty("--mark-bass", String(step));
    else node.style.removeProperty("--mark-bass");
  }
  return step;
}
export function pulseCorona(node, level, document = globalThis.document) {
  heard = { level: Number.isFinite(level) ? level : 0, at: globalThis.performance?.now?.() ?? Date.now() };
  pulseMarks(level, document);
  if (!node?.style) return;
  const value = coronaLevel(level, { theme: document?.documentElement?.dataset?.variant || "" });
  if ((shown.get(node) ?? 0) === value) return;
  shown.set(node, value);
  if (value) node.style.setProperty("--eclipse-bass", String(value));
  else node.style.removeProperty("--eclipse-bass");
}

// The app answers a missing file with its page (200, text/html), so a file counts only with its own type.
const isFile = (response, kind) =>
  !!response?.ok && String(response.headers?.get?.("content-type") || "").startsWith(kind);

/**
 * The eclipse behind the app: a fixed layer, hidden by CSS outside the theme. The first time Eclipse is on, the
 * rendered corona picture is looked for; the smaller one serves windows that would not show the larger's detail.
 */
export function wireEclipseSky({
  document = globalThis.document,
  window = globalThis.window,
  fetch = globalThis.fetch,
} = {}) {
  if (!document?.body || document.querySelector(".eclipse-sky")) return null;
  const sky = document.createElement("div"),
    orb = document.createElement("div");
  sky.className = "eclipse-sky";
  sky.setAttribute("aria-hidden", "true");
  orb.className = "eclipse-orb";
  for (const name of ["godrays", "sun", "glow", "veil", "rays", "chromo", "moon"]) {
    const part = document.createElement("i");
    part.className = "eclipse-" + name;
    orb.append(part);
  }
  // The silver glint sits on the moon's rim and travels with it.
  const glint = document.createElement("i");
  glint.className = "eclipse-glint";
  orb.lastChild.append(glint);
  // Totality dims the whole sky a little (theme-eclipse-cycle.js).
  const dusk = document.createElement("i");
  dusk.className = "eclipse-dusk";
  sky.append(dusk, orb);
  document.body.prepend(sky);
  let looked = false;
  const look = async () => {
    if (looked || document.documentElement.dataset.variant !== "eclipse") return;
    looked = true;
    const pixels = (window?.innerHeight || 900) * (window?.devicePixelRatio || 1) * 1.6;
    const order =
      pixels <= 1280
        ? [ECLIPSE_IMAGES.small, ECLIPSE_IMAGES.large]
        : [ECLIPSE_IMAGES.large, ECLIPSE_IMAGES.small];
    for (const address of order) {
      try {
        const response = await fetch(address, { method: "HEAD", cache: "no-store" });
        if (!isFile(response, "image/")) continue;
        sky.style.setProperty("--eclipse-image", `url("${address}")`);
        sky.classList.add("has-image");
        return address;
      } catch {
        /* The drawn corona stays. */
      }
    }
    return null;
  };
  document.addEventListener("deviload-theme-change", look);
  look();
  return { sky, look };
}

/**
 * The "Living background" switch in the Themes menu, beside Real glass, shown while Eclipse is the theme.
 */
export function wireLivingSwitch({ living, onChange = () => {}, document = globalThis.document } = {}) {
  const status = document?.getElementById?.("quick-theme-status");
  if (!living || !status) return null;
  const item = document.createElement("button"),
    label = document.createElement("span"),
    knob = document.createElement("span");
  item.type = "button";
  item.className = "quick-theme-glass quick-theme-living";
  item.setAttribute("role", "menuitemcheckbox");
  item.tabIndex = -1;
  knob.className = "quick-theme-switch";
  knob.setAttribute("aria-hidden", "true");
  knob.append(document.createElement("span"));
  item.append(label, knob);
  status.before(item);
  const sync = () => {
    label.textContent = t("Living background");
    item.title = t(
      "Stars, embers and flares drift around the eclipse. Slow drifting only when the system asks for less motion.",
    );
    item.setAttribute("aria-checked", String(living.living));
    item.hidden = document.documentElement.dataset.variant !== "eclipse";
  };
  item.addEventListener("click", () => {
    living.setLiving(!living.living);
    onChange();
    sync();
  });
  document.addEventListener("deviload-theme-change", sync);
  onLanguageChange(sync);
  sync();
  return { item, sync };
}

/**
 * A looping brand video (the About icon, the Devil Music mark): it plays only while it is on screen, the window is
 * visible and the system allows motion; otherwise its still picture (the poster) shows. The video loads the first
 * time it may play. Without a still picture the element steps aside; without the video the picture stays.
 */
export function wireLoopVideo(
  video,
  {
    document = globalThis.document,
    window = globalThis.window,
    reduced = () => globalThis.matchMedia?.("(prefers-reduced-motion: reduce)").matches,
  } = {},
) {
  if (!video) return null;
  let onScreen = false,
    loaded = false;
  const sync = () => {
    const play = onScreen && !document.hidden && !reduced();
    if (play && !loaded) {
      loaded = true;
      video.src = video.dataset.src;
    }
    if (play && video.src) Promise.resolve(video.play?.()).catch(() => {});
    else video.pause?.();
  };
  const still = new window.Image();
  still.onerror = () => (video.hidden = true);
  still.src = video.poster;
  video.addEventListener("error", () => {
    loaded = true;
    video.removeAttribute("src");
    video.load?.();
  });
  if (window.IntersectionObserver)
    new window.IntersectionObserver(entries => {
      onScreen = entries.some(entry => entry.isIntersecting);
      sync();
    }).observe(video);
  document.addEventListener("visibilitychange", sync);
  window.matchMedia?.("(prefers-reduced-motion: reduce)").addEventListener?.("change", sync);
  return { sync };
}

/** The animated icon beside the anniversary line in About. */
export function wireAboutIcon({ document = globalThis.document, ...options } = {}) {
  return wireLoopVideo(document?.getElementById?.("about-icon"), { document, ...options });
}

/** Every mark placeholder and looping brand video on the page; a mark whose picture is missing steps aside. */
export function wireBrandMarks({ document = globalThis.document, ...options } = {}) {
  fillBrandMarks(document);
  for (const mark of document.querySelectorAll?.("img.brand-mark") || []) {
    const hide = () => {
      mark.classList.add("is-missing");
      mark.parentElement?.classList.add("brand-mark-missing");
    };
    if (mark.complete && !mark.naturalWidth) hide();
    else mark.addEventListener("error", hide);
  }
  return [...(document.querySelectorAll?.("video.brand-loop") || [])].map(video =>
    wireLoopVideo(video, { document, ...options }),
  );
}

/**
 * Plays the 2.20 intro once, over the whole window, if the video is part of the app; without it nothing happens
 * and it is asked again at the next start. Silent, skipped for reduced motion, ended by a click or any key.
 */
export async function playEclipseIntro({
  document = globalThis.document,
  storage = globalThis.localStorage,
  fetch = globalThis.fetch,
  reduced = () => globalThis.matchMedia?.("(prefers-reduced-motion: reduce)").matches,
} = {}) {
  try {
    if (storage?.getItem(ECLIPSE_INTRO_KEY) || reduced()) return false;
  } catch {
    return false;
  }
  let found = false;
  try {
    const response = await fetch(ECLIPSE_INTRO, { method: "HEAD", cache: "no-store" });
    found = isFile(response, "video/");
  } catch {
    found = false;
  }
  if (!found) return false;
  try {
    storage?.setItem(ECLIPSE_INTRO_KEY, "1");
  } catch {
    /* It may show again; that is all. */
  }
  const layer = document.createElement("div"),
    video = document.createElement("video");
  layer.className = "eclipse-intro";
  layer.setAttribute("role", "presentation");
  layer.title = t("Skip");
  video.muted = true;
  video.playsInline = true;
  video.autoplay = true;
  video.src = ECLIPSE_INTRO;
  layer.append(video);
  document.body.append(layer);
  return new Promise(resolve => {
    let done = false;
    const end = () => {
      if (done) return;
      done = true;
      document.removeEventListener("keydown", end, true);
      layer.classList.add("is-leaving");
      setTimeout(() => {
        layer.remove();
        resolve(true);
      }, 650);
    };
    video.addEventListener("ended", end);
    video.addEventListener("error", end);
    layer.addEventListener("click", end);
    document.addEventListener("keydown", end, true);
    // A video that never starts does not hold the window.
    setTimeout(() => video.currentTime === 0 && end(), 4000);
    Promise.resolve(video.play?.()).catch(end);
  });
}

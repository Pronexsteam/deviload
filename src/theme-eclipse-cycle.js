// Eclipse's signature: the eclipse behind the app runs through its whole cycle in nine minutes. The moon slides over
// the sun (a bright sky and a narrowing crescent), totality comes (the window dims a little, the corona blooms, the
// stars come out), the diamond ring flashes on the moon's edge, and the light returns as the moon moves on.
//
// One time-based phase drives everything: the moving parts are Web Animations on the fixed layer (moon, sun, corona,
// dusk), which the compositor plays with no script per frame; the panels' rims step every second and a half; the
// canvas (theme-eclipse-living.js) reads the same phase for the stars and the diamond ring. The cycle's origin is
// kept, so it continues across restarts instead of always starting at the same point.
export const CYCLE = {
  period: 9 * 60000,
  key: "deviload-eclipse-cycle-origin",
  // Totality, then the diamond ring as the moon's edge uncovers the sun.
  totality: [0.38, 0.52],
  diamond: 0.525,
  // The still picture shown when the eclipse may not move: totality, its most recognisable moment.
  still: 0.45,
};

export function cycleOrigin({ storage = globalThis.localStorage, now = Date.now(), random = Math.random } = {}) {
  try {
    const saved = Number(storage?.getItem(CYCLE.key));
    if (Number.isFinite(saved) && saved > 0 && saved <= now) return saved;
    // A first start lands anywhere in the cycle.
    const origin = Math.round(now - random() * CYCLE.period);
    storage?.setItem(CYCLE.key, String(origin));
    return origin;
  } catch {
    return now;
  }
}

/** Where in the cycle [now] falls, from 0 to 1. */
export function cyclePhase(now, origin) {
  const value = ((now - origin) / CYCLE.period) % 1;
  return value < 0 ? value + 1 : value;
}

/** How total the eclipse is at [phase]: 0 with the sun uncovered, 1 in totality, eased in between. */
export function totality(phase) {
  const [start, end] = CYCLE.totality,
    reach = 0.12;
  if (phase >= start && phase <= end) return 1;
  const distance = phase < start ? start - phase : phase - end;
  const t = Math.max(0, 1 - distance / reach);
  return t * t * (3 - 2 * t);
}

/** How bright the panels' rims are at [phase]: 0.6 in daylight, down to 0.3 in totality. */
export function rimLevel(phase) {
  return 0.6 - 0.3 * totality(phase);
}

// The keyframes of each moving part, as offsets of the cycle. The moon comes from the lower left, covers the sun and
// leaves toward the upper right; it fades out at the far ends, where it jumps back unseen.
export const KEYFRAMES = {
  moon: [
    { offset: 0, transform: "translate(-118%, 32%)", opacity: 0 },
    { offset: 0.05, transform: "translate(-100%, 27%)", opacity: 1 },
    { offset: 0.38, transform: "translate(0, 0)", opacity: 1 },
    { offset: 0.52, transform: "translate(0, 0)", opacity: 1 },
    { offset: 0.87, transform: "translate(100%, -27%)", opacity: 1 },
    { offset: 0.93, transform: "translate(118%, -32%)", opacity: 0 },
    { offset: 1, transform: "translate(118%, -32%)", opacity: 0 },
  ],
  sun: [
    { offset: 0, opacity: 0.85 },
    { offset: 0.3, opacity: 0.75 },
    { offset: 0.38, opacity: 0.08 },
    { offset: 0.52, opacity: 0.08 },
    { offset: 0.6, opacity: 0.75 },
    { offset: 1, opacity: 0.85 },
  ],
  corona: [
    { offset: 0, opacity: 0.18, transform: "scale(0.96)" },
    { offset: 0.28, opacity: 0.35, transform: "scale(0.97)" },
    { offset: 0.38, opacity: 1, transform: "scale(1)" },
    { offset: 0.45, opacity: 1, transform: "scale(1.035)" },
    { offset: 0.52, opacity: 1, transform: "scale(1)" },
    { offset: 0.64, opacity: 0.35, transform: "scale(0.97)" },
    { offset: 1, opacity: 0.18, transform: "scale(0.96)" },
  ],
  // The corona's second, larger copy, turning the other way: its filaments cross the first copy's.
  veil: [
    { offset: 0, opacity: 0.08 },
    { offset: 0.36, opacity: 0.2 },
    { offset: 0.4, opacity: 0.55 },
    { offset: 0.5, opacity: 0.55 },
    { offset: 0.56, opacity: 0.2 },
    { offset: 1, opacity: 0.08 },
  ],
  // The chromosphere: a thin red rim with small pink prominences, seen only around totality.
  chromo: [
    { offset: 0, opacity: 0 },
    { offset: 0.35, opacity: 0 },
    { offset: 0.39, opacity: 1 },
    { offset: 0.515, opacity: 1 },
    { offset: 0.535, opacity: 0 },
    { offset: 1, opacity: 0 },
  ],
  dusk: [
    { offset: 0, opacity: 0 },
    { offset: 0.3, opacity: 0.1 },
    { offset: 0.38, opacity: 0.32 },
    { offset: 0.52, opacity: 0.32 },
    { offset: 0.6, opacity: 0.1 },
    { offset: 1, opacity: 0 },
  ],
};

export function wireEclipseCycle({ document = globalThis.document, storage = globalThis.localStorage, moving = () => true } = {}) {
  const sky = document.querySelector(".eclipse-sky");
  if (!sky?.animate) return null;
  const origin = cycleOrigin({ storage });
  const animations = new Map();
  const timing = { duration: CYCLE.period, iterations: Infinity, easing: "linear" };
  const place = animation => {
    animation.currentTime = (moving() ? cyclePhase(Date.now(), origin) : CYCLE.still) * CYCLE.period;
    if (moving()) animation.play();
    else animation.pause();
  };
  function bind(node, frames) {
    if (!node || animations.has(node)) return;
    const animation = node.animate(
      frames.map(frame => ({ easing: "ease-in-out", ...frame })),
      timing,
    );
    animations.set(node, animation);
    place(animation);
  }
  bind(sky.querySelector(".eclipse-moon"), KEYFRAMES.moon);
  bind(sky.querySelector(".eclipse-sun"), KEYFRAMES.sun);
  bind(sky.querySelector(".eclipse-glow"), KEYFRAMES.corona);
  bind(sky.querySelector(".eclipse-veil"), KEYFRAMES.veil);
  bind(sky.querySelector(".eclipse-chromo"), KEYFRAMES.chromo);
  bind(sky.querySelector(".eclipse-dusk"), KEYFRAMES.dusk);
  // While the window edge is dragged (ui-motion.js sets is-resizing) the cycle holds still, then returns to the
  // clock's place.
  let held = false;
  new MutationObserver(() => {
    const resizing = document.documentElement.classList.contains("is-resizing");
    if (resizing === held) return;
    held = resizing;
    for (const animation of animations.values()) resizing ? animation.pause() : place(animation);
  }).observe(document.documentElement, { attributes: true, attributeFilter: ["class"] });
  // The panels' rims follow the cycle in small steps, a few seconds apart: a masked edge that changed every frame
  // would be painted again every frame. They are softest in totality and flare briefly at the diamond ring.
  const rims = new Set();
  let flareUntil = 0,
    lastPhase = -1;
  const stepRims = () => {
    const phase = moving() ? cyclePhase(Date.now(), origin) : CYCLE.still;
    const passed = lastPhase >= 0 && lastPhase < CYCLE.diamond && phase >= CYCLE.diamond;
    lastPhase = phase;
    if (passed) flareUntil = Date.now() + 1500;
    const level = Date.now() < flareUntil ? 1 : rimLevel(phase);
    for (const rim of rims) {
      if (!rim.isConnected) {
        rims.delete(rim);
        continue;
      }
      const before = Number(rim.style.opacity || level);
      rim.style.transition = Math.abs(before - level) > 0.06 ? "opacity 0.8s cubic-bezier(0.22, 1, 0.36, 1)" : "none";
      rim.style.opacity = level.toFixed(2);
    }
  };
  setInterval(stepRims, 1500);
  return {
    origin,
    phase: () => (moving() ? cyclePhase(Date.now(), origin) : CYCLE.still),
    /** A panel's rim follows the cycle too. */
    bindRim: node => {
      rims.add(node);
      stepRims();
    },
    /** Back in step with the clock after a pause, or still when motion is not allowed. */
    sync() {
      for (const [node, animation] of animations) {
        if (!node.isConnected) animations.delete(node);
        else place(animation);
      }
    },
  };
}

/**
 * The rim light of the big panels: each panel's edge facing the eclipse is lit. The direction is measured into
 * --rim-x and --rim-y on the panel's rim element once the layout has settled: while a panel or the window is being
 * resized (dragging the sidebar open, say) the rims fade out instead of being measured every frame, and once the
 * resizing stops for a moment they are measured once and glide back in (theme-eclipse.css).
 */
export function wireEclipseRims({ document = globalThis.document, window = globalThis.window, cycle, selectors } = {}) {
  const orb = document.querySelector(".eclipse-orb");
  if (!orb) return null;
  const rims = new Map();
  // How long the layout must keep still before the rims are measured again.
  const settle = 180;
  let queued = 0,
    timer = 0,
    measured = false;
  // Panels that changed size on their own (a page whose header grows, the library dragged wider) and wait to be
  // measured. Only they and their rims step back meanwhile: a class on the root would restyle the whole page twice
  // for every such change.
  const settling = new Set();
  function measure() {
    queued = 0;
    // Everything is read before anything changes, so the reading never makes the browser restyle first.
    const box = orb.getBoundingClientRect(),
      sun = { x: box.left + box.width / 2, y: box.top + box.height / 2 };
    for (const [panel, rim] of rims) {
      if (!panel.isConnected) {
        rims.delete(panel);
        continue;
      }
      const r = panel.getBoundingClientRect();
      if (!r.width) continue;
      // The point of the panel's edge on the line from its centre toward the eclipse: the rim is lit around it.
      const cx = r.left + r.width / 2,
        cy = r.top + r.height / 2,
        dx = sun.x - cx,
        dy = sun.y - cy,
        reach = Math.min(
          dx ? r.width / 2 / Math.abs(dx) : Infinity,
          dy ? r.height / 2 / Math.abs(dy) : Infinity,
        );
      const x = Number.isFinite(reach) ? 50 + ((dx * reach) / r.width) * 100 : 100,
        y = Number.isFinite(reach) ? 50 + ((dy * reach) / r.height) * 100 : 0;
      const rx = `${Math.round(x)}%`,
        ry = `${Math.round(y)}%`;
      // Only a real change touches the style, so a settled page does no work.
      if (rim.style.getPropertyValue("--rim-x") !== rx) rim.style.setProperty("--rim-x", rx);
      if (rim.style.getPropertyValue("--rim-y") !== ry) rim.style.setProperty("--rim-y", ry);
    }
    measured = true;
    document.documentElement.classList.remove("eclipse-resizing");
    for (const panel of settling) {
      panel.classList.remove("eclipse-settling");
      rims.get(panel)?.classList.remove("eclipse-settling");
    }
    settling.clear();
  }
  const later = () => {
    window.clearTimeout(timer);
    timer = window.setTimeout(() => {
      if (!queued) queued = window.requestAnimationFrame(measure);
    }, settle);
  };
  // The window being resized: everything steps back until it settles.
  const schedule = () => {
    // The first measurement happens at once; later ones wait until the resizing settles.
    if (!measured) {
      if (!queued) queued = window.requestAnimationFrame(measure);
      return;
    }
    document.documentElement.classList.add("eclipse-resizing");
    later();
  };
  const observer = window.ResizeObserver
    ? new window.ResizeObserver(entries => {
        if (!measured) return schedule();
        for (const { target } of entries) {
          if (settling.has(target) || !rims.has(target)) continue;
          settling.add(target);
          target.classList.add("eclipse-settling");
          rims.get(target).classList.add("eclipse-settling");
        }
        later();
      })
    : null;
  function attach() {
    for (const panel of document.querySelectorAll(selectors.join(","))) {
      if (rims.has(panel)) continue;
      const rim = document.createElement("i");
      rim.className = "eclipse-rim";
      rim.setAttribute("aria-hidden", "true");
      panel.append(rim);
      rims.set(panel, rim);
      cycle?.bindRim(rim);
      observer?.observe(panel);
    }
    schedule();
  }
  window.addEventListener("resize", schedule);
  attach();
  return { attach, measure: schedule };
}

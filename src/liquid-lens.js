// Real refracting glass for a few surfaces. Blur alone only frosts what lies behind a panel; glass also bends
// it. Each lens gets an SVG filter whose displacement map pushes the backdrop inward near the rounded edge,
// the way a thick convex pane does, with the colour channels bent by slightly different amounts. Only
// Chromium (WebView2 on Windows) runs SVG filters in backdrop-filter; elsewhere the surfaces stay frosted.

const SVG = "http://www.w3.org/2000/svg";

export function lensSupported(nav = globalThis.navigator, css = globalThis.CSS) {
  // userAgentData exists only in Chromium; Safari and WebKitGTK parse url() in backdrop-filter but draw nothing.
  return Boolean(nav?.userAgentData && css?.supports?.("backdrop-filter", "url(#a)"));
}

// The switch in Settings: on unless turned off. Off, the surfaces keep their frosted look.
export const LENS_KEY = "deviload-liquid-glass";

export function lensEnabled(storage = globalThis.localStorage) {
  try {
    return storage?.getItem(LENS_KEY) !== "off";
  } catch {
    return true;
  }
}

export function setLensEnabled(
  on,
  { root = globalThis.document?.documentElement, storage = globalThis.localStorage } = {},
) {
  try {
    storage?.setItem(LENS_KEY, on ? "on" : "off");
  } catch {
    /* This session only. */
  }
  root?.classList.toggle("liquid-lens", Boolean(on) && lensSupported());
}

/** Signed distance from (x, y) to a rounded rectangle centred at the origin, negative inside, and its outward normal. */
export function roundedEdge(x, y, halfWidth, halfHeight, radius) {
  const sx = Math.sign(x) || 1;
  const sy = Math.sign(y) || 1;
  const qx = Math.abs(x) - (halfWidth - radius);
  const qy = Math.abs(y) - (halfHeight - radius);
  if (qx > 0 && qy > 0) {
    const length = Math.hypot(qx, qy);
    return { distance: length - radius, nx: (qx / length) * sx, ny: (qy / length) * sy };
  }
  const outside = Math.hypot(Math.max(qx, 0), Math.max(qy, 0));
  const distance = outside + Math.min(Math.max(qx, qy), 0) - radius;
  return qx > qy ? { distance, nx: sx, ny: 0 } : { distance, nx: 0, ny: sy };
}

/** How far the glass bends light at a depth from the edge: strongest at the rim, nothing past the bezel. */
export function bend(depth, bezel) {
  if (depth <= 0) return 1;
  const t = Math.min(depth / bezel, 1);
  return (1 - t) ** 2.4;
}

/** RGBA pixels of the displacement map: red and green carry the inward push, 128 is no push. */
export function displacementPixels(width, height, radius, bezel) {
  const data = new Uint8ClampedArray(width * height * 4);
  const halfWidth = width / 2;
  const halfHeight = height / 2;
  const r = Math.min(radius, halfWidth, halfHeight);
  for (let row = 0; row < height; row++) {
    for (let col = 0; col < width; col++) {
      const edge = roundedEdge(col + 0.5 - halfWidth, row + 0.5 - halfHeight, halfWidth, halfHeight, r);
      const push = bend(-edge.distance, bezel);
      const at = (row * width + col) * 4;
      data[at] = 128 - edge.nx * push * 127;
      data[at + 1] = 128 - edge.ny * push * 127;
      data[at + 2] = 128;
      data[at + 3] = 255;
    }
  }
  return data;
}

// The map is smooth, so a big panel's is drawn at half size and stretched: a quarter of the work when it opens.
function mapUrl(width, height, radius, bezel) {
  const scale = width * height > 60000 ? 0.5 : 1;
  const w = Math.max(1, Math.round(width * scale)),
    h = Math.max(1, Math.round(height * scale));
  const canvas = document.createElement("canvas");
  canvas.width = w;
  canvas.height = h;
  const context = canvas.getContext("2d");
  context.putImageData(
    new ImageData(displacementPixels(w, h, radius * scale, Math.max(2, bezel * scale)), w, h),
    0,
    0,
  );
  return canvas.toDataURL();
}

function node(name, attributes, parent) {
  const element = document.createElementNS(SVG, name);
  for (const [key, value] of Object.entries(attributes)) element.setAttribute(key, String(value));
  parent?.append(element);
  return element;
}

// One channel of the backdrop bent by its own amount: red bends most and blue least, so edges fringe faintly.
function channel(filter, scale, keep, result) {
  node(
    "feDisplacementMap",
    {
      in: "frost",
      in2: "map",
      scale,
      xChannelSelector: "R",
      yChannelSelector: "G",
      result: `${result}-bent`,
    },
    filter,
  );
  node("feColorMatrix", { in: `${result}-bent`, type: "matrix", values: keep, result }, filter);
}

function buildFilter(id, width, height, { strength, frost, saturate }, map) {
  const filter = node("filter", {
    id,
    x: 0,
    y: 0,
    width,
    height,
    filterUnits: "userSpaceOnUse",
    "color-interpolation-filters": "sRGB",
  });
  node("feGaussianBlur", { in: "SourceGraphic", stdDeviation: frost, result: "frost" }, filter);
  node(
    "feImage",
    {
      href: map,
      x: 0,
      y: 0,
      width,
      height,
      preserveAspectRatio: "none",
      result: "map",
    },
    filter,
  );
  channel(filter, strength, "1 0 0 0 0  0 0 0 0 0  0 0 0 0 0  0 0 0 1 0", "red");
  channel(filter, strength * 0.93, "0 0 0 0 0  0 1 0 0 0  0 0 0 0 0  0 0 0 1 0", "green");
  channel(filter, strength * 0.86, "0 0 0 0 0  0 0 0 0 0  0 0 1 0 0  0 0 0 1 0", "blue");
  node("feBlend", { in: "red", in2: "green", mode: "screen", result: "red-green" }, filter);
  node("feBlend", { in: "red-green", in2: "blue", mode: "screen", result: "bent" }, filter);
  node("feColorMatrix", { in: "bent", type: "saturate", values: saturate }, filter);
  return filter;
}

/** The angle of the light on the rims: it leans toward the pointer, as a lamp's reflection would. */
export function lightAngle(x, width) {
  const lean = Math.max(-1, Math.min(1, (x / Math.max(width, 1)) * 2 - 1));
  return Math.round(160 + lean * 35);
}

// The light is a variable on the root, read by every rim: writing it restyles the whole page. So it moves in
// steps of five degrees and is written only when the step changes, a dozen times across the window, not on
// every movement of the pointer.
function followLight(root) {
  let frame = 0;
  let x = 0;
  let written = "";
  window.addEventListener(
    "pointermove",
    event => {
      x = event.clientX;
      frame ||= requestAnimationFrame(() => {
        frame = 0;
        const angle = `${Math.round(lightAngle(x, window.innerWidth) / 5) * 5}deg`;
        if (angle === written) return;
        written = angle;
        root.style.setProperty("--lens-light", angle);
      });
    },
    { passive: true },
  );
}

const DEFAULTS = { bezel: 28, strength: 110, frost: 3, saturate: 1.5 };

/** A corner radius in pixels, from a computed value that may be a percentage of the shorter side. */
export function cornerRadius(value, width, height) {
  const number = parseFloat(value) || 0;
  return String(value).trim().endsWith("%") ? (Math.min(width, height) * number) / 100 : number;
}

/** Whether a computed text colour is dark (below about 45% lightness). */
export function darkInk(color) {
  const rgb = /rgba?\(\s*([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)/.exec(color || "");
  if (!rgb) return false;
  const [r, g, b] = rgb.slice(1, 4).map(Number);
  return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255 < 0.45;
}

/** Whether a computed style starts a new backdrop for what is inside it, so a lens there sees only its paint. */
export function startsBackdrop(style) {
  return Boolean(
    (style.backdropFilter && style.backdropFilter !== "none") ||
    (style.filter && style.filter !== "none") ||
    (style.maskImage && style.maskImage !== "none") ||
    (style.mixBlendMode && style.mixBlendMode !== "normal"),
  );
}

/** Whether a computed style shows a surface worth turning into glass: a fill or a visible border. */
export function hasSurface(style) {
  const visible = color => {
    const alpha = /rgba?\([^)]*,\s*([\d.]+)\)$/.exec(color || "");
    return Boolean(color) && color !== "transparent" && (!alpha || Number(alpha[1]) > 0.02);
  };
  const border = parseFloat(style.borderTopWidth) > 0 && visible(style.borderTopColor);
  return (
    visible(style.backgroundColor) ||
    (Boolean(style.backgroundImage) && style.backgroundImage !== "none") ||
    border
  );
}

/** The themes drawn as glass; the lens rules in liquid-lens.css are scoped to the same three. */
export const GLASS_THEMES = ["ambient", "aurora", "prism"];

/** Whether real glass is drawn right now: the switch is on and the theme is one of the glass ones. */
export function glassScope(root = globalThis.document?.documentElement) {
  return Boolean(root?.classList?.contains("liquid-lens") && GLASS_THEMES.includes(root.dataset?.theme));
}

// Flat glass that bends the page while the pointer or the keyboard is on it: buttons, fields, tabs and cards.
// Scroll arrows are dense glass that nothing shows through, so a bend there would cost frames for nothing.
export const HOVER_LENSES =
  ":is(.is-lens-control, .is-lens-block):not(.music-moods-arrow, .music-shelf-arrow, .is-lens-window)";
/** Below this a button is all rim; above the area a card is a panel, and bending it is a pass over half the page. */
export const HOVER_MIN = 24;
export const HOVER_MAX_AREA = 200000;
/** How long the pointer rests on a pane before it bends, in milliseconds. */
export const HOVER_REST = 70;

/** The glass of the one hovered button or card: a narrow bezel and a gentle bend that grows a little with
 * size. Nothing for a face too small to show it or too big to be worth it. */
export function hoverGlass(width, height, kind = "control") {
  const short = Math.min(width, height);
  // A long strip (the search field, a banner) would bend as one lens across the window: it stays flat.
  if (!(short >= HOVER_MIN) || width * height > HOVER_MAX_AREA || Math.max(width, height) / short > 8)
    return null;
  const bezel = Math.max(4, Math.min(kind === "block" ? 18 : 12, Math.round(short / 2.4)));
  const grown = Math.max(0, Math.min(1, (short - HOVER_MIN) / 40));
  return { bezel, strength: Math.round(30 + grown * 10), frost: kind === "block" ? 1.5 : 1, saturate: 1.2 };
}

/** Whether a flat pane may bend while hovered, from what was read about it. */
export function hoverQualifies({ width, height, kind, disabled, blocked, scrolling, scrolls, scope = true }) {
  // A panel that scrolls its own contents (a side column, a list) is a room, not a pane to pick up.
  return Boolean(scope && !disabled && !blocked && !scrolling && !scrolls && hoverGlass(width, height, kind));
}

/** Whether a computed style cuts what is inside it off from the page: a backdrop of its own, or fading. */
export function cutsBackdrop(style) {
  return startsBackdrop(style) || Number(style.opacity ?? 1) < 1;
}

/** Turns elements into lenses. Each one keeps its filter in step with its size and corner radius. */
let instance = null;

export function createLiquidLens({ root = document.documentElement } = {}) {
  // One set of filters and one watcher for the whole window, however many places ask for it.
  if (instance) return instance;
  if (!lensSupported()) {
    const hover = { enable: () => {}, disable: () => {}, active: false, element: null };
    return (instance = { attach: () => () => {}, watch: () => {}, hover, supported: false });
  }
  // The filters are built either way, so the switch in Settings takes effect at once; only this class draws them.
  root.classList.toggle("liquid-lens", lensEnabled());
  const defs = node("svg", {
    width: 0,
    height: 0,
    "aria-hidden": "true",
    style: "position:absolute;width:0;height:0;pointer-events:none",
  });
  document.body.append(defs);
  let count = 0;
  // Buttons, menus and tips come in the same few sizes again and again, so their maps are drawn once.
  const maps = new Map();
  const mapFor = (width, height, radius, bezel) => {
    const key = `${width}x${height}r${radius}b${bezel}`;
    if (!maps.has(key)) {
      if (maps.size > 80) maps.delete(maps.keys().next().value);
      maps.set(key, mapUrl(width, height, radius, bezel));
    }
    return maps.get(key);
  };
  const lenses = new Map();
  followLight(root);

  // Inside a panel that starts its own backdrop a lens would see only that panel's paint, not the page, so it
  // keeps the glass look without bending anything.
  const blocked = element => {
    for (
      let parent = element.parentElement;
      parent && parent !== document.body;
      parent = parent.parentElement
    ) {
      if (parent.classList.contains("is-lens") || startsBackdrop(getComputedStyle(parent))) return true;
    }
    return false;
  };

  // A surface that just turned into glass takes its new look at once. Its own transitions (a shadow easing in over
  // a quarter second, say) would otherwise all start together, and a page of cards turning into glass restyled
  // a few hundred elements on every frame for that long. The class goes once two frames have drawn the new look.
  const fresh = new Set();
  let settling = 0;
  const settleFresh = () => {
    if (settling || !fresh.size) return;
    settling = requestAnimationFrame(() =>
      requestAnimationFrame(() => {
        settling = 0;
        for (const element of fresh) element.classList.remove("is-lens-new");
        fresh.clear();
      }),
    );
  };

  // What attach has to read of an element before it changes anything. Reading one element after another was
  // changed makes the browser restyle the page for each, so a batch reads them all first (flush, below).
  const readLens = (element, coming = null) => {
    const style = getComputedStyle(element);
    let inside = false;
    for (let parent = element.parentElement; parent && parent !== document.body; parent = parent.parentElement) {
      if (coming?.has(parent)) inside = true;
    }
    return {
      blocked: inside || blocked(element),
      overflowY: style.overflowY,
      color: style.color,
      position: style.position,
      sizes: [],
    };
  };

  function attach(element, options = {}, known = null) {
    if (lenses.has(element)) return lenses.get(element).dispose;
    const id = `liquid-lens-${++count}`;
    const { tint, kind, rim: wantsRim = true, refract = true, ...rest } = options;
    const settings = { ...DEFAULTS, ...rest };
    // Bending costs a filter pass per lens on every frame the page moves under it. Dozens of buttons at once
    // would halve the frame rate, and over a plain panel the bend cannot be seen anyway, so buttons and cards
    // are frosted glass, and only the surfaces that float over the page bend it.
    const read = known || readLens(element);
    const flat = !refract || read.blocked;
    let filter = null;
    let size = "";
    // A panel that scrolls as a whole would carry a laid-on rim away with its contents, and buttons and fields
    // have labels that get rewritten, so those draw the rim with inner shadows instead.
    const scrolls = /auto|scroll/.test(read.overflowY);
    const rim = scrolls || !wantsRim ? null : document.createElement("span");
    if (rim) {
      rim.className = "liquid-lens-rim";
      rim.setAttribute("aria-hidden", "true");
      element.append(rim);
    }
    element.classList.add("is-lens", "is-lens-new");
    fresh.add(element);
    element.classList.toggle("is-lens-scroller", !rim);
    if (kind) element.classList.add(`is-lens-${kind}`);
    // A button drawn light with dark words would keep the dark words on clear glass, where they cannot be read.
    if (kind === "control" && darkInk(read.color)) element.classList.add("is-lens-ink");
    // The rim is laid over the element, so a toast in a stack has to be its own positioning box.
    const placed = Boolean(rim) && read.position === "static";
    if (placed) element.style.position = "relative";
    if (tint) element.style.setProperty("--lens-tint", tint);
    // Glass that does not bend needs no pass over what is behind it at all: its look is its own light and rim.
    // A panel that must stay readable over busy content can still ask for a plain blur.
    if (flat && settings.blur) element.style.setProperty("--lens-filter", `blur(${settings.blur}px)`);
    else if (flat) element.classList.add("is-lens-flat");

    const measure = () => {
      const width = Math.round(element.offsetWidth);
      const height = Math.round(element.offsetHeight);
      return { width, height, radius: Math.round(cornerRadius(getComputedStyle(element).borderTopLeftRadius, width, height)) };
    };
    const apply = ({ width, height, radius }) => {
      const next = `${width}x${height}r${radius}`;
      if (!width || !height || next === size) return;
      size = next;
      // A small button gets a bezel to suit it, or its whole face would be rim.
      const bezel = Math.min(settings.bezel, Math.max(4, Math.floor(Math.min(width, height) / 2.4)));
      const fresh = buildFilter(id, width, height, settings, mapFor(width, height, radius, bezel));
      filter ? filter.replaceWith(fresh) : defs.append(fresh);
      filter = fresh;
      element.style.setProperty("--lens-filter", `url(#${id})`);
    };
    const update = () => apply(measure());
    // Building a map costs a few milliseconds, so a window being dragged wider rebuilds it once it settles.
    let timer = 0;
    const observer = flat
      ? null
      : new ResizeObserver(() => {
          clearTimeout(timer);
          timer = setTimeout(update, size ? 120 : 0);
        });
    observer?.observe(element);
    // In a batch the sizes are read once everything has been changed, then the filters are built.
    if (!flat) known ? known.sizes.push({ measure, apply }) : update();

    const dispose = () => {
      clearTimeout(timer);
      observer?.disconnect();
      filter?.remove();
      rim?.remove();
      lenses.delete(element);
      element.classList.remove(
        "is-lens",
        "is-lens-scroller",
        `is-lens-${kind}`,
        "is-lens-ink",
        "is-lens-flat",
        "is-lens-new",
      );
      fresh.delete(element);
      element.style.removeProperty("--lens-filter");
      element.style.removeProperty("--lens-tint");
      if (placed) element.style.removeProperty("position");
    };
    lenses.set(element, { rim, dispose });
    settleFresh();
    return dispose;
  }

  // Surfaces that come and go (menus, tips, toasts, the buttons of a page just drawn) turn into lenses as they
  // appear. They are looked at when the app is idle, so a long list still draws at full speed.
  const watched = [];
  const queue = new Set();
  let pending = 0;
  const optionsFor = element => {
    if (lenses.has(element) || !element.isConnected) return null;
    for (const { selector, options, when } of watched) {
      if (element.matches(selector) && (!when || when(element))) return options;
    }
    return null;
  };
  // A batch is read in one go, then changed in one go, then measured in one go, so the page is restyled about
  // three times per batch rather than several times for each lens in it.
  const flush = deadline => {
    pending = 0;
    const started = performance.now(),
      budget = deadline ? Math.max(4, deadline.timeRemaining() - 2) : 12,
      batch = new Map();
    for (const element of queue) {
      if (batch.size >= 24 || performance.now() - started > budget / 3) break;
      queue.delete(element);
      const options = optionsFor(element);
      if (options) batch.set(element, options);
    }
    const coming = new Set(batch.keys()),
      reads = [...batch].map(([element, options]) => [element, options, readLens(element, coming)]);
    for (const [element, options, read] of reads) attach(element, options, read);
    const sizes = reads.flatMap(([, , read]) => read.sizes);
    const measured = sizes.map(size => size.measure());
    sizes.forEach((size, index) => size.apply(measured[index]));
    if (queue.size) schedule();
  };
  function schedule() {
    pending ||= globalThis.requestIdleCallback
      ? requestIdleCallback(flush, { timeout: 400 })
      : setTimeout(() => flush(null), 60);
  }
  const enqueue = element => {
    if (!(element instanceof Element)) return;
    for (const { selector } of watched) {
      if (element.matches(selector)) queue.add(element);
      element.querySelectorAll(selector).forEach(found => queue.add(found));
    }
    if (queue.size) schedule();
  };
  const mutations = new MutationObserver(records => {
    for (const record of records) record.addedNodes.forEach(enqueue);
    for (const [element, lens] of lenses) {
      if (!element.isConnected) lens.dispose();
      // Menus rebuild their contents on every opening; the rim goes back in.
      else if (lens.rim && !lens.rim.isConnected) element.append(lens.rim);
    }
  });

  /** Lenses for everything matching the selector, now and as it appears; `when` can still turn one down. */
  function watch(selector, options = {}, when = null) {
    if (!watched.length) mutations.observe(document.body, { childList: true, subtree: true });
    watched.push({ selector, options, when });
    document.querySelectorAll(selector).forEach(element => queue.add(element));
    schedule();
  }

  // The pane under the pointer (or holding keyboard focus) bends the page while it is there: one lens at a
  // time, so the cost is one small filter pass however many buttons the page has. All of them share a single
  // filter, rebuilt only when the next pane differs in size or corners.
  const HOVER_ID = "liquid-lens-hover";
  let hoverOn = false;
  let hoverFilter = null;
  let hoverBuilt = "";
  let hovered = null;
  let focused = null;
  let bent = null;
  let bentWasFlat = false;
  let bentFilter = "";
  let scroller = null;
  let scrolledAt = 0;
  let settle = 0;
  let rest = 0;

  // A pane inside a real lens, a window or anything that starts its own backdrop would bend only that paint.
  // Flat cards start none, so a button on a card still bends the page through it.
  const cutOff = element => {
    for (
      let parent = element.parentElement;
      parent && parent !== document.body;
      parent = parent.parentElement
    ) {
      const list = parent.classList;
      if (list.contains("is-lens") && (list.contains("is-lens-window") || !list.contains("is-lens-flat")))
        return true;
      if (cutsBackdrop(getComputedStyle(parent))) return true;
    }
    return false;
  };
  const unbend = () => {
    const element = bent;
    if (!element) return;
    bent = null;
    element.classList.remove("is-lens-hover");
    if (!element.classList.contains("is-lens")) return;
    if (bentWasFlat) element.classList.add("is-lens-flat");
    if (bentFilter) element.style.setProperty("--lens-filter", bentFilter);
    else element.style.removeProperty("--lens-filter");
  };
  // Measured once, as the pointer or the focus arrives; nothing is read while it moves about inside.
  const bendIfFit = element => {
    if (!element?.isConnected || !element.classList.contains("is-lens") || !glassScope(root)) return false;
    if (scroller?.contains(element)) return false;
    const kind = element.classList.contains("is-lens-block") ? "block" : "control";
    const width = Math.round(element.offsetWidth);
    const height = Math.round(element.offsetHeight);
    const disabled = element.matches(':disabled, [aria-disabled="true"]');
    if (!hoverQualifies({ width, height, kind, disabled })) return false;
    const style = getComputedStyle(element);
    const scrolls = kind === "block" && /auto|scroll/.test(style.overflowY);
    if (scrolls || cutOff(element)) return false;
    const glass = hoverGlass(width, height, kind);
    const radius = Math.round(cornerRadius(style.borderTopLeftRadius, width, height));
    const key = `${width}x${height}r${radius}b${glass.bezel}s${glass.strength}f${glass.frost}`;
    if (key !== hoverBuilt) {
      const fresh = buildFilter(HOVER_ID, width, height, glass, mapFor(width, height, radius, glass.bezel));
      hoverFilter ? hoverFilter.replaceWith(fresh) : defs.append(fresh);
      hoverFilter = fresh;
      hoverBuilt = key;
    }
    bent = element;
    bentWasFlat = element.classList.contains("is-lens-flat");
    bentFilter = element.style.getPropertyValue("--lens-filter");
    element.style.setProperty("--lens-filter", `url(#${HOVER_ID})`);
    element.classList.remove("is-lens-flat");
    element.classList.add("is-lens-hover");
    return true;
  };
  // The pointer wins over the focus; whichever pane is wanted and fit is the one lens.
  // The bend waits until the pointer has rested a moment, so sweeping across a row of buttons measures and
  // builds nothing; letting go is immediate.
  const choose = () => {
    if (bent && bent.isConnected && (bent === hovered || (bent === focused && !hovered))) return;
    unbend();
    clearTimeout(rest);
    rest = 0;
    if (!hoverOn || !(hovered || focused)) return;
    rest = setTimeout(() => {
      rest = 0;
      if (hoverOn && !bent && !bendIfFit(hovered)) bendIfFit(focused);
    }, HOVER_REST);
  };
  const paneOf = target => (target instanceof Element ? target.closest(HOVER_LENSES) : null);
  const onOver = event => {
    if (event.pointerType === "touch") return;
    const pane = paneOf(event.target);
    if (pane === hovered) return;
    hovered = pane;
    choose();
  };
  const onOut = event => {
    // Moves inside the window arrive as the next pointerover; only leaving the window needs this.
    if (event.relatedTarget || !hovered) return;
    hovered = null;
    choose();
  };
  const onFocusIn = event => {
    const pane = paneOf(event.target);
    focused = pane && event.target.matches(":focus-visible") ? pane : null;
    choose();
  };
  const onFocusOut = () => {
    if (!focused) return;
    focused = null;
    choose();
  };
  // A page scrolling under a lens redraws the bend on every frame, and a lens riding along in the scrolled
  // content does too, so the bend lets go while its container moves and comes back once it rests.
  const settled = () => {
    const rest = 150 - (performance.now() - scrolledAt);
    if (rest > 0) {
      settle = setTimeout(settled, rest);
      return;
    }
    settle = 0;
    scroller = null;
    if (hovered && !hovered.matches(":hover")) hovered = null;
    choose();
  };
  const moving = container => {
    if (bent && container.contains(bent)) {
      // Two containers moving at once: wait for the whole page.
      scroller = scroller && scroller !== container ? root : container;
      unbend();
      settle ||= setTimeout(settled, 150);
    } else if (!scroller || !(container === scroller || scroller.contains(container))) return;
    scrolledAt = performance.now();
  };
  const onScroll = event => moving(event.target instanceof Element ? event.target : root);
  const onWheel = () => moving(root);
  const passive = { passive: true };
  const capture = { passive: true, capture: true };
  const hover = {
    get active() {
      return hoverOn;
    },
    /** The pane bending the page right now, if any. */
    get element() {
      return bent;
    },
    enable() {
      if (hoverOn) return;
      hoverOn = true;
      document.addEventListener("pointerover", onOver, passive);
      document.addEventListener("pointerout", onOut, passive);
      document.addEventListener("focusin", onFocusIn, passive);
      document.addEventListener("focusout", onFocusOut, passive);
      document.addEventListener("scroll", onScroll, capture);
      document.addEventListener("wheel", onWheel, passive);
    },
    disable() {
      if (!hoverOn) return;
      hoverOn = false;
      document.removeEventListener("pointerover", onOver, passive);
      document.removeEventListener("pointerout", onOut, passive);
      document.removeEventListener("focusin", onFocusIn, passive);
      document.removeEventListener("focusout", onFocusOut, passive);
      document.removeEventListener("scroll", onScroll, capture);
      document.removeEventListener("wheel", onWheel, passive);
      clearTimeout(settle);
      clearTimeout(rest);
      settle = rest = 0;
      scroller = hovered = focused = null;
      unbend();
    },
  };
  hover.enable();

  instance = { attach, watch, hover, supported: true };
  return instance;
}

/** The panels and cards of the app that turn into glass. Set up before the buttons, so a button inside one
 * knows it sits in glass already. */
export const BLOCKS = [
  ".music-search",
  ".music-sidebar-stats",
  ".music-hero",
  ".supporters-board",
  ".engine-notice",
  ".download-composer",
  ".quick-link",
  ".media-modes",
  ".queue-tools-panel",
  ".queue-filters",
  ".job",
  ".media-library",
  ".media-library-filters",
  ".library-view",
  ".media-library-item",
  ".page-cinema",
  ".editor-card",
  ".library-more-actions",
].join(", ");

/** Windows over the app: Settings and the smaller dialogs. The full-screen player and Wrapped keep their looks. */
export const DIALOGS = [
  ".app-settings-dialog",
  ".watch-dialog",
  ".audio-dialog",
  "#log-dialog",
  ".notice-dialog",
  ".remove-dialog",
  ".power-dialog",
  ".playlist-dialog",
  ".library-edit-dialog",
  ".share-dialog",
  ".custom-theme-dialog",
  ".app-release-notes",
  ".music-settings-dialog",
  ".music-stats-dialog",
  ".music-cast-dialog",
  ".music-remote-dialog",
  ".music-room-dialog",
  ".music-library-dialog",
].join(", ");

/** The buttons, fields and tabs of the app that turn into glass: those with a face of their own. */
export const CONTROLS =
  'button, summary, select, textarea, [role="tab"], input:is([type="text"], [type="search"], [type="url"], [type="number"], [type="password"], [type="datetime-local"], :not([type]))';
const OWN_LOOK =
  ".primary, .switch, .music-play-button, .liquid-lens-rim, .quick-theme-menu > *, .window-chrome *";

// Icon buttons that are bare until hovered: the side columns, the player and the top bar. Glass everywhere
// means these too, each its own small pane.
const ALWAYS = [
  ".sidebar .nav",
  ".sidebar-collapse",
  "#support-float",
  ".music-dock .music-icon-button",
  ".mini-controls > button",
  ".topbar-actions > button",
  ".quick-theme-toggle",
  "#lang-current",
  ".music-primary-nav button",
  ".music-sidebar-navigation button",
  ".music-library-sidebar-actions button",
  ".music-heading-actions > button",
].join(", ");

export function wantsGlass(element, style = getComputedStyle(element)) {
  if (element.matches(OWN_LOOK)) return false;
  if (element.matches(ALWAYS)) return true;
  // A button showing a picture (a cover, a thumbnail) keeps it.
  if (/url\(/.test(style.backgroundImage || "")) return false;
  return hasSurface(style);
}

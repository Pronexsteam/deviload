// The app's mark wherever Deviload shows itself: the sidebar beside the name, the folded rail, the page of downloads,
// the Devil Music greeting, the full player's header and About. The core never moves; its corona brightens with
// the bass (theme-eclipse.js). The pictures are set in brand-mark.css.
const LAYERS = ["brand-mark-halo", "brand-mark-flare", "brand-mark-core"];

/** Fills an empty .brand-mark-ui wrapper (data-mark-size) with its glow, waves and shape; returns the wrapper. */
export function fillBrandMark(wrapper, document = globalThis.document) {
  if (!wrapper || wrapper.childElementCount) return wrapper;
  wrapper.style.setProperty("--mark-size", `${Number(wrapper.dataset.markSize) || 32}px`);
  wrapper.setAttribute("aria-hidden", "true");
  for (const name of LAYERS) {
    const layer = document.createElement("i");
    layer.className = name;
    wrapper.append(layer);
  }
  return wrapper;
}

/** A new mark of [size] CSS pixels, with extra classes. */
export function createBrandMark(size, className = "", document = globalThis.document) {
  const wrapper = document.createElement("span");
  wrapper.className = `brand-mark-ui ${className}`.trim();
  wrapper.dataset.markSize = String(size);
  return fillBrandMark(wrapper, document);
}

/** Every empty mark placeholder in the page. */
export function fillBrandMarks(document = globalThis.document) {
  for (const wrapper of document.querySelectorAll?.(".brand-mark-ui") || []) fillBrandMark(wrapper, document);
}

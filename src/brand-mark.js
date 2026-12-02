// The app's mark (the eclipse with its embossed note) wherever Deviload shows itself: the sidebar beside the name,
// the folded rail, the Devil Music greeting, the full player's header and About. One component: a wrapper holding
// the corona (halo) behind and the disc with the note (core) in front. The note never moves; only the halo breathes
// slowly and swells with the bass (--mark-bass, written in steps by theme-eclipse.js; brand-mark.css eases it).
//
// The pictures: mark-core-<size>.png (disc, note and glint) and mark-halo-<size>.png (the corona alone), whose canvas
// is 13/8 of the core's with the same centre. Each is chosen by srcset for the size shown and the screen's density.
export const CORE_SIZES = [24, 32, 48, 64, 96, 128, 256];
export const HALO_SIZES = [52, 104, 208, 416];
// The halo's canvas against the core's.
export const HALO_SCALE = 13 / 8;
const path = name => `assets/brand/${name}.png`;

/** A srcset of [prefix]-<size> pictures that serve [shown] CSS pixels at one, two and three device pixels per pixel. */
export function markSrcset(prefix, shown, sizes = CORE_SIZES) {
  const wanted = [1, 2, 3].map(ratio => sizes.find(value => value >= shown * ratio) || sizes.at(-1));
  return [...new Set(wanted)].map(value => `${path(`${prefix}-${value}`)} ${value}w`).join(", ");
}

/** Fills an empty .brand-mark-ui wrapper (data-mark-size) with its halo and core; returns the wrapper. */
export function fillBrandMark(wrapper, document = globalThis.document) {
  if (!wrapper || wrapper.childElementCount) return wrapper;
  const size = Number(wrapper.dataset.markSize) || 32,
    haloSize = Math.round(size * HALO_SCALE),
    halo = document.createElement("img"),
    core = document.createElement("img");
  wrapper.style.setProperty("--mark-size", `${size}px`);
  wrapper.setAttribute("aria-hidden", "true");
  halo.className = "brand-mark-halo";
  core.className = "brand-mark-core";
  for (const image of [halo, core]) {
    image.alt = "";
    image.decoding = "async";
  }
  // Without its core the mark steps aside; without its halo it stays, still.
  core.addEventListener("error", () => wrapper.classList.add("is-missing"));
  halo.addEventListener("error", () => wrapper.classList.add("no-halo"));
  core.sizes = `${size}px`;
  core.srcset = markSrcset("mark-core", size);
  core.src = path(`mark-core-${CORE_SIZES.find(value => value >= size) || CORE_SIZES.at(-1)}`);
  halo.sizes = `${haloSize}px`;
  halo.srcset = markSrcset("mark-halo", haloSize, HALO_SIZES);
  halo.src = path(`mark-halo-${HALO_SIZES.find(value => value >= haloSize) || HALO_SIZES.at(-1)}`);
  wrapper.append(halo, core);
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

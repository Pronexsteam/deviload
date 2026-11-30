// The home shelves can be seen two ways, picked with one switch beside the first shelf's name and remembered:
// a row (the scrolling lane) or a grid (every card at once).
export const SHELF_VIEWS = ["lane", "grid"];
const KEY = "deviload-music-shelf-view";
const OLD_KEY = "deviload-music-shelf-views";

/** The one view for all shelves from what is stored; anything else (an old carousel, vinyl or fan) is the row. */
export function storedView(value) {
  return SHELF_VIEWS.includes(value) ? value : "lane";
}

export function createShelfViews({ storage = globalThis.localStorage, t } = {}) {
  let chosen = "lane";
  try {
    chosen = storedView(storage?.getItem(KEY));
    storage?.removeItem?.(OLD_KEY);
  } catch {
    chosen = "lane";
  }
  const labels = { lane: () => t("Row"), grid: () => t("Grid") };
  const icons = { lane: "rows", grid: "squares-four" };
  let shelves = [],
    switcher = null,
    batch = false;
  const show = entry => {
    entry.shelf.dataset.view = chosen;
    if (chosen !== "lane") entry.grid.scrollLeft = 0;
  };
  const mark = () => {
    if (!switcher) return;
    switcher.style.setProperty("--at", String(SHELF_VIEWS.indexOf(chosen)));
    for (const option of switcher.children)
      option.setAttribute("aria-pressed", String(option.dataset.view === chosen));
  };
  function makeSwitcher() {
    const node = document.createElement("div");
    node.className = "music-shelf-views";
    node.setAttribute("role", "group");
    for (const value of SHELF_VIEWS) {
      const option = document.createElement("button");
      option.type = "button";
      option.className = "music-shelf-view";
      option.dataset.view = value;
      const glyph = document.createElement("span");
      glyph.className = "icon";
      glyph.dataset.icon = icons[value];
      glyph.setAttribute("aria-hidden", "true");
      option.append(glyph);
      option.addEventListener("click", () => {
        if (chosen === value) return;
        chosen = value;
        try {
          storage?.setItem(KEY, value);
        } catch {
          /* This session only. */
        }
        mark();
        for (const entry of shelves) show(entry);
      });
      node.append(option);
    }
    return node;
  }

  /** Shows a shelf the way chosen for the home; the first shelf of a drawing also gets the switch. */
  function mount(shelf, head, grid, key) {
    if (!shelf || !grid || !key) return;
    // Shelves mounted in one go belong to one drawing of the page; the first of them clears out the old ones.
    if (!batch) {
      batch = true;
      queueMicrotask(() => (batch = false));
      shelves = shelves.filter(entry => entry.shelf.isConnected);
      if (switcher && !switcher.isConnected) switcher = null;
    }
    const entry = { shelf, grid };
    shelves.push(entry);
    if (!switcher) {
      switcher = makeSwitcher();
      (head || shelf).append(switcher);
    }
    switcher.setAttribute("aria-label", t("Shelf view"));
    for (const option of switcher.children) option.title = option.ariaLabel = labels[option.dataset.view]();
    mark();
    show(entry);
  }

  return { mount, viewOf: () => chosen };
}

import { t } from "./i18n.js";

const controllers = new WeakMap();
let sequence = 0;

// Render calls refresh; one observer owns all live shelves in this root.
// No wheel handler is needed: trackpads and Shift+wheel retain native scrolling.
export function enhanceMusicShelves(root) {
  if (controllers.has(root)) {
    const controller = controllers.get(root);
    controller.refresh();
    return controller;
  }
  const rows = new Map(),
    view = root.ownerDocument.defaultView;
  let frame = 0,
    destroyed = false;
  const update = () => {
    frame = 0;
    // Read every shelf first and write afterwards, and only what changed: interleaving the two, or
    // rewriting equal values, makes the browser restyle the page once per shelf on every resize.
    const plans = [];
    for (const [grid, row] of rows) {
      if (!root.contains(grid)) continue;
      // A shelf scrolled out of sight is not drawn at all (content-visibility); measuring it would draw its
      // every card at once. It is measured when it comes back into sight.
      if (grid.checkVisibility && !grid.checkVisibility({ contentVisibilityAuto: true })) continue;
      const max = Math.max(0, grid.scrollWidth - grid.clientWidth),
        position = Math.max(0, Math.min(max, grid.scrollLeft)),
        horizontal = view.getComputedStyle(grid).gridAutoFlow.includes("column");
      const art = grid.querySelector(".music-art"),
        bounds = row.wrapper.getBoundingClientRect(),
        image = art?.getBoundingClientRect();
      plans.push({
        row,
        previous: !horizontal || position <= 2,
        next: !horizontal || max - position <= 2,
        overflows: horizontal && max > 2,
        y: image ? `${Math.max(20, image.top - bounds.top + image.height / 2)}px` : null,
      });
    }
    const set = (node, name, value) => {
      if (node[name] !== value) node[name] = value;
    };
    for (const { row, previous, next, overflows, y } of plans) {
      set(row.previous, "disabled", previous);
      set(row.previous, "hidden", previous);
      set(row.next, "disabled", next);
      set(row.next, "hidden", next);
      if (row.wrapper.classList.contains("music-shelf-overflows") !== overflows)
        row.wrapper.classList.toggle("music-shelf-overflows", overflows);
      // Set on the arrows themselves: set on the shelf, the value was handed down to every card in it.
      for (const arrow of [row.previous, row.next])
        if (y && arrow.style.getPropertyValue("--music-shelf-control-y") !== y)
          arrow.style.setProperty("--music-shelf-control-y", y);
    }
  };
  // While a side panel glides open or shut the shelves change width every frame; the arrows are measured
  // once it settles instead of forcing a layout on each of those frames.
  const workspace = root.closest?.("#devil-music") || root;
  let settle = 0;
  const schedule = () => {
    if (destroyed) return;
    if (
      workspace.classList?.contains("music-panel-animating") ||
      workspace.classList?.contains("music-library-animating")
    ) {
      clearTimeout(settle);
      settle = setTimeout(schedule, 90);
      return;
    }
    if (!frame) frame = view.requestAnimationFrame(update);
  };
  const observer = typeof view.ResizeObserver === "function" ? new view.ResizeObserver(schedule) : null;
  const detach = (grid, row, unwrap = false) => {
    observer?.unobserve(grid);
    if (row.art) observer?.unobserve(row.art);
    grid.removeEventListener("scroll", schedule);
    row.previous.remove();
    row.next.remove();
    grid.classList.remove("music-shelf-scroll");
    if (row.generatedId) grid.removeAttribute("id");
    if (unwrap && row.wrapper.parentNode) {
      row.wrapper.before(grid);
      row.wrapper.remove();
    }
    rows.delete(grid);
  };
  const makeButton = (direction, grid) => {
    const button = root.ownerDocument.createElement("button");
    button.type = "button";
    button.className = `music-shelf-arrow music-shelf-arrow-${direction < 0 ? "previous" : "next"}`;
    button.setAttribute("aria-controls", grid.id);
    const chevron = root.ownerDocument.createElement("span");
    chevron.className = "music-shelf-chevron";
    chevron.setAttribute("aria-hidden", "true");
    button.append(chevron);
    button.addEventListener("click", () => {
      const reduced = view.matchMedia?.("(prefers-reduced-motion: reduce)").matches;
      grid.scrollBy({
        left: direction * Math.max(1, Math.round(grid.clientWidth * 0.8)),
        behavior: reduced ? "auto" : "smooth",
      });
      schedule();
    });
    return button;
  };
  // New shelves are wrapped in the same moment they are rendered, so the page is laid out and painted once with
  // its arrows; wrapping them a frame later laid every card out a second time. Shelves added after a render
  // are picked up once the page has painted.
  let wrapTimer = 0;
  const refresh = () => {
    if (destroyed) return;
    for (const [grid, row] of rows) if (!root.contains(grid)) detach(grid, row);
    wrap();
    clearTimeout(wrapTimer);
    view.requestAnimationFrame(() => {
      clearTimeout(wrapTimer);
      wrapTimer = setTimeout(wrap, 0);
    });
  };
  const wrap = () => {
    if (destroyed) return;
    for (const grid of root.querySelectorAll(".music-card-grid")) {
      // Shelves scroll sideways everywhere except in result lists, which wrap into rows. Told by the selector, not
      // by asking the styles, which in the middle of a render would restyle the whole new page.
      if (rows.has(grid) || grid.closest(".music-results")) continue;
      const wrapper = root.ownerDocument.createElement("div");
      wrapper.className = "music-shelf-navigation";
      const generatedId = !grid.id;
      if (generatedId) grid.id = `music-shelf-scroll-${++sequence}`;
      grid.before(wrapper);
      wrapper.append(grid);
      grid.classList.add("music-shelf-scroll");
      const previous = makeButton(-1, grid),
        next = makeButton(1, grid),
        art = grid.querySelector(".music-art");
      wrapper.append(previous, next);
      rows.set(grid, { wrapper, previous, next, art, generatedId });
      grid.addEventListener("scroll", schedule, { passive: true });
      observer?.observe(grid);
      if (art) observer?.observe(art);
    }
    for (const row of rows.values()) {
      row.previous.setAttribute("aria-label", t("Previous tracks"));
      row.previous.title = t("Previous tracks");
      row.next.setAttribute("aria-label", t("Next tracks"));
      row.next.title = t("Next tracks");
    }
    // Measured on the next frame, with the browser's own layout, instead of forcing one in the middle of a render.
    schedule();
  };
  const destroy = () => {
    destroyed = true;
    clearTimeout(settle);
    clearTimeout(wrapTimer);
    if (frame) view.cancelAnimationFrame(frame);
    frame = 0;
    observer?.disconnect();
    view.removeEventListener("resize", schedule);
    root.removeEventListener("contentvisibilityautostatechange", shown, { capture: true });
    for (const [grid, row] of rows) detach(grid, row, true);
    controllers.delete(root);
  };
  const shown = event => {
    if (!event.skipped) schedule();
  };
  root.addEventListener("contentvisibilityautostatechange", shown, { capture: true });
  view.addEventListener("resize", schedule, { passive: true });
  const controller = { refresh, destroy };
  controllers.set(root, controller);
  refresh();
  return controller;
}

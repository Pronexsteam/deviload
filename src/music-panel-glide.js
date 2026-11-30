// Opening or closing a side panel changes the page's columns once, then slides the music into its new place with
// a transform, which the graphics card draws. Gliding the columns themselves laid the whole page out again on
// every frame of the move (every shelf, card and cover), which made the panels stutter.
const still = () =>
  globalThis.matchMedia?.("(prefers-reduced-motion: reduce)")?.matches ||
  globalThis.document?.documentElement?.dataset?.motion === "reduced";

export function glidePanels(
  workspace,
  change,
  { duration = 560, easing = "cubic-bezier(0.22, 0.8, 0.2, 1)" } = {},
) {
  const main = workspace?.querySelector?.(":scope > .music-main-content");
  if (!main || typeof main.animate !== "function" || still()) {
    change();
    return;
  }
  const before = main.getBoundingClientRect().left;
  change();
  // The page's own observers set the new columns in this same turn, just after this; the new place is read then,
  // before anything is drawn, so the music never shows in its new place first.
  Promise.resolve().then(() => {
    const shift = before - main.getBoundingClientRect().left;
    if (Math.abs(shift) < 1) return;
    main.animate([{ transform: `translateX(${shift}px)` }, { transform: "translateX(0)" }], {
      duration,
      easing,
    });
  });
}

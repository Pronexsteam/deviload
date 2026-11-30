// Opening or closing a side panel changes the page's columns once, then slides the music into its new place with
// a transform, which the graphics card draws. Gliding the columns themselves laid the whole page out again on
// every frame of the move (every shelf, card and cover), which made the panels stutter.
// Only the system's reduce-motion setting stops the glide: the app's own data-motion="reduced" is set on every
// start and only calms the background effects.
const still = () => globalThis.matchMedia?.("(prefers-reduced-motion: reduce)")?.matches === true;

/**
 * `side` is the panel itself. It opens like a drawer, its edge following the music, and when it closes it keeps
 * its open width over the freed column while the edge slides back; `closed` then gives it its narrow look.
 */
export function glidePanels(
  workspace,
  change,
  { side = null, closed = null, duration = 560, easing = "cubic-bezier(0.22, 0.8, 0.2, 1)" } = {},
) {
  const main = workspace?.querySelector?.(":scope > .music-main-content");
  if (!main || typeof main.animate !== "function" || still()) {
    change();
    closed?.();
    return null;
  }
  const before = main.getBoundingClientRect().left;
  const sideBefore = side?.getBoundingClientRect?.().width || 0;
  change();
  let animation = null;
  let early = 0;
  // The narrow look goes on once; set while the drawer still travels, its contents sit in the narrow part.
  const narrow = () => {
    clearTimeout(early);
    closed?.();
    closed = null;
  };
  const done = () => {
    if (!side) return;
    narrow();
    for (const name of ["width", "justify-self", "z-index", "padding-left", "padding-right"])
      side.style.removeProperty(name);
  };
  // The page's own observers set the new columns in this same turn, just after this; the new place is read then,
  // before anything is drawn, so nothing shows in its new place first.
  Promise.resolve().then(() => {
    const after = main.getBoundingClientRect();
    const shift = before - after.left;
    if (Math.abs(shift) >= 1)
      main.animate([{ transform: `translateX(${shift}px)` }, { transform: "translateX(0)" }], {
        duration,
        easing,
      });
    const box = side?.getBoundingClientRect?.();
    const grow = box ? box.width - sideBefore : 0;
    if (!box || !box.width || Math.abs(grow) < 1 || typeof side.animate !== "function") {
      done();
      return;
    }
    const atRight = box.left > after.left;
    const cut = Math.abs(grow);
    const radius = globalThis.getComputedStyle?.(side)?.borderTopLeftRadius || "0px";
    const inset = amount =>
      atRight ? `inset(0 0 0 ${amount}px round ${radius})` : `inset(0 ${amount}px 0 0 round ${radius})`;
    if (grow < 0) {
      // Closing: still open over the column it gives back, on top of the music sliding in under it.
      side.style.width = `${sideBefore}px`;
      side.style.justifySelf = atRight ? "end" : "start";
      side.style.zIndex = "2";
      // A quarter of the way, its words faded, the narrow look comes in: the drawer's spare width is padded off,
      // so its icons already stand where they will stay while it travels the rest, instead of an empty strip.
      if (closed)
        early = setTimeout(() => {
          narrow();
          const edge = atRight ? "padding-left" : "padding-right";
          const own = parseFloat(globalThis.getComputedStyle?.(side)?.getPropertyValue(edge)) || 0;
          side.style.setProperty(edge, `${own + cut}px`);
        }, duration * 0.25);
    }
    animation = side.animate(
      { clipPath: grow > 0 ? [inset(cut), inset(0)] : [inset(0), inset(cut)] },
      {
        duration,
        easing,
      },
    );
    animation.finished.then(done, done);
  });
  // A second click before the glide ends lands the first one at once.
  return {
    finish() {
      if (animation) animation.cancel();
      else done();
    },
  };
}

// The one beat for everything that moves with the music: 30 times a second, one frame for the whole page.
// The window is glass over glass, so any change draws all of it again. Loops that each kept their own time made the
// page draw on every display refresh (144 a second); on one beat all their changes fall into a single frame.
export const BEAT = 1000 / 30;

/** Milliseconds until the next beat, never so few that the page would draw twice on one beat. */
export function untilBeat(now = performance.now()) {
  const left = BEAT - (now % BEAT);
  return left < BEAT / 4 ? left + BEAT : left;
}

export function createBeat({
  page = globalThis.document,
  later = (fn, ms) => setTimeout(fn, ms),
  never = id => clearTimeout(id),
  frame = fn => requestAnimationFrame(fn),
  noFrame = id => cancelAnimationFrame(id),
  until = untilBeat,
} = {}) {
  const tasks = new Set();
  let timer = 0,
    drawing = 0;
  function run() {
    timer = drawing = 0;
    for (const task of [...tasks]) if (tasks.has(task)) task(performance.now());
    wait();
  }
  function wait() {
    if (timer || drawing || !tasks.size) return;
    timer = later(() => {
      timer = 0;
      // A minimised window draws no frames, but its music still feeds the small player's lights.
      if (page?.hidden) run();
      else drawing = frame(run);
    }, until());
  }
  page?.addEventListener?.("visibilitychange", () => {
    if (!drawing) return;
    noFrame(drawing);
    drawing = 0;
    wait();
  });
  /** Runs [task] on every beat until the returned function is called. */
  return task => {
    tasks.add(task);
    wait();
    return () => {
      tasks.delete(task);
      if (tasks.size) return;
      never(timer);
      if (drawing) noFrame(drawing);
      timer = drawing = 0;
    };
  };
}
export const onBeat = createBeat();

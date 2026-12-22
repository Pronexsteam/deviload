// The eclipse's sky moves a fraction of a pixel per display frame: one turn of the corona takes ten minutes. Left to
// the browser, those animations make the window redraw at the display's full rate, glass and all, for a movement
// nobody can see. This clock holds them and moves them all together ten times a second instead, in the frames the
// star layer (theme-eclipse-living.js) draws anyway.
export const SKY = {
  step: 100,
  // The glint on the bar's record is quick, so while it shows it moves at the star layer's pace.
  quickStep: 33,
  names: new Set([
    "eclipse-corona",
    "eclipse-grain",
    "eclipse-turn",
    "eclipse-spin",
    "eclipse-reflection",
    "eclipse-vinyl-glint",
    "eclipse-ember",
  ]),
};

/** Whether an animation belongs to the slow sky: one of the theme's own, or the cycle's on a part of the sky. */
export function isSkyAnimation(animation) {
  if (animation.animationName) return SKY.names.has(animation.animationName);
  return !animation.transitionProperty && !!animation.effect?.target?.closest?.(".eclipse-sky");
}

/** The glint is seen only in the last seventh of its round (eclipse-vinyl-glint in theme-eclipse.css). */
export function isGlinting(time, duration = 17000) {
  return ((time % duration) + duration) % duration > duration * 0.85;
}

export function createSkyClock({
  document = globalThis.document,
  now = () => performance.now(),
  // With "Living background" off the cycle (theme-eclipse-cycle.js) stands still at totality, and stays there.
  cycling = () => true,
} = {}) {
  const held = new Map();
  let last = -Infinity;
  const quick = at => {
    for (const [animation, start] of held)
      if (animation.animationName === "eclipse-vinyl-glint" && isGlinting(start.time + at - start.at))
        return true;
    return false;
  };
  /** Moves the sky if its next step is due; called often, it does nothing in between. */
  function step(at = now()) {
    const root = document.documentElement;
    if (document.hidden || root.dataset.variant !== "eclipse" || root.classList.contains("is-resizing"))
      return false;
    // A little early counts, or a step would wait for the frame after its own.
    if (at - last < (quick(at) ? SKY.quickStep : SKY.step) - 8) return false;
    last = at;
    // Anything that began or was set going again since the last step is taken over where it stands.
    for (const animation of document.getAnimations()) {
      if (animation.playState !== "running" || !isSkyAnimation(animation)) continue;
      held.set(animation, { time: Number(animation.currentTime) || 0, at });
      animation.pause();
    }
    for (const [animation, start] of held) {
      if (animation.playState === "idle" || !(animation.animationName || cycling())) held.delete(animation);
      else animation.currentTime = start.time + at - start.at;
    }
    return true;
  }
  return {
    step,
    get held() {
      return held.size;
    },
  };
}

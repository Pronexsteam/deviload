import { BEAT, onBeat } from "./beat.js";

// What turns while music plays: the cover discs. As endless CSS animations they
// had the whole window drawn again on every display refresh, even with nothing playing. Here the graphics process
// turns them in steps that fall on the page's beat, and they rest in silence.
const DISCS = ".picture-disc-rotor";
/** Milliseconds of one turn. */
export const TURN = 16000;
const LOOK = 400;

export function createMusicTurn({
  page = globalThis.document,
  view = globalThis,
  beat = onBeat,
  reduced = () => false,
} = {}) {
  let stop = null,
    turning = new Map(),
    lookedAt = -Infinity,
    startedAt = 0,
    played = 0;
  const known = new WeakMap();
  const plays = node => !!node.closest(".is-playing");
  // Only what is on the screen: outside it the page itself would have to do the turning.
  const shown = node => {
    if (node.checkVisibility?.() === false) return false;
    const box = node.getBoundingClientRect();
    return box.right > 0 && box.bottom > 0 && box.left < view.innerWidth && box.top < view.innerHeight;
  };
  function turn(node) {
    let animation = known.get(node);
    if (!animation) {
      animation = node.animate([{ transform: "rotate(0deg)" }, { transform: "rotate(360deg)" }], {
        duration: TURN,
        iterations: Infinity,
        easing: `steps(${Math.round(TURN / BEAT)})`,
      });
      known.set(node, animation);
    }
    animation.play();
    // One clock for all of them, so every step falls on the beat and a new disc joins the others.
    animation.startTime = startedAt - played;
    return animation;
  }
  function look(now) {
    lookedAt = now;
    const wanted = new Set([...page.querySelectorAll(DISCS)].filter(node => plays(node) && shown(node)));
    for (const [node, animation] of turning)
      if (!wanted.has(node)) {
        animation.pause();
        turning.delete(node);
      }
    for (const node of wanted) if (!turning.has(node)) turning.set(node, turn(node));
  }
  function rest(now) {
    for (const animation of turning.values()) animation.pause();
    turning = new Map();
    if (startedAt) played += Math.round((now - startedAt) / BEAT) * BEAT;
    startedAt = 0;
    stop?.();
    stop = null;
  }
  function tick(now) {
    startedAt ||= Math.round(now / BEAT) * BEAT;
    // Discs come and go with lists and pages; between looks only the known ones are asked.
    if (now - lookedAt >= LOOK || [...turning.keys()].some(node => node.matches(DISCS) && !plays(node)))
      look(now);
    if (!turning.size || reduced()) rest(now);
  }
  /** Something may have started to play; the turning ends by itself with the music. */
  return function wake() {
    if (stop || reduced()) return;
    lookedAt = -Infinity;
    stop = beat(tick);
  };
}
const still = globalThis.matchMedia?.("(prefers-reduced-motion: reduce)");
export const turnWithMusic = createMusicTurn({ reduced: () => !!still?.matches });

import test from "node:test";
import assert from "node:assert/strict";
import { glidePanels } from "../src/music-panel-glide.js";

function page(lefts) {
  const animations = [];
  const main = {
    getBoundingClientRect: () => ({ left: lefts.shift() }),
    animate: (frames, options) => animations.push({ frames, options }),
  };
  return { workspace: { querySelector: () => main }, animations };
}

test("a panel change moves the columns once and slides the music from where it was", async () => {
  const { workspace, animations } = page([240, 72]);
  let changed = 0;
  glidePanels(workspace, () => changed++);
  assert.equal(changed, 1);
  assert.equal(animations.length, 0, "the new place is read after the page's own observers, not inside the click");
  await Promise.resolve();
  assert.equal(animations.length, 1);
  assert.deepEqual(animations[0].frames, [{ transform: "translateX(168px)" }, { transform: "translateX(0)" }]);
});

test("music that stays in place does not move, and a page without the music still changes", async () => {
  const still = page([0, 0]);
  glidePanels(still.workspace, () => {});
  await Promise.resolve();
  assert.equal(still.animations.length, 0);
  let changed = false;
  glidePanels({ querySelector: () => null }, () => (changed = true));
  assert.equal(changed, true);
});

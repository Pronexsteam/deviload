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
  assert.equal(
    animations.length,
    0,
    "the new place is read after the page's own observers, not inside the click",
  );
  await Promise.resolve();
  assert.equal(animations.length, 1);
  assert.deepEqual(animations[0].frames, [
    { transform: "translateX(168px)" },
    { transform: "translateX(0)" },
  ]);
});

function panel(widths, left = 16) {
  const style = new Map();
  const animations = [];
  let finish;
  return {
    animations,
    end: () => finish(),
    getBoundingClientRect: () => ({ width: widths.shift(), left }),
    style: {
      values: style,
      set width(value) {
        style.set("width", value);
      },
      set justifySelf(value) {
        style.set("justify-self", value);
      },
      set zIndex(value) {
        style.set("z-index", value);
      },
      setProperty: (name, value) => style.set(name, value),
      removeProperty: name => style.delete(name),
    },
    animate(frames, options) {
      animations.push({ frames, options });
      return { finished: new Promise(resolve => (finish = resolve)), cancel() {} };
    },
  };
}

test("the library opens like a drawer whose edge follows the music", async () => {
  const { workspace, animations } = page([104, 272]);
  const side = panel([72, 240]);
  glidePanels(workspace, () => {}, { side });
  await Promise.resolve();
  assert.deepEqual(animations[0].frames, [
    { transform: "translateX(-168px)" },
    { transform: "translateX(0)" },
  ]);
  assert.deepEqual(side.animations[0].frames.clipPath, [
    "inset(0 168px 0 0 round 0px)",
    "inset(0 0px 0 0 round 0px)",
  ]);
  assert.equal(side.style.values.size, 0, "an opening drawer keeps its own width");
});

test("a closing library stays open over the freed column, then takes its narrow look", async () => {
  const { workspace } = page([272, 104]);
  const side = panel([240, 72]);
  let closed = 0;
  glidePanels(workspace, () => {}, { side, closed: () => closed++ });
  await Promise.resolve();
  assert.deepEqual(side.animations[0].frames.clipPath, [
    "inset(0 0px 0 0 round 0px)",
    "inset(0 168px 0 0 round 0px)",
  ]);
  assert.equal(side.style.values.get("width"), "240px");
  assert.equal(closed, 0, "the narrow look waits for the drawer");
  side.end();
  await new Promise(resolve => setTimeout(resolve));
  assert.equal(closed, 1);
  assert.equal(side.style.values.size, 0);
});

test("a quarter of the way shut, the library takes its narrow look with its icons in the narrow part", async () => {
  const { workspace } = page([272, 104]);
  const side = panel([240, 72]);
  let closed = 0;
  glidePanels(workspace, () => {}, { side, closed: () => closed++, duration: 50 });
  await Promise.resolve();
  await new Promise(resolve => setTimeout(resolve, 30));
  assert.equal(closed, 1, "the icons come before the drawer has quite stopped");
  assert.equal(side.style.values.get("padding-right"), "168px");
  side.end();
  await new Promise(resolve => setTimeout(resolve));
  assert.equal(closed, 1);
  assert.equal(side.style.values.size, 0);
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

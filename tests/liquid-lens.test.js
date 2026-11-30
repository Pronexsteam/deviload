import test from "node:test";
import assert from "node:assert/strict";
import {
  roundedEdge,
  bend,
  displacementPixels,
  lensSupported,
  lightAngle,
  cornerRadius,
  lensEnabled,
  setLensEnabled,
  LENS_KEY,
} from "../src/liquid-lens.js";

test("the edge of a rounded panel: distance and outward direction", () => {
  // A 200 × 80 panel with 20px corners, centred on the origin.
  assert.deepEqual(roundedEdge(0, 0, 100, 40, 20), { distance: -40, nx: 0, ny: 1 });
  assert.equal(roundedEdge(95, 0, 100, 40, 20).distance, -5);
  assert.equal(roundedEdge(95, 0, 100, 40, 20).nx, 1);
  assert.equal(roundedEdge(-95, 0, 100, 40, 20).nx, -1);
  assert.equal(roundedEdge(0, -38, 100, 40, 20).ny, -1);
  // In a corner the outward direction points along the diagonal.
  const corner = roundedEdge(100, 40, 100, 40, 20);
  assert.ok(Math.abs(corner.nx - Math.SQRT1_2) < 1e-9 && Math.abs(corner.ny - Math.SQRT1_2) < 1e-9);
  assert.ok(corner.distance > 0, "the very corner of the box lies outside the rounded shape");
});

test("glass bends light hardest at the rim and not at all past the bezel", () => {
  assert.equal(bend(0, 20), 1);
  assert.equal(bend(20, 20), 0);
  assert.equal(bend(40, 20), 0);
  assert.ok(bend(2, 20) > bend(10, 20));
});

test("the map pushes the backdrop inward at each edge and leaves the middle alone", () => {
  const width = 60;
  const height = 30;
  const pixels = displacementPixels(width, height, 10, 8);
  const at = (x, y) => [...pixels.slice((y * width + x) * 4, (y * width + x) * 4 + 4)];
  assert.deepEqual(at(30, 15), [128, 128, 128, 255], "the centre is clear glass");
  assert.ok(at(0, 15)[0] > 200, "at the left edge it looks to the right, inward");
  assert.ok(at(width - 1, 15)[0] < 60, "at the right edge it looks to the left");
  assert.ok(at(30, 0)[1] > 200, "at the top it looks down");
  assert.ok(at(30, height - 1)[1] < 60, "at the bottom it looks up");
});

test("only Chromium gets the lens, and the rim light leans toward the pointer", () => {
  const css = { supports: () => true };
  assert.equal(lensSupported({ userAgentData: {} }, css), true);
  assert.equal(lensSupported({}, css), false, "Safari and WebKitGTK parse the filter but never draw it");
  assert.equal(lensSupported({ userAgentData: {} }, { supports: () => false }), false);
  assert.equal(lightAngle(500, 1000), 160);
  assert.equal(lightAngle(0, 1000), 125);
  assert.equal(lightAngle(1000, 1000), 195);
  assert.equal(lightAngle(5000, 1000), 195);
});

test("a percentage corner is measured on the shorter side", () => {
  assert.equal(cornerRadius("50%", 120, 40), 20);
  assert.equal(cornerRadius("10px", 120, 40), 10);
  assert.equal(cornerRadius("", 120, 40), 0);
});

test("the Settings switch is on until turned off, and turning it off stops the drawing at once", () => {
  const store = new Map();
  const storage = { getItem: key => store.get(key) ?? null, setItem: (key, value) => store.set(key, value) };
  const classes = new Set(["liquid-lens"]);
  const root = { classList: { toggle: (name, on) => (on ? classes.add(name) : classes.delete(name)) } };
  assert.equal(lensEnabled(storage), true);
  setLensEnabled(false, { root, storage });
  assert.equal(store.get(LENS_KEY), "off");
  assert.equal(lensEnabled(storage), false);
  assert.equal(classes.has("liquid-lens"), false);
  assert.equal(
    lensEnabled({
      getItem: () => {
        throw new Error("blocked");
      },
    }),
    true,
  );
});

test("dark words are told apart from light ones", async () => {
  const { darkInk } = await import("../src/liquid-lens.js");
  assert.equal(darkInk("rgb(17, 19, 23)"), true);
  assert.equal(darkInk("rgba(20, 20, 20, 0.9)"), true);
  assert.equal(darkInk("rgb(240, 242, 246)"), false);
  assert.equal(darkInk("color(srgb 0.1 0.1 0.1)"), false, "unknown formats are left alone");
});

test("a hovered pane gets a narrow bezel and a gentle bend that suit its size", async () => {
  const { hoverGlass, HOVER_MIN, HOVER_MAX_AREA } = await import("../src/liquid-lens.js");
  assert.equal(hoverGlass(HOVER_MIN - 1, 80), null, "too small to show a bend");
  assert.equal(hoverGlass(120, 20), null);
  assert.equal(hoverGlass(0, 0), null);
  assert.equal(hoverGlass(NaN, 40), null);
  // A round 30px icon button: nearly all of the face is rim, and the bend is at its gentlest.
  assert.deepEqual(hoverGlass(30, 30), { bezel: 12, strength: 32, frost: 1, saturate: 1.2 });
  assert.equal(hoverGlass(24, 24).bezel, 10);
  assert.equal(hoverGlass(24, 24).strength, 30);
  // The bezel of a button never passes 12px, and the bend never passes 40.
  assert.equal(hoverGlass(156, 34).bezel, 12);
  assert.equal(hoverGlass(400, 120).bezel, 12);
  assert.equal(hoverGlass(400, 120).strength, 40);
  for (const [width, height] of [
    [24, 24],
    [80, 34],
    [174, 42],
    [300, 64],
    [500, 300],
  ]) {
    const glass = hoverGlass(width, height);
    assert.ok(glass.strength >= 30 && glass.strength <= 40, `${width}x${height}`);
    assert.ok(glass.bezel <= Math.min(width, height) / 2, "the rims of opposite edges do not meet");
  }
  // A card has room for a wider rim; a whole panel is left alone.
  assert.equal(hoverGlass(273, 72, "block").bezel, 18);
  assert.equal(hoverGlass(273, 72, "block").frost, 1.5);
  assert.equal(hoverGlass(1000, HOVER_MAX_AREA / 1000 + 1, "block"), null);
});

test("which panes bend under the pointer", async () => {
  const { hoverQualifies, cutsBackdrop, glassScope, HOVER_LENSES } = await import("../src/liquid-lens.js");
  const button = { width: 96, height: 34, kind: "control" };
  assert.equal(hoverQualifies(button), true);
  assert.equal(hoverQualifies({ ...button, disabled: true }), false);
  assert.equal(hoverQualifies({ ...button, blocked: true }), false, "inside the player, a menu or a window");
  assert.equal(hoverQualifies({ ...button, scrolling: true }), false);
  assert.equal(
    hoverQualifies({ ...button, scope: false }),
    false,
    "the switch is off or the theme is not glass",
  );
  assert.equal(hoverQualifies({ ...button, height: 20 }), false);
  assert.equal(hoverQualifies({ width: 225, height: 72, kind: "block" }), true);
  assert.equal(hoverQualifies({ width: 190, height: 600, kind: "block", scrolls: true }), false);
  assert.equal(hoverQualifies({ width: 1200, height: 700, kind: "block" }), false);

  // An ancestor with a backdrop of its own, or one that is fading, hides the page from what is inside it.
  const plain = { backdropFilter: "none", filter: "none", maskImage: "none", mixBlendMode: "normal" };
  assert.equal(cutsBackdrop({ ...plain, opacity: "1" }), false);
  assert.equal(cutsBackdrop(plain), false);
  assert.equal(cutsBackdrop({ ...plain, opacity: "0.6" }), true);
  assert.equal(
    cutsBackdrop({ ...plain, opacity: "1", maskImage: "linear-gradient(#000, transparent)" }),
    true,
  );
  assert.equal(cutsBackdrop({ ...plain, opacity: "1", backdropFilter: "blur(8px)" }), true);

  const root = (theme, ...classes) => ({
    dataset: { theme },
    classList: { contains: name => classes.includes(name) },
  });
  assert.equal(glassScope(root("ambient", "liquid-lens")), true);
  assert.equal(glassScope(root("prism", "liquid-lens")), true);
  assert.equal(glassScope(root("ambient")), false, "Real glass is switched off");
  assert.equal(glassScope(root("dark", "liquid-lens")), false, "not a glass theme");
  assert.equal(glassScope(null), false);
  assert.match(HOVER_LENSES, /\.is-lens-control/);
  assert.match(HOVER_LENSES, /\.is-lens-block/);
});

test("without lens support the hover switch is there and does nothing", async () => {
  const { createLiquidLens } = await import("../src/liquid-lens.js");
  const lens = createLiquidLens({ root: null });
  assert.equal(lens.supported, false);
  assert.equal(lens.hover.active, false);
  lens.hover.enable();
  lens.hover.disable();
  assert.equal(lens.hover.element, null);
});

test("a long strip such as the search field does not bend as one lens", async () => {
  const { hoverGlass } = await import("../src/liquid-lens.js");
  assert.equal(hoverGlass(1296, 48), null);
  assert.notEqual(hoverGlass(160, 40), null);
});

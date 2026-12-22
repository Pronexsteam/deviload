import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createBrandMark } from "../src/brand-mark.js";

const read = path => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const node = tag => ({
  tag,
  className: "",
  dataset: {},
  children: [],
  heard: {},
  get childElementCount() { return this.children.length; },
  style: { setProperty(name, value) { this[name] = value; } },
  classList: { names: new Set(), add(name) { this.names.add(name); } },
  setAttribute() {},
  addEventListener(name, fn) { this.heard[name] = fn; },
  append(...items) { this.children.push(...items); },
  remove() { this.removed = true; },
});

test("the mark: a corona and its light behind the core, filled once", () => {
  const mark = createBrandMark(64, "music-welcome-mark", { createElement: node });
  assert.equal(mark.className, "brand-mark-ui music-welcome-mark");
  assert.equal(mark.style["--mark-size"], "64px");
  assert.deepEqual(mark.children.map(child => child.className), ["brand-mark-halo", "brand-mark-flare", "brand-mark-core"]);
});

test("the mark's pictures ship", () => {
  const css = read("src/brand-mark.css");
  const pictures = [...css.matchAll(/url\("(assets\/brand\/[^"]+)"\)/g)].map(match => match[1]);
  assert.ok(pictures.length >= 4);
  for (const path of pictures) assert.ok(readFileSync(new URL("../src/" + path, import.meta.url)).length > 1000, path);
});

import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";

// The app's own dialogs are styled with dialog:not(<every music dialog>). A [class*="music"] test did the same, but
// a selector on the class attribute makes the browser recheck the buttons, icons and fields inside any element whose
// class changes, which made opening a side panel restyle every cover and icon of the music page.
const src = new URL("../src/", import.meta.url);
const files = readdirSync(src);
const css = files.filter(name => name.endsWith(".css")).map(name => readFileSync(new URL(name, src), "utf8"));
const listed = new Set(
  (readFileSync(new URL("app-surfaces.css", src), "utf8").match(/dialog:not\(([^)]*)\)/) || ["", ""])[1]
    .split(",")
    .map(part => part.trim().replace(/^\./, ""))
    .filter(Boolean),
);

test("no style selects by the class attribute", () => {
  for (const text of css) assert.doesNotMatch(text.replace(/\/\*[\s\S]*?\*\//g, ""), /\[class[*^$~|]?=/);
});

test("every music dialog is in the list the app's own dialog styles leave out", () => {
  const sources = files
    .filter(name => /\.(js|html)$/.test(name))
    .map(name => readFileSync(new URL(name, src), "utf8"))
    .join("\n");
  const dialogs = [
    ...sources.matchAll(/(?:el\(|createElement\()\s*"dialog"\s*,\s*"([^"]+)"/g),
    ...sources.matchAll(/(?:dialog|modal)\.className\s*=\s*"([^"]+)"/g),
    ...sources.matchAll(/<dialog[^>]*class="([^"]+)"/g),
  ].map(match => match[1].split(/\s+/));
  const music = dialogs.filter(classes => classes.some(name => name.includes("music")));
  assert.ok(music.length >= 10, String(music.length));
  for (const classes of music)
    assert.ok(
      classes.some(name => listed.has(name)),
      `dialog "${classes.join(" ")}" is missing from dialog:not(...) in app-surfaces.css`,
    );
});

// Builds the web frontend of the Devil Music iPhone app into mobile/dist (the Tauri frontendDist).
// Everything comes from src/ unchanged, at the same relative paths, so the desktop modules import each other
// exactly as they do on the desktop. The phone's own files are in mobile/web: index.html (the page template),
// boot.js (instead of main.js), phone-shell.js (tab bar, mini and full player), phone-init.js (light or dark
// before the first paint) and mobile.css. They land next to the src/ files in dist.
//
//   node scripts/build-mobile.mjs
import {
  cpSync,
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { dirname, join, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../", import.meta.url));
const src = join(root, "src");
const web = join(root, "mobile", "web");
const dist = join(root, "mobile", "dist");

// Classic scripts and modules the template loads directly. boot.js is resolved as if it sat in src/, which is
// where it lands in dist.
const ENTRY_MODULES = ["boot.js"];
const CLASSIC_SCRIPTS = ["theme-init.js", "phone-init.js"];
// Files of mobile/web other than the template, used instead of src/ files of the same name.
const PHONE_FILES = new Set(readdirSync(web).filter(name => name !== "index.html"));
// Stylesheets of the desktop page that style only the downloader, its dialogs or the supporters board.
const DESKTOP_ONLY_CSS = new Set([
  "completion.css",
  "download-options.css",
  "gallery-download.css",
  "supporters.css",
  "app-update-prompt.css",
  "library-files.css",
  "app-release-notes.css",
]);
// Effects the phone draws without: real and painted glass, the liquid timeline, the cover wash that follows the
// music, the pointer light and tilt, and click ripples. The phone look is flat (mobile.css), and an A12 would pay
// for each of them on every frame.
const PHONE_SKIPPED_CSS = new Set([
  "liquid-lens.css",
  "app-glass.css",
  "music-glass.css",
  "music-liquid.css",
  "music-ambient.css",
  "music-hover.css",
  "music-delight.css",
]);
// Folders copied whole because code builds names inside them at run time (icons by data-icon, brand logos by
// account) or CSS reaches every file through generated rules.
const ASSET_FOLDERS = ["assets/icons", "assets/fonts", "assets/brands"];

const posix = path => path.split(sep).join("/");
const fail = message => {
  console.error("build-mobile: " + message);
  process.exit(1);
};

// ---- the page --------------------------------------------------------------------------------------------
const desktop = readFileSync(join(src, "index.html"), "utf8");

// The element that starts at `start` up to its matching closing tag, counting nested tags of the same name.
function element(html, start, tag) {
  const pattern = new RegExp(`<${tag}\\b|</${tag}\\s*>`, "gi");
  pattern.lastIndex = start;
  let depth = 0;
  for (let match; (match = pattern.exec(html));) {
    depth += match[0][1] === "/" ? -1 : 1;
    if (depth === 0) return html.slice(start, match.index + match[0].length);
  }
  fail(`unclosed <${tag}> at ${start} in src/index.html`);
}
function extract(html, opening, tag) {
  const start = html.search(opening);
  if (start < 0) fail(`src/index.html has no ${opening}`);
  return element(html, start, tag);
}

const parts = {
  "music-section": extract(desktop, /<section\b[^>]*\bid="devil-music"/, "section"),
  "music-dialog": extract(desktop, /<dialog\b[^>]*\bid="music-preferences"/, "dialog"),
  "quick-theme": extract(desktop, /<div\b[^>]*\bclass="quick-theme-switcher"/, "div"),
  "lang-menu": extract(desktop, /<details\b[^>]*\bclass="[^"]*\blang-menu\b/, "details"),
};
const head = desktop.slice(0, desktop.search(/<body\b/i));
const stylesheets = [...head.matchAll(/<link\b[^>]*\brel="stylesheet"[^>]*>/gi)]
  .map(tag => tag[0].match(/\bhref="([^"]+)"/)?.[1])
  .filter(
    href => href && !/^[a-z]+:/i.test(href) && !DESKTOP_ONLY_CSS.has(href) && !PHONE_SKIPPED_CSS.has(href),
  );
if (!stylesheets.length) fail("no stylesheets found in src/index.html");
parts.stylesheets = stylesheets.map(href => `<link rel="stylesheet" href="${href}">`).join("\n");

let page = readFileSync(join(web, "index.html"), "utf8");
for (const [name, html] of Object.entries(parts)) {
  const marker = `<!-- @${name} -->`;
  if (!page.includes(marker)) fail(`mobile/web/index.html has no ${marker}`);
  page = page.replace(marker, () => html);
}
const leftover = page.match(/<!-- @[\w-]+ -->/);
if (leftover) fail(`unknown template marker ${leftover[0]}`);

// ---- the module graph -------------------------------------------------------------------------------------
// Static imports and re-exports at the start of a line (multi-line braces included), and import("literal").
const STATIC_IMPORT = /^[ \t]*(?:import|export)\s+(?:[\w$*{}\s,]+?\s+from\s+)?["']([^"'\n]+)["']/gm;
const DYNAMIC_IMPORT = /\bimport\(\s*["']([^"'\n]+)["']\s*\)/g;

const files = new Map(); // dist-relative path -> absolute source path
const missing = [];
function sourceOf(rel) {
  return PHONE_FILES.has(rel) ? join(web, rel) : join(src, rel);
}
function add(rel, from) {
  rel = posix(rel);
  if (files.has(rel)) return false;
  const path = sourceOf(rel);
  if (!existsSync(path) || !statSync(path).isFile()) {
    missing.push(`${rel} (from ${from})`);
    return false;
  }
  files.set(rel, path);
  return true;
}
const queue = [];
for (const entry of ENTRY_MODULES) if (add(entry, "template")) queue.push(entry);
for (const script of CLASSIC_SCRIPTS) add(script, "template");
while (queue.length) {
  const rel = queue.shift();
  const code = readFileSync(files.get(rel), "utf8");
  for (const pattern of [STATIC_IMPORT, DYNAMIC_IMPORT])
    for (const match of code.matchAll(pattern)) {
      const specifier = match[1];
      if (!specifier.startsWith("."))
        fail(`${rel} imports "${specifier}": bare imports cannot load in the app`);
      const target = posix(relative(src, resolve(src, dirname(rel), specifier)));
      if (target.startsWith("..")) fail(`${rel} imports ${specifier}, outside src/`);
      if (add(target, rel)) queue.push(target);
    }
}

// ---- stylesheets and assets -------------------------------------------------------------------------------
for (const href of stylesheets) add(href, "src/index.html");
add("mobile.css", "template");

const ASSET = /(?:\.\/)?(assets\/[\w./-]+\.(?:png|jpe?g|webp|gif|svg|woff2?|json|webm|mp4))\b/g;
const CSS_URL = /url\(\s*(["']?)([^"')]+)\1\s*\)/g;
function assetsIn(rel, text) {
  for (const match of text.matchAll(ASSET)) add(match[1], rel);
  if (rel.endsWith(".css"))
    // Inline data: images are dropped first: their SVG can hold url(#id) references of its own.
    for (const match of text.replace(/(["'])data:[\s\S]*?\1/g, '""').matchAll(CSS_URL)) {
      const url = match[2].trim();
      if (/^(?:data:|[a-z]+:|#)/i.test(url)) continue;
      add(posix(relative(src, resolve(src, dirname(rel), url.split(/[?#]/)[0]))), rel);
    }
}
assetsIn("index.html", page);
for (const [rel, path] of [...files])
  if (/\.(?:js|css)$/.test(rel)) assetsIn(rel, readFileSync(path, "utf8"));

// ---- write ------------------------------------------------------------------------------------------------
if (missing.length) fail("missing files:\n  " + missing.join("\n  "));
rmSync(dist, { recursive: true, force: true });
mkdirSync(dist, { recursive: true });
for (const [rel, path] of files) {
  const target = join(dist, rel);
  mkdirSync(dirname(target), { recursive: true });
  cpSync(path, target);
}
for (const folder of ASSET_FOLDERS) cpSync(join(src, folder), join(dist, folder), { recursive: true });
writeFileSync(join(dist, "index.html"), page);

// ---- summary ----------------------------------------------------------------------------------------------
const walk = folder =>
  readdirSync(folder, { withFileTypes: true }).flatMap(entry =>
    entry.isDirectory() ? walk(join(folder, entry.name)) : [join(folder, entry.name)],
  );
const written = walk(dist);
const bytes = written.reduce((sum, path) => sum + statSync(path).size, 0);
const count = ext => written.filter(path => path.endsWith(ext)).length;
console.log(
  `mobile/dist: ${written.length} files, ${(bytes / 1048576).toFixed(1)} MB ` +
    `(${count(".js")} JS, ${count(".css")} CSS, ${written.length - count(".js") - count(".css") - 1} assets, index.html)`,
);

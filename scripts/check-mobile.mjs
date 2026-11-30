// Checks a built mobile/dist the way the iPhone web view will load it: serves it over HTTP on 127.0.0.1,
// starts at index.html and follows every script, stylesheet, image, module import (static and dynamic),
// new URL(..., import.meta.url), CSS url() and @import, and literal "assets/..." path, and reports each one
// that does not load. It also checks that the page has the elements the shared music code looks up outside
// the music section.
//
//   node scripts/build-mobile.mjs && node scripts/check-mobile.mjs
import { createServer } from "node:http";
import { existsSync, readFileSync, statSync } from "node:fs";
import { extname, join, normalize } from "node:path";
import { fileURLToPath } from "node:url";

const dist = fileURLToPath(new URL("../mobile/dist/", import.meta.url));
if (!existsSync(join(dist, "index.html"))) {
  console.error("check-mobile: mobile/dist/index.html is missing; run node scripts/build-mobile.mjs first");
  process.exit(1);
}

const TYPES = {
  ".html": "text/html",
  ".js": "text/javascript",
  ".mjs": "text/javascript",
  ".css": "text/css",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".json": "application/json",
  ".woff2": "font/woff2",
};
const server = createServer((request, response) => {
  const path = decodeURIComponent(new URL(request.url, "http://x").pathname);
  const file = normalize(join(dist, path === "/" ? "index.html" : path));
  if (!file.startsWith(normalize(dist)) || !existsSync(file) || !statSync(file).isFile()) {
    response.writeHead(404).end();
    return;
  }
  response.writeHead(200, { "content-type": TYPES[extname(file)] || "application/octet-stream" });
  response.end(readFileSync(file));
});
await new Promise(resolve => server.listen(0, "127.0.0.1", resolve));
const origin = `http://127.0.0.1:${server.address().port}`;

const STATIC_IMPORT = /^[ \t]*(?:import|export)\s+(?:[\w$*{}\s,]+?\s+from\s+)?["']([^"'\n]+)["']/gm;
const DYNAMIC_IMPORT = /\bimport\(\s*["']([^"'\n]+)["']\s*\)/g;
const META_URL = /new URL\(\s*["']([^"'\n]+)["']\s*,\s*import\.meta\.url\s*\)/g;
const ASSET = /["'`(](?:\.\/)?(assets\/[\w./-]+\.(?:png|jpe?g|webp|gif|svg|woff2?|json|webm|mp4))\b/g;
const CSS_URL = /url\(\s*(["']?)([^"')]+)\1\s*\)/g;
const CSS_IMPORT = /@import\s+(?:url\()?\s*["']([^"']+)["']/g;
const HTML_REF = /<(?:script|link|img|source)\b[^>]*?\b(?:src|href)="([^"]+)"/gi;

const seen = new Map(); // url -> referrer
const missing = [];
const queue = [];
function visit(reference, base, referrer) {
  if (/^(?:data:|blob:|#|about:|javascript:)/i.test(reference)) return;
  const url = new URL(reference, base);
  if (url.origin !== origin) return missing.push(`${reference} (from ${referrer}): not a local file`);
  url.hash = url.search = "";
  if (seen.has(url.href)) return;
  seen.set(url.href, referrer);
  queue.push(url);
}
const name = url => url.pathname.slice(1) || "index.html";

visit("/index.html", origin, "start");
let html = "";
while (queue.length) {
  const url = queue.shift();
  const response = await fetch(url);
  if (!response.ok) {
    missing.push(`${name(url)} (from ${seen.get(url.href)}): HTTP ${response.status}`);
    continue;
  }
  const ext = extname(url.pathname);
  if (![".html", ".js", ".mjs", ".css"].includes(ext)) {
    await response.arrayBuffer();
    continue;
  }
  const text = await response.text();
  const from = name(url);
  // Paths in JS and HTML are resolved against the page (assets/...) or the module (imports).
  const page = new URL("/index.html", origin);
  if (ext === ".html") {
    html = text;
    for (const match of text.matchAll(HTML_REF)) visit(match[1], url, from);
    for (const match of text.matchAll(ASSET)) visit(match[1], page, from);
  } else if (ext === ".css") {
    const css = text.replace(/(["'])data:[\s\S]*?\1/g, '""');
    for (const match of css.matchAll(CSS_URL)) visit(match[2].trim(), url, from);
    for (const match of css.matchAll(CSS_IMPORT)) visit(match[1], url, from);
  } else {
    for (const pattern of [STATIC_IMPORT, DYNAMIC_IMPORT, META_URL])
      for (const match of text.matchAll(pattern)) visit(match[1], url, from);
    for (const match of text.matchAll(ASSET)) visit(match[1], page, from);
  }
}
server.close();

// Elements outside #devil-music that the shared music code and boot.js look up by id.
const SHELL_IDS = [
  "devil-music",
  "music-preferences",
  "music-search",
  "music-status",
  "music-tab",
  "downloads-tab",
  "notice-button",
  "quick-theme-button",
  "quick-theme-menu",
  "quick-theme-status",
  "lang-current",
];
const ids = new Set([...html.matchAll(/\bid="([^"]+)"/g)].map(match => match[1]));
for (const id of SHELL_IDS) if (!ids.has(id)) missing.push(`#${id}: not in index.html`);
for (const [label, pattern] of [
  ['main[data-page="music"]', /<main\b[^>]*\bdata-page="music"/],
  [".topbar", /<header\b[^>]*\bclass="topbar"/],
  [".workspace-breadcrumb", /\bclass="workspace-breadcrumb"/],
])
  if (!pattern.test(html)) missing.push(`${label}: not in index.html`);

// Every native command the shipped code can ask for must be either implemented by the iPhone app or answered
// in boot.js; otherwise it would reach Tauri as an unknown command.
const boot = readFileSync(join(dist, "boot.js"), "utf8");
const listed = source => new Set([...source.matchAll(/^\s*"([a-z0-9_]+)",?$/gm)].map(match => match[1]));
const native = listed(boot.slice(boot.indexOf("const NATIVE"), boot.indexOf("const OPTIONAL_NATIVE")));
const optional = listed(
  boot
    .slice(boot.indexOf("const OPTIONAL_NATIVE"), boot.indexOf("export const UNAVAILABLE"))
    .replace(/[[\],]/g, "\n"),
);
const answered = new Set(
  [...boot.slice(boot.indexOf("const FALLBACKS")).matchAll(/^\s{2}([a-z0-9_]+):/gm)].map(match => match[1]),
);
const commands = new Map();
for (const url of seen.keys()) {
  if (!url.endsWith(".js") || url.endsWith("/boot.js")) continue;
  const file = join(dist, new URL(url).pathname);
  const code = readFileSync(file, "utf8");
  const patterns = [
    /\binvoke\w*\??\.?\(\s*["'`]([a-z0-9]+(?:_[a-z0-9]+)+)["'`]/g,
    /\b(?:status|signOut|command|open|signIn)\s*:\s*\[?\s*["']([a-z0-9]+(?:_[a-z0-9]+)+)["']/g,
    /\?\s*["']((?:scrobble|music)_[a-z0-9_]+)["']\s*:\s*["']((?:scrobble|music)_[a-z0-9_]+)["']/g,
  ];
  for (const pattern of patterns)
    for (const match of code.matchAll(pattern))
      for (const command of match.slice(1).filter(Boolean)) commands.set(command, name(new URL(url)));
}
const unanswered = [...commands].filter(
  ([command]) => !native.has(command) && !optional.has(command) && !answered.has(command),
);
for (const [command, file] of unanswered)
  missing.push(`invoke("${command}") in ${file}: not handled in boot.js`);
console.log(
  `check-mobile: ${commands.size} native commands used: ${[...commands.keys()].filter(c => native.has(c)).length} ` +
    `native, ${[...commands.keys()].filter(c => !native.has(c) && (answered.has(c) || optional.has(c))).length} ` +
    `answered in boot.js`,
);

const counts = {};
for (const url of seen.keys()) counts[extname(url) || "/"] = (counts[extname(url) || "/"] || 0) + 1;
console.log(
  `check-mobile: ${seen.size} references followed (` +
    Object.entries(counts)
      .sort()
      .map(([ext, count]) => `${count} ${ext}`)
      .join(", ") +
    ")",
);
if (missing.length) {
  console.error(`check-mobile: ${missing.length} problem(s):\n  ` + missing.join("\n  "));
  process.exit(1);
}
console.log("check-mobile: every referenced file loads, and the shell elements are present.");

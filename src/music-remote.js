const $ = id => document.getElementById("remote-" + id),
  themes = ["ambient", "glass-light", "aurora", "prism"];
// The bearer stays in this tab's fragment, never in server request URLs or storage.
const token = location.hash.slice(1);
let state = null,
  labels = {},
  connected = false,
  dragging = new Set(),
  received = 0,
  busy = false,
  sequence = 0,
  queued = new Map(),
  sending = false,
  lastError = false;
const client = Array.from(crypto.getRandomValues(new Uint32Array(2))).join("-");
const paths = {
  play: "M8 5l11 7-11 7z",
  pause: "M9 5v14M15 5v14",
  previous: "M5 5v14M19 5L8 12l11 7z",
  next: "M19 5v14M5 5l11 7-11 7z",
  shuffle: "M3 6h3c5 0 7 12 12 12h3m-4-4 4 4-4 4M3 18h3c2 0 4-3 6-6s4-6 6-6h3m-4-4 4 4-4 4",
  repeat: "M4 8h13l-3-3m3 3-3 3M20 16H7l3-3m-3 3 3 3M4 8v6m16 2v-6",
  mute: "M4 9h4l5-4v14l-5-4H4zM17 8c3 2 3 6 0 8",
};
function icon(name, path) {
  const node = $(name);
  if (node.dataset.glyph === path) return;
  node.dataset.glyph = path;
  const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  svg.setAttribute("viewBox", "0 0 24 24");
  const shape = document.createElementNS(svg.namespaceURI, "path");
  shape.setAttribute("d", paths[path]);
  svg.append(shape);
  node.replaceChildren(svg);
}
const time = n => `${Math.floor((n || 0) / 60)}:${String(Math.floor((n || 0) % 60)).padStart(2, "0")}`;
const paint = n => n.style.setProperty("--range-progress", (Number(n.value) * 100).toFixed(3) + "%");
function render(snapshot) {
  state = snapshot.player;
  labels = snapshot.labels || {};
  received = performance.now();
  document.documentElement.lang = snapshot.lang || "en";
  document.documentElement.dataset.theme = themes.includes(state.theme) ? state.theme : "ambient";
  const variants = ["noir", "vinyl", "paper", "eclipse", "neon", "ocean", "ember", "forest", "sakura"];
  if (variants.includes(state.variant)) document.documentElement.dataset.variant = state.variant;
  else delete document.documentElement.dataset.variant;
  $("title").textContent = state.title || labels.empty || "Devil Music";
  $("artist").textContent = state.artist || "";
  $("note").textContent = labels.note || "Sound plays on your computer.";
  const valid = /^https:\/\/(i\.ytimg\.com|lh3\.googleusercontent\.com|yt3\.googleusercontent\.com)\//.test(
    state.image || "",
  );
  if (valid && $("art").dataset.wanted !== state.image) {
    $("art").dataset.wanted = state.image;
    $("art").src = state.image;
  }
  $("art").hidden = !valid;
  $("empty").hidden = valid;
  document.documentElement.style.setProperty(
    "--remote-art",
    valid ? `url(${JSON.stringify(state.image)})` : "none",
  );
  for (const name of ["play", "previous", "next", "repeat", "shuffle", "mute"]) {
    icon(name, name === "play" ? (state.playing ? "pause" : "play") : name);
    $(name).ariaLabel = $(name).title = labels[name === "play" && state.playing ? "pause" : name] || name;
    $(name).disabled = !connected || !state.active;
  }
  $("previous").disabled ||= !state.previousEnabled;
  $("next").disabled ||= !state.nextEnabled;
  $("repeat").setAttribute("aria-pressed", String(state.repeat !== "off"));
  $("repeat").dataset.one = String(state.repeat === "one");
  $("shuffle").setAttribute("aria-pressed", String(!!state.shuffle));
  $("mute").setAttribute("aria-pressed", String(!state.volume));
  $("volume").ariaLabel = labels.volume || "Volume";
  $("seek").ariaLabel = labels.seek || "Playback position";
  $("volume").disabled = !connected;
  $("seek").disabled = !connected || !state.duration;
  if (!dragging.has("volume") && !queued.has("volume") && !sending) {
    $("volume").value = state.volume;
    paint($("volume"));
    $("volume-label").textContent = Math.round(state.volume * 100) + "%";
  }
  $("duration").textContent = time(state.duration);
  $("status").textContent = lastError
    ? labels.failed || "Could not control playback."
    : labels.connected || "Connected";
  document.body.dataset.link = lastError ? "error" : "live";
}
// The largest cover is not always published; a smaller one is the fallback. YouTube answers a missing one
// either with an error or with a 120x90 placeholder, so both lead to the fallback.
const smallerCover = () => {
  const art = $("art"),
    next = art.src.replace(/\/maxresdefault\.(jpg|webp)/, "/hqdefault.$1");
  if (next !== art.src) art.src = next;
};
$("art").addEventListener("error", smallerCover);
$("art").addEventListener("load", () => {
  if ($("art").naturalWidth <= 120) smallerCover();
});
// The current lyric line fills in as it is sung, timed here from the position the computer sent.
let lyric = null,
  lyricAt = 0,
  lyricKey = "";
function paintLyric() {
  const node = $("lyric");
  const line = lyric?.line;
  node.hidden = !line?.text;
  if (!line?.text) return;
  const key = lyric.id + "|" + line.at;
  if (key !== lyricKey) {
    lyricKey = key;
    node.textContent = line.text;
    node.classList.remove("is-new");
    void node.offsetWidth;
    node.classList.add("is-new");
  }
  const time =
      lyric.position + (lyric.playing ? ((performance.now() - lyricAt) / 1000) * (lyric.rate || 1) : 0),
    span = Math.max(0.5, (line.end || line.at + 4) - line.at);
  node.style.setProperty(
    "--fill",
    Math.min(100, Math.max(0, ((time - line.at) / span) * 100)).toFixed(1) + "%",
  );
}
async function poll() {
  if (busy) return;
  busy = true;
  try {
    const response = await fetch("/state", {
      headers: { "X-Remote-Token": token },
      signal: AbortSignal.timeout(3500),
    });
    if (!response.ok) throw Error();
    connected = true;
    const snapshot = await response.json();
    render(snapshot);
    lyric = snapshot.lyric || null;
    lyricAt = performance.now();
    paintLyric();
  } catch {
    connected = false;
    $("status").textContent = labels.offline || "Disconnected — scan the QR code in Deviload again.";
    document.body.dataset.link = "offline";
    document.querySelectorAll("button,input").forEach(n => (n.disabled = true));
  } finally {
    busy = false;
    setTimeout(poll, document.hidden ? 2000 : 500);
  }
}
async function flush() {
  if (sending || !connected) return;
  sending = true;
  try {
    while (queued.size) {
      const [key, a] = queued.entries().next().value;
      queued.delete(key);
      const response = await fetch("/action", {
        method: "POST",
        headers: { "Content-Type": "application/json", "X-Remote-Token": token },
        body: JSON.stringify(a),
        signal: AbortSignal.timeout(3500),
      });
      if (!response.ok) throw Error();
      lastError = false;
    }
  } catch {
    lastError = true;
    queued.clear();
    $("status").textContent = labels.failed || "Could not control playback.";
    document.body.dataset.link = "error";
  } finally {
    sending = false;
  }
}
function action(action, value = null) {
  const id = client + "-" + ++sequence;
  queued.set(["volume", "seek"].includes(action) ? action : id, { id, action, value });
  flush();
}
for (const node of document.querySelectorAll("[data-action]")) {
  node.addEventListener("click", () => action(node.dataset.action));
  node.addEventListener("pointerdown", () => navigator.vibrate?.(8));
}
for (const name of ["volume", "seek"]) {
  const input = $(name);
  input.addEventListener("pointerdown", () => dragging.add(name));
  const release = () => dragging.delete(name);
  input.addEventListener("pointerup", release);
  input.addEventListener("pointercancel", release);
  input.addEventListener("blur", release);
  input.addEventListener("input", () => {
    paint(input);
    if (name === "volume") $("volume-label").textContent = Math.round(input.value * 100) + "%";
    else $("time").textContent = time(input.value * (state?.duration || 0));
    action(name, Number(input.value));
  });
}
function frame() {
  if (state && connected && !document.hidden && !dragging.has("seek") && !queued.has("seek") && !sending) {
    const position = Math.min(
      state.duration,
      state.position + (state.playing ? Math.min(1, (performance.now() - received) / 1000) : 0),
    );
    $("seek").value = state.duration ? position / state.duration : 0;
    paint($("seek"));
    $("time").textContent = time(position);
  }
  if (lyric && !document.hidden) paintLyric();
  requestAnimationFrame(frame);
}
frame();
poll();

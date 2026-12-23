// The phone as a remote. The key stays after "#": it is never part of an address the computer is asked for.
const $ = id => document.getElementById(id), token = location.hash.slice(1), me = crypto.getRandomValues(new Uint32Array(2)).join("-");
const draw = { play: '<path class="f" d="M8 5v14l11-7z"/>', pause: '<path class="f" d="M7 5h4v14H7zM13 5h4v14h-4z"/>', next: '<path class="f" d="M6 6v12l9-6zM16 6h2.4v12H16z"/>', previous: '<path class="f" d="M18 6v12l-9-6zM5.6 6H8v12H5.6z"/>',
  shuffle: '<path d="M4 7h3l9 10h4M4 17h3l3-3.3M13 10.3 16 7h4M18 5l2 2-2 2M18 15l2 2-2 2"/>', smart: '<path d="M4 7h2.5l8 10H19M4 17h2.5l2.6-3.2M17 15l2 2-2 2"/><path class="f" d="M17 2.500l1.300 3.200 3.200 1.300-3.200 1.300L17 11.500l-1.300-3.200L12.500 7l3.200-1.300z"/>',
  repeat: '<path d="M5 11V9a2 2 0 0 1 2-2h11M16 5l2 2-2 2M19 13v2a2 2 0 0 1-2 2H6M8 19l-2-2 2-2"/>', one: '<path d="M5 11V9a2 2 0 0 1 2-2h11M16 5l2 2-2 2M19 13v2a2 2 0 0 1-2 2H6M8 19l-2-2 2-2M11.200 10.800l1.300-.8v4.200"/>',
  sound: '<path d="M4 10v4h3l4 3.500v-11L7 10zM15 9.500a4 4 0 0 1 0 5M17.500 7a7.500 7.500 0 0 1 0 10"/>', silent: '<path d="M4 10v4h3l4 3.500v-11L7 10zM15.500 9.500l5 5M20.500 9.500l-5 5"/>',
  heart: '<path d="M12 19.500 5 12.700a4.300 4.300 0 0 1 6-6.100l1 1 1-1a4.300 4.300 0 0 1 6 6.100z"/>', loved: '<path class="f" d="M12 20 4.600 13a4.700 4.700 0 0 1 6.600-6.700l.8.8.8-.8a4.700 4.700 0 0 1 6.600 6.700z"/>' };
function icon(id, name) { const at = $(id); if (at.dataset.name !== name) { at.dataset.name = name; at.innerHTML = '<svg viewBox="0 0 24 24">' + draw[name] + "</svg>"; } }
const clock = s => { s = Math.max(0, Math.floor(s || 0)); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0"); };
let state = null, words = null, got = 0, serial = 0, held = "", quiet = 0, misses = 0, listed = "";
const here = () => state ? Math.min(state.duration || 1e9, state.position + (state.playing ? (performance.now() - got) / 1000 * (state.rate || 1) : 0)) : 0;
function range(id, part) { const at = $(id); at.value = part; at.style.setProperty("--at", Math.max(0, Math.min(1, part)) * 100 + "%"); }
function link(kind, text) { document.body.dataset.link = kind; $("status").textContent = text; }
function show(all) {
  state = all.player; words = all.lyric; got = performance.now();
  const extra = all.labels || {}, root = document.documentElement;
  for (const name of ["red", "high", "deep", "ink", "soft", "back"]) if (/^#[0-9a-f]{6}$/i.test(extra[name] || "")) root.style.setProperty("--" + name, extra[name]);
  root.classList.toggle("light", extra.light === "1");
  document.body.classList.toggle("plays", state.playing);
  $("title").textContent = state.title || "Включите песню"; $("artist").textContent = state.artist || "";
  const seen = /^https:\/\/(i\.ytimg\.com|lh3\.googleusercontent\.com|yt3\.googleusercontent\.com)\//.test(state.image || "");
  if (seen && $("art").dataset.of !== state.image) { $("art").dataset.of = state.image; $("art").src = state.image; }
  $("art").classList.toggle("wide", /ytimg/.test(state.image)); $("art").hidden = !seen; $("empty").hidden = seen;
  icon("play", state.playing ? "pause" : "play"); icon("next", "next"); icon("previous", "previous");
  icon("shuffle", extra.smart === "1" ? "smart" : "shuffle"); $("shuffle").classList.toggle("on", state.shuffle);
  icon("repeat", state.repeat === "one" ? "one" : "repeat"); $("repeat").classList.toggle("on", state.repeat !== "off");
  icon("mute", state.volume ? "sound" : "silent"); icon("like", extra.liked === "1" ? "loved" : "heart"); $("like").classList.toggle("on", extra.liked === "1");
  $("next").disabled = !state.nextEnabled; $("previous").disabled = !state.previousEnabled;
  if (held !== "volume" && performance.now() > quiet) range("volume", state.volume);
  $("all").textContent = clock(state.duration);
  const key = JSON.stringify(state.queue); $("after").hidden = !state.queue.length;
  if (key !== listed) { listed = key; $("queue").replaceChildren(...state.queue.map((song, n) => { const li = document.createElement("li"), b = document.createElement("b"), s = document.createElement("span"); b.textContent = song.title; s.textContent = song.artist; li.append(b, s); li.onclick = () => send("jump", n); return li; })); }
}
async function read() {
  if (document.hidden) return;
  try {
    const answer = await fetch("/state", { headers: { "X-Remote-Token": token }, cache: "no-store" });
    if (answer.status === 403 || answer.status === 410) return link("lost", "Отключено. Отсканируйте код ещё раз");
    if (!answer.ok) throw 0;
    show(await answer.json()); misses = 0; link("live", "На связи");
  } catch { if (++misses > 2) link("lost", "Компьютер не отвечает"); }
}
async function send(action, value = null) {
  navigator.vibrate?.(8);
  const body = JSON.stringify({ id: me + "-" + ++serial, action, value });
  // The computer does one press once, however often it is told of it.
  for (let n = 0; n < 3; n++) try { const answer = await fetch("/action", { method: "POST", headers: { "X-Remote-Token": token, "Content-Type": "application/json" }, body }); if (!answer.ok) break; setTimeout(read, 160); return; } catch { await new Promise(done => setTimeout(done, 150)); }
  link("lost", "Не получилось");
}
for (const name of ["play", "next", "previous", "shuffle", "repeat", "mute", "like"]) $(name).onclick = () => send(name);
$("seek").oninput = () => { held = "seek"; range("seek", Number($("seek").value)); $("now").textContent = clock($("seek").value * state?.duration); };
$("seek").onchange = () => { const part = Number($("seek").value); if (state?.duration) { state.position = part * state.duration; got = performance.now(); send("seek", part); } held = ""; };
let late = 0;
$("volume").oninput = () => { held = "volume"; quiet = performance.now() + 900; range("volume", Number($("volume").value)); clearTimeout(late); late = setTimeout(() => send("volume", Number($("volume").value)), 90); };
$("volume").onchange = () => { held = ""; };
// Between two answers the time and the words go on by themselves.
function frame() {
  const now = here();
  if (state && held !== "seek") { range("seek", state.duration ? now / state.duration : 0); $("now").textContent = clock(now); }
  const line = words?.line, text = line?.text || "", at = $("lyric");
  if (at.textContent !== text) at.textContent = text;
  if (text) at.style.setProperty("--sung", Math.max(0, Math.min(1, (now - line.at) / Math.max(0.4, line.end - line.at))) * 100 + "%");
  requestAnimationFrame(frame);
}
setInterval(read, 600); document.addEventListener("visibilitychange", read); read(); frame();

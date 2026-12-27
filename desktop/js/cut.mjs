// What Devil Cut works out by itself: where each clip stands, what a cut leaves, where the beats fall. No drawing here.
export const MOST = 60, SOUNDS = 40, LAYERS = 40, LEAST = 0.1;
/// A photo, a stopped frame and a text have no end of their own.
export const ENDLESS = 3600;
export const SPEEDS = [0.5, 0.75, 1, 1.25, 1.5, 2, 3];
export const CANVASES = [["16:9", 16 / 9], ["9:16", 9 / 16], ["1:1", 1], ["4:5", 4 / 5], ["source", 0]];
export const TRANSITIONS = [["none", qsTr("Встык")], ["fade", qsTr("Наплыв")], ["fadeblack", qsTr("Через чёрный")], ["fadewhite", qsTr("Вспышка")], ["slideleft", qsTr("Сдвиг")], ["slideup", qsTr("Вверх")], ["wipeleft", qsTr("Шторка")], ["circleopen", qsTr("Круг")],
  ["zoom", qsTr("Наезд")], ["whip", qsTr("Рывок")], ["spin", qsTr("Вихрь")], ["blur", qsTr("Туман")], ["glitch", qsTr("Сбой")], ["pixel", qsTr("Пиксели")], ["diag", qsTr("Наискосок")], ["burn", qsTr("Прожиг")]];
export const LOOK = { speed: 1, volume: 1, fadeIn: false, fadeOut: false, rotate: 0, flip: false, brightness: 0, contrast: 1, saturation: 1, warmth: 0, caption: "", captionPosition: "bottom", captionStyle: "outline", captionSize: 1, transition: "none", joint: 0.5,
  effect: "none", force: 0.5, onBeat: false, move: "none", zoom: 1, panX: 0, panY: 0, clean: false };
// What can happen to the picture of a clip; the numbers of the shader (fx.frag) follow this order.
export const EFFECTS = [["none", qsTr("Нет"), ""], ["punch", qsTr("Толчок"), "beat"], ["shake", qsTr("Тряска"), "beat"], ["glitch", qsTr("Сбой"), "beat"], ["chrome", qsTr("Призма"), "light"], ["tape", qsTr("Кассета"), "old"], ["film", qsTr("Кинолента"), "old"], ["glow", qsTr("Сияние"), "light"], ["blur", qsTr("Туман"), "frame"], ["rush", qsTr("Скорость"), "frame"], ["pixel", qsTr("Пиксели"), "old"], ["mirror", qsTr("Зеркало"), "frame"],
  ["flash", qsTr("Вспышка"), "beat"], ["invert", qsTr("Негатив"), "beat"], ["throb", qsTr("Дрожь"), "beat"], ["split", qsTr("Раздвоение"), "beat"], ["bokeh", qsTr("Блики"), "light"], ["hdr", qsTr("HDR"), "light"], ["lighten", qsTr("Осветление"), "light"], ["dim", qsTr("Затемнение"), "light"], ["edges", qsTr("Контуры"), "light"], ["leak", qsTr("Засветка"), "light"], ["rays", qsTr("Лучи"), "light"], ["rainbow", qsTr("Радуга"), "light"], ["open", qsTr("Открытие"), "frame"], ["doors", qsTr("Две створки"), "frame"], ["smear", qsTr("Смаз"), "frame"], ["whirl", qsTr("Воронка"), "frame"], ["waves", qsTr("Волны"), "frame"], ["lens", qsTr("Линза"), "frame"], ["kaleido", qsTr("Калейдоскоп"), "frame"], ["screens", qsTr("Экраны"), "frame"], ["tunnel", qsTr("Тоннель"), "frame"], ["scan", qsTr("RGB-скан"), "old"], ["crt", qsTr("Кинескоп"), "old"], ["comic", qsTr("Комикс"), "old"], ["sketch", qsTr("Набросок"), "old"], ["poster", qsTr("Плакат"), "old"], ["night", qsTr("Ночная съёмка"), "old"], ["heat", qsTr("Тепловизор"), "old"], ["single", qsTr("Красный акцент"), "old"], ["code", qsTr("Матрица"), "old"], ["snow", qsTr("Снег"), "fest"], ["sparks", qsTr("Искры"), "fest"], ["confetti", qsTr("Конфетти"), "fest"], ["salute", qsTr("Салют"), "fest"], ["rain", qsTr("Дождь"), "fest"], ["hearts", qsTr("Сердца"), "fest"], ["garland", qsTr("Гирлянда"), "fest"], ["frost", qsTr("Иней"), "fest"], ["smoke", qsTr("Дым"), "fest"]];
export const HEAPS = [["beat", qsTr("Ритм")], ["light", qsTr("Свет")], ["frame", qsTr("Кадр")], ["old", qsTr("Ретро")], ["fest", qsTr("Праздник")]];
// These live on the beats alone; those happen once, when the clip begins.
export const PULSES = ["punch", "flash", "invert", "throb", "split"], ONCE = ["lighten", "open", "doors"];
export const MOVES = [["none", qsTr("Стоит")], ["in", qsTr("Наезд")], ["out", qsTr("Отъезд")], ["left", qsTr("Влево")], ["right", qsTr("Вправо")], ["up", qsTr("Вверх")], ["down", qsTr("Вниз")]];
// Ready moods: brightness, contrast, saturation, warmth.
export const MOODS = [[qsTr("Как есть"), 0, 1, 1, 0], [qsTr("Кино"), -0.03, 1.18, 0.86, 0.22], [qsTr("Сочно"), 0.02, 1.12, 1.45, 0.06], [qsTr("Лето"), 0.05, 1.04, 1.2, 0.6], [qsTr("Лёд"), 0.02, 1.08, 0.88, -0.6], [qsTr("Плёнка"), 0.06, 0.84, 0.78, 0.4], [qsTr("Ч/б"), 0, 1.15, 0, 0], [qsTr("Нуар"), -0.08, 1.5, 0, 0]];
let serial = 0;
export function id() { return Date.now().toString(36) + (serial++).toString(36); }
const hold = (value, low, high) => Math.max(low, Math.min(high, value));

export function length(clip) { return (clip.end - clip.start) / clip.look.speed; }
export function soundLength(sound) { return (sound.end - sound.start) / sound.speed; }
/// Where each clip stands. A clip that comes in through a transition starts before the last one ends, as in the saved video.
export function layout(clips) {
  const out = [];
  let end = 0;
  clips.forEach((clip, n) => {
    const lasts = length(clip), over = n && clip.look.transition !== "none" ? Math.min(clip.look.joint ?? 0.5, out[n - 1].lasts / 2, lasts / 2) : 0;
    out.push({ id: clip.id, at: end - over, lasts: lasts, over: over });
    end = end - over + lasts;
  });
  return out;
}
export function total(laid) { const last = laid[laid.length - 1]; return last ? last.at + last.lasts : 0; }
/// The clip seen at a moment: of two that overlap, the one coming in.
export function under(laid, time) { let found = -1; for (let n = 0; n < laid.length; n++) if (laid[n].at <= time + 1e-6) found = n; return found; }
export function clip(key, start, end, look) { return { id: id(), key: key, start: start, end: end, look: Object.assign({}, LOOK, look) }; }

/// Where the camera stands in a clip: how near, and how far aside in parts of the frame. "part" is 0 at its beginning and 1 at its end.
export function camera(look, part, hit) {
  const p = hold(part, 0, 1), zoom = look.zoom ?? 1, out = { zoom: zoom, x: look.panX ?? 0, y: look.panY ?? 0 }, far = 0.09;
  if (look.move === "in") out.zoom = zoom * (1 + 0.28 * p); else if (look.move === "out") out.zoom = zoom * (1.28 - 0.28 * p);
  else if (look.move && look.move !== "none") {
    // Nearer by as much as it travels, so no edge comes into sight.
    out.zoom = zoom * (1 + 2.5 * far); const go = (p - 0.5) * 2 * far / zoom;
    if (look.move === "left") out.x -= go; else if (look.move === "right") out.x += go; else if (look.move === "up") out.y -= go; else out.y += go;
  }
  if (look.effect === "punch") out.zoom *= 1 + 0.36 * (look.force ?? 0.5) * hit;
  return out;
}
/// How fresh the last beat is: 1 on it, nearly nothing before the next.
export function hit(beats, time) {
  let a = 0, b = beats?.length ?? 0;
  while (a < b) { const m = (a + b) >> 1; if (beats[m] <= time + 0.004) a = m + 1; else b = m; }
  return a ? Math.exp(-Math.max(0, time - beats[a - 1]) * 6.5) : 0;
}
/// The beats an effect dances to: the music's own, or an even step where there is none.
export function drum(beats, time, inside) { return beats?.length ? hit(beats, time) : Math.exp(-(Math.max(0, inside) % 1) * 6.5); }

// ---- Layers: words, photos and videos over the clips. "x" and "y" are the middle, in parts of the frame.
export const LAYER = { kind: "text", key: "", start: 0, at: 0, lasts: 3, x: 0.5, y: 0.5, size: 1, turn: 0, alpha: 1, flip: false, come: "none", go: "none", loop: "none",
  words: "", style: "plain", font: "", ink: "", align: 1, round: 0.06, keyed: false, tone: "#00c040", reach: 0.4, volume: 1 };
// Looks of a text: its colour, a second one for the lower half, the edge with its width, the plate, the shadow and the glow.
export const STYLES = [
  { id: "plain", name: qsTr("Просто"), ink: "#ffffff", shade: 0.55 },
  { id: "outline", name: qsTr("Обводка"), ink: "#ffffff", edge: "#101010", wide: 0.075 },
  { id: "box", name: qsTr("Плашка"), ink: "#ffffff", plate: "#a6000000" },
  { id: "paper", name: qsTr("Наклейка"), ink: "#111111", plate: "#ffffff" },
  { id: "sun", name: qsTr("Жёлтый"), ink: "#ffd91f", edge: "#141008", wide: 0.085, shade: 0.4 },
  { id: "fire", name: qsTr("Огонь"), ink: "#ffe14a", low: "#ff3b1f", edge: "#2a0703", wide: 0.06, shade: 0.5 },
  { id: "ice", name: qsTr("Лёд"), ink: "#ffffff", low: "#6fc4ff", edge: "#0b2a52", wide: 0.05, shade: 0.4 },
  { id: "neon", name: qsTr("Неон"), ink: "#fff2f6", glow: "#ff2f6d" },
  { id: "badge", name: qsTr("Стикер"), ink: "#ff2d46", edge: "#ffffff", wide: 0.12, shade: 0.5 },
  { id: "hollow", name: qsTr("Контур"), ink: "#00ffffff", edge: "#ffffff", wide: 0.045 }];
export function style(id) { return STYLES.find(one => one.id === id) ?? STYLES[0]; }
export const INKS = ["", "#ffffff", "#111111", "#ff2d46", "#ff8a1f", "#ffd91f", "#3ddc84", "#36c5ff", "#5b6cff", "#c65bff", "#ff6fb1"];
// Typefaces that fit a video. Only those this computer has are offered.
export const FONTS = ["Onest", "Segoe UI Black", "Impact", "Bahnschrift", "Arial Black", "Georgia", "Times New Roman", "Segoe Print", "Segoe Script", "Comic Sans MS", "Courier New", "Trebuchet MS", "Helvetica Neue", "Avenir Next", "Futura", "Didot", "Marker Felt", "Chalkboard SE", "American Typewriter", "DejaVu Sans", "Noto Sans", "Noto Serif", "Ubuntu", "Liberation Serif"];
export const STICKERS = ["🔥", "❤️", "😂", "😍", "😎", "🤯", "😱", "🥳", "👍", "👀", "💯", "⭐", "✨", "⚡", "🎉", "🎵", "🎬", "👑", "💀", "👻", "🚀", "💥", "➡️", "✅"];
// How a layer comes and goes. The last two are for words only.
export const COMINGS = [["none", qsTr("Сразу")], ["fade", qsTr("Проявление")], ["rise", qsTr("Снизу")], ["drop", qsTr("Сверху")], ["left", qsTr("Слева")], ["right", qsTr("Справа")], ["grow", qsTr("Рост")], ["pop", qsTr("Прыжок")], ["spin", qsTr("Вихрь")], ["blur", qsTr("Из тумана")], ["type", qsTr("По буквам")], ["words", qsTr("По словам")]];
export const LOOPS = [["none", qsTr("Стоит")], ["pulse", qsTr("Дышит")], ["float", qsTr("Парит")], ["swing", qsTr("Качается")], ["shake", qsTr("Дрожит")], ["blink", qsTr("Мигает")], ["beat", qsTr("В ритм")]];
export function layer(kind, part) { return Object.assign({}, LAYER, { id: id(), kind: kind }, part); }
const out3 = p => 1 - Math.pow(1 - p, 3), back = p => { const q = p - 1; return 1 + 2.7 * q * q * q + 1.7 * q * q; };
/// What a layer does at a moment of the project. Nothing here remembers anything, so a saved frame is the frame that was seen.
export function motion(one, time, beats) {
  const inside = time - one.at, letters = Math.max(1, Array.from(one.words ?? "").length);
  const slow = way => way === "type" ? letters * 0.055 : way === "words" ? (one.words ?? "").split(/\s+/).length * 0.2 : 0.55;
  const tin = Math.min(slow(one.come), one.lasts * (one.come === "type" || one.come === "words" ? 0.7 : 0.45)), tout = Math.min(slow(one.go) * 0.8, one.lasts * 0.4);
  const out = { dx: 0, dy: 0, scale: 1, turn: 0, alpha: 1, blur: 0, shown: 1, whole: false };
  const step = (way, p) => {      // p: 0 not here, 1 stands
    const e = out3(p);
    if (way === "none") return;
    if (way === "type" || way === "words") { out.shown = Math.min(out.shown, p); if (way === "words") out.whole = true; return; }
    if (way === "pop") { out.scale *= Math.max(0.01, back(p)); out.alpha *= Math.min(1, p * 4); return; }
    out.alpha *= Math.min(1, p * 1.6);
    if (way === "rise") out.dy += (1 - e) * 0.16; else if (way === "drop") out.dy -= (1 - e) * 0.16; else if (way === "left") out.dx -= (1 - e) * 0.22; else if (way === "right") out.dx += (1 - e) * 0.22;
    else if (way === "grow") out.scale *= 0.45 + 0.55 * e; else if (way === "spin") { out.turn -= (1 - e) * 200; out.scale *= 0.2 + 0.8 * e; } else if (way === "blur") { out.blur = Math.max(out.blur, 1 - e); out.scale *= 1 + 0.12 * (1 - e); }
  };
  if (inside < tin) step(one.come, hold(inside / tin, 0, 1));
  if (one.lasts - inside < tout) step(one.go, hold((one.lasts - inside) / tout, 0, 1));
  const t = Math.max(0, inside), wave = Math.sin(t * 6.2832 / 1.8);
  if (one.loop === "pulse") out.scale *= 1 + 0.05 * wave; else if (one.loop === "float") { out.dy += 0.012 * wave; out.turn += 1.2 * Math.sin(t * 2.3); } else if (one.loop === "swing") out.turn += 6 * Math.sin(t * 3.6);
  else if (one.loop === "shake") { const n = Math.floor(t * 24); out.dx += 0.004 * Math.sin(n * 12.9); out.dy += 0.004 * Math.sin(n * 78.2); out.turn += 1.4 * Math.sin(n * 37.7); }
  else if (one.loop === "blink") out.alpha *= (t % 0.8) < 0.5 ? 1 : 0.12; else if (one.loop === "beat") out.scale *= 1 + 0.2 * drum(beats, time, t);
  return out;
}
/// The part of the words that is seen while they are being written, as rich text: the rest keeps its place unseen.
export function written(words, shown, whole) {
  const safe = text => text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\n/g, "<br>");
  if (shown >= 1) return safe(words);
  let cut = 0;
  if (whole) { const ends = []; const find = /\S+/g; for (let got = find.exec(words); got; got = find.exec(words)) ends.push(got.index + got[0].length); cut = ends[Math.ceil(shown * ends.length) - 1] ?? 0; }
  else cut = Array.from(words).slice(0, Math.round(shown * Array.from(words).length)).join("").length;
  return safe(words.slice(0, cut)) + "<font color=\"#00000000\">" + safe(words.slice(cut)) + "</font>";
}
/// Rows of layers: one that lies over another in time and in the picture stands above it on the line as well.
export function piled(layers) {
  const out = new Map(), done = [];
  let count = 0;
  for (const one of layers) { let row = 0; for (const other of done) if (other.at < one.at + one.lasts - 0.001 && one.at < other.at + other.lasts - 0.001) row = Math.max(row, out.get(other.id) + 1); out.set(one.id, row); done.push(one); count = Math.max(count, row + 1); }
  return { of: out, count: count };
}
/// Layers go with the clip they stand on: when clips change places or lengths, each stays at the same moment of the same film.
export function followed(layers, clips, laid, next, nextLaid) {
  if (!layers.length) return layers;
  const spots = new Map(next.map((one, n) => [one.id, { clip: one, spot: nextLaid[n] }]));
  let same = true;
  const out = layers.map(one => {
    const n = under(laid, one.at), was = clips[n], now = was ? spots.get(was.id) : null;
    if (!now || one.at > laid[n].at + laid[n].lasts) return one;
    const second = was.start + (one.at - laid[n].at) * was.look.speed, at = hold(now.spot.at + (second - now.clip.start) / now.clip.look.speed, now.spot.at, now.spot.at + Math.max(0, now.spot.lasts - 0.1));
    if (Math.abs(at - one.at) < 1e-4) return one;
    same = false;
    return Object.assign({}, one, { at: at });
  });
  return same ? layers : out;
}
/// Whether FFmpeg alone can save it, as it always did. Everything else is drawn by the program itself.
export function plainly(project) {
  return !project.layers.length && project.clips.every(one => one.hold === undefined && one.photo !== true && one.look.effect === "none" && one.look.move === "none" && one.look.zoom === 1 && !one.look.panX && !one.look.panY && TRANSITIONS.findIndex(kind => kind[0] === one.look.transition) < 8);
}

export function split(clips, laid, time) {
  const n = under(laid, time), one = clips[n];
  if (!one) return null;
  const point = one.start + (time - laid[n].at) * one.look.speed;
  if (point - one.start < LEAST || one.end - point < LEAST) return null;
  const first = Object.assign({}, one, { end: point, look: Object.assign({}, one.look, { fadeOut: false }) });
  const second = Object.assign({}, one, { id: id(), start: point, look: Object.assign({}, one.look, { fadeIn: false, transition: "none" }) });
  return { clips: clips.slice(0, n).concat([first, second], clips.slice(n + 1)), id: second.id };
}
/// An edge moved to a second of the file: never past its ends, never closer than a tenth to the other edge.
export function trimmed(one, edge, second, duration) {
  return edge === "start" ? { start: hold(second, 0, one.end - LEAST * (one.look?.speed ?? one.speed)) } : { end: hold(second, one.start + LEAST * (one.look?.speed ?? one.speed), duration) };
}
/// The nearest of the points within reach, or the value itself.
export function snap(value, points, reach) {
  let best = null, far = reach;
  for (const point of points) { const off = Math.abs(point - value); if (off <= far) { far = off; best = point; } }
  return best === null ? { at: value, hit: false } : { at: best, hit: true };
}
/// The song's beats on the project's own clock.
export function beatsOn(beats, music, lasts, song) {
  if (!music || !beats?.length) return [];
  const out = [];
  // A song shorter than the film begins again, and its beats with it.
  for (let turn = 0; turn < (song > 1 ? 500 : 1); turn++) for (const one of beats) { const at = one - music.start + turn * (song || 0); if (at > lasts + 0.001) return out; if (at >= 0) out.push(at); }
  return out;
}
/// Cuts on the beat. Many clips: each keeps its beginning and ends on a beat. One long video: its best is unknown, so pieces are
/// taken evenly from all of it. "beats" are on the project's clock and may go past its end.
export function rhythm(clips, beats, every) {
  if (!clips.length || beats.length < every + 1) return null;
  const pace = (beats[beats.length - 1] - beats[0]) / (beats.length - 1), piece = pace * every;
  const from = beats.findIndex(one => one >= piece * 0.5), marks = [0];
  for (let n = from; n >= 0 && n < beats.length; n += every) marks.push(beats[n]);
  const bare = (one, start, end, first) => Object.assign({}, one, { id: first ? one.id : id(), start: start, end: end, look: Object.assign({}, one.look, { transition: "none", fadeIn: false, fadeOut: false }) });
  if (clips.length === 1) {
    const one = clips[0], speed = one.look.speed, lasts = one.end - one.start, count = Math.min(MOST, marks.length - 1, Math.floor(length(one) / piece));
    if (count < 2) return null;
    return marks.slice(0, count).map((mark, n) => { const take = (marks[n + 1] - mark) * speed, start = Math.min(one.start + lasts * n / count, one.end - take); return bare(one, start, start + take, !n); });
  }
  const out = [];
  let at = 0;
  for (const one of clips) {
    const lasts = length(one), ends = marks.filter(mark => mark > at + LEAST && mark <= at + lasts + 0.001);
    // Too short for a whole piece: any beat will do, and without one it stays as it is.
    const end = ends[0] ?? beats.filter(beat => beat > at + LEAST && beat <= at + lasts + 0.001).pop() ?? at + lasts;
    out.push(bare(one, one.start, Math.min(one.end, one.start + (end - at) * one.look.speed), true));
    at = end;
  }
  return out;
}
/// The same clip without its pauses. When there is no room for all the pieces, the longest pauses go first.
export function without(one, quiet, room) {
  let gaps = quiet.map(gap => [Math.max(one.start, gap[0]), Math.min(one.end, gap[1])]).filter(gap => gap[1] - gap[0] >= 0.3);
  if (gaps.length > room - 1) gaps = gaps.sort((a, b) => (b[1] - b[0]) - (a[1] - a[0])).slice(0, Math.max(0, room - 1)).sort((a, b) => a[0] - b[0]);
  const out = [];
  let from = one.start;
  for (const gap of gaps.concat([[one.end, one.end]])) {
    if (gap[0] - from >= 0.2) out.push(Object.assign({}, one, { id: out.length ? id() : one.id, start: from, end: gap[0], look: Object.assign({}, one.look, { transition: out.length ? "none" : one.look.transition, fadeIn: !out.length && one.look.fadeIn, fadeOut: false }) }));
    from = gap[1];
  }
  if (!out.length || !gaps.length) return null;
  if (one.look.fadeOut) out[out.length - 1].look.fadeOut = true;
  return out;
}

/// How far apart the pictures of the strip stand, in seconds of the file: never narrower than one picture.
export function stride(wide, seconds) {
  const least = wide * seconds;      // seconds under one picture
  let step = 1 / 32;
  while (step < least) step *= 2;
  return step > 1 / 32 && step * 0.75 >= least ? step * 0.75 : step;
}
/// A round step for the ruler, so that its words never touch.
export function tick(scale) { return [0.1, 0.2, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800].find(one => one * scale >= 74) ?? 3600; }
export function clock(seconds, fine) {
  const all = Math.max(0, Math.round((Number(seconds) || 0) * (fine ? 10 : 1)) / (fine ? 10 : 1)), hours = Math.floor(all / 3600), minutes = Math.floor(all / 60) % 60, rest = all % 60;
  return (hours ? hours + ":" + String(minutes).padStart(2, "0") : minutes) + ":" + (fine ? rest.toFixed(1).padStart(4, "0") : String(Math.floor(rest)).padStart(2, "0"));
}

/// A project as it is kept, whatever is missing or strange in it.
export function whole(data) {
  const number = (value, usual, low, high) => Number.isFinite(value) ? hold(value, low, high) : usual, sane = one => one && typeof one.key === "string" && one.key && Number.isFinite(one.start) && Number.isFinite(one.end) && one.end > one.start && one.start >= 0;
  const look = own => {
    const out = Object.assign({}, LOOK, own);
    if (!SPEEDS.includes(out.speed)) out.speed = 1;
    if (!TRANSITIONS.some(one => one[0] === out.transition)) out.transition = "none";
    out.volume = number(out.volume, 1, 0, 2); out.brightness = number(out.brightness, 0, -0.5, 0.5); out.contrast = number(out.contrast, 1, 0.5, 2); out.saturation = number(out.saturation, 1, 0, 3); out.warmth = number(out.warmth, 0, -1, 1);
    out.caption = String(out.caption ?? "").slice(0, 120);
    if (!EFFECTS.some(one => one[0] === out.effect)) out.effect = "none";
    if (!MOVES.some(one => one[0] === out.move)) out.move = "none";
    out.force = number(out.force, 0.5, 0, 1); out.joint = number(out.joint, 0.5, 0.2, 1.5); out.zoom = number(out.zoom, 1, 1, 4); out.panX = number(out.panX, 0, -1, 1); out.panY = number(out.panY, 0, -1, 1); out.onBeat = out.onBeat === true; out.clean = out.clean === true;
    return out;
  };
  const piece = own => {
    const out = Object.assign({}, LAYER, own, { id: own.id || id() }), known = (list, value) => list.some(one => one[0] === value) ? value : "none";
    out.at = number(out.at, 0, 0, 1e5); out.lasts = number(out.lasts, 3, LEAST, ENDLESS); out.start = number(out.start, 0, 0, 1e6); out.x = number(out.x, 0.5, -0.5, 1.5); out.y = number(out.y, 0.5, -0.5, 1.5); out.size = number(out.size, 1, 0.05, 8); out.turn = number(out.turn, 0, -360, 360);
    out.alpha = number(out.alpha, 1, 0, 1); out.volume = number(out.volume, 1, 0, 2); out.round = number(out.round, 0, 0, 0.5); out.reach = number(out.reach, 0.4, 0, 1); out.words = String(out.words ?? "").slice(0, 300); out.come = known(COMINGS, out.come); out.go = known(COMINGS, out.go); out.loop = known(LOOPS, out.loop);
    return out;
  };
  const clips = Array.from(data?.clips ?? []).filter(sane).slice(0, MOST).map(one => Object.assign({ id: one.id || id(), key: one.key, start: one.start, end: one.end, look: look(one.look) }, one.photo === true ? { photo: true } : {}, Number.isFinite(one.hold) ? { hold: Math.max(0, one.hold) } : {}));
  let layers = Array.from(data?.layers ?? []).filter(one => one && ["text", "photo", "video"].includes(one.kind) && (one.kind === "text" || typeof one.key === "string" && one.key)).slice(0, LAYERS).map(piece);
  // Words used to belong to a clip. Now they are a layer over it, in the same place and of the same size.
  layout(clips).forEach((spot, n) => {
    const own = clips[n].look, words = own.caption.trim();
    if (!words) return;
    if (layers.length < LAYERS) layers = layers.concat([piece({ kind: "text", words: words, style: own.captionStyle === "box" ? "box" : "outline", at: spot.at, lasts: spot.lasts, size: number(own.captionSize, 1, 0.5, 2), y: own.captionPosition === "top" ? 0.12 : own.captionPosition === "center" ? 0.5 : 0.88 })]);
    own.caption = "";
  });
  return { layers: layers, name: String(data?.name ?? "").slice(0, 60), canvas: CANVASES.some(one => one[0] === data?.canvas) ? data.canvas : "16:9", fit: ["fit", "fill", "blur"].includes(data?.fit) ? data.fit : "fit",
    clips: clips,
    sounds: Array.from(data?.sounds ?? []).filter(one => sane(one) && Number.isFinite(one.at)).slice(0, SOUNDS).map(one => ({ id: one.id || id(), key: one.key, start: one.start, end: one.end, at: Math.max(0, one.at), speed: SPEEDS.includes(one.speed) ? one.speed : 1, volume: number(one.volume, 1, 0, 2), fadeIn: one.fadeIn === true, fadeOut: one.fadeOut === true })),
    music: data?.music?.key ? { key: data.music.key, volume: number(data.music.volume, 0.6, 0, 2), start: number(data.music.start, 0, 0, 1e6), under: data.music.under === true } : null, updated: Number(data?.updated) || 0 };
}
/// Deviload's own projects: there a file is a number, and the very old ones are known by their names.
export function fromDeviload(all) {
  const out = {}, one = item => Object.assign({}, item, { key: "d" + item.jobId, id: "" });
  for (const name in all ?? {}) {
    const old = all[name];
    if (!old || typeof old !== "object") continue;
    const music = old.music ?? (old.audioId ? { jobId: old.audioId, volume: 0.35 } : null);
    out["deviload-" + name.replace(/[^\w-]/g, "_").slice(0, 60)] = whole(Object.assign({}, old, { name: old.name ?? ("canvas" in old || "updated" in old ? "" : name), clips: Array.from(old.clips ?? []).map(one), sounds: Array.from(old.audio ?? []).map(one), music: music ? { key: "d" + music.jobId, volume: music.volume } : null }));
  }
  return out;
}
/// Rows of sounds: those that overlap stand one under another.
export function rows(sounds) {
  const ends = [], out = new Map();
  for (const one of sounds.slice().sort((a, b) => a.at - b.at)) { let row = ends.findIndex(end => end <= one.at + 0.001); if (row < 0) row = ends.length; ends[row] = one.at + soundLength(one); out.set(one.id, row); }
  return { of: out, count: ends.length };
}
/// Which picture a place of the strip shows: the places are used in a circle, so scrolling changes only those that left.
export function slot(n, first, count) { return first + ((n - first) % count + count) % count; }
/// What the video can be saved as, and by which codecs.
export const FORMATS = { mp4: ["h264", "h265", "av1"], mov: ["h264", "h265", "prores"], mkv: ["h264", "h265", "av1", "vp9"], webm: ["vp9", "av1"], gif: [], mp3: [], m4a: [], wav: [], flac: [] };
export const CODECS = { h264: "H.264", h265: "H.265", av1: "AV1", vp9: "VP9", prores: "ProRes" };
export const GRADES = [["light", qsTr("Лёгкое")], ["normal", qsTr("Обычное")], ["high", qsTr("Высокое")], ["best", qsTr("Лучшее")]];
export function told(choice) {
  if (choice.format === "gif") return qsTr("Короткая картинка без звука. Чем выше качество, тем больше кадр и плавнее движение.");
  if (choice.format === "wav" || choice.format === "flac") return choice.format === "wav" ? qsTr("Звук без сжатия, для монтажа и записи.") : qsTr("Звук без потерь, вдвое легче WAV.");
  if (choice.format === "mp3") return qsTr("Играет на чём угодно.");
  if (choice.format === "m4a") return qsTr("Чуть чище MP3 при том же размере.");
  return ({ h264: qsTr("Откроется на любом устройстве и сайте."), h265: qsTr("Вдвое легче, но старые устройства могут не открыть."), av1: qsTr("Самый лёгкий файл для новых устройств и YouTube."), vp9: qsTr("Для сайтов и браузеров."), prores: qsTr("Огромный файл для дальнейшего монтажа в других программах.") })[choice.codec] ?? "";
}
/// Choices that go together: a codec the format does not know gives way to its first one.
export function agreed(choice) {
  const codecs = FORMATS[choice.format] ?? null, out = Object.assign({}, choice);
  if (!codecs) { out.format = "mp4"; out.codec = "h264"; } else if (codecs.length && !codecs.includes(out.codec)) out.codec = codecs[0];
  if (!GRADES.some(one => one[0] === out.grade)) out.grade = "normal";
  return out;
}
/// About how many bytes it will take.
export function guess(seconds, choice, own) {
  const n = Math.max(0, GRADES.findIndex(one => one[0] === choice.grade));
  if (choice.format === "wav") return seconds * 192000;
  if (choice.format === "flac") return seconds * 100000;
  if (choice.format === "mp3" || choice.format === "m4a") return seconds * [16000, 24000, 32000, 40000][n];
  if (choice.format === "gif") return seconds * [250000, 700000, 1500000, 3000000][n];
  const size = Math.pow((choice.quality || own || 1080) / 1080, 1.7), pace = Math.pow((choice.fps || 30) / 30, 0.6);
  if (choice.codec === "prores") return seconds * size * (choice.fps || 30) / 30 * [5.6e6, 12.7e6, 18.4e6, 27.5e6][n];
  return seconds * ([16000, 24000, 32000, 40000][n] + size * pace * 650000 * [0.42, 1, 1.6, 2.8][n] * ({ h265: 0.55, vp9: 0.6, av1: 0.45 }[choice.codec] ?? 1));
}

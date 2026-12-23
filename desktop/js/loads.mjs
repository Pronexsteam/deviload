// What the downloads section works out by itself: links, sizes, words for what went wrong.
export const VIDEO = [["best", qsTr("Максимум")], ["1080", "1080p"], ["720", "720p"], ["480", "480p"]];
export const AUDIO = [["mp3", "MP3"], ["opus", "Opus"], ["flac", "FLAC"], ["wav", "WAV"]];
/// A file's name without what is there for the disk only: the ending, the video's mark, the words for a piece.
export function named(file) {
  const text = file.replace(/\.[^.]+$/, ""), piece = / - clip ([\d.]+)-([\d.]+)( - Devil Cut GIF)?$/.exec(text);
  const plain = (piece ? text.slice(0, piece.index) : text).replace(/\s*\[[^\]]{6,20}\]$/, "");
  return piece ? plain + " · " + clock(Number(piece[1])) + "–" + clock(Number(piece[2])) : plain;
}
/// A collection's name out of a playlist's title, as long as the queue takes it.
export function bunch(text) { return Array.from(String(text ?? "").replace(/[\u0000-\u001f\u007f-\u009f\s]+/g, " ").trim()).slice(0, 60).join("").trim(); }
/// A link to something that can grow: a playlist, a set or a channel.
export const lasting = url => /[?&]list=[\w-]+|\/sets\/|youtube\.com\/(@|channel\/|c\/|user\/)/.test(url);
export const isAudio = quality => AUDIO.some(one => one[0] === quality);
export function links(text) {
  // An address copied without its beginning is one too: youtu.be/abc, but not two words with a dot.
  if (/^\s*(?!\S*\.\.)[\w-]+(\.[\w-]+)*\.[a-z]{2,}\/\S+\s*$/i.test(String(text))) text = "https://" + String(text).trim();
  return Array.from(new Set((String(text).match(/https?:\/\/[^\s<>"']+/g) ?? []).map(one => one.replace(/[),.;]+$/, ""))));
}
export function videoId(url) { const found = /^https?:\/\/(?:[\w-]+\.)*(?:youtube\.com\/(?:watch\?(?:.*&)?v=|shorts\/|live\/|embed\/)|youtu\.be\/)([\w-]{11})/.exec(url); return found ? found[1] : ""; }
export function site(url) { const found = /^https?:\/\/(?:www\.|m\.)?([^\/:?#]+)/.exec(url); return found ? found[1].toLowerCase() : ""; }
const comma = value => String(value).replace(".", qsTr(","));
export function bytes(n) {
  if (!(n > 0)) return "";
  const units = [qsTr("Б"), qsTr("КБ"), qsTr("МБ"), qsTr("ГБ")]; let at = 0;
  while (n >= 1000 && at < 3) { n /= 1024; at++; }
  return comma(at < 2 || n >= 100 ? Math.round(n) : Math.round(n * 10) / 10) + " " + units[at];
}
export function speed(text) {
  // The queue says megabytes a second.
  return Number(text) > 0 ? comma(text) + qsTr(" МБ/с") : "";
}
export function left(seconds) {
  if (!(seconds > 0)) return "";
  if (seconds < 60) return qsTr("ещё ") + Math.round(seconds) + qsTr(" с");
  if (seconds < 3600) return qsTr("ещё ") + Math.round(seconds / 60) + qsTr(" мин");
  return qsTr("ещё ") + Math.floor(seconds / 3600) + qsTr(" ч ") + Math.round(seconds % 3600 / 60) + qsTr(" мин");
}
export function clock(seconds) {
  const s = Math.max(0, Math.round(seconds)), two = n => String(n).padStart(2, "0"), h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60;
  return h ? h + ":" + two(m) + ":" + two(s % 60) : m + ":" + two(s % 60);
}
/// "1:05", "65" or "1:02:03" in seconds; null for anything else.
export function seconds(text) {
  const parts = String(text).trim().replace(",", ".").split(":");
  if (!parts[0] || parts.length > 3 || parts.some(one => !/^\d+(\.\d+)?$/.test(one))) return null;
  return parts.reduce((sum, one) => sum * 60 + Number(one), 0);
}
/// How large each quality of this video comes out, and how tall it really is: what the site has decides.
export function sizes(formats, duration, container) {
  const all = Array.from(formats ?? []), weight = one => one.bytes || (one.bitrate && duration ? one.bitrate * 125 * duration : 0);
  const sounds = all.filter(one => one.hasAudio && !one.hasVideo), films = all.filter(one => one.hasVideo && one.height);
  const best = (list, first) => list.slice().sort((a, b) => (first(b) - first(a)) || ((b.bitrate ?? 0) - (a.bitrate ?? 0)))[0];
  const sound = best(sounds, one => container === "webm" ? /opus/.test(one.audioCodec) : container === "mp4" ? /mp4a/.test(one.audioCodec) : 0);
  const out = {};
  for (const [name] of VIDEO) {
    const fit = films.filter(one => name === "best" || one.height <= Number(name)), top = Math.max(0, ...fit.map(one => one.height));
    const same = fit.filter(one => one.height === top), film = best(same.some(weight) ? same.filter(weight) : same, one => container === "mp4" ? /avc|h264/.test(one.videoCodec) : 0);
    if (film) out[name] = { height: film.height, bytes: weight(film) ? weight(film) + (film.hasAudio ? 0 : weight(sound ?? {})) : 0 };
  }
  if (duration > 0) { out.mp3 = { bytes: duration * 40000 }; out.wav = { bytes: duration * 192000 }; const opus = best(sounds, one => /opus/.test(one.audioCodec)); if (opus) out.opus = { bytes: weight(opus) }; }
  return out;
}
export function trouble(kind, line) {
  const page = /HTTP Error (\d+)/.exec(line)?.[1];
  if (page === "404" || page === "410") return qsTr("Такой страницы нет. Проверьте ссылку");
  if (/drm/i.test(line)) return qsTr("Это видео защищено от копирования");
  return { RateLimited: qsTr("Сайт просит подождать. Попробуйте позже"), Authentication: qsTr("Сайт пускает только после входа"), Unavailable: qsTr("Видео удалено или недоступно в вашей стране"), Unsupported: qsTr("Этот сайт или ссылка не поддерживаются"), Permission: qsTr("Не получилось записать файл: нет места или доступа к папке"), Network: qsTr("Связь прервалась") }[kind]
    ?? (String(line).replace(/^ERROR:\s*(\[[^\]]+\]\s*)?/, "").slice(0, 160) || qsTr("Не получилось скачать"));
}
/// Which tab a task belongs to.
export function group(status) { return ["done", "skipped"].includes(status) ? "done" : ["error", "cancelled", "interrupted"].includes(status) ? "bad" : "now"; }

// What the converter works out by itself: which formats go together, what a file is, about how much it will take. No drawing and no disk here.
import { FORMATS as FILMS, CODECS, GRADES, guess as weigh } from "./cut.mjs";
import { clock, bytes } from "./loads.mjs";
export { CODECS, GRADES, clock, bytes };
export const KINDS = [["video", qsTr("Видео")], ["audio", qsTr("Музыка")], ["photo", qsTr("Фото")]];
export const FILM = ["mp4", "mov", "mkv", "webm", "gif"];
export const TUNE = ["mp3", "m4a", "opus", "wav", "flac"];
export const STILL = ["jpg", "png", "webp", "avif"];
export const NAMES = { webm: "WebM", webp: "WebP", opus: "Opus" };
export function shown(format) { return NAMES[format] ?? String(format).toUpperCase(); }
export const USUAL = {
  video: { format: "mp4", codec: "h264", grade: "normal", size: 0, fps: 0, limit: 0, copy: false, level: false },
  audio: { format: "mp3", codec: "", grade: "high", size: 0, fps: 0, limit: 0, copy: false, level: false },
  photo: { format: "jpg", codec: "", grade: "high", size: 0, fps: 0, limit: 0, copy: false, level: false },
};
/// Ready choices by what the file is for: [name, icon, what changes].
export const READY = {
  video: [[qsTr("Для всего"), "tv", {}], [qsTr("Вдвое легче"), "speed", { codec: "h265" }], [qsTr("В чат до 10 МБ"), "phone", { limit: 10 }], [qsTr("В почту до 25 МБ"), "card", { limit: 25 }], [qsTr("Для монтажа"), "cut", { format: "mov", codec: "prores", grade: "high" }], [qsTr("Только звук"), "note", { format: "mp3", codec: "", grade: "high" }], ["GIF", "film", { format: "gif", codec: "" }]],
  audio: [[qsTr("Для всего"), "note", {}], [qsTr("Полегче"), "speed", { format: "opus" }], [qsTr("Для iPhone"), "phone", { format: "m4a" }], [qsTr("Без потерь"), "disc", { format: "flac" }], [qsTr("Для записи"), "tone", { format: "wav" }]],
  photo: [[qsTr("Для всего"), "photo", {}], [qsTr("Для сайта"), "globe", { format: "webp", size: 1440 }], [qsTr("Самое лёгкое"), "speed", { format: "avif" }], [qsTr("Без потерь"), "tiles", { format: "png" }]],
};
const same = (a, b) => ["format", "codec", "grade", "size", "fps", "limit", "copy"].every(name => a[name] === b[name]);
export function ready(kind, n) { return agreed(kind, Object.assign({}, USUAL[kind], READY[kind][n][2])); }
export function readyAt(kind, choice) { return READY[kind].findIndex((one, n) => same(ready(kind, n), choice)); }
export function codecsOf(format, hevc) { return (FILMS[format] ?? []).filter(one => one !== "h265" || hevc !== false); }
export function isSound(format) { return TUNE.includes(format); }

/// Choices that go together, whatever was kept from another day.
export function agreed(kind, choice) {
  const out = Object.assign({}, USUAL[kind], choice), all = kind === "video" ? FILM.concat(TUNE) : kind === "audio" ? TUNE : STILL;
  if (!all.includes(out.format)) out.format = USUAL[kind].format;
  if (!GRADES.some(one => one[0] === out.grade)) out.grade = USUAL[kind].grade;
  const codecs = codecsOf(out.format);
  if (!codecs.length) out.codec = ""; else if (!codecs.includes(out.codec)) out.codec = codecs[0];
  out.limit = Math.max(0, Math.min(4000, Math.round(Number(out.limit) || 0)));
  // A limit is kept by one well-known way: MP4 for a film, MP3 for a song.
  if (out.limit) { out.copy = false; out.level = false; out.format = isSound(out.format) || kind === "audio" ? "mp3" : "mp4"; out.codec = out.format === "mp4" ? "h264" : ""; if (kind === "photo") out.limit = 0; }
  if (out.copy && !["mp4", "mov", "mkv"].includes(out.format)) out.copy = false;
  if (out.copy) out.level = false;
  return out;
}

const PICTURES = { mp4: ["h264", "hevc", "mpeg4", "av1"], mov: ["h264", "hevc", "mpeg4", "prores", "mjpeg"] };
const SOUNDS = ["aac", "mp3", "ac3", "eac3", "alac"], WORDS = ["mov_text", "subrip", "ass", "ssa", "webvtt", "text"];
export function tracks(file, kind) { return Array.from(file?.tracks ?? []).filter(one => one.kind === kind); }
/// The tracks that go into the new file: the first sound and no words until others are chosen.
export function taken(file, format) {
  const own = file.own ?? {}, sounds = own.sounds ?? tracks(file, "audio").slice(0, 1).map(one => one.index);
  return { sounds: isSound(format) ? sounds.slice(0, 1) : sounds, words: isSound(format) || format === "gif" ? [] : own.words ?? [] };
}
/// What is inside can go over as it is.
export function fits(file, format) {
  if (file.kind !== "video" || !["mp4", "mov", "mkv"].includes(format)) return false;
  if (format === "mkv") return true;
  const use = taken(file, format), all = Array.from(file.tracks ?? []);
  return PICTURES[format].includes(file.videoCodec) && use.sounds.every(n => { const one = all.find(track => track.index === n); return one && (SOUNDS.includes(one.codec) || format === "mov" && one.codec.startsWith("pcm_")); });
}
/// Why this file cannot become that; an empty string when it can.
export function wrong(file, choice) {
  if (file.error) return trouble(file.error);
  if (isSound(choice.format) && file.kind === "video" && !file.audio) return qsTr("В этом видео нет звука");
  if (choice.format === "gif" && file.duration > 60.5) return qsTr("GIF бывает до минуты, вырежьте кусок в DevilCut");
  if (choice.copy && !fits(file, choice.format)) return qsTr("Без пережатия сюда не встанет, выберите MKV");
  if (choice.limit && file.bytes <= choice.limit * 1e6) return qsTr("Файл уже меньше ") + choice.limit + qsTr(" МБ");
  if (!["mkv", "gif"].includes(choice.format) && !isSound(choice.format) && taken(file, choice.format).words.some(n => !WORDS.includes(file.tracks.find(one => one.index === n)?.codec))) return qsTr("Субтитры-картинки помещаются только в MKV");
  return "";
}
export function jobOf(file, choice, folder, fast) {
  const out = { path: file.path, name: file.title ?? "", folder: folder, format: choice.format, codec: choice.codec, grade: choice.grade, size: choice.size, fps: choice.fps, limit: choice.limit, copy: choice.copy, level: choice.level, fast: fast };
  if (file.kind !== "photo") { const use = taken(file, choice.format); out.audioTracks = use.sounds; out.subtitleTracks = use.words; }
  return out;
}
/// The same words for the same work: a try is not made twice.
export function mark(file, choice, fast) { return JSON.stringify([jobOf(file, choice, "", fast && !!choice.codec), file.bytes], (name, value) => name === "name" ? undefined : value); }

const CALLED = { hevc: "H.265", h264: "H.264", av1: "AV1", vp9: "VP9", vp8: "VP8", prores: "ProRes", mpeg4: "MPEG-4", mjpeg: "JPEG", vorbis: "Vorbis", opus: "Opus" };
export function ending(name) { const found = /\.([^.]+)$/.exec(name); return found ? found[1].toLowerCase() : ""; }
export function stem(name) { return String(name).replace(/\.[^.]+$/, ""); }
export function facts(file) {
  if (file.error) return trouble(file.error);
  const size = file.width && file.height ? file.kind === "photo" ? file.width + "×" + file.height : Math.min(file.width, file.height) + "p" : "";
  return [shown(ending(file.name)), size, file.kind === "video" ? CALLED[file.videoCodec] ?? file.videoCodec : "", file.hdr ? "HDR" : "", file.duration ? clock(file.duration) : "", bytes(file.bytes)].filter(one => one).join(" · ");
}
/// About how many bytes it will take; "known" is what a try said about the same choice: [said, guessed].
export function guess(file, choice, known) {
  if (choice.limit) return Math.min(file.bytes, choice.limit * 1e6);
  if (choice.copy) return file.bytes;
  let out;
  if (file.kind === "photo") {
    const short = Math.min(file.width, file.height), part = choice.size && short > choice.size ? choice.size / short : 1, dots = file.width * file.height * part * part, n = GRADES.findIndex(one => one[0] === choice.grade);
    out = dots * ({ jpg: [0.1, 0.2, 0.42, 0.75], png: [1.6, 1.6, 1.6, 1.6], webp: [0.06, 0.11, 0.2, 0.4], avif: [0.03, 0.06, 0.12, 0.24] }[choice.format]?.[n] ?? 0.2);
  } else if (choice.format === "opus") out = file.duration * [8000, 12000, 16000, 24000][GRADES.findIndex(one => one[0] === choice.grade)];
  else {
    const short = Math.min(file.width || 1080, file.height || 1080), size = choice.size ? Math.min(choice.size, short) : short, fps = file.fps > 0 ? choice.fps ? Math.min(choice.fps, file.fps) : file.fps : 30;
    out = weigh(file.duration, { format: choice.format, codec: choice.codec, grade: choice.grade, quality: size, fps: fps }, short);
    // A film that is light already does not become many times heavier.
    if (choice.codec && choice.codec !== "prores") out = Math.min(out, file.bytes * 1.15);
  }
  return Math.round(known && known[1] > 0 ? out * Math.max(0.05, Math.min(20, known[0] / known[1])) : out);
}
/// "−72%" or "+15%": how the new size stands to the old one.
export function change(before, after) {
  if (!(before > 0 && after > 0)) return "";
  const part = Math.round((after / before - 1) * 100);
  return part === 0 ? qsTr("столько же") : part < 0 ? "−" + -part + "%" : after / before >= 3 ? qsTr("в ") + Math.round(after / before) + qsTr(" раза больше").replace("раза", Math.round(after / before) % 10 > 1 && Math.round(after / before) % 10 < 5 && (Math.round(after / before) % 100 < 10 || Math.round(after / before) % 100 > 20) ? "раза" : "раз") : "+" + part + "%";
}
export function told(kind, choice) {
  if (choice.limit) return qsTr("Подберу качество сам, чтобы файл был не больше ") + choice.limit + qsTr(" МБ.");
  if (choice.copy) return qsTr("Меняется только обёртка: качество то же, готово за секунды.");
  if (kind === "photo") return ({ jpg: qsTr("Откроется везде. Прозрачные места станут белыми."), png: qsTr("Без потерь, с прозрачностью. Для фотографий тяжёлый."), webp: qsTr("Легче JPG, с прозрачностью. Для сайтов и чатов."), avif: qsTr("Самый лёгкий, но старые программы его не откроют.") })[choice.format];
  return ({ gif: qsTr("Короткая картинка без звука. Чем выше качество, тем больше кадр."), mp3: qsTr("Играет на чём угодно."), m4a: qsTr("Чуть чище MP3 при том же размере."), opus: qsTr("Самый лёгкий при хорошем звуке. Старые плееры могут не открыть."), wav: qsTr("Звук без сжатия, для монтажа и записи."), flac: qsTr("Звук без потерь, вдвое легче WAV.") })[choice.format]
    ?? ({ h264: qsTr("Откроется на любом устройстве и сайте."), h265: qsTr("Вдвое легче, но старые устройства могут не открыть."), av1: qsTr("Самый лёгкий файл для новых устройств и YouTube."), vp9: qsTr("Для сайтов и браузеров."), prores: qsTr("Огромный файл для монтажа в других программах.") })[choice.codec] ?? "";
}
export function trouble(error) {
  const text = String(error ?? "");
  const all = [[/no space|enough free disk|not enough space/i, qsTr("На диске не хватает места")], [/export folder was not found/i, qsTr("Папки для сохранения нет на месте")], [/file was not found|No such file/i, qsTr("Файла нет на месте")], [/not supported/i, qsTr("Такой файл я не открою")], [/not a video or an audio|could not be read|could not read|Invalid data/i, qsTr("Файл повреждён, или это не видео, музыка и не фото")], [/no sound/i, qsTr("В файле нет звука")], [/no picture/i, qsTr("В файле нет картинки")],
    [/too long for this size|could not fit/i, qsTr("В такой размер не поместится, возьмите больше")], [/already smaller/i, qsTr("Файл уже меньше этого размера")], [/up to 60 seconds/i, qsTr("GIF бывает до минуты")], [/cannot be copied/i, qsTr("Без пережатия сюда не встанет, выберите MKV")], [/Picture subtitles/i, qsTr("Субтитры-картинки помещаются только в MKV")], [/timed out/i, qsTr("Файл слишком долго читается")], [/Permission denied|denied/i, qsTr("Нет доступа к файлу или папке")]];
  return all.find(one => one[0].test(text))?.[1] ?? qsTr("Не получилось перевести этот файл");
}

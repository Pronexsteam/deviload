import { BLOCK, cues, FilmFile, filmLevels, filmLevel, filmOffset, filmPicture, filmSound, FilmStore, filmVoices } from './film.ts';
const equal = (a: unknown, b: unknown, what = '') => { if (JSON.stringify(a) !== JSON.stringify(b)) throw Error(`${what}: ${JSON.stringify(a)} instead of ${JSON.stringify(b)}`); };
const picture = (itag: number, label: string, mime: string, more = {}) => ({ itag, quality_label: label, mime_type: mime, has_video: true, has_audio: false, content_length: 1000, ...more });
const formats = [picture(315, '2160p60', 'video/webm; codecs="vp9"'), picture(701, '2160p60 HDR', 'video/mp4; codecs="av01.0.13M.10"', { color_info: { primaries: 'BT2020' } }), picture(401, '2160p60', 'video/mp4; codecs="av01.0.13M.08"'),
  picture(271, '1440p', 'video/mp4; codecs="av01"'), picture(248, '1080p', 'video/webm; codecs="vp9"', { height: 818 }), picture(137, '1080p', 'video/mp4; codecs="avc1.640028"', { height: 818 }), picture(136, '720p', 'video/mp4; codecs="avc1"'),
  picture(18, '360p', 'video/mp4; codecs="avc1, mp4a"', { has_audio: true }), picture(134, '360p', 'video/mp4; codecs="avc1"', { content_length: 0 })];
Deno.test('every level is offered once, by its known name, in the format most cards play', () => {
  equal(filmLevels(formats).map(f => f.itag), [315, 271, 137, 136]);
  equal(filmLevel(formats[5]), 1080);
  equal(filmPicture(formats, 1080)!.itag, 137); equal(filmPicture(formats, 1200)!.itag, 137); equal(filmPicture(formats, 144)!.itag, 136, 'the smallest there is');
  equal(filmLevels([formats[1]]).length, 1, 'a film only in HDR is still played');
});
Deno.test('the original voice comes first, a dub and an even sound can be asked for', () => {
  const sound = (itag: number, id: string, more = {}) => ({ itag, mime_type: 'audio/mp4', has_audio: true, has_video: false, content_length: 5, audio_track: { id, display_name: id }, ...more });
  const all = [sound(251, 'ru.3', { is_auto_dubbed: true, language: 'ru' }), sound(140, 'ru.3'), sound(251, 'en.4', { is_original: true, language: 'en' }), sound(140, 'en.4', { is_drc: true, is_original: true }), sound(140, 'en.4', { is_original: true })];
  equal(filmVoices(all).map(v => [v.id, v.language, v.original, v.made]), [['en.4', 'en', true, false], ['ru.3', 'ru', false, true]]);
  equal([filmSound(all)!.itag, filmSound(all)!.is_drc ?? false], [140, false]); equal(filmSound(all, 'en.4', true)!.is_drc, true);
  equal(filmSound(all, 'ru.3', true)!.itag, 140, 'no even one: the plain one'); equal(filmSound(all, 'gone')!.audio_track!.id, 'en.4');
  equal(filmVoices([{ itag: 140, mime_type: 'audio/mp4', has_audio: true, content_length: 5 }])[0].original, true);
});
Deno.test('the index of a WebM file leads to the wanted second', () => {
  const point = (time: number, place: number) => [0xbb, 0x8b, 0xb3, 0x82, time >> 8, time & 255, 0xb7, 0x85, 0xf7, 0x81, 1, 0xf1, 0x80 + 1, place].slice(0, 14);
  const body = [point(0, 40), point(5000, 90), point(10000, 200)].map(p => { p[1] = 0x80 + p.length - 2; p[7] = 0x80 + p.length - 8; return p; }).flat();
  const bytes = new Uint8Array([0x1a, 0x45, 0xdf, 0xa3, 0x82, 1, 2, 0x18, 0x53, 0x80, 0x67, 0x01, 0, 0, 0, 0, 0, 9, 9, 0xec, 0x81, 0, 0x1c, 0x53, 0xbb, 0x6b, 0x80 + body.length, ...body, 0x1f, 0x43, 0xb6, 0x75, 0x81, 0]);
  equal(cues(bytes), { starts: [59, 109, 219], times: [0, 5000, 10000] });
  equal(filmOffset(bytes, 7, 15, 1000), 109); equal(filmOffset(bytes, 0, 15, 1000), 0); equal(filmOffset(new Uint8Array(9), 50, 100, 1000), 500, 'no index: by the share');
});
const source = (size: number) => Uint8Array.from({ length: size }, (_, i) => (i * 31 + (i >> 9)) & 255);
async function film(size: number, load: ConstructorParameters<typeof FilmFile>[4], limit?: number, seconds = 10) {
  const folder = await Deno.makeTempDir(), store = new FilmStore(folder, limit);
  return { file: new FilmFile('abcdefghijk', size, seconds, 'video/mp4', load, store), store, folder };
}
async function all(file: FilmFile, from: number, to: number) { const out: number[] = []; for (let at = from; at < to;) { const bytes = await file.read(at, Math.min(65536, to - at)); if (!bytes.length) throw Error('empty'); for (const b of bytes) out.push(b); at += bytes.length; } return Uint8Array.from(out); }
const same = (a: Uint8Array, b: Uint8Array) => { if (a.length !== b.length || a.some((v, i) => v !== b[i])) throw Error('other bytes'); };
const steady = (data: Uint8Array, asked: number[]): ConstructorParameters<typeof FilmFile>[4] => async (from, to, signal, take) => { asked.push(from / BLOCK); for (let at = from; at < to; at += 200000) { await new Promise(r => setTimeout(r, 1)); if (signal.aborted) throw Error('aborted'); take(at, data.subarray(at, Math.min(to, at + 200000))); } };
Deno.test('a film reads exactly as its source, also after jumps, and only what is near is fetched', async () => {
  const data = source(BLOCK * 12 + 777), asked: number[] = [], { file, store, folder } = await film(data.length, steady(data, asked), undefined, 1200);
  same(await all(file, 0, 300000), data.subarray(0, 300000));
  same(await all(file, BLOCK * 9 + 5, BLOCK * 9 + 400000), data.subarray(BLOCK * 9 + 5, BLOCK * 9 + 400000));
  same(await all(file, BLOCK - 10, BLOCK + 10), data.subarray(BLOCK - 10, BLOCK + 10)); same(await all(file, data.length - 100, data.length), data.subarray(data.length - 100));
  if (asked.includes(6) || asked.includes(7)) throw Error('the middle was never watched: ' + asked);
  if (!(file.ready > 0)) throw Error('nothing ready');
  await new Promise(r => setTimeout(r, 60)); await file.remove(); equal([store.bytes, [...Deno.readDirSync(folder)].length], [0, 0], 'nothing is left behind');
  await Deno.remove(folder, { recursive: true });
});
Deno.test('a broken line is tried again, a dead one says so and can be asked again later', async () => {
  const data = source(BLOCK * 2), good = steady(data, []); let fail = 2;
  const one = await film(data.length, (...a) => fail-- > 0 ? Promise.reject(Error('Video HTTP 500')) : good(...a));
  same(await all(one.file, 0, 1000), data.subarray(0, 1000)); await one.file.remove(); await Deno.remove(one.folder, { recursive: true });
  const two = await film(data.length, () => Promise.reject(Error('429 limited'))); let said = '';
  await two.file.read(0, 10).catch(e => said = e.message); equal(said, '429 limited'); await two.file.remove(); await Deno.remove(two.folder, { recursive: true });
});
Deno.test('old blocks leave when the room is over, and come back when they are watched again', async () => {
  const data = source(BLOCK * 8), asked: number[] = [], { file, store, folder } = await film(data.length, steady(data, asked), BLOCK * 3);
  same(await all(file, 0, data.length), data); if (store.bytes > BLOCK * 3) throw Error('too much is kept');
  same(await all(file, 0, 1000), data.subarray(0, 1000)); equal(asked.filter(n => n === 0).length, 2);
  await new Promise(r => setTimeout(r, 80)); await file.remove(); await Deno.remove(folder, { recursive: true });
});

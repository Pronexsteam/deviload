import { readBytes } from './storage.ts';
import { segmentIndex } from './segments.ts';

// A film for Cinema: picture and sound are two files of YouTube's, each read by the player as if it lay here.
// Only what is about to be watched is fetched, a block at a time, and blocks wait on the disk, never in memory.
export const BLOCK = 1024 * 1024;

export type FilmFormat = { itag: number; mime_type: string; has_video?: boolean; has_audio?: boolean; quality_label?: string; height?: number; width?: number; fps?: number; bitrate?: number;
  content_length?: number | string; is_drc?: boolean; is_original?: boolean; is_auto_dubbed?: boolean; audio_track?: { id?: string; display_name?: string; audio_is_default?: boolean }; language?: string | null; color_info?: { primaries?: string } };

const codec = (format: FilmFormat) => /avc1/.test(format.mime_type) ? 'h264' : /av01/.test(format.mime_type) ? 'av1' : /vp0?9/.test(format.mime_type) ? 'vp9' : '';
const sized = (format: FilmFormat) => Number(format.content_length) > 0;
const bright = (format: FilmFormat) => /HDR/.test(format.quality_label ?? '') || /2020/.test(format.color_info?.primaries ?? '');
// The number people know a quality by: a wide film of 1920x818 is "1080p".
export const filmLevel = (format: FilmFormat) => Number(/^\d+/.exec(format.quality_label ?? '')?.[0]) || Number(format.height) || 0;

// One picture for each level, tallest first. H.264 is played by every graphics card but ends at 1080p; above it VP9
// is known to more cards than AV1.
export function filmLevels<T extends FilmFormat>(formats: T[]): T[] {
  const order = ['h264', 'vp9', 'av1'], levels = new Map<number, T>();
  const all = formats.filter(f => f.has_video && !f.has_audio && sized(f) && codec(f) && filmLevel(f) > 0), plain = all.filter(f => !bright(f));
  for (const format of plain.length ? plain : all) {
    const known = levels.get(filmLevel(format));
    if (!known || order.indexOf(codec(format)) < order.indexOf(codec(known))) levels.set(filmLevel(format), format);
  }
  return [...levels.entries()].sort((a, b) => b[0] - a[0]).map(entry => entry[1]);
}
export function filmPicture<T extends FilmFormat>(formats: T[], level: number): T | undefined {
  const levels = filmLevels(formats);
  return levels.find(f => filmLevel(f) <= level) ?? levels.at(-1);
}

// The sound tracks: the original one first, then dubs. An even one has its loud and quiet places brought together.
export type Voice = { id: string; name: string; language: string; original: boolean; made: boolean };
const voiceId = (format: FilmFormat) => format.audio_track?.id ?? '';
export function filmVoices<T extends FilmFormat>(formats: T[]): Voice[] {
  const voices = new Map<string, Voice>();
  for (const f of formats) if (f.has_audio && !f.has_video && sized(f) && !voices.has(voiceId(f)))
    voices.set(voiceId(f), { id: voiceId(f), name: f.audio_track?.display_name ?? '', language: f.language ?? voiceId(f).split('.')[0], original: f.audio_track ? !!f.is_original : true, made: !!f.is_auto_dubbed });
  return [...voices.values()].sort((a, b) => Number(b.original) - Number(a.original));
}
export function filmSound<T extends FilmFormat>(formats: T[], voice = '', even = false): T | undefined {
  const all = formats.filter(f => f.has_audio && !f.has_video && sized(f));
  const wanted = all.some(f => voiceId(f) === voice) ? voice : filmVoices(formats)[0]?.id;
  const rank = (f: T) => (!!f.is_drc === even ? 0 : 10) + (f.itag === 140 ? 0 : f.itag === 251 ? 1 : f.itag === 250 ? 2 : 3);
  return all.filter(f => voiceId(f) === wanted).sort((a, b) => rank(a) - rank(b))[0];
}

// The byte where the piece showing this second begins, read from the index at the head of the file.
export function filmOffset(head: Uint8Array, seconds: number, length: number, size: number): number {
  if (!(seconds > 0) || !(length > 0)) return 0;
  const index = segmentIndex(head) ?? cues(head);
  if (!index) return Math.min(size - 1, Math.floor(size * Math.min(1, seconds / length)));
  let found = 0;
  for (let i = 0; i < index.times.length && index.times[i] <= seconds * 1000; i++) found = i;
  return index.starts[found] ?? 0;
}
// The index of a WebM file: Segment > Cues > CuePoint > time and place. Times are in milliseconds, as YouTube writes them.
export function cues(bytes: Uint8Array): { starts: number[]; times: number[] } | undefined {
  let at = 0, base = 0; const starts: number[] = [], times: number[] = [];
  const width = () => at < bytes.length && bytes[at] ? Math.clz32(bytes[at]) - 23 : 0;
  const number = (count: number) => { let value = 0; for (let i = 0; i < count; i++) value = value * 256 + (bytes[at++] ?? 0); return value; };
  while (at < bytes.length) {
    const wide = width(); if (!wide || wide > 4) break;
    const id = number(wide), long = width(); if (!long) break;
    const first = bytes[at++] & (0xff >> long); let size = first;
    for (let i = 1; i < long; i++) size = size * 256 + (bytes[at++] ?? 0);
    if (id === 0x18538067) { base = at; continue; }                      // Segment
    if (id === 0x1c53bb6b || id === 0xbb || id === 0xb7) continue;        // Cues, CuePoint, CueTrackPositions
    if (id === 0x1f43b675) break;                                          // the first Cluster: the index is over
    if (id === 0xb3 && size <= 8) times.push(number(size));
    else if (id === 0xf1 && size <= 8) starts.push(base + number(size));
    else at += size;
  }
  return times.length && times.length === starts.length ? { starts, times } : undefined;
}

// Where all blocks of all films wait. The oldest go first once there are too many.
export class FilmStore {
  private kept = new Map<string, { size: number; drop: () => void }>();
  private total = 0;
  constructor(readonly folder: string, readonly limit = 2 * 1024 * 1024 * 1024) {}
  path(name: string) { return `${this.folder}/${name}`; }
  async put(name: string, bytes: Uint8Array, drop: () => void) {
    // Another player may have swept the folder of a film that stood still for long.
    try { await Deno.writeFile(this.path(name), bytes); } catch (error) { if (!(error instanceof Deno.errors.NotFound)) throw error; await Deno.mkdir(this.folder, { recursive: true }); await Deno.writeFile(this.path(name), bytes); }
    this.kept.set(name, { size: bytes.length, drop }); this.total += bytes.length;
    for (const [old, block] of this.kept) { if (this.total <= this.limit || old === name) break; block.drop(); await this.remove(old); }
  }
  async remove(name: string) {
    const block = this.kept.get(name); if (!block) return;
    this.kept.delete(name); this.total -= block.size;
    await Deno.remove(this.path(name)).catch(() => {});
  }
  get bytes() { return this.total; }
}

type Block = { bytes?: Uint8Array; have: number; done: boolean; control?: AbortController };
export type Load = (from: number, to: number, signal: AbortSignal, take: (at: number, bytes: Uint8Array) => void) => Promise<void>;

export class FilmFile {
  token = crypto.randomUUID(); readers = 0; error = ''; closed = false;
  prefix = new Uint8Array(); video = true;
  idle = false;                                   // opened ahead of need: only its beginning is fetched
  private viewer = 0; private blocks = new Map<number, Block>(); private loading = 0; private misses = 0; private failedAt = 0;
  private waiters = new Set<() => void>();
  constructor(readonly id: string, readonly size: number, readonly seconds: number, readonly mime: string, private readonly load: Load, private readonly store: FilmStore, private readonly ahead = 90, private readonly atOnce = 2) {}
  private span(n: number) { return [n * BLOCK, Math.min(this.size, (n + 1) * BLOCK)]; }
  private wake() { for (const waiter of [...this.waiters]) waiter(); }
  private changed() { return new Promise<void>(done => { const once = () => { clearTimeout(timer); this.waiters.delete(once); done(); }, timer = setTimeout(once, 500); this.waiters.add(once); }); }
  // How many blocks after the viewer are wanted: about a minute and a half of the film, but not a flood of 4K.
  private reach() { return this.idle ? 1 : Math.max(3, Math.min(400, Math.ceil(this.size / Math.max(1, this.seconds) * this.ahead / BLOCK))); }

  async read(offset: number, length: number, _reader = 0, gone = () => false): Promise<Uint8Array> {
    this.idle = false; this.viewer = offset;
    if (this.error && Date.now() - this.failedAt > 3000) { this.error = ''; this.misses = 0; }
    const n = Math.floor(offset / BLOCK), from = n * BLOCK, end = Math.min(this.size, offset + length);
    while (true) {
      if (this.closed || gone()) throw Error('Cancelled');
      this.follow();
      const block = this.blocks.get(n);
      if (block && from + block.have > offset) {
        const stop = Math.min(end, from + block.have);
        if (block.bytes) return block.bytes.slice(offset - from, stop - from);
        try { return await readBytes(this.store.path(this.name(n)), offset - from, stop - offset); }
        catch { this.blocks.delete(n); continue; }   // gone from the disk: fetched again
      }
      if (this.error) throw Error(this.error);
      await this.changed();
    }
  }
  private name(n: number) { return `${this.token}-${n}`; }
  // Points the download at a moment nobody reads yet, so its first picture is on the way before the player asks.
  aim(offset: number) { this.viewer = Math.max(0, Math.min(this.size - 1, offset)); this.follow(); }
  private follow() {
    if (this.closed || this.error) return;
    const n = Math.floor(this.viewer / BLOCK), last = Math.min(Math.ceil(this.size / BLOCK) - 1, n + this.reach());
    // A viewer who moved takes the line with them.
    for (const [at, block] of this.blocks) if (block.control && at !== 0 && (at < n || at > last)) block.control.abort();
    for (let at = n; at <= last && this.loading < this.atOnce; at++) if (!this.blocks.has(at)) void this.fetch(at);
  }
  private async fetch(n: number) {
    const [from, to] = this.span(n), control = new AbortController(), block: Block = { bytes: new Uint8Array(to - from), have: 0, done: false, control };
    this.blocks.set(n, block); this.loading++;
    let wait = 0;
    try {
      await this.load(from, to, control.signal, (at, bytes) => { block.bytes!.set(bytes, at - from); block.have = at - from + bytes.length; this.wake(); });
      block.done = true; block.control = undefined; this.misses = 0;
      if (this.closed) throw Error('Cancelled');
      await this.store.put(this.name(n), block.bytes!, () => this.blocks.delete(n));
      if (this.closed) await this.store.remove(this.name(n)); else block.bytes = undefined;
    } catch (error) {
      if (!block.done) this.blocks.delete(n);     // a full disk keeps the block in memory; a broken fetch is asked again
      if (!control.signal.aborted && !this.closed && !block.done) {
        this.misses++; wait = Math.min(4000, 250 * 2 ** this.misses);
        if (this.misses > 5 || /429/.test(String(error))) { this.error = String((error as Error)?.message ?? error); this.failedAt = Date.now(); }
      }
    } finally {
      if (wait && !this.error) await new Promise(done => setTimeout(done, wait));
      this.loading--; this.wake(); this.follow();
    }
  }
  // The film from the viewer on that is already here, in seconds.
  get ready() {
    let at = Math.floor(this.viewer / BLOCK), end = this.viewer;
    for (; ; at++) { const block = this.blocks.get(at); if (!block) break; end = at * BLOCK + block.have; if (!block.done) break; }
    return Math.max(0, end - this.viewer) / this.size * this.seconds;
  }
  cancel() { this.closed = true; for (const block of this.blocks.values()) block.control?.abort(); this.wake(); }
  async remove() { this.cancel(); for (const n of [...this.blocks.keys()]) await this.store.remove(this.name(n)); this.blocks.clear(); }
}

export const CLIP_LIMIT = 160 * 1024 * 1024;

type VideoFormat = { itag: number; mime_type: string; has_video?: boolean; has_audio?: boolean; height?: number; content_length?: number | string; is_drc?: boolean };

// H.264 video without sound, the tallest not above the wanted height, or else the smallest there is.
export function clipFormat<T extends VideoFormat>(formats: T[], height: number): T | undefined {
  const usable = formats.filter(f => f.has_video && !f.has_audio && !f.is_drc && /^video\/mp4;.*avc1/.test(f.mime_type) && Number(f.height) > 0 && Number(f.content_length) > 0 && Number(f.content_length) <= CLIP_LIMIT);
  const fit = usable.filter(f => Number(f.height) <= height).sort((a, b) => Number(b.height) - Number(a.height));
  return fit[0] ?? usable.sort((a, b) => Number(a.height) - Number(b.height))[0];
}

// The heights a listener can choose between, tallest first.
export function clipHeights<T extends VideoFormat>(formats: T[]): number[] {
  const usable = formats.filter(f => clipFormat([f], 100000) === f).map(f => Number(f.height));
  return [...new Set(usable)].sort((a, b) => b - a);
}

// How a video is opened at the song's position. Its file begins with the initialization and the segment index;
// the picture for a moment of the song is a stretch somewhere later, fetched by its own range request.
export const CLIP_OPENING = 1048576;
// A little of the first fragment comes with the head: a player reads into it before it jumps to its position.
const HEAD_EXTRA = 65536;
type Indexed = { starts: number[]; times: number[] };

// How many bytes from the start hold the initialization and the whole segment index.
export function clipHead(format: { index_range?: { end?: number } }, size: number): number {
  const end = Number(format.index_range?.end);
  return Math.min(size, (Number.isSafeInteger(end) && end > 0 ? end + 1 : HEAD_EXTRA) + HEAD_EXTRA);
}

// The byte where the segment showing this second begins; 0 when it is the first one or the index is unknown.
export function clipOffset(index: Indexed | undefined, seconds: number): number {
  if (!index || !(seconds > 0)) return 0;
  let found = 0;
  for (let i = 0; i < index.times.length && index.times[i] <= seconds * 1000; i++) found = i;
  return found > 0 ? index.starts[found] : 0;
}

// Each place a video shows has its own stream, so the mini player, Canvas and the music video never take one
// another's. The second of a pair carries the next quality while the first still plays.
export const CLIP_SLOTS = ['clip', 'clip-b', 'mini', 'mini-b', 'canvas'] as const;
export const clipSlot = (value: unknown): string => (CLIP_SLOTS as readonly string[]).includes(String(value)) ? String(value) : 'clip';

// How far ahead of the viewer a video is fetched, in seconds: about a minute for a music video, only its own
// few seconds for a short loop. The fetch resumes once the viewer has used up half of that.
export function clipReach(span: unknown, ahead = 75, resume = 40): { ahead: number; resume: number } {
  const seconds = Number(span);
  if (!(seconds > 0) || seconds >= ahead) return { ahead, resume };
  const near = Math.max(4, seconds);
  return { ahead: near, resume: Math.min(resume, near / 2) };
}

// The measured speed of the link in bytes a second, steadied over the last few transfers; 0 while unknown.
export function linkSpeed() {
  let speed = 0;
  return {
    note(bytes: number, ms: number) {
      if (!(bytes >= 65536) || !(ms >= 0)) return;
      const now = bytes * 1000 / Math.max(1, ms);
      speed = speed ? speed * 0.6 + now * 0.4 : now;
    },
    get value() { return Math.round(speed); },
  };
}

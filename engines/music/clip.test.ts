const assertEquals=(actual:unknown,expected:unknown)=>{const a=JSON.stringify(actual),b=JSON.stringify(expected);if(a!==b)throw Error(`${a} !== ${b}`);};
import { clipFormat, CLIP_LIMIT } from './clip.ts';

const video = (itag: number, height: number, mime = 'video/mp4; codecs="avc1.4d401f"', size = 5_000_000) => ({ itag, height, mime_type: mime, has_video: true, has_audio: false, content_length: size });

Deno.test('a music video uses silent H.264 video near the wanted height', () => {
  const formats = [video(137, 1080), video(136, 720), video(135, 480), video(247, 720, 'video/webm; codecs="vp9"'), { ...video(18, 360), has_audio: true }, { itag: 140, mime_type: 'audio/mp4; codecs="mp4a.40.2"', has_audio: true, content_length: 3_000_000 }];
  assertEquals(clipFormat(formats, 720)?.itag, 136);
  assertEquals(clipFormat(formats, 600)?.itag, 135);
  assertEquals(clipFormat([video(137, 1080), video(136, 720)], 480)?.itag, 136);
  assertEquals(clipFormat([video(136, 720, undefined, CLIP_LIMIT + 1)], 720), undefined);
  assertEquals(clipFormat(formats.slice(3), 720), undefined);
});

import { clipHeights } from './clip.ts';
Deno.test('the quality list names each usable height once, tallest first', () => {
  const formats = [video(136, 720), video(298, 720), video(135, 480), video(137, 1080), video(247, 1440, 'video/webm; codecs="vp9"'), { ...video(18, 360), has_audio: true }];
  assertEquals(clipHeights(formats), [1080, 720, 480]);
});

import { clipHead, clipOffset, clipSlot, clipReach, linkSpeed } from './clip.ts';
import { Ranges } from './ranges.ts';
Deno.test('the head of a video holds its whole segment index and a little of the first fragment', () => {
  assertEquals(clipHead({ index_range: { end: 1227 } }, 26_000_000), 1228 + 65536);
  // Without an index range a generous guess is taken; a tiny file is taken whole.
  assertEquals(clipHead({}, 26_000_000), 131072);
  assertEquals(clipHead({ index_range: { end: 1227 } }, 50_000), 50_000);
});

Deno.test('a moment of the song maps to the start of the segment that shows it', () => {
  const index = { starts: [1228, 300_000, 650_000, 900_000], times: [0, 5000, 10000, 15000] };
  assertEquals(clipOffset(index, 0), 0);
  assertEquals(clipOffset(index, 4.9), 0);
  assertEquals(clipOffset(index, 5), 300_000);
  assertEquals(clipOffset(index, 12.5), 650_000);
  assertEquals(clipOffset(index, 9999), 900_000);
  // No index, or no sensible time: the video simply opens at its beginning.
  assertEquals(clipOffset(undefined, 60), 0);
  assertEquals(clipOffset(index, NaN), 0);
  assertEquals(clipOffset(index, -3), 0);
});

Deno.test('every place a video shows has its own stream, and unknown places share the main one', () => {
  for (const slot of ['clip', 'clip-b', 'mini', 'mini-b', 'canvas']) assertEquals(clipSlot(slot), slot);
  for (const slot of [undefined, '', 'other', 'canvas/../x', 7]) assertEquals(clipSlot(slot), 'clip');
});

Deno.test('a short loop is fetched only a few seconds ahead, a music video about a minute', () => {
  assertEquals(clipReach(0), { ahead: 75, resume: 40 });
  assertEquals(clipReach(undefined), { ahead: 75, resume: 40 });
  assertEquals(clipReach(12), { ahead: 12, resume: 6 });
  assertEquals(clipReach(1), { ahead: 4, resume: 2 });
  assertEquals(clipReach(500), { ahead: 75, resume: 40 });
});

Deno.test('the link speed steadies over transfers and ignores ones too small to tell', () => {
  const speed = linkSpeed();
  assertEquals(speed.value, 0);
  speed.note(1000, 1);
  assertEquals(speed.value, 0);
  speed.note(1_000_000, 1000);
  assertEquals(speed.value, 1_000_000);
  speed.note(2_000_000, 1000);
  assertEquals(speed.value, 1_400_000);
});

Deno.test('a fetch for a gap stops where bytes already here begin', () => {
  const ranges = new Ranges();
  ranges.add(0, 100); ranges.add(500, 700);
  assertEquals(ranges.reach(100, 1000), 500);
  assertEquals(ranges.reach(100, 300), 300);
  assertEquals(ranges.reach(700, 1000), 1000);
  // Asked from inside bytes already here there is nothing to fetch at that point.
  assertEquals(ranges.reach(550, 1000), 550);
});

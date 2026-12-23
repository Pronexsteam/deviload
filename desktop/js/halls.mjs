import { when } from "./kino.mjs";
import { clock, bytes } from "./loads.mjs";
export { clock };
export const size = bytes;
// What the sections share: how cards of films stand on the two lines of the page. No drawing here.
/// A whole number of cards from the first line of the page to the last, each about as wide as wanted; nothing is cut and nothing is left over.
export function frames(width, want, gap = 16, least = 2) {
  const wide = Math.max(1, Math.floor(width)), many = Math.max(least, Math.round((wide + gap) / (want + gap)));
  for (let g = gap; g < gap + many; g++) if ((wide - (many - 1) * g) % many === 0) return { many: many, gap: g, side: (wide - (many - 1) * g) / many };
  return { many: many, gap: gap, side: Math.floor((wide - (many - 1) * gap) / many) };
}
/// A few keys of one kind: as many beside each other as fill their last line too, none narrower than `least`.
export function even(count, width, least, gap = 12) {
  let many = 1;
  for (let n = 2; n <= count; n++) if (count % n === 0 && (width - (n - 1) * gap) / n >= least) many = n;
  return { many: many, gap: gap, side: Math.floor((width - (many - 1) * gap) / many) };
}
/// How much was heard in the last `days`, and in as many days before them up to the same hour; `known` says the memory reaches so far back.
export function heard(history, days, now) {
  const day = 86400000, start = new Date(now); start.setHours(0, 0, 0, 0);
  const from = start.getTime() - (days - 1) * day, back = days * day; let fresh = 0, old = 0, first = now;
  for (const item of history) { const length = item.duration || 200; if (item.when < first) first = item.when; if (item.when >= from) fresh += length; else if (item.when >= from - back && item.when <= now - back) old += length; }
  return { now: fresh, before: old, known: first <= from - back + day };
}
/// Things of many days as lines of a list: the name of the day, then its cards, `many` in a line. `at` is when, in milliseconds.
export function days(list, many, now) {
  const out = []; let last = null, line = null;
  for (const one of list) {
    const day = when(one.at || 0, now);
    if (day !== last) { out.push({ day: day, cards: [] }); last = day; line = null; }
    if (!line || line.length === many) { line = []; out.push({ day: "", cards: line }); }
    line.push(one);
  }
  return out;
}

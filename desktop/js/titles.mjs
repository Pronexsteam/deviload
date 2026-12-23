// The song behind a video's name: "Artist - Song (Official Video)" by some channel is that song by that artist.
export function bare(title) {
  return String(title ?? "").replace(/\s*[([][^)\]]*[)\]]?/g, " ").replace(/\s*[|｜].*$/, "").replace(/\b(official|music video|lyrics?( video)?|audio|visuali[sz]er|video ?clip|hd|4k)\b/gi, " ").replace(/\s+/g, " ").replace(/^[\s\-–—]+|[\s\-–—]+$/g, "")
}
export function plain(text) { return String(text ?? "").toLowerCase().replace(/ё/g, "е").replace(/[^a-z0-9\u00c0-\u024f\u0370-\u1fff\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]+/g, " ").trim() }
/** Pairs worth asking for, the likeliest first: [song, artist]. */
export function readings(title, artist) {
  const whole = bare(title) || String(title ?? ""), out = [], cut = whole.match(/^(.+?)\s+[-–—]\s+(.+)$/)
  if (cut) { out.push([cut[2], cut[1].replace(/\s+(ft|feat)\.?\s.*$/i, "")]); if (plain(cut[2]) === plain(artist)) out.unshift([cut[1], artist]) }
  out.push([cut && plain(cut[1]) === plain(artist) ? cut[2] : whole, artist])
  return out.filter((one, n) => one[0] && out.findIndex(two => plain(two[0]) === plain(one[0]) && plain(two[1]) === plain(one[1])) === n)
}
/** The best of what was found for one reading, and whether its times can be trusted. */
export function best(found, title, artist, length) {
  const far = one => Math.abs((one.duration ?? 0) - length), t = plain(bare(title)), a = plain(artist)
  const by = one => { const b = plain(one.artist); return !a || !!b && (b.includes(a) || a.includes(b)) }
  const fit = Array.from(found ?? []).filter(one => by(one) && (plain(bare(one.title)) === t || !!a && far(one) <= 2)).sort((x, y) => far(x) - far(y))
  const near = fit.filter(one => far(one) <= 4), one = near.find(x => x.words) ?? near.find(x => x.synced) ?? fit[0]
  return one ? { id: one.id, timed: far(one) <= 4 } : null
}

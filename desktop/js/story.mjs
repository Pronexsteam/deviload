// The week, the month or the year as stories: what was heard, and what was not.
const DAY = 86400000;
const tidy = text => String(text || "").trim().toLowerCase();
function tally(list) {
  const songs = {}, artists = {}, hours = Array(24).fill(0);
  let seconds = 0;
  for (const item of list) {
    const length = item.duration || 200; seconds += length; hours[new Date(item.when).getHours()] += length;
    const song = songs[item.id] || (songs[item.id] = { item: item, title: item.title, artist: (item.artists || [])[0] || "", image: item.image, plays: 0, seconds: 0 });
    song.plays++; song.seconds += length;
    for (const name of item.artists || []) { const one = artists[tidy(name)] || (artists[tidy(name)] = { name: name, image: item.image, item: item, plays: 0, seconds: 0, first: item.when }); one.plays++; one.seconds += length; one.first = Math.min(one.first, item.when); }
  }
  const top = table => Object.keys(table).map(key => table[key]).sort((a, b) => b.seconds - a.seconds || b.plays - a.plays);
  return { seconds: seconds, plays: list.length, songs: top(songs), artists: top(artists), hours: hours };
}
/** The slides worth showing. A slide with nothing to say is left out. */
export function slides(history, liked, days, date) {
  const now = date || new Date(), midnight = n => new Date(now.getFullYear(), now.getMonth(), now.getDate() - n).getTime();
  const start = midnight(days - 1), before = midnight(days * 2 - 1), oldest = history.reduce((least, item) => Math.min(least, item.when), Infinity);
  const mine = history.filter(item => item.when >= start && item.when <= now.getTime()), past = history.filter(item => item.when < start);
  if (!mine.length) return [];
  const all = tally(mine), was = tally(past), out = [], songs = all.songs, first = songs[0], pick = n => (songs[n] || first).item;
  const minutes = Math.max(1, Math.round(all.seconds / 60));
  out.push({ kind: "intro", look: 0, seconds: 4.6, from: start, to: now.getTime(), images: unique(songs.map(song => song.image)).slice(0, 7), image: pick(1).image, song: pick(1) });
  // Compared only with a whole earlier stretch: half a week would flatter.
  const earlier = oldest < before + DAY ? tally(past.filter(item => item.when >= before)).seconds / 60 : 0;
  out.push({ kind: "minutes", look: 1, seconds: 5.4, minutes: minutes, plays: all.plays, change: earlier >= 20 ? Math.round((minutes / earlier - 1) * 100) : null, image: pick(1).image, song: pick(1) });
  if (all.artists[0]) { const star = all.artists[0], theirs = songs.find(song => (song.item.artists || []).some(name => tidy(name) === tidy(star.name))); out.push({ kind: "artist", look: 2, seconds: 6, name: star.name, minutes: Math.max(1, Math.round(star.seconds / 60)), plays: star.plays, count: songs.filter(song => (song.item.artists || []).some(name => tidy(name) === tidy(star.name))).length, image: star.image, song: theirs.item }); }
  if (first.plays > 1) out.push({ kind: "song", look: 4, seconds: 6.4, title: first.title, artist: first.artist, plays: first.plays, image: first.image, song: first.item });
  if (songs.length > 2) out.push({ kind: "songs", look: 5, seconds: 7, songs: songs.slice(0, 5).map(song => ({ title: song.title, artist: song.artist, image: song.image, plays: song.plays, part: song.seconds / first.seconds })), image: pick(2).image, song: pick(2), list: songs.slice(0, 5).map(song => song.item) });
  if (all.plays > 4) { const peak = all.hours.indexOf(Math.max(...all.hours)); out.push({ kind: "hour", look: 3, seconds: 5.6, peak: peak, hours: all.hours, who: peak < 5 || peak > 21 ? qsTr("Ночной слушатель") : peak < 11 ? qsTr("Утренний слушатель") : peak < 17 ? qsTr("Дневной слушатель") : qsTr("Вечерний слушатель"), image: pick(3).image, song: pick(2) }); }
  if (days === 7) {
    const week = []; for (let n = 6; n >= 0; n--) { const from = midnight(n), to = midnight(n - 1); week.push({ date: from, seconds: mine.reduce((sum, item) => sum + (item.when >= from && item.when < to ? item.duration || 200 : 0), 0) }); }
    const most = week.reduce((top, day) => day.seconds > top.seconds ? day : top, week[0]);
    if (week.filter(day => day.seconds).length > 1) out.push({ kind: "day", look: 1, seconds: 5.6, date: most.date, minutes: Math.max(1, Math.round(most.seconds / 60)), days: week.map(day => ({ date: day.date, part: day.seconds / most.seconds })), image: pick(4).image, song: pick(3) });
  }
  // Names heard for the first time: only when there is an earlier time to compare with.
  const known = {}; for (const one of was.artists) known[tidy(one.name)] = true;
  const fresh = past.length ? all.artists.filter(one => !known[tidy(one.name)]) : [];
  if (fresh.length) out.push({ kind: "fresh", look: 0, seconds: 5.6, count: fresh.length, artists: fresh.slice(0, 6).map(one => ({ name: one.name, image: one.image })), image: fresh[0].image, song: fresh[0].item });
  // Loved, and yet not played this time.
  const heard = {}, seen = {}; for (const song of songs) heard[tidy(song.title) + "|" + tidy(song.artist)] = true;
  const missed = liked.map(item => ({ item: item, liked: true, plays: 0 })).concat(was.songs.filter(song => song.plays > 1)).filter(one => { const key = tidy(one.item.title) + "|" + tidy((one.item.artists || [])[0]); if (heard[key] || seen[key]) return false; return seen[key] = true; }).map(one => one.item);
  if (missed.length > 1) out.push({ kind: "missed", look: 6, seconds: 6.4, count: missed.length, songs: missed.slice(0, 4).map(item => ({ title: item.title, artist: (item.artists || [])[0] || "", image: item.image })), list: missed.slice(0, 30), image: missed[0].image, song: missed[0] });
  out.push({ kind: "summary", look: 7, seconds: 9, from: start, to: now.getTime(), minutes: minutes, plays: all.plays, count: songs.length, artist: all.artists[0] ? all.artists[0].name : "", artists: all.artists.length, songs: songs.slice(0, 3).map(song => ({ title: song.title, artist: song.artist, image: song.image })), image: first.image, song: first.item });
  return out;
}
const unique = list => list.filter((one, n) => one && list.indexOf(one) === n);
/** 0 to 1 from a second on, landing softly. */
export function ease(t, from, length) { const x = Math.min(1, Math.max(0, (t - from) / length)); return 1 - Math.pow(1 - x, 4); }
/** The same with a small leap past the goal. */
export function pop(t, from, length) { const x = Math.min(1, Math.max(0, (t - from) / length)) - 1; return 1 + 2.4 * x * x * x + 1.4 * x * x; }

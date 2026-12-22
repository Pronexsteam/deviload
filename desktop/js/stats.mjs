// What the history says about a stretch of time.
const DAY = 86400000;
export function recap(history, days) {
  const now = new Date(), start = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime() - (days - 1) * DAY;
  const mine = history.filter(item => item.when >= start), songs = {}, artists = {}, hours = Array(24).fill(0), week = [];
  let seconds = 0;
  for (let n = 6; n >= 0; n--) { const day = new Date(now.getFullYear(), now.getMonth(), now.getDate() - n); week.push({ date: day.getTime(), seconds: 0 }); }
  for (const item of mine) {
    const length = item.duration || 200, artist = (item.artists && item.artists[0]) || "";
    seconds += length; hours[new Date(item.when).getHours()] += length;
    const song = songs[item.id] || (songs[item.id] = { item: item, title: item.title, artist: artist, image: item.image, plays: 0, seconds: 0 });
    song.plays++; song.seconds += length;
    for (const name of item.artists || []) { const one = artists[name] || (artists[name] = { name: name, image: item.image, plays: 0, seconds: 0 }); one.plays++; one.seconds += length; }
    const day = week.find((one, n) => item.when >= one.date && (n === 6 || item.when < week[n + 1].date));
    if (day) day.seconds += length;
  }
  const top = table => Object.keys(table).map(key => table[key]).sort((a, b) => b.seconds - a.seconds);
  return { minutes: Math.round(seconds / 60), plays: mine.length, songs: top(songs), artists: top(artists), hours: hours, days: week };
}
/** The listening profile the other parts read: how often and when each song was last heard. */
export function profile(history) {
  const entries = {};
  for (const item of history) {
    const entry = entries[item.id] || (entries[item.id] = { item: item, plays: 0, score: 0, lastPlayed: item.when });
    entry.plays++; entry.score++; entry.lastPlayed = Math.max(entry.lastPlayed, item.when);
  }
  return entries;
}

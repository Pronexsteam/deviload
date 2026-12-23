// From Deviload's music-taste-map-model.js by port.mjs.
// The taste map: artists from this device's listening as stars, sized by how much they were played, and
// joined when they sing together or were listened to one after another. Nothing leaves the device.
import { Set, Map } from "./fast.mjs";
const SESSION_GAP = 45 * 60000;
const clean = value => (typeof value === "string" ? value.trim().replace(/\s+/g, " ").slice(0, 60) : "");
const keyOf = name => name.normalize("NFKC").toLowerCase();
const artistsOf = item =>
  [...new Set((Array.isArray(item?.artists) ? item.artists : []).map(clean).filter(Boolean))].slice(0, 4);

export function tasteGraph({ entries = [], recent = [], maxNodes = 60, maxLinks = 160 } = {}) {
  const nodes = new Map(),
    links = new Map();
  // Each artist shows the cover of the song of theirs played most, preferring songs where they are named first.
  const add = (name, weight, image = "", lead = false) => {
    const key = keyOf(name);
    const node = nodes.get(key) || { key, name, weight: 0, image: "", imageWeight: 0 };
    node.weight += weight;
    const claim = weight * (lead ? 2 : 1);
    if (typeof image === "string" && image && claim > node.imageWeight) {
      node.image = image;
      node.imageWeight = claim;
    }
    nodes.set(key, node);
    return key;
  };
  const join = (a, b, weight, sung) => {
    if (!a || !b || a === b) return;
    const id = a < b ? `${a}\u0000${b}` : `${b}\u0000${a}`;
    const link = links.get(id) || { a: a < b ? a : b, b: a < b ? b : a, weight: 0 };
    link.weight += weight;
    if (sung) link.sung = true;
    links.set(id, link);
  };
  const played = (Array.isArray(entries) ? entries : []).filter(
    entry => entry?.item && (entry.plays > 0 || entry.score > 0),
  );
  for (const entry of played) {
    const names = artistsOf(entry.item),
      weight = Math.max(1, Number(entry.plays) || 0);
    const keys = names.map((name, i) => add(name, weight / names.length, entry.item.image, i === 0));
    // Singing together is the strongest bond.
    for (let i = 0; i < keys.length; i++) for (let j = i + 1; j < keys.length; j++) join(keys[i], keys[j], 2, true);
  }
  // Listened to one after another in the same sitting.
  const timed = played
    .filter(entry => Number.isFinite(entry.lastPlayed) && entry.lastPlayed > 0)
    .sort((a, b) => a.lastPlayed - b.lastPlayed);
  for (let i = 1; i < timed.length; i++)
    if (timed[i].lastPlayed - timed[i - 1].lastPlayed < SESSION_GAP) {
      const a = artistsOf(timed[i - 1].item)[0],
        b = artistsOf(timed[i].item)[0];
      if (a && b) join(keyOf(a), keyOf(b), 1);
    }
  const list = (Array.isArray(recent) ? recent : []).filter(item => item?.kind === "song" || item?.artists);
  for (let i = 0; i < list.length; i++) {
    const first = artistsOf(list[i])[0];
    if (first) add(first, 0.25, list[i].image, true);
    const next = artistsOf(list[i + 1])[0];
    if (first && next) join(keyOf(first), keyOf(next), 0.5);
  }
  const kept = [...nodes.values()].sort((a, b) => b.weight - a.weight).slice(0, maxNodes),
    allowed = new Set(kept.map(node => node.key));
  const edges = [...links.values()]
    .filter(link => allowed.has(link.a) && allowed.has(link.b))
    .sort((a, b) => b.weight - a.weight)
    .slice(0, maxLinks);
  const group = tasteGroups(kept, edges);
  return {
    nodes: kept.map(node => ({ key: node.key, name: node.name, weight: node.weight, image: node.image, group: group.get(node.key) ?? 0 })),
    links: edges,
  };
}

// Neighbourhoods by weighted label spreading: each artist takes the label its strongest neighbours share.
// Labels are numbered by size, so the biggest neighbourhood always gets the first colour.
export function tasteGroups(nodes, links) {
  const label = new Map(nodes.map((node, i) => [node.key, i])),
    around = new Map(nodes.map(node => [node.key, []]));
  for (const link of links) {
    around.get(link.a)?.push([link.b, link.weight]);
    around.get(link.b)?.push([link.a, link.weight]);
  }
  for (let round = 0; round < 12; round++) {
    let changed = false;
    for (const node of nodes) {
      const votes = new Map();
      for (const [other, weight] of around.get(node.key))
        votes.set(label.get(other), (votes.get(label.get(other)) || 0) + weight);
      let best = label.get(node.key),
        most = votes.get(best) || 0;
      for (const [value, weight] of votes)
        if (weight > most || (weight === most && value < best)) {
          best = value;
          most = weight;
        }
      if (best !== label.get(node.key)) {
        label.set(node.key, best);
        changed = true;
      }
    }
    if (!changed) break;
  }
  const sizes = new Map();
  for (const value of label.values()) sizes.set(value, (sizes.get(value) || 0) + 1);
  const order = [...sizes].sort((a, b) => b[1] - a[1] || a[0] - b[0]).map(([value]) => value);
  return new Map([...label].map(([key, value]) => [key, order.indexOf(value)]));
}

// The order round the table. Neighbourhoods sit together, those with most in common side by side; in each of them the ones
// heard most sit in the middle and the others to both sides of them, so the circle swells and falls like a string of beads.
export function seatArtists(nodes, links) {
  const crews = new Map(), home = new Map(nodes.map(node => [node.key, node.group])), bond = new Map();
  for (const node of nodes) crews.set(node.group, [...(crews.get(node.group) || []), node]);
  for (const link of links) {
    const a = home.get(link.a), b = home.get(link.b);
    if (a !== b) for (const id of [a + " " + b, b + " " + a]) bond.set(id, (bond.get(id) || 0) + link.weight);
  }
  const left = [...crews.keys()].sort((a, b) => crews.get(b).length - crews.get(a).length || a - b), order = left.splice(0, 1);
  while (left.length) {
    const first = order[0], last = order[order.length - 1];
    let best = 0, most = -1, front = false;
    left.forEach((crew, n) => {
      const after = bond.get(last + " " + crew) || 0, before = bond.get(first + " " + crew) || 0;
      if (Math.max(after, before) > most) { most = Math.max(after, before); best = n; front = before > after; }
    });
    const crew = left.splice(best, 1)[0];
    if (front) order.unshift(crew); else order.push(crew);
  }
  const out = [];
  for (const crew of order) {
    const row = [];
    crews.get(crew).slice().sort((a, b) => b.weight - a.weight).forEach((node, n) => (n % 2 ? row.push(node) : row.unshift(node)));
    out.push(...row);
  }
  return out;
}

// An ellipse measured by the way along it: spot(part) gives the place and the direction outward after that part of the whole
// way, so beads keep their distance wherever the string is turned to.
export function ringOf(wide, high, steps = 720) {
  const ways = [0];
  let x = wide, y = 0;
  for (let n = 1; n <= steps; n++) {
    const a = (n / steps) * Math.PI * 2, u = Math.cos(a) * wide, v = Math.sin(a) * high;
    ways.push(ways[n - 1] + Math.hypot(u - x, v - y));
    x = u;
    y = v;
  }
  const length = ways[steps];
  return {
    length,
    spot(part) {
      const want = (part - Math.floor(part)) * length;
      let low = 0, top = steps;
      while (top - low > 1) { const mid = (low + top) >> 1; if (ways[mid] <= want) low = mid; else top = mid; }
      const a = ((low + (want - ways[low]) / Math.max(1e-9, ways[top] - ways[low])) / steps) * Math.PI * 2;
      const nx = Math.cos(a) / wide, ny = Math.sin(a) / high, d = Math.hypot(nx, ny);
      return { x: Math.cos(a) * wide, y: Math.sin(a) * high, nx: nx / d, ny: ny / d };
    },
  };
}

// A QR code of a short text: byte mode, correction level M, versions 1 to 10. Answers with rows of booleans.
const EACH = [0, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26], BLOCKS = [0, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5];
function room(v) { let all = (16 * v + 128) * v + 64; if (v >= 2) { const n = Math.floor(v / 7) + 2; all -= (25 * n - 10) * n - 55; if (v >= 7) all -= 36; } return Math.floor(all / 8); }
function times(x, y) { let z = 0; for (let i = 7; i >= 0; i--) { z = (z << 1) ^ ((z >>> 7) * 0x11d); z ^= ((y >>> i) & 1) * x; } return z; }
function divisor(n) { const out = Array(n).fill(0); out[n - 1] = 1; let root = 1; for (let i = 0; i < n; i++) { for (let j = 0; j < n; j++) { out[j] = times(out[j], root); if (j + 1 < n) out[j] ^= out[j + 1]; } root = times(root, 2); } return out; }
function rest(data, by) { const out = by.map(() => 0); for (const one of data) { const f = one ^ out.shift(); out.push(0); by.forEach((c, i) => { out[i] ^= times(c, f); }); } return out; }
export function qr(text) {
  const bytes = []; for (const c of unescape(encodeURIComponent(text))) bytes.push(c.charCodeAt(0));
  let v = 1; while (v <= 10 && bytes.length + (v < 10 ? 2 : 3) > room(v) - EACH[v] * BLOCKS[v]) v++;
  if (v > 10) return [];
  const bits = [], put = (value, n) => { for (let i = n - 1; i >= 0; i--) bits.push((value >>> i) & 1); }, whole = room(v), fit = (whole - EACH[v] * BLOCKS[v]) * 8;
  put(4, 4); put(bytes.length, v < 10 ? 8 : 16); for (const b of bytes) put(b, 8);
  put(0, Math.min(4, fit - bits.length)); put(0, (8 - bits.length % 8) % 8);
  for (let pad = 0xec; bits.length < fit; pad ^= 0xec ^ 0x11) put(pad, 8);
  const data = []; for (let i = 0; i < bits.length; i += 8) data.push(bits.slice(i, i + 8).reduce((a, b) => a * 2 + b, 0));
  // Blocks, each with its own correction, woven together.
  const n = BLOCKS[v], ecc = EACH[v], short = n - whole % n, long = Math.floor(whole / n), by = divisor(ecc), blocks = [];
  for (let i = 0, k = 0; i < n; i++) { const part = data.slice(k, k + long - ecc + (i < short ? 0 : 1)); k += part.length; blocks.push([part, rest(part, by)]); }
  const code = [];
  for (let i = 0; i <= long - ecc; i++) for (const [part] of blocks) if (i < part.length) code.push(part[i]);
  for (let i = 0; i < ecc; i++) for (const [, tail] of blocks) code.push(tail[i]);
  const size = v * 4 + 17, dark = [], fixed = []; for (let y = 0; y < size; y++) { dark.push(Array(size).fill(false)); fixed.push(Array(size).fill(false)); }
  const set = (x, y, on) => { dark[y][x] = !!on; fixed[y][x] = true; };
  for (let i = 0; i < size; i++) { set(6, i, i % 2 === 0); set(i, 6, i % 2 === 0); }
  const eye = (cx, cy) => { for (let dy = -4; dy <= 4; dy++) for (let dx = -4; dx <= 4; dx++) { const x = cx + dx, y = cy + dy, d = Math.max(Math.abs(dx), Math.abs(dy)); if (x >= 0 && x < size && y >= 0 && y < size) set(x, y, d !== 2 && d !== 4); } };
  eye(3, 3); eye(size - 4, 3); eye(3, size - 4);
  if (v >= 2) {
    const count = Math.floor(v / 7) + 2, step = Math.ceil((v * 4 + 4) / (count * 2 - 2)) * 2, at = [6]; for (let p = size - 7; at.length < count; p -= step) at.splice(1, 0, p);
    at.forEach((x, i) => at.forEach((y, j) => { if (i === 0 && j === 0 || i === 0 && j === count - 1 || i === count - 1 && j === 0) return; for (let dy = -2; dy <= 2; dy++) for (let dx = -2; dx <= 2; dx++) set(x + dx, y + dy, Math.max(Math.abs(dx), Math.abs(dy)) !== 1); }));
  }
  const format = mask => {
    let r = mask; for (let i = 0; i < 10; i++) r = (r << 1) ^ ((r >>> 9) * 0x537);   // level M is 00
    const b = ((mask << 10) | r) ^ 0x5412, bit = i => (b >>> i) & 1;
    for (let i = 0; i <= 5; i++) set(8, i, bit(i)); set(8, 7, bit(6)); set(8, 8, bit(7)); set(7, 8, bit(8)); for (let i = 9; i < 15; i++) set(14 - i, 8, bit(i));
    for (let i = 0; i < 8; i++) set(size - 1 - i, 8, bit(i)); for (let i = 8; i < 15; i++) set(8, size - 15 + i, bit(i)); set(8, size - 8, true);
  };
  format(0);
  if (v >= 7) { let r = v; for (let i = 0; i < 12; i++) r = (r << 1) ^ ((r >>> 11) * 0x1f25); const b = (v << 12) | r; for (let i = 0; i < 18; i++) { const a = size - 11 + i % 3, c = Math.floor(i / 3); set(a, c, (b >>> i) & 1); set(c, a, (b >>> i) & 1); } }
  let i = 0;
  for (let right = size - 1; right >= 1; right -= 2) { if (right === 6) right = 5; for (let k = 0; k < size; k++) for (let j = 0; j < 2; j++) { const x = right - j, y = ((right + 1) & 2) === 0 ? size - 1 - k : k; if (!fixed[y][x] && i < code.length * 8) { dark[y][x] = !!((code[i >>> 3] >>> (7 - (i & 7))) & 1); i++; } } }
  const flips = [(x, y) => (x + y) % 2, (x, y) => y % 2, x => x % 3, (x, y) => (x + y) % 3, (x, y) => (Math.floor(x / 3) + Math.floor(y / 2)) % 2, (x, y) => x * y % 2 + x * y % 3, (x, y) => (x * y % 2 + x * y % 3) % 2, (x, y) => ((x + y) % 2 + x * y % 3) % 2];
  const flip = mask => { for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) if (!fixed[y][x] && flips[mask](x, y) === 0) dark[y][x] = !dark[y][x]; };
  // The mask without long runs, squares and too much of one colour.
  const ugly = () => { let bad = 0, all = 0; for (let a = 0; a < size; a++) for (const line of [k => dark[a][k], k => dark[k][a]]) { let run = 1; for (let k = 1; k <= size; k++) { if (k < size && line(k) === line(k - 1)) run++; else { if (run >= 5) bad += run - 2; run = 1; } } } for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) { all += dark[y][x]; if (x && y && dark[y][x] === dark[y - 1][x] && dark[y][x] === dark[y][x - 1] && dark[y][x] === dark[y - 1][x - 1]) bad += 3; } return bad + Math.floor(Math.abs(all * 20 - size * size * 10) / (size * size)) * 10; };
  let best = 0, least = Infinity; for (let m = 0; m < 8; m++) { format(m); flip(m); const now = ugly(); if (now < least) { least = now; best = m; } flip(m); }
  format(best); flip(best);
  return dark;
}

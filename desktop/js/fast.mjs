// The engine's own Set and Map look through all they hold at every question: with five thousand songs one Set takes a twelfth of a
// second, with twenty thousand more than one. These two ask a table and are used wherever a library may be large. The order of
// what was put in is kept, as in the usual ones.
const GONE = {};
export class Map {
  constructor(from) { this.clear(); if (from) for (const pair of from) this.set(pair[0], pair[1]); }
  clear() { this.words = Object.create(null); this.numbers = Object.create(null); this.names = []; this.things = []; this.size = 0; }
  place(key) { const n = typeof key === "string" ? this.words[key] : typeof key === "number" ? this.numbers[key] : this.names.indexOf(key); return n === undefined ? -1 : n; }
  note(key, n) { if (typeof key === "string") this.words[key] = n; else if (typeof key === "number") this.numbers[key] = n; }
  has(key) { return this.place(key) >= 0; }
  get(key) { const n = this.place(key); return n < 0 ? undefined : this.things[n]; }
  set(key, thing) {
    const n = this.place(key);
    if (n >= 0) this.things[n] = thing; else { this.note(key, this.names.length); this.names.push(key); this.things.push(thing); this.size++; }
    return this;
  }
  delete(key) {
    const n = this.place(key); if (n < 0) return false;
    this.note(key, undefined); this.names[n] = this.things[n] = GONE; this.size--;
    // When most of it is holes it is written anew.
    if (this.names.length > 32 && this.size * 2 < this.names.length) { const kept = this.entries(); this.clear(); for (const pair of kept) this.set(pair[0], pair[1]); }
    return true;
  }
  keys() { return this.size === this.names.length ? this.names.slice() : this.names.filter(one => one !== GONE); }
  values() { return this.size === this.names.length ? this.things.slice() : this.things.filter(one => one !== GONE); }
  entries() { const out = []; for (let n = 0; n < this.names.length; n++) if (this.names[n] !== GONE) out.push([this.names[n], this.things[n]]); return out; }
  forEach(act) { for (const pair of this.entries()) act(pair[1], pair[0], this); }
  [Symbol.iterator]() { return this.entries()[Symbol.iterator](); }
}
export class Set extends Map {
  constructor(from) { super(); if (from) for (const one of from) this.add(one); }
  add(one) { return this.set(one, one); }
  entries() { return this.keys().map(one => [one, one]); }
  [Symbol.iterator]() { return this.keys()[Symbol.iterator](); }
}

// The head of a line under a hand. The mouse tells whole pixels: a slow hand comes as one pixel now and one later, and a head that
// ran to each of them went by jerks. A soft spring carries it instead, the softer the slower the hand is, so it stays within a few
// pixels of the pointer and moves evenly. "way" is kept between the pictures: { x, u, speed, last }, all in pixels.
export function begin(x, to) { return { x: x, u: 0, speed: 0, last: to } }
export function follow(way, to, dt) {
  dt = Math.max(0.001, Math.min(0.05, dt))
  way.speed += (Math.abs(to - way.last) / dt - way.speed) * (1 - Math.exp(-dt * 8)); way.last = to
  // A press far away is reached at once, not strolled to.
  const firm = Math.min(120, 18 + 0.35 * way.speed + Math.min(40, Math.max(0, Math.abs(to - way.x) - 4) * 1.5))
  const steps = Math.ceil(dt / 0.003), h = dt / steps
  for (let n = 0; n < steps; n++) { way.u += ((to - way.x) * firm * firm - 2 * firm * way.u) * h; way.x += way.u * h }
  return way.x
}

// Eclipse's living background: a faint starfield, embers and silver dust drifting up past the corona, slow sun rays
// from behind the disc, now and then a stronger ray sweeping down across the window until its light catches the
// player bar's edge, a shooting star, a small prominence rising from the corona, and the diamond ring flashing on
// the moon's rim with a chain of lens ghosts running toward the player (also on a strong bass hit). One fixed canvas over the moon and under the app; at most 30 frames a second at no more than 1.5 device
// pixels per pixel; the number of particles follows the window's size. It stops entirely while the window is
// hidden, unfocused for half a minute, under the full player or in Cinema, and outside the theme. The moon's place
// is measured on resize only, so a frame never asks the page for layout.
//
// The system's reduce-motion setting keeps the eclipse still unless the listener leaves "Living background" on
// (the default): then only the slow drift of particles and the stars' twinkle run, without the sudden events.
import { CYCLE, totality } from "./theme-eclipse-cycle.js";

export const LIVING_KEY = "deviload-eclipse-living";
export const LIVING = {
  fps: 30,
  glassFps: 20,
  maxRatio: 1.5,
  minParticles: 60,
  maxParticles: 120,
  // One particle per this many CSS pixels of window, within the bounds above.
  areaPerParticle: 14000,
  areaPerStar: 7000,
  unfocusedPause: 30000,
  prominence: [20000, 40000],
  // Star specks and dust inside the player bar's glass: a few, faint.
  barSpecks: 12,
  shootingStar: [60000, 120000],
  sweep: [25000, 45000],
  // A bass hit this strong, rising, sets off lens ghosts; not more often than this.
  bassFlare: 0.86,
  bassFlareGap: 9000,
};

export function readLiving(storage = globalThis.localStorage) {
  try {
    return storage?.getItem(LIVING_KEY) !== "0";
  } catch {
    return true;
  }
}
export function saveLiving(on, storage = globalThis.localStorage) {
  try {
    storage?.setItem(LIVING_KEY, on ? "1" : "0");
  } catch {
    /* Kept for this session. */
  }
}

/** How many particles and stars a window of this size gets. */
export function livingCounts(width, height) {
  const area = Math.max(0, width) * Math.max(0, height);
  return {
    particles: Math.round(
      Math.min(LIVING.maxParticles, Math.max(LIVING.minParticles, area / LIVING.areaPerParticle)),
    ),
    stars: Math.round(Math.min(420, area / LIVING.areaPerStar)),
  };
}

/** Whether the layer may run now, and how: "off", "calm" (slow drift only) or "full". */
export function livingMode({
  eclipse = false,
  living = true,
  reducedMotion = false,
  hidden = false,
  unfocusedFor = 0,
  stageOpen = false,
  cinema = false,
} = {}) {
  if (!eclipse || hidden || stageOpen || cinema || unfocusedFor > LIVING.unfocusedPause) return "off";
  if (reducedMotion) return living ? "calm" : "off";
  return living ? "full" : "off";
}

const between = (random, [low, high]) => low + random() * (high - low);

export function createEclipseLiving({
  document = globalThis.document,
  window = globalThis.window,
  storage = globalThis.localStorage,
  bass = () => 0,
  // Where the eclipse cycle is (theme-eclipse-cycle.js): stars come out in totality, the diamond ring follows it.
  phase = () => CYCLE.still,
  // Called with every frame this layer draws (eclipse-clock.js moves the rest of the sky in them).
  onFrame = () => {},
  random = Math.random,
} = {}) {
  const sky = document.querySelector(".eclipse-sky"),
    orb = sky?.querySelector(".eclipse-orb");
  if (!sky || !orb) return null;
  const canvas = document.createElement("canvas");
  canvas.className = "eclipse-living";
  canvas.setAttribute("aria-hidden", "true");
  sky.append(canvas);
  const context = canvas.getContext("2d", { alpha: true });
  const motion = window.matchMedia?.("(prefers-reduced-motion: reduce)");
  let living = readLiving(storage),
    ratio = 1,
    width = 0,
    height = 0,
    moon = { x: 0, y: 0, r: 1 },
    particles = [],
    stars = [],
    starLayer = null,
    frame = 0,
    wait = 0,
    last = 0,
    blurredAt = 0,
    events = { prominence: 0, star: 0, sweep: 0 },
    lastPhase = -1,
    bar = null,
    specks = [],
    dock = null,
    rays = null,
    raysFar = null,
    shaft = null,
    spritesFor = 0,
    lastLevel = 0,
    lastFlare = 0,
    active = [],
    stats = { frames: 0, cost: 0 };

  function particle(anywhere) {
    const ember = random() < 0.45;
    return {
      x: random() * width,
      y: anywhere ? random() * height : height + 10 + random() * 40,
      vx: (random() - 0.5) * 8,
      vy: -(4 + random() * 12),
      size: ember ? 0.8 + random() * 1.6 : 0.5 + random() * 1.1,
      ember,
      phase: random() * Math.PI * 2,
      sway: 0.3 + random() * 0.9,
    };
  }
  function measure() {
    ratio = Math.min(LIVING.maxRatio, window.devicePixelRatio || 1);
    width = window.innerWidth;
    height = window.innerHeight;
    canvas.width = Math.round(width * ratio);
    canvas.height = Math.round(height * ratio);
    const box = orb.getBoundingClientRect();
    moon = { x: box.left + box.width / 2, y: box.top + box.height / 2, r: box.width / 2 };
    const bar = document.querySelector(".music-dock");
    const barBox = bar?.getClientRects().length ? bar.getBoundingClientRect() : null;
    dock = barBox ? { left: barBox.left, right: barBox.right, top: barBox.top, node: bar } : null;
    measureBar(barBox);
    // The light sprites are soft, so they are painted at a lower resolution and drawn larger, and kept while the
    // moon's size stays within a sixth of the size they were painted for: a resize does not paint them again.
    if (!rays || Math.abs(moon.r / spritesFor - 1) > 0.16) {
      spritesFor = moon.r;
      rays = raySprite(22, 1);
      raysFar = raySprite(16, 0.4);
      shaft = shaftSprite();
    }
    const counts = livingCounts(width, height);
    particles = Array.from({ length: counts.particles }, () => particle(true));
    stars = Array.from({ length: counts.stars }, () => ({
      x: random() * width,
      y: random() * height,
      size: random() < 0.08 ? 1.3 : 0.6 + random() * 0.5,
      light: 0.15 + random() * 0.45,
      twinkle: random() < 0.06 ? 0.4 + random() * 1.4 : 0,
      phase: random() * Math.PI * 2,
    })).filter(star => Math.hypot(star.x - moon.x, star.y - moon.y) > moon.r * 1.05);
    // The steady stars are painted once; only the few that twinkle are drawn each frame.
    starLayer = document.createElement("canvas");
    starLayer.width = canvas.width;
    starLayer.height = canvas.height;
    const layer = starLayer.getContext("2d");
    layer.scale(ratio, ratio);
    for (const star of stars)
      if (!star.twinkle) {
        layer.fillStyle = `rgba(225, 228, 236, ${star.light})`;
        layer.fillRect(star.x, star.y, star.size, star.size);
      }
  }
  // The sun rays, painted once into a sprite: soft wedges of red-gold light fanning out from the disc's centre.
  // Each frame only turns and fades it (drawImage), so the rays cost the GPU a single textured quad.
  // Each shaft is a long tapered quad leaving the moon's edge: bright and warm where it starts, fading along its
  // length, softened across by a blur that differs from shaft to shaft. Painted once per window size.
  function raySprite(count = 22, warmth = 1) {
    const size = Math.round(Math.min(2048, Math.hypot(width, height) * 1.25)),
      scale = Math.min(1, 900 / size),
      sprite = document.createElement("canvas");
    sprite.width = sprite.height = Math.round(size * scale);
    sprite.drawSize = size;
    const paint = sprite.getContext("2d"),
      centre = size / 2;
    paint.globalCompositeOperation = "lighter";
    paint.scale(scale, scale);
    paint.translate(centre, centre);
    for (let i = 0; i < count; i++) {
      const angle = (i / count) * Math.PI * 2 + (random() - 0.5) * 0.22,
        start = moon.r * (0.96 + random() * 0.06),
        reach = centre * (0.55 + random() * 0.45),
        base = moon.r * (0.04 + random() * 0.11),
        tip = base * (0.15 + random() * 0.25),
        strength = 0.1 + random() * 0.16;
      paint.save();
      paint.rotate(angle);
      paint.filter = `blur(${Math.max(2, Math.round((10 + random() * 16) * scale))}px)`;
      // A bright narrow core and two wider, fainter bands: feathered across, with no straight edge left.
      for (const [width, share] of [
        [0.45, 0.55],
        [1, 0.3],
        [1.7, 0.15],
      ]) {
        const along = paint.createLinearGradient(start, 0, reach, 0);
        along.addColorStop(0, `rgba(255, ${Math.round(150 + 60 * warmth)}, ${Math.round(130 + 40 * warmth)}, ${strength * 1.6 * share})`);
        along.addColorStop(0.18, `rgba(255, 110, 100, ${strength * share})`);
        along.addColorStop(0.55, `rgba(240, 50, 80, ${strength * 0.35 * share})`);
        along.addColorStop(1, "rgba(200, 30, 70, 0)");
        paint.fillStyle = along;
        paint.beginPath();
        paint.moveTo(start, -base * width);
        paint.lineTo(reach, -Math.max(tip, base * 0.6) * width);
        paint.lineTo(reach, Math.max(tip, base * 0.6) * width);
        paint.lineTo(start, base * width);
        paint.closePath();
        paint.fill();
      }
      paint.restore();
    }
    return sprite;
  }
  // The player bar's glass holds a few star specks and dust motes of its own, on a small canvas under its controls.
  // A glint that now and then runs around the ring of the player bar's vinyl (theme-eclipse.css animates it).
  function vinylGlint() {
    const art = document.querySelector(".music-dock .music-now-art");
    if (art && !art.querySelector(":scope > .eclipse-vinyl-glint")) {
      const node = document.createElement("i");
      node.className = "eclipse-vinyl-glint";
      node.setAttribute("aria-hidden", "true");
      art.append(node);
    }
  }
  function measureBar(box) {
    vinylGlint();
    if (!box || !dock?.node) {
      bar = null;
      return;
    }
    let node = dock.node.querySelector(":scope > .eclipse-bar-specks");
    if (!node) {
      node = document.createElement("canvas");
      node.className = "eclipse-bar-specks";
      node.setAttribute("aria-hidden", "true");
      dock.node.prepend(node);
    }
    node.width = Math.round(box.width * ratio);
    node.height = Math.round(box.height * ratio);
    bar = { node, context: node.getContext("2d"), width: box.width, height: box.height };
    specks = Array.from({ length: LIVING.barSpecks }, () => ({
      x: random() * box.width,
      y: 4 + random() * (box.height - 8),
      vx: (random() < 0.5 ? -1 : 1) * (1.5 + random() * 3),
      size: 0.5 + random() * 0.8,
      star: random() < 0.4,
      phase: random() * Math.PI * 2,
    }));
  }
  function drawBar(dt, speed, level) {
    if (!bar || !bar.node.isConnected) return;
    const paint = bar.context;
    paint.setTransform(ratio, 0, 0, ratio, 0, 0);
    paint.clearRect(0, 0, bar.width, bar.height);
    for (const speck of specks) {
      speck.phase += dt * 1.3;
      speck.x += speck.vx * dt * speed;
      if (speck.x < -4) speck.x = bar.width + 4;
      if (speck.x > bar.width + 4) speck.x = -4;
      const light = (speck.star ? 0.32 : 0.18) * (0.6 + 0.4 * Math.sin(speck.phase)) + level * 0.12;
      paint.fillStyle = speck.star ? `rgba(240, 242, 248, ${light})` : `rgba(255, 120, 130, ${light})`;
      paint.fillRect(speck.x, speck.y, speck.size, speck.size);
    }
    for (const item of active) {
      if (item.kind !== "bar-ghosts") continue;
      const fade = Math.sin(Math.min(1, (performance.now() - item.start) / item.length) * Math.PI);
      item.places.forEach((place, i) => {
        paint.strokeStyle = i % 2 ? `rgba(230, 234, 242, ${0.22 * fade})` : `rgba(255, 110, 125, ${0.26 * fade})`;
        paint.lineWidth = 1;
        paint.beginPath();
        paint.arc(bar.width * place, bar.height * 0.42, 6 + i * 3, 0, Math.PI * 2);
        paint.stroke();
      });
    }
  }
  // Where on the player bar a ray from the sun at [angle] lands, or null when it misses.
  function barHit(angle) {
    if (!dock) return null;
    const dy = Math.sin(angle);
    if (dy <= 0.05) return null;
    const x = moon.x + ((dock.top - moon.y) / dy) * Math.cos(angle);
    return x >= dock.left && x <= dock.right ? x : null;
  }
  // The glint the sweeping ray leaves on the player bar's top edge: one small element moved by the compositor.
  let glint = null;
  function showGlint(x, strength) {
    if (!dock?.node) return;
    if (!glint || !dock.node.contains(glint)) {
      glint = document.createElement("span");
      glint.className = "eclipse-dock-glint";
      glint.setAttribute("aria-hidden", "true");
      dock.node.prepend(glint);
    }
    glint.style.transform = `translateX(${Math.round(x - dock.left)}px)`;
    glint.style.opacity = strength.toFixed(2);
  }
  // A beam of light much brighter than the rest, turning from the sun down across the window.
  // The sweeping shaft of light, painted once: feathered on both sides (stacked soft bands, then blurred), widening
  // a little with distance, brightest near the sun and dissolving long before its end. Each frame only turns it.
  function shaftSprite() {
    const length = Math.round(Math.min(2400, Math.hypot(width, height) * 1.1)),
      tall = Math.round(Math.max(60, moon.r * 0.7)),
      scale = Math.min(1, 700 / length),
      sprite = document.createElement("canvas"),
      draft = document.createElement("canvas");
    sprite.width = draft.width = Math.round(length * scale);
    sprite.height = draft.height = Math.max(8, Math.round(tall * scale));
    sprite.drawWidth = length;
    sprite.drawHeight = tall;
    const paint = draft.getContext("2d"),
      middle = tall / 2;
    paint.scale(scale, scale);
    paint.globalCompositeOperation = "lighter";
    // Narrow bright core, then wider fainter bands: across the shaft the light falls off like a bell curve.
    for (const [spread, alpha] of [
      [0.18, 0.5],
      [0.34, 0.24],
      [0.5, 0.12],
    ]) {
      const along = paint.createLinearGradient(0, 0, length, 0);
      along.addColorStop(0, `rgba(255, 196, 160, ${alpha})`);
      along.addColorStop(0.12, `rgba(255, 130, 110, ${alpha * 0.8})`);
      along.addColorStop(0.45, `rgba(240, 60, 90, ${alpha * 0.3})`);
      along.addColorStop(0.8, `rgba(220, 40, 80, ${alpha * 0.06})`);
      along.addColorStop(1, "rgba(220, 40, 80, 0)");
      paint.fillStyle = along;
      paint.beginPath();
      paint.moveTo(0, middle - tall * spread * 0.45);
      paint.lineTo(length, middle - tall * spread);
      paint.lineTo(length, middle + tall * spread);
      paint.lineTo(0, middle + tall * spread * 0.45);
      paint.closePath();
      paint.fill();
    }
    const out = sprite.getContext("2d");
    out.filter = `blur(${Math.max(2, Math.round(tall * 0.12 * scale))}px)`;
    out.drawImage(draft, 0, 0);
    return sprite;
  }
  // Fades that ease in and out over about a second and a half instead of switching.
  const easeEdges = (t, length, edge = 1500) => {
    const e = Math.min(1, (t * length) / edge, ((1 - t) * length) / edge);
    return e <= 0 ? 0 : e * e * (3 - 2 * e);
  };
  function drawSweep(item, t) {
    if (!shaft) return;
    const angle = item.from + (item.to - item.from) * t,
      glow = easeEdges(t, item.length);
    context.save();
    context.globalCompositeOperation = "lighter";
    context.globalAlpha = 0.85 * glow;
    context.translate(moon.x, moon.y);
    context.rotate(angle);
    context.drawImage(shaft, moon.r * 0.92, -shaft.drawHeight / 2, shaft.drawWidth, shaft.drawHeight);
    // A little dust drifting outward inside the light.
    for (let i = 0; i < 9; i++) {
      const run = ((item.dust + i / 9 + t * 0.6) % 1) * shaft.drawWidth * 0.7,
        side = Math.sin(i * 7.3 + t * 9) * shaft.drawHeight * 0.12;
      context.fillStyle = `rgba(255, 225, 210, ${0.5 * glow * (1 - run / (shaft.drawWidth * 0.7))})`;
      context.fillRect(moon.r * 0.92 + run, side, 1.3, 1.3);
    }
    context.restore();
    const x = barHit(angle);
    if (x !== null) showGlint(x, glow * 0.8);
    else if (glint) glint.style.opacity = "0";
  }
  // Lens ghosts: rings and hexagons strung along the line from the sun through the window's centre, toward the
  // player bar, with an anamorphic streak through the sun.
  function drawGhosts(item, t) {
    const fade = Math.sin(Math.min(1, t) * Math.PI) * item.strength;
    const cx = width / 2,
      cy = height / 2;
    context.globalCompositeOperation = "lighter";
    for (const [place, size, red, hexagon] of item.ghosts) {
      const x = moon.x + (cx - moon.x) * place * 2,
        y = moon.y + (cy - moon.y) * place * 2,
        radius = moon.r * size;
      context.fillStyle = red ? `rgba(255, 70, 90, ${0.09 * fade})` : `rgba(220, 225, 235, ${0.07 * fade})`;
      context.strokeStyle = red ? `rgba(255, 110, 120, ${0.16 * fade})` : `rgba(235, 238, 245, ${0.12 * fade})`;
      context.lineWidth = 1;
      context.beginPath();
      if (hexagon)
        for (let side = 0; side <= 6; side++) {
          const turn = (side / 6) * Math.PI * 2 + 0.3;
          context[side ? "lineTo" : "moveTo"](x + Math.cos(turn) * radius, y + Math.sin(turn) * radius);
        }
      else context.arc(x, y, radius, 0, Math.PI * 2);
      context.fill();
      context.stroke();
    }
    const streak = context.createLinearGradient(0, moon.y, width, moon.y);
    streak.addColorStop(0, "rgba(255, 90, 110, 0)");
    streak.addColorStop(Math.min(0.98, Math.max(0.02, moon.x / width)), `rgba(255, 200, 210, ${0.3 * fade})`);
    streak.addColorStop(1, "rgba(255, 90, 110, 0)");
    context.fillStyle = streak;
    context.fillRect(0, moon.y - 1.5, width, 3);
    context.globalCompositeOperation = "source-over";
  }
  const ghosts = strength => ({
    kind: "ghosts",
    start: performance.now(),
    length: 1600,
    strength,
    ghosts: Array.from({ length: 6 }, (_, i) => [
      0.25 + i * 0.17 + random() * 0.05,
      0.03 + random() * 0.09,
      random() < 0.55,
      random() < 0.5,
    ]),
  });
  const schedule = (now, mode) => {
    events.sweep = now + between(random, LIVING.sweep);
    events.prominence = now + between(random, LIVING.prominence);
    events.star = now + between(random, LIVING.shootingStar);
    if (mode !== "full") events.prominence = events.star = events.sweep = Infinity;
  };
  // A loop of red rising from the corona's edge and falling back, fading as it goes.
  function drawProminence(item, t) {
    const grow = Math.sin(Math.min(1, t) * Math.PI);
    const { angle, spread, height: tall } = item;
    const a = { x: moon.x + Math.cos(angle - spread) * moon.r, y: moon.y + Math.sin(angle - spread) * moon.r };
    const b = { x: moon.x + Math.cos(angle + spread) * moon.r, y: moon.y + Math.sin(angle + spread) * moon.r };
    const top = moon.r * (1 + tall * grow);
    const c = { x: moon.x + Math.cos(angle) * top * 1.15, y: moon.y + Math.sin(angle) * top * 1.15 };
    context.lineCap = "round";
    for (const [lineWidth, alpha] of [
      [9, 0.07],
      [4, 0.18],
      [1.6, 0.6],
    ]) {
      context.strokeStyle = `rgba(255, ${lineWidth > 5 ? 40 : 90}, ${lineWidth > 5 ? 70 : 100}, ${alpha * grow})`;
      context.lineWidth = lineWidth;
      context.beginPath();
      context.moveTo(a.x, a.y);
      context.quadraticCurveTo(c.x, c.y, b.x, b.y);
      context.stroke();
    }
  }
  // The diamond ring: the glint on the rim swells into a white star with a long, thin lens streak.
  function drawDiamond(t) {
    const glow = Math.sin(Math.min(1, t) * Math.PI);
    const x = moon.x + moon.r * 0.79,
      y = moon.y - moon.r * 0.62;
    const radius = moon.r * (0.08 + glow * 0.18);
    const flare = context.createRadialGradient(x, y, 0, x, y, radius);
    flare.addColorStop(0, `rgba(255, 255, 255, ${0.95 * glow})`);
    flare.addColorStop(0.25, `rgba(255, 236, 236, ${0.55 * glow})`);
    flare.addColorStop(1, "rgba(255, 120, 140, 0)");
    context.fillStyle = flare;
    context.fillRect(x - radius, y - radius, radius * 2, radius * 2);
    const streak = context.createLinearGradient(0, y, width, y);
    streak.addColorStop(0, "rgba(255, 210, 220, 0)");
    streak.addColorStop(Math.min(0.98, Math.max(0.02, x / width)), `rgba(255, 245, 248, ${0.45 * glow})`);
    streak.addColorStop(1, "rgba(255, 210, 220, 0)");
    context.fillStyle = streak;
    context.fillRect(0, y - 0.75, width, 1.5);
    context.fillStyle = `rgba(255, 255, 255, ${0.35 * glow})`;
    context.fillRect(x - 0.6, y - radius * 1.6, 1.2, radius * 3.2);
  }
  function drawShootingStar(item, t) {
    const head = { x: item.x + item.dx * t, y: item.y + item.dy * t };
    const tail = { x: head.x - item.dx * 0.18, y: head.y - item.dy * 0.18 };
    const fade = Math.sin(Math.min(1, t) * Math.PI);
    const line = context.createLinearGradient(tail.x, tail.y, head.x, head.y);
    line.addColorStop(0, "rgba(230, 232, 240, 0)");
    line.addColorStop(1, `rgba(245, 246, 250, ${0.8 * fade})`);
    context.strokeStyle = line;
    context.lineWidth = 1.2;
    context.beginPath();
    context.moveTo(tail.x, tail.y);
    context.lineTo(head.x, head.y);
    context.stroke();
  }
  function draw(now, dt, mode) {
    const started = performance.now();
    const level = Math.min(1, Math.max(0, bass() || 0)),
      speed = (mode === "calm" ? 0.5 : 1) * (1 + level * 0.8);
    context.setTransform(ratio, 0, 0, ratio, 0, 0);
    context.clearRect(0, 0, width, height);
    // The stars come out as totality nears.
    const cyclePoint = phase(),
      night = totality(cyclePoint);
    context.globalAlpha = 0.3 + 0.7 * night;
    context.drawImage(starLayer, 0, 0, width, height);
    context.globalAlpha = 1;
    // The rays turn very slowly and breathe, a little brighter with the bass.
    // Two sets of shafts drift against each other, the far one dimmer and slower; brighter as totality nears.
    if (rays && raysFar) {
      const size = rays.drawSize,
        turn = mode === "calm" ? 0 : now / 1000,
        // The sun, moon and corona keep their own cycle: the music never moves them.
        glow = (mode === "calm" ? 0.55 : 0.7) + 0.35 * night + 0.12 * Math.sin(now / 5200);
      context.save();
      context.globalCompositeOperation = "lighter";
      context.translate(moon.x, moon.y);
      context.globalAlpha = Math.min(1, glow * 0.55);
      context.rotate(-turn * 0.0035);
      context.drawImage(raysFar, -size / 2, -size / 2, size, size);
      context.rotate(turn * 0.0035 + turn * 0.006);
      context.globalAlpha = Math.min(1, glow);
      context.drawImage(rays, -size / 2, -size / 2, size, size);
      context.restore();
    }
    for (const star of stars) {
      if (!star.twinkle) continue;
      const light = star.light * (0.55 + 0.45 * Math.sin(now / 1000 * star.twinkle + star.phase));
      context.fillStyle = `rgba(235, 238, 246, ${light})`;
      context.fillRect(star.x, star.y, star.size, star.size);
    }
    for (const item of particles) {
      item.phase += dt * item.sway;
      item.x += (item.vx + Math.sin(item.phase) * 6) * dt * speed;
      item.y += item.vy * dt * speed;
      if (item.y < -12 || item.x < -20 || item.x > width + 20) Object.assign(item, particle(false));
      // Passing near the corona, a particle catches its light.
      const near = Math.abs(Math.hypot(item.x - moon.x, item.y - moon.y) / moon.r - 1.25);
      const lit = near < 0.4 ? (0.4 - near) * 1.6 : 0;
      const twinkle = 0.65 + 0.35 * Math.sin(item.phase * 3);
      const alpha = Math.min(1, (item.ember ? 0.35 : 0.22) * twinkle + lit * 0.5 + level * 0.25);
      const size = item.size * (1 + lit * 0.8 + level * 0.4);
      context.fillStyle = item.ember
        ? `rgba(255, ${Math.round(70 + lit * 120)}, ${Math.round(90 + lit * 90)}, ${alpha})`
        : `rgba(220, 224, 232, ${alpha})`;
      context.beginPath();
      context.arc(item.x, item.y, size, 0, Math.PI * 2);
      context.fill();
    }
    if (now >= events.prominence) {
      active.push({
        kind: "prominence",
        start: now,
        length: 4200,
        angle: random() * Math.PI * 2,
        spread: 0.06 + random() * 0.08,
        height: 0.12 + random() * 0.14,
      });
      events.prominence = now + between(random, LIVING.prominence);
    }
    if (now >= events.sweep) {
      // From just right of straight down to past the player bar's far end, slowly.
      active.push({ kind: "sweep", start: now, length: 8000, from: Math.PI * 0.42, to: Math.PI * 0.86, dust: random() });
      events.sweep = now + between(random, LIVING.sweep);
    }
    const hit = level >= LIVING.bassFlare && lastLevel < LIVING.bassFlare;
    if (mode === "full" && hit && now - lastFlare > LIVING.bassFlareGap) {
      lastFlare = now;
      active.push(ghosts(0.6));
    }
    lastLevel = level;
    // The diamond ring, as the cycle passes it: the flash, the lens ghosts and a few small artifacts in the player bar.
    const crossed =
      lastPhase >= 0 &&
      (lastPhase <= cyclePoint
        ? lastPhase < CYCLE.diamond && cyclePoint >= CYCLE.diamond
        : lastPhase < CYCLE.diamond || cyclePoint >= CYCLE.diamond);
    if (mode === "full" && crossed) {
      active.push({ kind: "diamond", start: now, length: 1700 });
      active.push(ghosts(1));
      const places = [0.2 + random() * 0.1, 0.45 + random() * 0.1, 0.75 + random() * 0.1];
      active.push({ kind: "bar-ghosts", start: now, length: 1800, places });
    }
    lastPhase = cyclePoint;
    if (now >= events.star) {
      const fromLeft = random() < 0.5;
      active.push({
        kind: "star",
        start: now,
        length: 900,
        x: fromLeft ? random() * width * 0.4 : width * (0.6 + random() * 0.4),
        y: random() * height * 0.35,
        dx: (fromLeft ? 1 : -1) * width * (0.25 + random() * 0.15),
        dy: height * (0.12 + random() * 0.1),
      });
      events.star = now + between(random, LIVING.shootingStar);
    }
    const before = active.length;
    active = active.filter(item => now - item.start < item.length);
    if (glint && before !== active.length && !active.some(item => item.kind === "sweep")) glint.style.opacity = "0";
    for (const item of active) {
      const t = (now - item.start) / item.length;
      if (item.kind === "prominence") drawProminence(item, t);
      else if (item.kind === "diamond") drawDiamond(t);
      else if (item.kind === "sweep") drawSweep(item, t);
      else if (item.kind === "ghosts") drawGhosts(item, t);
      else if (item.kind === "bar-ghosts") continue;
      else drawShootingStar(item, t);
    }
    drawBar(dt, speed, level);
    const cost = performance.now() - started;
    stats.frames += 1;
    stats.cost += cost;
  }
  const state = () =>
    livingMode({
      eclipse: document.documentElement.dataset.variant === "eclipse",
      living,
      reducedMotion: !!motion?.matches,
      hidden: document.hidden,
      unfocusedFor: blurredAt ? performance.now() - blurredAt : 0,
      stageOpen: document.body.classList.contains("music-stage-open"),
      cinema: document.querySelector("main")?.dataset.page === "cinema",
    });
  let running = "off",
    measured = false;
  function tick(now) {
    frame = 0;
    const mode = state();
    if (mode === "off") return stop();
    if (mode !== running) schedule(now, mode);
    running = mode;
    // At most 30 frames a second: a frame that comes early is skipped. While the window edge is being dragged
    // (ui-motion.js sets is-resizing) the layer holds its last frame, so every new size is drawn quickly.
    // Under Real glass every frame of this layer is bent again by each lens above it, so it draws fewer frames.
    const resizing = document.documentElement.classList.contains("is-resizing"),
      fps = document.documentElement.classList.contains("liquid-lens") ? LIVING.glassFps : LIVING.fps;
    if (!resizing && (!last || now - last >= 1000 / fps - 2)) {
      onFrame();
      draw(now, last ? Math.min(0.1, (now - last) / 1000) : 1 / fps, mode);
      last = now;
    }
    // The next frame is asked for only shortly before it is due. Asking on every display refresh (up to 144 a
    // second) and skipping most made the page produce a frame each time, and every frame restyled each animated
    // part of the sky; between frames the sky's animations run on the compositor alone.
    const due = resizing ? 100 : Math.max(0, 1000 / fps - (performance.now() - last) - 4);
    wait = window.setTimeout(() => {
      wait = 0;
      frame = window.requestAnimationFrame(tick);
    }, due);
  }
  function stop() {
    if (frame) window.cancelAnimationFrame(frame);
    window.clearTimeout(wait);
    frame = 0;
    wait = 0;
    last = 0;
    running = "off";
    if (glint) glint.style.opacity = "0";
    // A still frame stays when the layer stops inside the theme (living background off, reduced motion).
    if (document.documentElement.dataset.variant === "eclipse" && measured && !document.hidden) {
      context.setTransform(ratio, 0, 0, ratio, 0, 0);
      context.clearRect(0, 0, width, height);
      context.drawImage(starLayer, 0, 0, width, height);
    }
  }
  function refresh() {
    if (document.documentElement.dataset.variant !== "eclipse") return stop();
    if (!measured) {
      measure();
      measured = true;
    }
    if (state() === "off") return stop();
    if (!frame && !wait) frame = window.requestAnimationFrame(tick);
  }
  let resizeTimer = 0;
  window.addEventListener("resize", () => {
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(() => {
      if (!measured) return;
      measure();
      if (!frame && !wait) stop();
    }, 200);
  });
  window.addEventListener("blur", () => {
    blurredAt = performance.now();
    setTimeout(refresh, LIVING.unfocusedPause + 100);
  });
  window.addEventListener("focus", () => {
    blurredAt = 0;
    refresh();
  });
  document.addEventListener("visibilitychange", refresh);
  document.addEventListener("deviload-theme-change", refresh);
  motion?.addEventListener?.("change", refresh);
  // The full player and Cinema come and go through classes and the page attribute.
  new window.MutationObserver(refresh).observe(document.body, { attributes: true, attributeFilter: ["class"] });
  const main = document.querySelector("main");
  if (main) new window.MutationObserver(refresh).observe(main, { attributes: true, attributeFilter: ["data-page"] });
  refresh();
  return {
    get living() {
      return living;
    },
    setLiving(on) {
      living = !!on;
      saveLiving(living, storage);
      refresh();
    },
    stats: () => ({ ...stats, average: stats.frames ? stats.cost / stats.frames : 0, mode: running }),
    refresh,
  };
}

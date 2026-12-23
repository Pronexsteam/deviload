// From Deviload's music-room-sync.js by port.mjs.
// The time that has passed counts at the speed the song is played with.
export function roomPosition(packet, elapsed = 0, pace = 1) {
  const state = packet?.state || {},
    position = Number.isFinite(state.position) ? Math.max(0, state.position) : 0;
  const extra = state.playing
    ? (Math.min(30000, Math.max(0, packet.age_ms || 0)) +
        Math.min(4000, Math.max(0, packet.transport_ms || 0)) +
        Math.max(0, elapsed)) /
      1000
    : 0;
  return Math.min(state.duration > 0 ? state.duration : 86400, position + extra * pace);
}
// A film takes seconds to come up at another place, so it is hurried or held back for longer before it is moved.
export function filmCorrection(actual, expected) {
  const drift = expected - actual,
    far = Math.abs(drift);
  if (far > 3) return { seek: expected, rate: 1 };
  const by = far < 0.15 ? 0 : far < 0.5 ? 0.04 : 0.08;
  return { seek: null, rate: drift > 0 ? 1 + by : 1 - by };
}
export function roomCorrection(actual, expected) {
  const drift = expected - actual;
  if (Math.abs(drift) > 1.25) return { seek: expected, rate: 1 };
  return { seek: null, rate: Math.abs(drift) < 0.12 ? 1 : drift > 0 ? 1.025 : 0.975 };
}

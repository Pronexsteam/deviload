import test from "node:test";
import assert from "node:assert/strict";
import { roomPosition, roomCorrection } from "../js/room.mjs";
const packet = { state: { position: 20, duration: 100, playing: true }, age_ms: 400, transport_ms: 100 };
test("the place of the leader's song moves on at the speed it is played with", () => {
  assert.equal(roomPosition(packet, 1500), 22);
  assert.equal(roomPosition(packet, 1500, 0.85), 21.7);
  assert.equal(roomPosition(packet, 1500, 1.25), 22.5);
  assert.equal(roomPosition({ ...packet, state: { ...packet.state, playing: false } }, 1500, 1.25), 20);
  assert.equal(roomPosition({ ...packet, state: { ...packet.state, position: 99.5 } }, 1500, 1.25), 100);
});
test("a guest who is right about the speed needs no jump", () => {
  assert.deepEqual(roomCorrection(21.7, roomPosition(packet, 1500, 0.85)), { seek: null, rate: 1 });
});

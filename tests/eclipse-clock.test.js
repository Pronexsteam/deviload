import test from "node:test";
import assert from "node:assert/strict";
import { createSkyClock, isGlinting, isSkyAnimation } from "../src/eclipse-clock.js";

const animation = (animationName, currentTime = 0, inSky = false) => ({
  animationName,
  currentTime,
  playState: "running",
  effect: { target: { closest: () => (inSky ? {} : null) } },
  pause() {
    this.playState = "paused";
  },
});
const page = animations => ({
  hidden: false,
  documentElement: { dataset: { variant: "eclipse" }, classList: { contains: () => false } },
  getAnimations: () => animations,
});

test("the slow sky moves ten times a second, by as much as the time that passed", () => {
  const spin = animation("eclipse-spin", 5000),
    record = animation("picture-disc", 0),
    clock = createSkyClock({ document: page([spin, record]) });
  assert.equal(clock.step(1000), true);
  assert.equal(spin.playState, "paused");
  assert.equal(record.playState, "running", "what is not the sky is left alone");
  assert.equal(clock.step(1050), false, "not due yet");
  assert.equal(spin.currentTime, 5000);
  clock.step(1100);
  assert.equal(spin.currentTime, 5100);
  spin.currentTime = 40;
  spin.playState = "running";
  clock.step(1200);
  clock.step(1300);
  assert.equal(spin.currentTime, 140, "one set going again is taken over from its new place");
  spin.playState = "idle";
  clock.step(1400);
  assert.equal(clock.held, 0);
});

test("the cycle's own animations rest with the living background off, and nothing moves out of sight", () => {
  let cycling = true;
  const moon = animation(undefined, 0, true),
    document = page([moon]),
    clock = createSkyClock({ document, cycling: () => cycling });
  assert.equal(isSkyAnimation(moon), true);
  assert.equal(isSkyAnimation(animation(undefined)), false);
  clock.step(0);
  cycling = false;
  moon.currentTime = 777;
  clock.step(100);
  clock.step(200);
  assert.equal(moon.currentTime, 777);
  document.hidden = true;
  assert.equal(clock.step(900), false);
});

test("the glint on the record is quick only while it shows", () => {
  assert.equal(isGlinting(1000), false);
  assert.equal(isGlinting(17000 * 3 + 16000), true);
  const clock = createSkyClock({ document: page([animation("eclipse-vinyl-glint", 16000)]) });
  clock.step(0);
  assert.equal(clock.step(33), true);
});

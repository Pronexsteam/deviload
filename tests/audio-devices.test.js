import test from "node:test";
import assert from "node:assert/strict";
globalThis.document = { documentElement: { lang: "en" }, addEventListener() {}, querySelectorAll: () => [] };
const { createAudioDevices, DEVICES_KEY, readDevices } = await import("../src/audio-devices.js");

const device = (kind, deviceId, label) => ({ kind, deviceId, label });
function setup(saved) {
  const values = new Map(saved ? [[DEVICES_KEY, JSON.stringify(saved)]] : []),
    listeners = {};
  const media = {
    devices: [
      device("audiooutput", "default", "Default - Speakers"),
      device("audiooutput", "s1", "Speakers"),
      device("audiooutput", "h1", "Headphones"),
      device("audioinput", "m1", "Desk microphone"),
    ],
    enumerateDevices: async () => media.devices,
    addEventListener: (name, fn) => (listeners[name] = fn),
  };
  const storage = { getItem: key => values.get(key) ?? null, setItem: (key, value) => values.set(key, value) };
  const player = () => ({ sinkId: "", moves: 0, async setSinkId(id) { this.moves++; this.sinkId = id; } });
  return { media, storage, listeners, player, values, devices: createAudioDevices({ storage, media }) };
}
const settle = () => new Promise(resolve => setTimeout(resolve, 0));

test("a chosen output is applied to every player at once, kept, and given to later ones", async () => {
  const h = setup();
  await h.devices.ready;
  const one = h.devices.follow(h.player());
  assert.deepEqual(h.devices.list("output").map(item => item.label), ["Speakers", "Headphones"]);
  await h.devices.choose("output", "h1");
  assert.equal(one.sinkId, "h1");
  const later = h.devices.follow(h.player());
  await settle();
  assert.equal(later.sinkId, "h1");
  assert.deepEqual(readDevices(h.storage).output, { id: "h1", label: "Headphones" });
  await h.devices.choose("output", "");
  assert.equal(one.sinkId, "", "back to the system's own");
});

test("an unplugged device gives way to the system's own and takes over again when it returns", async () => {
  const h = setup({ output: { id: "h1", label: "Headphones" } });
  const player = h.devices.follow(h.player());
  await h.devices.ready;
  assert.equal(player.sinkId, "h1");
  const all = h.media.devices;
  h.media.devices = all.filter(item => item.deviceId !== "h1");
  await h.listeners.devicechange();
  assert.equal(player.sinkId, "");
  assert.equal(h.devices.chosen("output").label, "Headphones", "the choice is remembered");
  h.media.devices = [...h.media.devices, device("audiooutput", "h2", "Headphones")];
  await h.listeners.devicechange();
  assert.equal(player.sinkId, "h2", "found by name under a new id");
});

test("the microphone is asked for exactly, and only while it is connected", async () => {
  const h = setup({ input: { id: "m1", label: "Desk microphone" } });
  await h.devices.ready;
  assert.deepEqual(h.devices.microphone(), { deviceId: { exact: "m1" } });
  h.media.devices = [];
  await h.listeners.devicechange();
  assert.deepEqual(h.devices.microphone(), {});
  assert.equal(h.devices.named(), false);
});

test("a player that refuses the device keeps playing, and damaged settings mean the system's own", async () => {
  const h = setup({ output: { id: "h1", label: "Headphones" } });
  await h.devices.ready;
  h.devices.follow({ sinkId: "", setSinkId: async () => { throw new Error("busy"); } });
  h.devices.follow({});
  await settle();
  assert.deepEqual(readDevices({ getItem: () => "{broken" }), { output: null, input: null });
});

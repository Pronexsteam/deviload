// Turns ten seconds of sound into the fingerprint, off the window's own thread.
import { shazamSignature } from "./signature.mjs";
const table = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
WorkerScript.onMessage = function (message) {
  const text = message.sound, value = new Uint8Array(128);
  for (let n = 0; n < 64; n++) value[table.charCodeAt(n)] = n;
  const size = Math.floor((text.length * 3) / 4) - (text.endsWith("==") ? 2 : text.endsWith("=") ? 1 : 0), bytes = new Uint8Array(size + 3);
  for (let i = 0, at = 0; i < text.length; i += 4) {
    const n = (value[text.charCodeAt(i)] << 18) | (value[text.charCodeAt(i + 1)] << 12) | (value[text.charCodeAt(i + 2)] << 6) | value[text.charCodeAt(i + 3)];
    bytes[at++] = n >> 16; bytes[at++] = (n >> 8) & 255; bytes[at++] = n & 255;
  }
  const samples = new Int16Array(size >> 1);
  let loud = 0;
  for (let n = 0; n < samples.length; n++) { const v = bytes[n * 2] | (bytes[n * 2 + 1] << 8); samples[n] = v > 32767 ? v - 65536 : v; loud = Math.max(loud, Math.abs(samples[n])); }
  const mark = shazamSignature(samples);
  WorkerScript.sendMessage({ uri: mark.uri, samplems: mark.samplems, peaks: mark.peaks, loud: loud });
};

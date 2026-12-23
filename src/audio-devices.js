import { t, onLanguageChange } from "./i18n.js";

// Which speakers play and which microphone listens. The choice is kept on this computer and applied at once; a
// device that is unplugged gives way to the system's own, and comes back by itself when it is plugged in again.
export const DEVICES_KEY = "deviload-audio-devices-v1";
const KINDS = { output: "audiooutput", input: "audioinput" };

export function readDevices(storage = globalThis.localStorage) {
  let raw = null;
  try {
    raw = JSON.parse(storage?.getItem(DEVICES_KEY) || "null");
  } catch {
    /* Damaged settings mean the system's own devices. */
  }
  const one = value =>
    value && typeof value.id === "string" && value.id
      ? { id: value.id.slice(0, 200), label: String(value.label || "").slice(0, 200) }
      : null;
  return { output: one(raw?.output), input: one(raw?.input) };
}

/** The chosen device among those connected: by id, or by name when the browser gave it a new id. */
export const findDevice = (list, wanted) =>
  (wanted &&
    (list.find(device => device.id === wanted.id) ||
      (wanted.label && list.find(device => device.label === wanted.label)))) ||
  null;

/** Connected devices of one kind, without the browser's own "default" entries, which repeat a real device. */
export const namedDevices = (devices, kind) =>
  devices
    .filter(
      device =>
        device.kind === KINDS[kind] &&
        device.deviceId &&
        device.label &&
        !["default", "communications"].includes(device.deviceId),
    )
    .map(device => ({ id: device.deviceId, label: device.label }));

export function createAudioDevices({
  storage = globalThis.localStorage,
  media = globalThis.navigator?.mediaDevices,
  onError = () => {},
} = {}) {
  const outputs = new Set(),
    listeners = new Set();
  let saved = readDevices(storage),
    known = [];
  const changed = () => listeners.forEach(listener => listener());
  async function refresh() {
    try {
      known = (await media?.enumerateDevices?.()) || [];
    } catch {
      known = [];
    }
    changed();
  }
  const list = kind => namedDevices(known, kind);
  const sink = () => findDevice(list("output"), saved.output)?.id || "";
  async function route(target) {
    if (typeof target.setSinkId !== "function" || (target.sinkId || "") === sink()) return;
    try {
      await target.setSinkId(sink());
    } catch (error) {
      // The sound stays where it was; an unplugged device is dealt with by the next device change.
      if (error?.name !== "AbortError") onError(error);
    }
  }
  // Players that are part of the page are found there, so ones made and dropped along the way are not kept alive.
  const page = globalThis.document,
    shown = () => [...(page?.querySelectorAll?.("audio,video") || [])];
  const routeAll = () => Promise.all([...new Set([...outputs, ...shown()])].map(route));
  page?.addEventListener?.("play", event => route(event.target), true);
  media?.addEventListener?.("devicechange", () => refresh().then(routeAll));
  globalThis.addEventListener?.("storage", event => {
    if (event.key !== DEVICES_KEY) return;
    saved = readDevices(storage);
    changed();
    routeAll();
  });
  const ready = refresh().then(routeAll);
  return {
    ready,
    refresh,
    list,
    /** Whether the names are known; the browser tells them only once the microphone is allowed. */
    named: () => known.some(device => device.label),
    chosen: kind => saved[kind],
    connected: kind => findDevice(list(kind), saved[kind]),
    route,
    /** A player or a sound graph that follows the chosen speakers from now on. */
    follow(target) {
      outputs.add(target);
      route(target);
      return target;
    },
    async choose(kind, id) {
      const device = list(kind).find(item => item.id === id) || null;
      saved = { ...saved, [kind]: device };
      try {
        storage?.setItem(DEVICES_KEY, JSON.stringify(saved));
      } catch {
        /* Kept for this session. */
      }
      changed();
      if (kind === "output") await routeAll();
    },
    /** What getUserMedia needs to listen to the chosen microphone; nothing means the system's own. */
    microphone() {
      const device = findDevice(list("input"), saved.input);
      return device ? { deviceId: { exact: device.id } } : {};
    },
    /** Opens the microphone for a moment, which is what makes the browser tell the names. Nothing is recorded. */
    async reveal() {
      const stream = await media.getUserMedia({ audio: true });
      for (const track of stream.getTracks()) track.stop();
      await refresh();
      await routeAll();
    },
    onChange(listener) {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
  };
}

let shared = null;
/** The one set of devices of this window. */
export const audioDevices = () => (shared ||= createAudioDevices());

/** A row with a list of devices; before their names are known, a button that asks for them. */
export function deviceRow(kind, { devices = audioDevices(), notify = () => {} } = {}) {
  const row = document.createElement("div"),
    label = document.createElement("label"),
    caption = document.createElement("span"),
    select = document.createElement("select"),
    reveal = document.createElement("button");
  row.className = "audio-device-row";
  reveal.type = "button";
  reveal.className = "outline small";
  label.append(caption, select);
  row.append(label, reveal);
  function refresh() {
    const title = kind === "output" ? t("Play sound on") : t("Listen with"),
      wanted = devices.chosen(kind),
      connected = devices.connected(kind),
      choices = [["", t("System default")], ...devices.list(kind).map(item => [item.id, item.label])];
    if (wanted && !connected) choices.push(["gone", t("{device} (not connected)", { device: wanted.label })]);
    caption.textContent = select.ariaLabel = title;
    select.replaceChildren(
      ...choices.map(([value, text]) =>
        Object.assign(document.createElement("option"), { value, textContent: text }),
      ),
    );
    select.value = connected ? connected.id : wanted ? "gone" : "";
    const named = devices.named();
    select.hidden = !named;
    reveal.hidden = named;
    reveal.textContent = t("Choose a device");
    reveal.title = t(
      "The names of the devices are shown once the microphone is allowed. Nothing is recorded.",
    );
  }
  select.addEventListener("change", () => {
    if (select.value !== "gone") devices.choose(kind, select.value);
  });
  reveal.addEventListener("click", async () => {
    reveal.disabled = true;
    try {
      await devices.reveal();
    } catch {
      notify(t("No microphone is available. Allow Deviload to use it in Windows privacy settings."), true);
    } finally {
      reveal.disabled = false;
    }
  });
  refresh();
  devices.onChange(refresh);
  onLanguageChange(refresh);
  return row;
}

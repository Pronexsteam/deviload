// The voice DJ: now and then, as one song gives way to the next, a short pre-recorded line (src/assets/dj) plays
// over the start of the new song while the music steps back by 10 dB. It greets the first song of a session for
// the time of day, notices the song of the week, a new release, a forgotten favourite, a run of skips, a long
// session, DJ mix changing the energy, a daylist and the sleep timer (music-voice-dj-model.js chooses).
// Off until the listener turns it on: a button on the player, a block in music settings and a one-time card on
// the home lead to it. It keeps quiet in the Focus mood, while another app plays sound, while casting and in a
// listening room as a guest. Russian lines for the Russian interface, English for the others.
import { t, onLanguageChange, language } from "./i18n.js";
import { DJ_LINES } from "./music-voice-dj-lines.js";
import { audioDevices } from "./audio-devices.js";
import {
  readVoiceDj,
  nextGap,
  chooseLine,
  quietReason,
  DJ_KEY,
  DJ_DUCK,
  DJ_SESSION_GAP,
} from "./music-voice-dj-model.js";

export const DJ_CARD_KEY = "deviload-music-voice-dj-card";

export const voiceLineUrl = (id, lang = language()) => `assets/dj/${lang === "ru" ? "ru" : "en"}/${id}.mp3`;

export function createVoiceDj({
  storage = globalThis.localStorage,
  decks,
  getAudio,
  getLevel = () => 1,
  quiet = () => ({}),
  button,
  notify = () => {},
  makeAudio = () => new Audio(),
  now = Date.now,
  random = Math.random,
  schedule = setInterval,
}) {
  let settings = readVoiceDj(null);
  try {
    settings = readVoiceDj(JSON.parse(storage?.getItem(DJ_KEY) || "null"));
  } catch {
    /* Defaults: off. */
  }
  const listeners = new Set();
  function save() {
    try {
      storage?.setItem(DJ_KEY, JSON.stringify(settings));
    } catch {
      /* Kept for this session. */
    }
    for (const listener of listeners) listener(settings);
  }
  // A listening session: the lines spoken in it, songs since the last line and the time played.
  let session = null;
  const freshSession = () => ({
    used: new Set(),
    songsSince: 0,
    gap: nextGap(settings.frequency, random),
    skipStreak: 0,
    playedMs: 0,
    lastPlaying: now(),
  });
  // Moments waiting for the next change of song.
  let pending = { daylist: "", sleep: "", focusStart: false };
  let speaking = null,
    waiting = 0,
    lastTick = now();
  // Time played counts toward the long-session lines; a long pause ends the session.
  schedule(() => {
    const time = now(),
      audio = getAudio();
    if (session && audio && !audio.paused) {
      session.playedMs += Math.min(10000, time - lastTick);
      session.lastPlaying = time;
    }
    lastTick = time;
  }, 5000);
  const ended = () => !session || now() - session.lastPlaying > DJ_SESSION_GAP;

  // --- The voice ---------------------------------------------------------------------------------------------
  const buttons = new Set();
  let pulse = null,
    pulseFrame = 0;
  function setSpeaking(on, level = 0) {
    for (const node of buttons) {
      node.classList.toggle("is-speaking", on);
      node.style.setProperty("--dj-level", on ? String(Math.round(level * 100) / 100) : "0");
    }
  }
  // The button moves with the voice itself when the page can listen to it; otherwise a gentle steady pulse.
  function follow(voice) {
    try {
      const Context = window.AudioContext || window.webkitAudioContext;
      if (!Context) return;
      pulse ||= { context: new Context() };
      if (pulse.context.state !== "running") {
        pulse.context.resume().catch(() => {});
        return;
      }
      const source = pulse.context.createMediaElementSource(voice),
        analyser = pulse.context.createAnalyser();
      analyser.fftSize = 512;
      source.connect(analyser);
      analyser.connect(pulse.context.destination);
      const data = new Uint8Array(analyser.fftSize);
      const frame = () => {
        if (speaking?.voice !== voice) {
          source.disconnect();
          analyser.disconnect();
          return;
        }
        analyser.getByteTimeDomainData(data);
        let energy = 0;
        for (const value of data) energy += ((value - 128) / 128) ** 2;
        setSpeaking(true, Math.min(1, Math.sqrt(energy / data.length) * 4));
        pulseFrame = requestAnimationFrame(frame);
      };
      pulseFrame = requestAnimationFrame(frame);
      for (const node of buttons) node.classList.add("is-following");
    } catch {
      /* The steady pulse stays. */
    }
  }
  function finish(voice) {
    if (speaking?.voice !== voice) return;
    clearTimeout(speaking.timer);
    speaking = null;
    cancelAnimationFrame(pulseFrame);
    for (const node of buttons) node.classList.remove("is-following");
    setSpeaking(false);
    decks?.duck?.(1, 0.9);
    voice.pause();
  }
  /** Plays one line over the music, which steps back while the voice speaks. [count] marks it as spoken. */
  function speak(line, { count = true } = {}) {
    if (!line || speaking) return false;
    const voice = makeAudio();
    audioDevices().route(voice);
    voice.preload = "auto";
    voice.src = voiceLineUrl(line.id);
    voice.volume = Math.max(0, Math.min(1, settings.volume * Math.min(1, getLevel() * 1.15 + 0.05)));
    speaking = { voice, line, timer: setTimeout(() => finish(voice), 15000) };
    if (count && session) {
      session.used.add(line.id);
      session.songsSince = 0;
      session.gap = nextGap(settings.frequency, random);
    }
    voice.addEventListener("ended", () => finish(voice));
    voice.addEventListener("error", () => finish(voice));
    const audio = getAudio();
    if (audio && !audio.paused) decks?.duck?.(DJ_DUCK, 0.35);
    setSpeaking(true, 0.4);
    follow(voice);
    Promise.resolve(voice.play()).catch(() => finish(voice));
    return true;
  }
  // The music paused or stopped by the listener: the voice stops too.
  for (const node of decks?.nodes || [])
    node.addEventListener("pause", () => {
      if (speaking && node === getAudio()) finish(speaking.voice);
    });
  const silent = () => quietReason({ ...quiet(), enabled: settings.enabled, speaking: !!speaking });

  // --- Changes of song ---------------------------------------------------------------------------------------
  /**
   * Called as playback moves to another song. [to] is the song coming, [skipped] whether the last one was skipped,
   * [energy] DJ mix's change of energy, [moodChange] whether the queue changed character, [tempo] the new song's.
   */
  function transition({ to, skipped = false, track = {}, energy = "", moodChange = false, tempo = 0 } = {}) {
    if (!to?.id) return;
    // A line still waiting for the last song to start is dropped: this song is another moment.
    clearInterval(waiting);
    const first = ended();
    if (first) session = freshSession();
    session.skipStreak = skipped ? session.skipStreak + 1 : 0;
    session.songsSince += 1;
    const events = pending;
    pending = { daylist: "", sleep: "", focusStart: false };
    if (!settings.enabled) return;
    const line = chooseLine(
      DJ_LINES,
      {
        time: now(),
        first,
        songsSince: session.songsSince,
        gap: session.gap,
        sessionMinutes: session.playedMs / 60000,
        skipStreak: session.skipStreak,
        track,
        energy,
        moodChange: moodChange && !first,
        tempo,
        ...events,
      },
      { used: session.used, random },
    );
    if (!line) return;
    if (line.kind === "skip") session.skipStreak = 0;
    // The line plays once the new song is really playing, over its first seconds.
    const started = now();
    waiting = setInterval(() => {
      const audio = getAudio();
      if (now() - started > 25000) return clearInterval(waiting);
      if (!audio || audio.paused || audio.readyState < 3 || audio.currentTime < 0.6) return;
      clearInterval(waiting);
      // In the Focus mood the DJ says only that it will keep quiet, once.
      const reason = silent();
      if (!reason || (reason === "focus" && line.kind === "focus")) speak(line);
    }, 250);
  }
  /** A moment for the next change of song: "daylist-start", "daylist-changed", "sleep-ending" or "focus". */
  function expect(kind) {
    if (kind === "daylist-start") pending.daylist = "start";
    else if (kind === "daylist-changed") pending.daylist = "changed";
    else if (kind === "sleep-ending") pending.sleep = "ending";
    else if (kind === "focus") pending.focusStart = true;
  }
  /** A moment the DJ answers at once over the music: "sleep" (the timer set). */
  function react(kind) {
    const audio = getAudio();
    if (!settings.enabled || silent() || !audio || audio.paused) return;
    if (ended()) session = freshSession();
    const line = chooseLine(
      DJ_LINES,
      { time: now(), songsSince: 0, gap: Infinity, sleep: kind === "sleep" ? "on" : "" },
      { used: session.used, random },
    );
    if (line?.kind === "sleep") speak(line);
  }
  /** One line to hear what the DJ sounds like, whether or not it is on. */
  function sample() {
    if (speaking) finish(speaking.voice);
    const line =
      chooseLine(DJ_LINES, { time: now(), first: true }, { random }) ||
      DJ_LINES.find(line => line.kind === "generic");
    return speak(line, { count: false });
  }
  function setEnabled(value) {
    settings = { ...settings, enabled: !!value };
    if (!settings.enabled && speaking) finish(speaking.voice);
    save();
  }

  // --- Controls ----------------------------------------------------------------------------------------------
  /** The DJ button for the player: lit while on, pulsing while the DJ speaks. */
  function playerButton() {
    const node = button(t("Voice DJ"), "broadcast", () => {
      setEnabled(!settings.enabled);
      notify(
        settings.enabled ? t("Voice DJ is on. It talks between songs now and then.") : t("Voice DJ is off."),
      );
      // Turned on, it says hello at once, so the listener knows what to expect.
      if (settings.enabled) sample();
    });
    node.classList.add("music-voice-dj-button");
    buttons.add(node);
    const sync = () => {
      const label = settings.enabled ? t("Voice DJ is on") : t("Voice DJ");
      node.title = node.ariaLabel = label;
      node.setAttribute("aria-pressed", String(settings.enabled));
    };
    sync();
    listeners.add(sync);
    onLanguageChange(sync);
    return node;
  }
  /** The "Voice DJ" block of music settings: on and off, how often, how loud, and a sample. */
  function settingsBlock() {
    const box = document.createElement("fieldset"),
      legend = document.createElement("legend"),
      enable = document.createElement("label"),
      enableInput = document.createElement("input"),
      enableText = document.createElement("span"),
      often = document.createElement("label"),
      oftenText = document.createElement("span"),
      oftenInput = document.createElement("select"),
      loud = document.createElement("label"),
      loudText = document.createElement("span"),
      loudInput = document.createElement("input"),
      note = document.createElement("p");
    box.className = "music-catalog-context music-voice-dj-settings";
    enableInput.type = "checkbox";
    enableInput.id = "music-voice-dj";
    enable.append(enableInput, enableText);
    often.className = "music-voice-dj-row";
    often.append(oftenText, oftenInput);
    loud.className = "music-voice-dj-row";
    loudInput.type = "range";
    loudInput.min = "0.1";
    loudInput.max = "1";
    loudInput.step = "0.05";
    loud.append(loudText, loudInput);
    note.className = "music-yield-note";
    const sampleButton = button(
      t("Play a sample"),
      null,
      () => sample(),
      "outline small music-voice-dj-sample",
    );
    box.append(legend, enable, often, loud, sampleButton, note);
    enableInput.addEventListener("change", () => setEnabled(enableInput.checked));
    oftenInput.addEventListener("change", () => {
      settings = readVoiceDj({ ...settings, frequency: oftenInput.value });
      if (session) session.gap = nextGap(settings.frequency, random);
      save();
    });
    loudInput.addEventListener("input", () => {
      settings = readVoiceDj({ ...settings, volume: Number(loudInput.value) });
      if (speaking)
        speaking.voice.volume = Math.min(1, settings.volume * Math.min(1, getLevel() * 1.15 + 0.05));
      save();
    });
    const labels = () => {
      legend.textContent = t("Voice DJ");
      enableText.textContent = t("Talk between songs now and then");
      oftenText.textContent = t("How often");
      oftenInput.replaceChildren(
        ...[
          ["rare", t("Rarely")],
          ["sometimes", t("Sometimes")],
          ["often", t("Often")],
        ].map(([value, text]) => {
          const option = document.createElement("option");
          option.value = value;
          option.textContent = text;
          return option;
        }),
      );
      loudText.textContent = t("Voice volume");
      loudInput.ariaLabel = t("Voice volume");
      sampleButton.textContent = sampleButton.title = sampleButton.ariaLabel = t("Play a sample");
      note.textContent = t(
        "Short recorded lines in Russian or English, never song names. Quiet in the Focus mood, while another app plays sound and while casting.",
      );
      sync();
    };
    const sync = () => {
      enableInput.checked = settings.enabled;
      oftenInput.value = settings.frequency;
      loudInput.value = String(settings.volume);
      oftenInput.disabled = loudInput.disabled = !settings.enabled;
    };
    labels();
    listeners.add(sync);
    onLanguageChange(labels);
    return box;
  }
  /** The one-time "New: Voice DJ" card for the home, until it is answered. Null once it has been. */
  function homeCard() {
    try {
      if (storage?.getItem(DJ_CARD_KEY) || settings.enabled) return null;
    } catch {
      return null;
    }
    const card = document.createElement("section"),
      text = document.createElement("div"),
      title = document.createElement("strong"),
      body = document.createElement("span"),
      actions = document.createElement("div");
    card.className = "music-voice-dj-card";
    text.className = "music-voice-dj-card-text";
    title.textContent = t("New: Voice DJ");
    body.textContent = t(
      "Now and then a voice between songs: a greeting for the time of day, your song of the week, a new release from an artist you play.",
    );
    text.append(title, body);
    const done = () => {
      try {
        storage?.setItem(DJ_CARD_KEY, "1");
      } catch {
        /* Shown again next time. */
      }
      card.remove();
    };
    actions.className = "music-voice-dj-card-actions";
    actions.append(
      button(t("Play a sample"), null, () => sample(), "outline small"),
      button(
        t("Turn on"),
        "broadcast",
        () => {
          setEnabled(true);
          notify(t("Voice DJ is on. It talks between songs now and then."));
          done();
        },
        "music-primary music-text-button",
      ),
      button(t("Not now"), null, done, "quiet"),
    );
    const icon = document.createElement("span");
    icon.className = "music-voice-dj-card-icon";
    icon.append(Object.assign(document.createElement("span"), { className: "icon" }));
    icon.firstChild.dataset.icon = "broadcast";
    icon.firstChild.setAttribute("aria-hidden", "true");
    card.append(icon, text, actions);
    return card;
  }
  return {
    get settings() {
      return settings;
    },
    get speaking() {
      return !!speaking;
    },
    transition,
    expect,
    react,
    sample,
    setEnabled,
    playerButton,
    settingsBlock,
    homeCard,
  };
}

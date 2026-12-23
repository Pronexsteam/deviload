import { t, onLanguageChange } from "./i18n.js";
import { createLean } from "./music-lean.js";
import { arrangeScene, artistFaces } from "./music-scene-model.js";

// The stage of the Devil Music home. The cover of the song is the moon of an eclipse, its corona in the colour of the
// theme; the songs around it hang in depth on both sides, so a new song flies into the middle instead of being
// swapped. Under it, the doors: what Devil Music can do besides playing, each with a picture of its own.
// Nothing here moves by itself: only a change of song and the pointer do.

const make = (tag, className = "", text = "") => {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text) node.textContent = text;
  return node;
};

export function createMusicScene({ cover, button, onPlay, onWave, onLyrics, onClip }) {
  const root = make("section", "dm-scene"),
    space = make("div", "dm-space"),
    ring = make("div", "dm-ring"),
    corona = make("span", "dm-corona brand-mark-ui"),
    story = make("div", "dm-story"),
    eyebrow = make("span", "dm-eyebrow"),
    title = make("h2", "dm-title"),
    artist = make("p", "dm-artist"),
    actions = make("div", "dm-actions");
  // The corona brightens with the bass together with the app's marks (theme-eclipse.js).
  corona.setAttribute("aria-hidden", "true");
  corona.append(make("i", "dm-corona-rim"), make("i", "dm-corona-rays"), make("i", "brand-mark-flare"));
  const main = button(t("Play"), "play", () => state.item && onPlay(state.item), "dm-play primary"),
    mainLabel = make("span");
  main.append(mainLabel);
  const act = (label, glyph, action) => {
    const node = button(label(), glyph, action, "dm-act"),
      text = make("span", "", label());
    node.append(text);
    onLanguageChange(() => (text.textContent = node.title = node.ariaLabel = label()));
    return node;
  };
  const wave = act(
      () => t("Find my rhythm"),
      "shuffle",
      () => onWave(),
    ),
    words = act(
      () => t("Lyrics"),
      "music-notes",
      () => onLyrics(),
    ),
    clip = act(
      () => t("Music video"),
      "video-camera",
      () => onClip(),
    );
  actions.append(main, wave, words, clip);
  story.append(eyebrow, title, artist, actions);
  ring.append(corona);
  space.append(ring);
  root.append(space, story);

  const sleeves = new Map();
  let state = { item: null, playing: false, resume: false },
    shown = "";
  function sleeve(item) {
    const node = button(item.title, null, () => state.item && onPlay(item), "dm-sleeve");
    // The reflection is a second, turned picture: -webkit-box-reflect was drawn anew with every frame of the page.
    const floor = make("span", "dm-reflection");
    floor.setAttribute("aria-hidden", "true");
    floor.append(cover(item, "", 160));
    node.replaceChildren(cover(item, "", 480), floor);
    return node;
  }
  function arrange(list) {
    const key = list.map(({ item, slot }) => `${slot}:${item.id}`).join("|");
    if (key === shown) return;
    shown = key;
    const wanted = new Map(list.map(entry => [entry.item.id, entry]));
    for (const [id, node] of sleeves)
      if (!wanted.has(id)) {
        sleeves.delete(id);
        node.remove();
      }
    for (const { item, slot } of list) {
      let node = sleeves.get(item.id);
      if (!node) {
        node = sleeve(item);
        sleeves.set(item.id, node);
        ring.append(node);
      }
      // A kept node changes its place, and CSS flies it there.
      node.dataset.slot = String(slot);
      node.tabIndex = Math.abs(slot) > 1 ? -1 : 0;
      node.title = node.ariaLabel = t("Play {title}", { title: item.title });
    }
  }
  function label() {
    const { item, playing, resume } = state;
    eyebrow.textContent = playing
      ? t("NOW PLAYING")
      : resume
        ? t("CONTINUE LISTENING")
        : t("Your next listen");
    mainLabel.textContent = playing ? t("Open player") : t("Play");
    main.title = main.ariaLabel = mainLabel.textContent;
    main.querySelector(".icon").dataset.icon = playing ? "arrows-out" : "play";
    root.classList.toggle("is-playing", playing);
    root.classList.toggle("has-track", !!item);
    title.textContent = item?.title || t("Start with music you love");
    title.classList.toggle("is-long", title.textContent.length > 26);
    title.classList.toggle("is-very-long", title.textContent.length > 44);
    artist.textContent = item ? (item.artists || []).join(", ") : t("Search for an artist or start a mix.");
    main.hidden = !item;
    words.hidden = clip.hidden = !item || !resume;
  }
  function update({ item = null, playing = false, resume = false, queue = [], others = [] } = {}) {
    state = { item, playing, resume };
    label();
    arrange(arrangeScene({ item, queue, others }));
  }
  onLanguageChange(label);

  // The whole ring leans towards the pointer.
  const lean = createLean(
    (x, y, settled) => {
      ring.style.transform =
        settled && !x && !y ? "" : `rotateX(${x.toFixed(2)}deg) rotateY(${y.toFixed(2)}deg)`;
    },
    { stiffness: 0.05, damping: 0.8 },
  );
  let box = null;
  root.addEventListener("pointerenter", () => (box = root.getBoundingClientRect()));
  root.addEventListener("pointermove", event => {
    if (event.pointerType === "touch") return;
    box ||= root.getBoundingClientRect();
    lean.to(
      (0.5 - (event.clientY - box.top) / box.height) * 7,
      ((event.clientX - box.left) / box.width - 0.5) * 12,
    );
  });
  root.addEventListener("pointerleave", () => {
    box = null;
    lean.release();
  });
  label();
  return { root, update };
}

// The pictures on the doors: two layers each, the front one standing off the glass.
const PICTURES = {
  clip: [
    '<path d="M18 26h84v52H18z"/><path d="M18 36h84M30 26l-7 10M46 26l-7 10M62 26l-7 10M78 26l-7 10M94 26l-7 10"/>',
    '<path class="solid" d="M51 45v24l21-12z"/>',
  ],
  map: [
    '<path d="M22 66 44 34l24 20 30-24M68 54l14 24M44 34l-8 48"/>',
    '<circle class="solid" cx="44" cy="34" r="8"/><circle class="solid" cx="68" cy="54" r="11"/><circle class="solid" cx="98" cy="30" r="6"/><circle class="solid" cx="22" cy="66" r="5"/><circle class="solid" cx="82" cy="78" r="5"/><circle class="solid" cx="36" cy="82" r="3"/>',
  ],
  dj: [
    '<path d="M38 50a22 22 0 0 0 44 0M60 72v16M46 88h28M22 38v24M12 46v8M98 38v24M108 46v8"/>',
    '<rect class="solid" x="48" y="16" width="24" height="46" rx="12"/>',
  ],
  room: [
    '<circle cx="44" cy="52" r="32"/><circle cx="44" cy="52" r="20"/><circle cx="44" cy="52" r="5"/>',
    '<circle class="solid" cx="82" cy="58" r="26"/><circle class="hole" cx="82" cy="58" r="6"/>',
  ],
  listen: [
    '<circle cx="60" cy="52" r="42"/><circle cx="60" cy="52" r="29"/>',
    '<path class="bold" d="M42 46v12M51 38v28M60 28v48M69 38v28M78 46v12"/>',
  ],
  cast: [
    '<path d="M16 24h88v54H62M16 36v-12"/>',
    '<path class="bold" d="M16 52a26 26 0 0 1 26 26M16 38a40 40 0 0 1 40 40"/><circle class="solid" cx="19" cy="76" r="5"/>',
  ],
};
// The covers on a door: which pictures it takes and how many. The map's stars are the listener's artists, the room's
// two records and the video's frame are the song itself and the one after it.
const COVERS = { clip: 1, map: 5, room: 2 };
const picture = (name, layer) => {
  const box = make("span", `dm-door-layer is-${layer ? "front" : "back"}`);
  box.innerHTML = `<svg viewBox="0 0 120 104" aria-hidden="true">${PICTURES[name][layer]}</svg>`;
  return box;
};

/** [doors]: { id, title(), text(), open, target? }; a door follows aria-pressed of its [target] control. */
export function createMusicDoors({ button, cover, doors }) {
  const root = make("nav", "dm-doors");
  const relabel = [],
    walls = new Map();
  for (const { id, title, text, open, target } of doors) {
    const node = button(title(), null, () => open(node), "dm-door"),
      name = make("strong"),
      note = make("small"),
      art = make("span", "dm-door-art"),
      copy = make("span", "dm-door-copy");
    node.dataset.door = id;
    const wall = make("span", "dm-door-covers");
    if (COVERS[id]) walls.set(id, { node, wall, key: "" });
    art.append(picture(id, 0), wall, picture(id, 1));
    copy.append(name, note);
    node.replaceChildren(art, copy);
    root.append(node);
    const label = () => {
      const on = target?.getAttribute("aria-pressed") === "true";
      name.textContent = title();
      note.textContent = on ? t("On") : text();
      node.title = "";
      node.ariaLabel = `${name.textContent}. ${note.textContent}`;
      if (target) node.setAttribute("aria-pressed", String(on));
    };
    relabel.push(label);
    if (target)
      new MutationObserver(label).observe(target, { attributes: true, attributeFilter: ["aria-pressed"] });
  }
  const labels = () => {
    root.ariaLabel = t("More of Devil Music");
    relabel.forEach(run => run());
  };
  onLanguageChange(labels);
  labels();

  let door = null,
    box = null;
  const leans = new WeakMap();
  const leanOf = node => {
    let lean = leans.get(node);
    if (!lean) {
      lean = createLean(
        (x, y) => {
          node.style.setProperty("--lx", `${x.toFixed(2)}deg`);
          node.style.setProperty("--ly", `${y.toFixed(2)}deg`);
        },
        { stiffness: 0.09, damping: 0.78 },
      );
      leans.set(node, lean);
    }
    return lean;
  };
  const leave = () => {
    if (door) leanOf(door).release();
    door = box = null;
  };
  root.addEventListener("pointermove", event => {
    if (event.pointerType === "touch") return;
    const next = event.target.closest?.(".dm-door") || null;
    if (next !== door) {
      leave();
      door = next;
      box = next?.getBoundingClientRect() || null;
    }
    if (!door) return;
    leanOf(door).to(
      (0.5 - (event.clientY - box.top) / box.height) * 16,
      ((event.clientX - box.left) / box.width - 0.5) * 18,
    );
  });
  root.addEventListener("pointerleave", leave);
  /** [item] and [next]: the song and the one after it; [songs]: what the listener plays, for the artists' faces. */
  function update({ item = null, next = null, songs = [] } = {}) {
    const wanted = { clip: [item], map: artistFaces(songs, COVERS.map), room: [item, next] };
    for (const [id, wall] of walls) {
      const items = wanted[id].filter(song => song?.image),
        key = items.map(song => song.id).join("|");
      if (key === wall.key) continue;
      wall.key = key;
      wall.wall.replaceChildren(...items.map(song => cover(song, "", 160)));
      wall.node.classList.toggle("has-covers", items.length === COVERS[id]);
    }
  }
  return { root, update };
}

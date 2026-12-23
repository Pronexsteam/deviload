import { t, tn, errorText, translateMessage } from "./i18n.js";

// The library shows a file's own picture, and a card with everything the file says about itself.
const audio = file => /\.(mp3|flac|wav|m4a|ogg|opus|aac)$/i.test(file || "");
const covers = new Map();
const keyOf = job => `${job.id}\n${job.file}\n${job.bytes || 0}`;

export function coverAddress(name, convert = globalThis.window?.__TAURI__?.core?.convertFileSrc) {
  return /^[a-f0-9]{64}\.jpg$/.test(name || "") ? convert?.(`library-${name}`, "music-art") || "" : "";
}

/** The file's cover, asked for once per file; "" when it has none. */
export function libraryCover(job, invoke) {
  const key = keyOf(job);
  if (!covers.has(key))
    covers.set(
      key,
      invoke("library_cover", { id: job.id }).then(
        name => coverAddress(name),
        () => {
          covers.delete(key);
          return "";
        },
      ),
    );
  return covers.get(key);
}

/** Puts each card's own picture in place once the card comes into view. */
export function createLibraryCovers(invoke, Observer = globalThis.IntersectionObserver) {
  const waiting = new WeakMap();
  let observer = null;
  async function show(art, job) {
    const address = await libraryCover(job, invoke);
    if (!address || !art.isConnected) return;
    const image = document.createElement("img");
    image.alt = "";
    image.className = "library-own-cover";
    image.addEventListener("load", () => {
      art.querySelector("img:not(.library-own-cover)")?.remove();
      art.querySelector(".media-art-symbol")?.after(image);
      art.classList.toggle("is-square", image.naturalWidth <= image.naturalHeight * 1.05);
    });
    image.src = address;
  }
  return {
    reset() {
      observer?.disconnect();
      observer = new Observer(
        entries => {
          for (const { isIntersecting, target } of entries) {
            if (!isIntersecting) continue;
            observer.unobserve(target);
            show(target, waiting.get(target));
          }
        },
        { rootMargin: "300px" },
      );
    },
    // A song's own cover is the real one; a video's preview from its site stays when there is one.
    add(art, job, hasPreview) {
      if (hasPreview && !audio(job.file)) return;
      waiting.set(art, job);
      observer.observe(art);
    },
  };
}

const NAMES = {
  title: () => t("Title"),
  artist: () => t("Artist"),
  album: () => t("Album"),
  album_artist: () => t("Album artist"),
  track: () => t("Track"),
  disc: () => t("Disc"),
  date: () => t("Date"),
  genre: () => t("Genre"),
  composer: () => t("Composer"),
  publisher: () => t("Publisher"),
  copyright: () => t("Copyright"),
  encoder: () => t("Encoder"),
  comment: () => t("Comment"),
  description: () => t("Description"),
  lyrics: () => t("Lyrics"),
  purl: () => t("Link"),
  synopsis: () => t("Synopsis"),
};
const ORDER = Object.keys(NAMES);
const LONG = ["description", "synopsis", "comment", "lyrics"];

/** Tags as [name, value, long], the familiar ones first; the same text under two names is shown once. */
export function tagRows(tags) {
  const place = key => (ORDER.includes(key) ? ORDER.indexOf(key) : ORDER.length);
  const seen = new Set();
  return Object.entries(tags || {})
    .map(([key, value]) => [/^(unsynced)?lyrics/.test(key) ? "lyrics" : key, String(value)])
    .sort((a, b) => place(a[0]) - place(b[0]) || a[0].localeCompare(b[0]))
    .filter(([key, value]) => {
      const same = LONG.includes(key) || key === "purl" ? value : `${key}\n${value}`;
      return !seen.has(same) && seen.add(same);
    })
    .map(([key, value]) => [key, value, LONG.includes(key) || value.length > 90]);
}

export function wireLibraryCard({ invoke, node, lengthText, sizeText, actions }) {
  const dialog = node("dialog", "library-card-dialog");
  document.body.append(dialog);
  dialog.addEventListener("click", event => {
    if (event.target === dialog) dialog.close();
  });
  let serial = 0;
  const fact = (list, name, value, long = false) => {
    if (!value) return;
    const row = node("div", long ? "is-long" : "");
    row.append(node("dt", "", name), node("dd", "", value));
    list.append(row);
  };
  return async function open(job) {
    const mine = ++serial,
      close = node("button", "dialog-close library-card-close", "×"),
      art = node("div", "library-card-art"),
      head = node("div", "library-card-head"),
      title = node("h2", "", job.file.split(/[\\/]/).pop()),
      by = node("p", "library-card-by"),
      chips = node("div", "library-card-chips"),
      buttons = node("div", "library-card-actions"),
      body = node("div", "library-card-body");
    close.type = "button";
    close.title = close.ariaLabel = t("Close");
    close.addEventListener("click", () => dialog.close());
    art.append(node("span", "media-art-symbol", audio(job.file) ? "♫" : "▶"));
    head.append(title, by, chips, buttons);
    actions(buttons, job, () => dialog.close());
    body.append(node("p", "library-card-wait", t("Reading the file…")));
    dialog.setAttribute("aria-label", t("File details"));
    dialog.replaceChildren(close, art, head, body);
    if (!dialog.open) dialog.showModal();
    libraryCover(job, invoke).then(address => {
      if (mine !== serial || !address) return;
      const image = node("img");
      image.alt = "";
      image.src = address;
      art.append(image);
      dialog.style.setProperty("--card-cover", `url(${JSON.stringify(address)})`);
    });
    dialog.style.removeProperty("--card-cover");
    try {
      const info = await invoke("library_details", { id: job.id });
      if (mine !== serial) return;
      if (info.title) title.textContent = info.title;
      by.textContent = [info.artist, info.album].filter(Boolean).join(" · ");
      const main = info.streams.find(stream => stream.kind === (audio(job.file) ? "audio" : "video"));
      for (const text of [
        (job.file.match(/\.([^.\\/]+)$/)?.[1] || "").toUpperCase(),
        info.duration ? lengthText(info.duration) : "",
        info.bytes ? sizeText(info.bytes) : "",
        info.bitrate ? t("{rate} kbps", { rate: Math.round(info.bitrate / 1000) }) : "",
        main?.detail,
      ].filter(Boolean))
        chips.append(node("span", "", text));
      const tags = node("dl"),
        file = node("dl");
      for (const [key, value, long] of tagRows(info.tags)) fact(tags, NAMES[key]?.() || key, value, long);
      const kinds = { video: t("Video"), audio: t("Audio"), subtitle: t("Subtitles") };
      for (const stream of info.streams)
        fact(
          file,
          kinds[stream.kind],
          [
            stream.codec.toUpperCase(),
            stream.detail,
            stream.bitrate ? t("{rate} kbps", { rate: Math.round(stream.bitrate / 1000) }) : "",
            stream.language === "und" ? "" : stream.language,
          ]
            .filter(Boolean)
            .join(" · "),
        );
      fact(file, t("Container"), info.container);
      if (info.chapters) fact(file, t("Chapters"), tn("{count} chapter", "{count} chapters", info.chapters));
      fact(file, t("File name"), info.file);
      fact(file, t("Folder"), job.file.replace(/[\\/][^\\/]*$/, ""));
      fact(file, t("Source"), job.url);
      body.replaceChildren(
        ...(tags.children.length ? [node("h3", "", t("Tags")), tags] : []),
        node("h3", "", t("File")),
        file,
      );
    } catch (error) {
      if (mine === serial)
        body.replaceChildren(node("p", "library-card-wait", translateMessage(errorText(error))));
    }
  };
}

import { t, onLanguageChange, locale } from "./i18n.js";
import { playlistArtwork } from "./music-playlist-art.js";
import { playlistFolders } from "./music-library-model.js";
import { glidePanels } from "./music-panel-glide.js";

const STORAGE_KEY = "deviload-music-library-panel";
const FOLDERS_KEY = "deviload-music-folders-closed";
const DRAG_TYPE = "application/x-deviload-playlist";
const el = (tag, cls, text) => {
  const node = document.createElement(tag);
  node.className = cls;
  if (text !== undefined) node.textContent = text;
  return node;
};
const glyph = name => {
  const node = el("span", "icon");
  node.dataset.icon = name;
  node.setAttribute("aria-hidden", "true");
  return node;
};
const normalize = value =>
  String(value || "")
    .normalize("NFKC")
    .toLowerCase()
    .trim();

export function createMusicLibrarySidebar({
  workspace,
  saved,
  onPlaylist,
  onFavorites,
  onOffline,
  onCreate,
  onHome,
  summary,
  cover,
  onMoveToFolder,
}) {
  const content = el("div", "music-main-content"),
    aside = el("aside", "music-library-sidebar"),
    header = el("div", "music-library-sidebar-head"),
    title = el("h3", ""),
    headActions = el("div", "music-library-sidebar-actions");
  aside.id = "music-library-panel";
  title.id = "music-library-panel-title";
  aside.setAttribute("aria-labelledby", title.id);
  content.append(...workspace.childNodes);
  workspace.append(aside, content);
  workspace.classList.add("has-library-sidebar");
  const makeButton = (cls, icon, action) => {
    const node = el("button", cls);
    node.type = "button";
    if (icon) node.append(glyph(icon));
    node.addEventListener("click", action);
    return node;
  };
  const media = window.matchMedia("(min-width:960px)");
  let preference = null,
    active = null,
    destroyed = false,
    animation = 0,
    glide = null;
  try {
    const value = localStorage.getItem(STORAGE_KEY);
    if (value === "open" || value === "closed") preference = value;
  } catch {
    /* Local preferences are optional. */
  }
  let opened = preference ? preference === "open" : media.matches;
  let closedFolders = new Set();
  try {
    const value = JSON.parse(localStorage.getItem(FOLDERS_KEY) || "[]");
    if (Array.isArray(value))
      closedFolders = new Set(value.filter(key => typeof key === "string").slice(0, 200));
  } catch {
    /* Local preferences are optional. */
  }
  const toggle = makeButton("music-library-panel-toggle", "sidebar-simple", () =>
      setOpen(!opened, true, true),
    ),
    toggleText = el("span", "");
  toggle.append(toggleText);
  toggle.setAttribute("aria-controls", aside.id);
  const toolbar = content.querySelector(".music-toolbar");
  if (toolbar) toolbar.prepend(toggle);
  else content.prepend(toggle);
  const create = makeButton("music-icon-button", "plus", () => {
    if (!media.matches) setOpen(false, true, false);
    onCreate();
  });
  const close = makeButton("music-icon-button", "sidebar-simple", () => setOpen(!opened, true, true));
  // The layout may move this control out of the panel; the class finds it wherever it ends up.
  close.classList.add("music-library-collapse");
  headActions.append(create, close);
  header.append(title, headActions);
  const searchWrap = el("div", "music-library-sidebar-search"),
    search = el("input", "");
  search.type = "search";
  search.maxLength = 60;
  search.autocomplete = "off";
  search.spellcheck = false;
  searchWrap.append(glyph("magnifying-glass"), search);
  const list = el("nav", "music-library-sidebar-list"),
    empty = el("p", "music-library-sidebar-empty");
  empty.setAttribute("role", "status");
  const primary = el("nav", "music-primary-nav"),
    home = makeButton("music-primary-nav-link", "house-simple", () => navigate(() => onHome?.()));
  const homeLabel = el("span", "");
  home.append(homeLabel);
  primary.append(home, close);
  const body = el("div", "music-library-body");
  body.append(header, searchWrap, list, empty);
  aside.append(primary, body);
  const stats = el("section", "music-sidebar-stats"),
    statsLabel = el("span", "music-sidebar-stats-label"),
    statsValue = el("strong", ""),
    statsDetail = el("span", "music-sidebar-stats-detail"),
    statsNote = el("span", "music-sidebar-stats-note"),
    chart = el("div", "music-sidebar-stats-chart");
  chart.setAttribute("aria-hidden", "true");
  stats.append(statsLabel, statsValue, statsNote, chart, statsDetail);
  // The stats refresh while a song plays: text is written only when it changes, and the chart is rebuilt only
  // when its days do, so a playing song does not keep replacing nodes in the page.
  const write = (node, text) => {
    if (node.textContent !== text) node.textContent = text;
  };
  let chartKey = "";
  function refreshStats() {
    if (!summary || destroyed) return;
    const value = summary();
    write(statsLabel, t("Your last 7 days"));
    write(statsValue, t("{minutes} min", { minutes: value.totalMinutes }));
    stats.hidden = !value.totalMinutes;
    write(
      statsDetail,
      value.totalSeconds
        ? t("{plays} listens · On this device", { plays: value.totalQualifiedPlays })
        : t("Your next song starts the story."),
    );
    stats.setAttribute("aria-label", t("Your last 7 days"));
    stats.title =
      statsDetail.textContent +
      " · " +
      t("Only listening on this device is counted. Private sessions are excluded.");
    const days = value.days || [],
      maximum = Math.max(1, ...days.map(day => day.seconds));
    write(
      statsNote,
      value.topArtist
        ? t("Mostly {artist}", { artist: value.topArtist })
        : t("{plays} listens", { plays: value.totalQualifiedPlays }),
    );
    // Bars move by whole minutes: a few seconds more do not redraw the chart.
    const key = [locale(), ...days.map(day => `${day.date}:${Math.round(day.seconds / 60)}`)].join();
    if (key === chartKey) return;
    chartKey = key;
    const letter = new Intl.DateTimeFormat(locale(), { weekday: "narrow" }),
      dateLabel = new Intl.DateTimeFormat(locale(), { weekday: "short", day: "numeric", month: "short" });
    chart.replaceChildren(
      ...days.map((day, index) => {
        const date = new Date(day.date + "T12:00:00"),
          column = el("span", "music-stats-day"),
          track = el("span", "music-stats-track"),
          fill = el("span", "music-stats-fill");
        fill.style.height = day.seconds ? `${Math.max(14, (day.seconds / maximum) * 100)}%` : "0";
        track.append(fill);
        column.append(track, el("span", "music-stats-weekday", letter.format(date)));
        column.classList.toggle("is-today", index === days.length - 1);
        column.classList.toggle("is-empty", !day.seconds);
        column.title = `${dateLabel.format(date)} · ${t("{minutes} min", { minutes: Math.round(day.seconds / 60) })}`;
        return column;
      }),
    );
  }
  function setOpen(value, remember = false, focus = false) {
    // On a wide window a closed library folds into a rail of icons and covers instead of disappearing.
    const rail = !value && media.matches;
    // Folding and unfolding glide; window resizes stay immediate.
    const gliding = value !== opened && workspace.isConnected;
    glide?.finish();
    glide = null;
    const settle = delay => {
      clearTimeout(animation);
      animation = setTimeout(() => {
        workspace.classList.remove("music-library-animating");
        aside.classList.remove("is-folding");
      }, delay);
    };
    if (gliding) {
      workspace.classList.add("music-library-animating");
      aside.classList.add("is-folding");
      settle(620);
    }
    opened = value;
    // The same state on the column itself: the styles of what is inside it hang on these, so folding restyles
    // the column only. Hung on the page, a rule ending in a tag (button, span) or * restyled every icon and cover.
    const look = () => {
      aside.classList.toggle("is-open", value);
      aside.classList.toggle("is-rail", rail);
    };
    const apply = () => {
      aside.hidden = !value && !rail;
      workspace.classList.toggle("library-panel-open", value);
      workspace.classList.toggle("music-library-rail", rail);
      document.body.classList.toggle(
        "music-rail-start",
        rail && !workspace.classList.contains("music-panels-swapped"),
      );
      // Folding into the rail keeps the open look until the drawer has closed over it.
      if (!rail || value) look();
    };
    // A shutting drawer fades its words out first, so no cut-off labels show while it closes.
    aside.classList.toggle("is-shutting", gliding && rail && media.matches);
    if (gliding && media.matches)
      glide = glidePanels(workspace, apply, {
        side: aside,
        closed: rail
          ? () => {
              aside.classList.remove("is-shutting");
              look();
              // The rail's icons fade in once the drawer has shut.
              aside.classList.add("is-folding");
              settle(320);
            }
          : null,
      });
    else if (gliding) glidePanels(workspace, apply);
    else {
      apply();
      look();
    }
    toggle.setAttribute("aria-expanded", String(value));
    closeLabel();
    if (remember) {
      preference = value ? "open" : "closed";
      try {
        localStorage.setItem(STORAGE_KEY, preference);
      } catch {
        /* Remain usable with denied storage. */
      }
    }
    if (focus) {
      if (value && !media.matches) home.focus();
      else if (!value) toggle.focus();
    }
  }
  function closeLabel() {
    const label = opened ? t("Collapse library") : t("Expand library");
    close.title = label;
    close.setAttribute("aria-label", label);
    close.setAttribute("aria-expanded", String(opened));
  }
  function navigate(callback) {
    if (!media.matches) setOpen(false, true, false);
    callback();
  }
  function row(name, count, art, action, id, pinned = false, description = null) {
    const node = makeButton("music-library-nav-item", null, () => navigate(action)),
      copy = el("span", "music-library-nav-copy"),
      label = el("strong", "", name),
      meta = el("small", "", description ?? t("{count} tracks", { count }));
    if (pinned) {
      const pin = el("span", "music-library-nav-pin", "★");
      pin.setAttribute("aria-label", t("Pinned playlist"));
      meta.prepend(pin);
    }
    copy.append(label, meta);
    node.append(art, copy);
    node.title = name;
    node.dataset.collection = id;
    node.classList.toggle("selected", active === id);
    if (active === id) node.setAttribute("aria-current", "page");
    return node;
  }
  function dropTarget(node, folder) {
    node.addEventListener("dragover", event => {
      if (!event.dataTransfer.types.includes(DRAG_TYPE)) return;
      event.preventDefault();
      event.dataTransfer.dropEffect = "move";
      node.classList.add("is-drop-target");
    });
    node.addEventListener("dragleave", () => node.classList.remove("is-drop-target"));
    node.addEventListener("drop", event => {
      node.classList.remove("is-drop-target");
      const id = event.dataTransfer.getData(DRAG_TYPE);
      if (!id) return;
      event.preventDefault();
      onMoveToFolder(id, folder);
    });
  }
  function refresh(activeId) {
    if (destroyed) return;
    if (activeId !== undefined) active = activeId;
    home.setAttribute("aria-current", active === "home" ? "page" : "false");
    const query = normalize(search.value);
    list.replaceChildren();
    {
      const heart = el("span", "music-library-nav-art music-library-liked-art", "♥");
      heart.setAttribute("aria-hidden", "true");
      list.append(row(t("Liked songs"), saved.favorites?.length || 0, heart, onFavorites, "favorites"));
    }
    if (onOffline) {
      const art = el("span", "music-library-nav-art");
      art.append(glyph("download-simple"));
      list.append(
        row(t("Downloaded music"), null, art, onOffline, "offline", false, t("Available without internet")),
      );
    }
    const playlists = saved.playlists || [];
    const { folders, loose } = playlistFolders(playlists, (a, b) => a.localeCompare(b, locale()));
    let matchingPlaylists = 0;
    const playlistRow = playlist => {
      const art = el("span", "music-library-nav-art");
      if (cover) art.append(playlistArtwork(playlist, cover, 96));
      else art.append(glyph("playlist"));
      const node = row(
        playlist.name,
        playlist.items?.length || 0,
        art,
        () => onPlaylist(playlist.id),
        playlist.id,
        playlist.pinned,
      );
      if (onMoveToFolder) {
        node.draggable = true;
        node.addEventListener("dragstart", event => {
          event.dataTransfer.setData(DRAG_TYPE, playlist.id);
          event.dataTransfer.effectAllowed = "move";
        });
        // Dropping on a playlist outside any folder takes the dragged one out of its folder.
        if (!playlist.folder) dropTarget(node, "");
      }
      return node;
    };
    for (const folder of folders) {
      // A folder whose name matches shows all its playlists; otherwise only the matching ones.
      const shown =
        query && !normalize(folder.name).includes(query)
          ? folder.playlists.filter(playlist => normalize(playlist.name).includes(query))
          : folder.playlists;
      if (!shown.length) continue;
      matchingPlaylists += shown.length;
      const open = !!query || !closedFolders.has(folder.key) || folder.playlists.some(p => p.id === active);
      const group = el("div", "music-library-folder"),
        head = makeButton("music-library-nav-item music-library-folder-head", null, () => {
          if (closedFolders.has(folder.key)) closedFolders.delete(folder.key);
          else closedFolders.add(folder.key);
          try {
            localStorage.setItem(FOLDERS_KEY, JSON.stringify([...closedFolders]));
          } catch {
            /* Kept for this session. */
          }
          refresh();
        }),
        items = el("div", "music-library-folder-items");
      const art = el("span", "music-library-nav-art music-library-folder-art"),
        copy = el("span", "music-library-nav-copy");
      art.append(glyph("folders"));
      copy.append(
        el("strong", "", folder.name),
        el("small", "", t("Playlists: {count}", { count: folder.playlists.length })),
      );
      head.append(art, copy, glyph("caret-down"));
      head.setAttribute("aria-expanded", String(open));
      head.dataset.folder = folder.name;
      if (onMoveToFolder) dropTarget(head, folder.name);
      head.title = folder.name;
      items.hidden = !open;
      items.append(...shown.map(playlistRow));
      group.classList.toggle("is-open", open);
      group.append(head, items);
      list.append(group);
    }
    for (const playlist of loose) {
      if (query && !normalize(playlist.name).includes(query)) continue;
      matchingPlaylists++;
      list.append(playlistRow(playlist));
    }
    empty.textContent = query
      ? t("No matching playlists.")
      : t("Create a playlist to keep your favorites close.");
    empty.hidden = query ? matchingPlaylists > 0 : playlists.length > 0;
  }
  function translate() {
    if (destroyed) return;
    title.textContent = t("Playlists");
    list.setAttribute("aria-label", t("Your library"));
    toggleText.textContent = t("Your library");
    toggle.title = t("Show or hide your music library");
    toggle.setAttribute("aria-label", t("Show or hide your music library"));
    homeLabel.textContent = t("Music home");
    primary.setAttribute("aria-label", t("Devil Music"));
    toggleText.textContent = t("Library");
    create.title = t("Create playlist");
    create.setAttribute("aria-label", t("Create playlist"));
    closeLabel();
    search.placeholder = t("Search your playlists");
    search.setAttribute("aria-label", t("Search your playlists"));
    refresh();
    refreshStats();
  }
  const onResize = () => {
    setOpen(preference === null ? media.matches : opened);
  };
  const onEscape = event => {
    if (event.key === "Escape" && opened) {
      event.preventDefault();
      event.stopPropagation();
      setOpen(false, true, true);
    }
  };
  search.addEventListener("input", () => refresh());
  aside.addEventListener("keydown", onEscape);
  media.addEventListener("change", onResize);
  onLanguageChange(translate);
  translate();
  setOpen(opened);
  return {
    refresh,
    refreshStats,
    stats: summary ? stats : null,
    open() {
      if (!opened) setOpen(true, false, false);
    },
    get opened() {
      return opened;
    },
    destroy() {
      if (destroyed) return;
      destroyed = true;
      media.removeEventListener("change", onResize);
      aside.removeEventListener("keydown", onEscape);
      stats.remove();
      toggle.remove();
      aside.remove();
      content.replaceWith(...content.childNodes);
      workspace.classList.remove("has-library-sidebar", "library-panel-open");
    },
  };
}

import { t } from "./i18n.js";
import { tracks, reorderTrack } from "./music-state.js";
import {
  movePlaylistTracks,
  transferPlaylistTracks,
  duplicateGroups,
  folderName,
  playlistFolders,
} from "./music-library-model.js";
import { playlistArtwork } from "./music-playlist-art.js";

export function createMusicLibrary({ saved, commit, onOpen, notify, button, cover }) {
  saved.playlists ??= [];
  const el = (tag, cls, text) => {
    const node = document.createElement(tag);
    node.className = cls;
    if (text != null) node.textContent = text;
    return node;
  };
  const find = id => saved.playlists.find(list => list.id === id);
  let previous = null;
  function update(lists, remember = true) {
    let message = "";
    {
      const before = saved.playlists;
      if (commit(lists)) {
        if (remember) previous = before;
        return true;
      }
      message = t("Could not save your music preferences.");
    }

    notify(message, true);
    const modal = document.querySelector(".music-library-dialog[open]");
    if (modal) {
      let error = modal.querySelector("[role=alert]");
      if (!error) {
        error = el("p", "music-status error");
        error.setAttribute("role", "alert");
        modal.append(error);
      }
      error.textContent = message;
    }
    return false;
  }
  function dialog(title, build) {
    const modal = el("dialog", "music-library-dialog"),
      heading = el("h3", "", title),
      body = el("div", "music-library-dialog-body");
    modal.setAttribute("aria-label", title);
    const close = button(t("Close"), "x-circle", () => modal.close());
    const head = el("header", "music-library-dialog-head");
    head.append(heading, close);
    modal.append(head, body);
    document.body.append(modal);
    const previous = document.activeElement;
    modal.addEventListener("close", () => {
      modal.remove();
      if (previous?.isConnected) previous.focus();
    });
    build(body, () => modal.close());
    modal.showModal();
    return modal;
  }
  // item: one song for a new playlist, or a list of songs (the play queue); name: a suggested name.
  function edit(id, item, suggested = "") {
    const existing = find(id);
    const modal = dialog(existing ? t("Edit playlist") : t("Create playlist"), (body, close) => {
      const form = el("form", "music-playlist-form"),
        label = el("label", "", t("Playlist name")),
        name = el("input", "");
      name.type = "text";
      name.required = true;
      name.maxLength = 60;
      name.value = existing?.name || suggested;
      label.append(name);
      const descriptionLabel = el("label", "", t("Description")),
        description = el("textarea", "");
      description.maxLength = 300;
      description.rows = 3;
      description.value = existing?.description || "";
      descriptionLabel.append(description);
      // A folder is just a name; typing a new one creates it and the last playlist leaving it removes it.
      const folderLabel = el("label", "", t("Folder")),
        folder = el("input", ""),
        known = el("datalist", "");
      folder.type = "text";
      folder.maxLength = 48;
      folder.placeholder = t("No folder");
      folder.value = existing?.folder || "";
      known.id = "music-playlist-folders";
      folder.setAttribute("list", known.id);
      known.append(
        ...playlistFolders(saved.playlists).folders.map(group => {
          const option = el("option", "");
          option.value = group.name;
          return option;
        }),
      );
      folderLabel.append(folder, known);
      let artwork = existing?.cover || "";
      const image = el("input", "");
      image.type = "file";
      image.accept = "image/png,image/jpeg,image/webp";
      image.hidden = true;
      const preview = el("div", "music-playlist-edit-art");
      const redraw = () => {
        preview.replaceChildren(
          playlistArtwork({ name: existing?.name || "", items: existing?.items, cover: artwork }, cover, 160),
        );
      };
      redraw();
      const upload = button(t("Choose cover"), null, () => image.click(), "outline small"),
        reset = button(
          t("Use track artwork"),
          null,
          () => {
            artwork = "";
            redraw();
          },
          "quiet small",
        ),
        imageStatus = el("p", "");
      imageStatus.setAttribute("role", "status");
      image.addEventListener("change", async () => {
        const file = image.files[0];
        image.value = "";
        if (!file) return;
        upload.disabled = true;
        submit.disabled = true;
        try {
          if (file.size > 8 * 1024 * 1024 || !/^image\/(png|jpeg|webp)$/.test(file.type))
            throw Error(t("Choose a PNG, JPEG or WebP image up to 8 MB."));
          const bitmap = await createImageBitmap(file);
          try {
            const canvas = document.createElement("canvas");
            canvas.width = canvas.height = 320;
            const size = Math.min(bitmap.width, bitmap.height);
            canvas
              .getContext("2d")
              .drawImage(
                bitmap,
                (bitmap.width - size) / 2,
                (bitmap.height - size) / 2,
                size,
                size,
                0,
                0,
                320,
                320,
              );
            const value = canvas.toDataURL("image/webp", 0.75);
            if (value.length > 110000) throw Error(t("This cover is too detailed. Choose a smaller image."));
            artwork = value;
            redraw();
            imageStatus.textContent = "";
          } finally {
            bitmap.close();
          }
        } catch (error) {
          imageStatus.textContent = error.message;
        } finally {
          upload.disabled = false;
          submit.disabled = false;
        }
      });
      const artworkActions = el("div", "setting-actions");
      artworkActions.append(upload, reset, image);
      form.append(preview, artworkActions, imageStatus);
      const actions = el("div", "music-library-actions");
      actions.append(button(t("Cancel"), null, close, "quiet small"));
      const submit = el("button", "music-primary", t("Save playlist"));
      submit.type = "submit";
      actions.append(submit);
      form.append(label, descriptionLabel, folderLabel, actions);
      body.append(form);
      form.addEventListener("submit", event => {
        event.preventDefault();
        const title = name.value.trim();
        if (!title) {
          name.focus();
          return;
        }
        const playlist = {
          ...(existing || {
            id: crypto.randomUUID(),
            items: Array.isArray(item) ? tracks(item) : item ? [item] : [],
          }),
          name: title,
          description: description.value.trim(),
          cover: artwork,
        };
        delete playlist.folder;
        if (folderName(folder.value)) playlist.folder = folderName(folder.value);
        const lists = existing
          ? saved.playlists.map(list => (list.id === id ? playlist : list))
          : [playlist, ...saved.playlists];
        if (update(lists)) {
          close();
          onOpen(playlist.id);
        }
      });
    });
    modal.querySelector("input[type=text]").focus();
  }
  function folderDialog(title, value, save) {
    dialog(title, (body, close) => {
      const form = el("form", "music-playlist-form"),
        label = el("label", "", t("Folder name")),
        input = el("input", "");
      input.type = "text";
      input.required = true;
      input.maxLength = 48;
      input.value = value;
      label.append(input);
      const actions = el("div", "music-library-actions"),
        submit = el("button", "music-primary", t("Save"));
      submit.type = "submit";
      actions.append(button(t("Cancel"), null, close, "quiet small"), submit);
      form.append(label, actions);
      body.append(form);
      form.addEventListener("submit", event => {
        event.preventDefault();
        const name = folderName(input.value);
        if (!name) return input.focus();
        if (save(name) !== false) close();
      });
      queueMicrotask(() => input.select());
    });
  }
  function picker(item) {
    dialog(t("Add to playlist"), (body, close) => {
      body.closest("dialog")?.classList.add("music-playlist-picker");
      // The song being added, as it looks in the player.
      const song = el("div", "music-picker-song"),
        cover = el("img", "music-picker-song-cover"),
        names = el("div", "music-picker-song-names");
      cover.alt = "";
      if (item.image) cover.src = item.image;
      else cover.hidden = true;
      names.append(
        el("strong", "", item.title),
        el("small", "", item.artists?.join(", ") || item.subtitle || ""),
      );
      song.append(cover, names);
      body.append(song);
      const create = button(
        t("Create playlist"),
        "plus",
        () => {
          close();
          edit(null, item);
        },
        "music-library-create music-picker-create",
      );
      body.append(create);
      // Many playlists: a search on top, and the list scrolls on its own instead of growing past the screen.
      const search = el("input", "music-picker-search");
      search.type = "search";
      search.placeholder = t("Find a playlist");
      search.setAttribute("aria-label", t("Find a playlist"));
      search.hidden = saved.playlists.length <= 6;
      const list = el("div", "music-picker-list"),
        none = el("p", "music-picker-none", t("No playlist with that name."));
      none.hidden = true;
      const rows = saved.playlists.map(playlist => {
        const included = playlist.items.some(track => track.id === item.id);
        const choice = button(
          playlist.name,
          null,
          () => {
            if (
              update(
                saved.playlists.map(value =>
                  value.id === playlist.id ? { ...value, items: tracks([...value.items, item]) } : value,
                ),
              )
            ) {
              close();
              notify(t("Added to playlist: {name}", { name: playlist.name }));
            }
          },
          "music-playlist-choice",
        );
        const thumb = artwork(playlist);
        thumb.classList.add("music-picker-cover");
        const copy = el("span", "music-picker-copy");
        copy.append(
          el("strong", "", playlist.name),
          el("small", "", t("{count} tracks", { count: playlist.items.length })),
        );
        const state = el("span", "music-picker-state", included ? t("Already added") : "");
        choice.replaceChildren(thumb, copy, state);
        choice.disabled = included;
        choice.dataset.name = playlist.name.toLocaleLowerCase();
        list.append(choice);
        return choice;
      });
      search.addEventListener("input", () => {
        const query = search.value.trim().toLocaleLowerCase();
        let shown = 0;
        for (const row of rows) {
          row.hidden = !!query && !row.dataset.name.includes(query);
          if (!row.hidden) shown++;
        }
        none.hidden = shown > 0;
      });
      body.append(search, list, none);
      if (!search.hidden) queueMicrotask(() => search.focus());
    });
  }
  function overview(root) {
    const intro = el("div", "music-library-intro");
    intro.append(
      el("p", "", t("Your playlists. Your order. Always here.")),
      button(t("Create playlist"), "plus", () => edit(), "music-primary music-text-button"),
    );
    root.append(intro);
    if (!saved.playlists.length) {
      const empty = el("div", "music-empty");
      empty.append(
        el("h4", "", t("Make room for your favorites")),
        el("p", "", t("Create a playlist, then add songs from search or your liked songs.")),
      );
      root.append(empty);
      return;
    }
    const grid = el("div", "music-playlists-grid");
    for (const list of [...saved.playlists].sort((a, b) => Number(!!b.pinned) - Number(!!a.pinned))) {
      const card = button(list.name, null, () => onOpen(list.id), "music-playlist-tile"),
        art = artwork(list);
      card.dataset.playlistId = list.id;
      card.replaceChildren(
        art,
        el("strong", "", (list.pinned ? "★ " : "") + list.name),
        el("span", "", t("{count} tracks", { count: list.items.length })),
      );
      grid.append(card);
    }
    root.append(grid);
  }
  function remove(id) {
    const list = find(id);
    if (!list) return;
    dialog(t("Delete playlist"), (body, close) => {
      body.append(
        el("p", "", t("Delete “{name}”? Downloaded music will stay on this computer.", { name: list.name })),
      );
      const actions = el("div", "music-library-actions");
      actions.append(
        button(t("Cancel"), null, close, "quiet small"),
        button(
          t("Delete playlist"),
          null,
          () => {
            if (update(saved.playlists.filter(value => value.id !== id))) {
              close();
              onOpen(null);
            }
          },
          "music-primary",
        ),
      );
      body.append(actions);
    });
  }
  function artwork(list) {
    return playlistArtwork(list, cover);
  }
  function removeTracks(id, ids) {
    const chosen = new Set(ids);
    if (
      update(
        saved.playlists.map(list =>
          list.id === id ? { ...list, items: list.items.filter(item => !chosen.has(item.id)) } : list,
        ),
      )
    ) {
      onOpen(id);
      notify(t("Tracks removed. You can undo this change."));
      return true;
    }
    return false;
  }
  function transfer(id, ids, move) {
    dialog(move ? t("Move to playlist") : t("Copy to playlist"), (body, close) => {
      const targets = saved.playlists.filter(list => list.id !== id);
      if (!targets.length) body.append(el("p", "", t("Create another playlist first.")));
      for (const list of targets)
        body.append(
          button(
            list.name,
            null,
            () => {
              if (update(transferPlaylistTracks(saved.playlists, id, list.id, ids, move))) {
                close();
                onOpen(id);
                notify(t("Playlist updated."));
              }
            },
            "music-playlist-choice",
          ),
        );
    });
  }
  function duplicates(id) {
    const groups = duplicateGroups(find(id)?.items || []);
    dialog(t("Review similar tracks"), (body, close) => {
      if (!groups.length) {
        body.append(el("p", "", t("No similar duplicates found.")));
        return;
      }
      body.append(
        el(
          "p",
          "",
          t(
            "Tracks with matching titles and artists may be different versions. Select only the copies you want to remove.",
          ),
        ),
      );
      const selected = new Set();
      for (const group of groups) {
        const section = el("div", "music-duplicate-group");
        section.append(el("strong", "", group[0].title));
        for (const item of group) {
          const label = el("label", "");
          const box = el("input", "");
          box.type = "checkbox";
          box.addEventListener("change", () =>
            box.checked ? selected.add(item.id) : selected.delete(item.id),
          );
          label.append(box, el("span", "", item.subtitle || item.title), cover(item));
          section.append(label);
        }
        body.append(section);
      }
      body.append(
        button(
          t("Remove selected"),
          null,
          () => {
            if (selected.size) {
              if (removeTracks(id, [...selected])) close();
            }
          },
          "music-primary",
        ),
      );
    });
  }
  return {
    find,
    overview,
    picker,
    artwork,
    duplicates,
    transfer,
    removeTracks,
    /** Adds a song to a playlist without the picker; false when it is not there or already holds the song. */
    addTo(id, item) {
      const playlist = find(id);
      if (!playlist || !item || playlist.items.some(track => track.id === item.id)) return false;
      if (
        !update(
          saved.playlists.map(value =>
            value.id === id ? { ...value, items: tracks([...value.items, item]) } : value,
          ),
        )
      )
        return false;
      notify(t("Added to playlist: {name}", { name: playlist.name }));
      return true;
    },
    create: () => edit(),
    createFrom: (items, name) => edit(null, items, name),
    rename: id => edit(id),
    remove,
    invalidateUndo() {
      previous = null;
    },
    canUndo: () => !!previous,
    undo(id) {
      if (previous && update(previous, false)) {
        previous = null;
        onOpen(find(id) ? id : null);
      }
    },
    // Folders are names on playlists; these change every playlist that carries the name.
    setFolder(id, name) {
      const folder = folderName(name);
      const lists = saved.playlists.map(x => {
        if (x.id !== id) return x;
        const next = { ...x };
        delete next.folder;
        return folder ? { ...next, folder } : next;
      });
      if (find(id)) update(lists);
    },
    newFolder(id) {
      folderDialog(t("New folder"), "", name => this.setFolder(id, name));
    },
    renameFolder(name) {
      const key = folderName(name).toLocaleLowerCase();
      folderDialog(t("Rename folder"), folderName(name), next =>
        update(
          saved.playlists.map(x =>
            folderName(x.folder).toLocaleLowerCase() === key ? { ...x, folder: next } : x,
          ),
        ),
      );
    },
    ungroup(name) {
      const key = folderName(name).toLocaleLowerCase();
      update(
        saved.playlists.map(x => {
          if (folderName(x.folder).toLocaleLowerCase() !== key) return x;
          const next = { ...x };
          delete next.folder;
          return next;
        }),
      );
    },
    pin(id) {
      const list = find(id);
      if (list && update(saved.playlists.map(x => (x.id === id ? { ...x, pinned: !x.pinned } : x))))
        onOpen(id);
    },
    reorder(id, ids, before) {
      const list = find(id);
      if (
        list &&
        update(
          saved.playlists.map(x =>
            x.id === id ? { ...x, items: movePlaylistTracks(x.items, ids, before) } : x,
          ),
        )
      )
        onOpen(id);
    },
    removeTrack(id, trackId) {
      removeTracks(id, [trackId]);
    },
    move(id, trackId, position) {
      const list = find(id);
      if (
        list &&
        update(
          saved.playlists.map(value =>
            value.id === id ? { ...value, items: reorderTrack(value.items, trackId, position) } : value,
          ),
        )
      )
        onOpen(id);
    },
  };
}

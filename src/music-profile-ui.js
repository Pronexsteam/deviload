import { t, onLanguageChange, errorText, language } from "./i18n.js";
import { exportMusicProfile, importMusicProfile } from "./music-profile.js";
import { readCollectionTransfer, mergeCollectionTransfer } from "./music-collection-transfer.js";
import { exportLibrary, libraryLists } from "./music-library-export.js";

export function wireMusicProfile({ invoke, read, restore }) {
  const root = document.getElementById("music-profile"),
    file = root.querySelector("input"),
    summary = root.querySelector("[data-summary]"),
    preview = root.querySelector("[data-preview]"),
    status = root.querySelector("[role=status]");
  const exporting = root.querySelector("[data-export]"),
    importing = root.querySelector("[data-import]"),
    apply = root.querySelector("[data-restore]"),
    cancel = root.querySelector("[data-cancel]");
  let candidate = null,
    busy = false,
    collection = null;
  const replacementWarning = preview.querySelector("[data-replacement-warning]");
  function describe() {
    apply.textContent = collection ? t("Add collection") : t("Restore music profile");
    if (replacementWarning) replacementWarning.hidden = !!collection;
    if (collection) {
      summary.textContent = t(
        "Add {tracks} tracks in {playlists} playlists. Existing music, settings and recommendations stay saved.",
        {
          tracks: new Set(
            [...collection.favorites, ...collection.playlists.flatMap(p => p.items)].map(t => t.id),
          ).size,
          playlists: collection.playlists.length,
        },
      );
      return;
    }
    if (candidate)
      summary.textContent = t(
        "Likes: {likes}. History: {history}. Learned tracks: {tracks}. Playlists: {playlists}.",
        {
          likes: candidate.saved.favorites.length,
          history: candidate.saved.recent.length,
          tracks: Object.keys(candidate.taste.entries).length,
          playlists: candidate.saved.playlists.length,
        },
      );
  }
  onLanguageChange(describe);
  // The library for other apps: a spreadsheet, a playlist file for players, or plain data.
  const shelf = document.createElement("div"),
    shelfLabel = document.createElement("label"),
    format = document.createElement("select"),
    exportLibraryButton = document.createElement("button");
  shelf.className = "setting-actions music-library-export";
  exportLibraryButton.type = "button";
  exportLibraryButton.className = "outline small";
  for (const value of ["csv", "m3u", "json"]) {
    const option = document.createElement("option");
    option.value = value;
    format.append(option);
  }
  shelfLabel.append(format);
  shelf.append(exportLibraryButton, shelfLabel);
  exporting.closest(".setting-actions")?.after(shelf);
  const shelfText = () => {
    exportLibraryButton.textContent = t("Export library");
    format.setAttribute("aria-label", t("File format"));
    const names = {
      csv: t("CSV · for Excel and Google Sheets"),
      m3u: t("M3U · playlist for players"),
      json: t("JSON · plain data"),
    };
    for (const option of format.options) option.textContent = names[option.value];
  };
  shelfText();
  onLanguageChange(shelfText);
  async function run(action) {
    if (busy) return;
    busy = true;
    [exporting, importing, apply, cancel].forEach(button => (button.disabled = true));
    status.textContent = "";
    try {
      await action();
    } catch (error) {
      status.textContent = errorText(error);
    } finally {
      busy = false;
      [exporting, importing, apply, cancel].forEach(button => (button.disabled = false));
    }
  }
  exporting.addEventListener("click", () =>
    run(async () => {
      const { saved, taste } = read(),
        data = exportMusicProfile(saved, taste);
      if (window.__TAURI__?.core?.invoke) {
        if (!(await invoke("export_music_profile", { text: data }))) return;
      } else {
        const url = URL.createObjectURL(new Blob([data], { type: "application/json" })),
          link = document.createElement("a");
        link.href = url;
        link.download = "devil-music-profile.json";
        document.body.append(link);
        link.click();
        link.remove();
        setTimeout(() => URL.revokeObjectURL(url), 60000);
      }
      status.textContent = t(
        "Music profile exported ({size} KB). Keep the file to restore your preferences.",
        { size: Math.max(1, Math.ceil(new TextEncoder().encode(data).length / 1024)) },
      );
    }),
  );
  exportLibraryButton.addEventListener("click", () =>
    run(async () => {
      const { saved } = read(),
        likedName = t("Liked songs");
      if (!libraryLists(saved, likedName).length) {
        status.textContent = t("Your library is empty: like songs or make a playlist first.");
        return;
      }
      const text = exportLibrary(saved, format.value, { likedName });
      if (!(await invoke("export_music_library", { text, format: format.value }))) return;
      status.textContent = t("Library exported.");
    }),
  );
  // Automatic backups: a copy of the profile in the app's folder once a week, the newest six kept, and any of
  // them brought back through the same preview as an imported file.
  const AUTO_KEY = "deviload-music-backup-auto",
    WEEK = 7 * 24 * 60 * 60;
  const backup = document.createElement("div"),
    autoLabel = document.createElement("label"),
    auto = document.createElement("input"),
    autoText = document.createElement("span"),
    last = document.createElement("p"),
    copiesRow = document.createElement("div"),
    copiesSelect = document.createElement("select"),
    restoreCopy = document.createElement("button"),
    backupNow = document.createElement("button");
  backup.className = "music-backup";
  autoLabel.className = "checkline";
  auto.type = "checkbox";
  autoLabel.append(auto, autoText);
  last.className = "music-backup-last";
  copiesRow.className = "setting-actions";
  restoreCopy.type = backupNow.type = "button";
  restoreCopy.className = backupNow.className = "outline small";
  copiesRow.append(copiesSelect, restoreCopy, backupNow);
  backup.append(autoLabel, last, copiesRow);
  shelf.after(backup);
  let copies = [];
  const autoOn = () => {
    try {
      return localStorage.getItem(AUTO_KEY) !== "off";
    } catch {
      return true;
    }
  };
  auto.checked = autoOn();
  auto.addEventListener("change", () => {
    try {
      localStorage.setItem(AUTO_KEY, auto.checked ? "on" : "off");
    } catch {
      /* The choice lasts for this session. */
    }
  });
  const day = seconds =>
    new Date(seconds * 1000).toLocaleDateString(language(), {
      day: "numeric",
      month: "long",
      year: "numeric",
    });
  function backupText() {
    autoText.textContent = t("Back up my music every week");
    restoreCopy.textContent = t("Restore this backup");
    backupNow.textContent = t("Back up now");
    copiesSelect.setAttribute("aria-label", t("Backups"));
    last.textContent = copies.length
      ? t("Last backup: {date} · kept: {count}", {
          date: day(copies[0].savedAt),
          count: copies.length,
        })
      : t("No backups yet.");
    for (const [index, option] of [...copiesSelect.options].entries())
      option.textContent = day(copies[index].savedAt);
    copiesSelect.hidden = restoreCopy.hidden = !copies.length;
  }
  async function listCopies() {
    try {
      copies = (await invoke("music_backup_list")) || [];
    } catch {
      copies = [];
    }
    copiesSelect.replaceChildren(...copies.map(copy => new Option("", copy.name)));
    backupText();
  }
  async function saveCopy() {
    const { saved, taste } = read();
    await invoke("music_backup_save", { text: exportMusicProfile(saved, taste) });
    await listCopies();
  }
  onLanguageChange(backupText);
  backupNow.addEventListener("click", () =>
    run(async () => {
      await saveCopy();
      status.textContent = t("Backup saved.");
    }),
  );
  restoreCopy.addEventListener("click", () =>
    run(async () => {
      const source = await invoke("music_backup_read", { name: copiesSelect.value });
      collection = null;
      candidate = importMusicProfile(source);
      describe();
      preview.hidden = false;
    }),
  );
  // Syncing with Devil Music on a phone over Wi-Fi (music_sync.rs), in its own small window: "Sync with phone" (here,
  // beside the music profile, and in the player's More menu through the deviload-phone-sync event) asks which phone.
  // The iPhone gets a QR code with this computer's address and a one-time token; it reads this profile and sends
  // back its liked songs and playlists, which are added here the way an imported collection is: nothing is
  // replaced. Android is shown as coming soon. Closing the window ends the sync.
  const sync = document.createElement("div"),
    syncButton = document.createElement("button"),
    syncDialog = document.createElement("dialog"),
    syncTitle = document.createElement("h2"),
    syncLead = document.createElement("p"),
    syncClose = document.createElement("button"),
    syncChoice = document.createElement("div"),
    iphoneButton = document.createElement("button"),
    androidButton = document.createElement("button"),
    syncCode = document.createElement("div"),
    syncNote = document.createElement("p");
  sync.className = "setting-actions music-phone-sync";
  syncButton.type = syncClose.type = iphoneButton.type = androidButton.type = "button";
  syncButton.className = "outline small";
  syncDialog.className = "music-library-dialog music-sync-dialog";
  syncClose.className = "outline small music-sync-close";
  syncChoice.className = "music-phone-sync-choice";
  syncLead.className = "music-sync-lead";
  // A phone tile: its picture, the name, and a line under it (the Android one says it is coming soon).
  const tile = (node, glyph, name) => {
    const picture = document.createElement("span"),
      label = document.createElement("strong"),
      line = document.createElement("small");
    picture.className = "icon music-sync-phone-icon";
    picture.dataset.icon = glyph;
    label.textContent = name;
    node.className = "music-sync-phone";
    node.append(picture, label, line);
    return line;
  };
  const iphoneLine = tile(iphoneButton, "phone-iphone", "iPhone"),
    androidLine = tile(androidButton, "phone-android", "Android");
  androidButton.disabled = true;
  androidButton.classList.add("is-soon");
  syncChoice.append(iphoneButton, androidButton);
  syncCode.className = "music-sync-code";
  syncCode.hidden = true;
  syncNote.className = "music-backup-last";
  syncDialog.append(syncTitle, syncLead, syncChoice, syncCode, syncNote, syncClose);
  sync.append(syncButton);
  backup.after(sync);
  document.body.append(syncDialog);
  let syncing = false;
  const syncText = () => {
    syncButton.textContent = syncTitle.textContent = t("Sync with phone");
    syncLead.textContent = t("Your music goes to the phone, and its liked songs and playlists come back here.");
    iphoneLine.textContent = "Devil Music";
    androidLine.textContent = t("Coming soon");
    syncClose.textContent = syncing ? t("Stop syncing") : t("Close");
  };
  syncText();
  onLanguageChange(syncText);
  async function stopSync(message = "") {
    const was = syncing;
    syncing = false;
    syncCode.hidden = true;
    syncCode.replaceChildren();
    syncChoice.hidden = false;
    syncNote.textContent = message;
    syncText();
    if (was) await invoke("music_sync_stop").catch(() => {});
  }
  function openSync() {
    if (!syncDialog.open) {
      syncNote.textContent = "";
      syncDialog.showModal();
    }
  }
  syncButton.addEventListener("click", openSync);
  addEventListener("deviload-phone-sync", openSync);
  syncClose.addEventListener("click", () => syncDialog.close());
  syncDialog.addEventListener("close", () => {
    if (syncing) stopSync();
  });
  iphoneButton.addEventListener("click", async () => {
    iphoneButton.disabled = true;
    try {
      const { saved, taste } = read();
      const { link } = await invoke("music_sync_start", { profile: exportMusicProfile(saved, taste) });
      syncing = true;
      syncText();
      syncChoice.hidden = true;
      syncCode.replaceChildren();
      syncCode.hidden = false;
      new window.QRCode(syncCode, {
        text: link,
        width: 200,
        height: 200,
        colorDark: "#111111",
        colorLight: "#ffffff",
        correctLevel: window.QRCode.CorrectLevel.M,
      });
      syncNote.textContent = t(
        "Open Devil Music on your iPhone, go to Settings and scan this code. Both devices must be on the same Wi-Fi.",
      );
    } catch (error) {
      syncNote.textContent = errorText(error);
    } finally {
      iphoneButton.disabled = false;
    }
  });
  window.__TAURI__?.event?.listen?.("music-sync-received", async event => {
    try {
      await restore(mergeCollectionTransfer(read(), readCollectionTransfer(String(event.payload))));
      await stopSync(t("Synced with your iPhone. Its liked songs and playlists were added here."));
    } catch (error) {
      status.textContent = errorText(error);
    }
  });
  // The weekly copy is made quietly a little after start, so it never slows the app down as it opens.
  if (window.__TAURI__?.core?.invoke)
    setTimeout(async () => {
      await listCopies();
      const newest = copies[0]?.savedAt || 0;
      if (autoOn() && Date.now() / 1000 - newest >= WEEK) await saveCopy().catch(() => {});
    }, 20000);
  importing.addEventListener("click", () => file.click());
  file.addEventListener("change", () =>
    run(async () => {
      const selected = file.files[0];
      file.value = "";
      candidate = null;
      collection = null;
      preview.hidden = true;
      if (!selected) return;
      const source = await selected.text();
      if (JSON.parse(source)?.format === "devil-music-collection")
        collection = readCollectionTransfer(source);
      else candidate = importMusicProfile(source);
      describe();
      preview.hidden = false;
    }),
  );
  cancel.addEventListener("click", () => {
    candidate = null;
    collection = null;
    preview.hidden = true;
  });
  apply.addEventListener("click", () =>
    run(async () => {
      if (collection) {
        await restore(mergeCollectionTransfer(read(), collection));
        collection = null;
        preview.hidden = true;
        status.textContent = t("Collection added. Your listening preferences were kept.");
        return;
      }
      if (!candidate) return;
      await restore(candidate);
      candidate = null;
      preview.hidden = true;
      status.textContent = t("Music profile restored. Recommendations will use these preferences.");
    }),
  );
}

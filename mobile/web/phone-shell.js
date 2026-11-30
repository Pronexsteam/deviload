// The iPhone frame around the shared music page: a tab bar at the bottom, the player bar as a mini player
// above it, the full player opening on its player face, and the date over the home greeting. It drives the
// page only through the controls the desktop already has (it clicks them), so the music code is the same on
// both; mobile.css lays everything out.
import { t, onLanguageChange, locale } from "./i18n.js";

const one = selector => document.querySelector(selector);

// Calls back once the selector matches: now, or when the music page has built it.
function whenPresent(selector, callback) {
  const found = one(selector);
  if (found) {
    callback(found);
    return;
  }
  const observer = new MutationObserver(() => {
    const node = one(selector);
    if (!node) return;
    observer.disconnect();
    callback(node);
  });
  observer.observe(document.body, { childList: true, subtree: true });
}

// Views that belong to each tab; any other page (an artist, an album, a mix) stays under the tab it was
// opened from.
const LIBRARY_VIEWS = new Set(["library", "playlist", "interest", "favorites", "recent", "offline"]);
const TABS = [
  { id: "home", icon: "house-simple", label: "Music home" },
  { id: "library", icon: "playlist", label: "Library" },
  { id: "search", icon: "magnifying-glass", label: "Search" },
  { id: "stats", icon: "equalizer", label: "Recap" },
];

function wireTabs(workspace) {
  const bar = document.createElement("nav");
  bar.className = "phone-tabbar";
  const tabs = TABS.map(tab => {
    const node = document.createElement("button"),
      icon = document.createElement("span"),
      label = document.createElement("span");
    node.type = "button";
    node.className = "phone-tab";
    node.dataset.tab = tab.id;
    icon.className = "icon";
    icon.dataset.icon = tab.icon;
    icon.setAttribute("aria-hidden", "true");
    label.className = "phone-tab-label";
    node.append(icon, label);
    node.addEventListener("click", () => choose(tab.id));
    bar.append(node);
    return { id: tab.id, key: tab.label, node, label };
  });
  document.body.append(bar);
  const translate = () => {
    bar.setAttribute("aria-label", t("Devil Music"));
    for (const tab of tabs) tab.label.textContent = t(tab.key);
  };
  translate();
  onLanguageChange(translate);

  let active = "",
    beforeStats = "home";
  function mark(id) {
    if (active === id) return;
    active = id;
    for (const tab of tabs) {
      const on = tab.id === id;
      tab.node.classList.toggle("is-active", on);
      if (on) tab.node.setAttribute("aria-current", "page");
      else tab.node.removeAttribute("aria-current");
    }
    document.body.dataset.phoneTab = id;
  }
  const view = () => workspace.dataset.view || "home";
  const toTop = (behavior = "smooth") =>
    workspace.querySelector(".music-main-content")?.scrollTo({ top: 0, behavior });
  function choose(id) {
    if (id === "stats") {
      // The listening summary opens "Your week in music" with its month and year pages.
      const card = one(".music-sidebar-stats");
      if (!card) return;
      if (active !== "stats") beforeStats = active;
      card.click();
      const dialog = one(".music-stats-dialog");
      if (!dialog?.open) return;
      mark("stats");
      dialog.addEventListener("close", () => active === "stats" && mark(beforeStats), { once: true });
      return;
    }
    const was = active;
    // Another tab starts at its top, as a separate page would.
    if (was !== id) toTop("instant");
    if (id === "home") {
      mark("home");
      if (view() !== "home") one(".music-navigation-home")?.click();
      else toTop();
    } else if (id === "library") {
      mark("library");
      if (view() !== "library") one('[data-music-view="library"]')?.click();
      else toTop();
    } else if (id === "search") {
      // The search page starts from the moods; results and the pages opened from them stay under it.
      if (was !== "search" && !["home", "search"].includes(view())) one(".music-navigation-home")?.click();
      mark("search");
      const input = document.getElementById("music-query");
      input?.focus({ preventScroll: true });
      input?.select();
    }
  }
  new MutationObserver(() => {
    const current = view();
    document.body.dataset.phoneView = current;
    if (current === "search") mark("search");
    else if (LIBRARY_VIEWS.has(current)) mark("library");
    else if (current === "home" && active !== "search" && active !== "stats") mark("home");
  }).observe(workspace, { attributes: true, attributeFilter: ["data-view"] });
  document.body.dataset.phoneView = view();
  mark(LIBRARY_VIEWS.has(view()) ? "library" : view() === "search" ? "search" : "home");
}

// Library, Liked songs and History: the desktop keeps these page buttons in the library sidebar, which the
// phone does not show; they move under the library pages' title, as a row of pills.
function wireLibraryPills(tabs) {
  const content = one("#devil-music > .music-main-content"),
    heading = content?.querySelector(":scope > .music-content-heading");
  if (heading) heading.after(tabs);
}

// The player bar is the mini player: a tap anywhere but its buttons opens the full player, the way a tap on
// its cover does; a swipe up opens it too, and a swipe left or right skips to the next or previous song with the
// bar's own (hidden) buttons.
function wireMiniPlayer() {
  let swiped = false;
  document.addEventListener(
    "click",
    event => {
      const dock = event.target.closest?.(".music-dock");
      if (!dock || document.body.classList.contains("music-stage-open")) return;
      if (swiped) {
        swiped = false;
        event.preventDefault();
        event.stopPropagation();
        return;
      }
      if (event.target.closest("button, input, summary, a, select, .music-now-art")) return;
      dock.querySelector(".music-now-art")?.click();
    },
    true,
  );
  let start = null;
  document.addEventListener(
    "touchstart",
    event => {
      const dock = event.target.closest?.(".music-dock");
      start =
        dock && event.touches.length === 1 && !document.body.classList.contains("music-stage-open")
          ? { dock, x: event.touches[0].clientX, y: event.touches[0].clientY }
          : null;
    },
    { passive: true },
  );
  document.addEventListener(
    "touchmove",
    event => {
      if (!start) return;
      const dx = event.touches[0].clientX - start.x,
        dy = event.touches[0].clientY - start.y;
      // The song slides a little with the finger, so the gesture shows what it will do.
      if (Math.abs(dx) > Math.abs(dy)) start.dock.style.setProperty("--phone-swipe", `${dx * 0.35}px`);
    },
    { passive: true },
  );
  document.addEventListener(
    "touchend",
    event => {
      if (!start) return;
      const { dock, x, y } = start;
      start = null;
      dock.style.removeProperty("--phone-swipe");
      const dx = event.changedTouches[0].clientX - x,
        dy = event.changedTouches[0].clientY - y;
      const buttons = [...dock.querySelectorAll(".music-transport-buttons > button")];
      const find = name => buttons.find(node => node.querySelector(`.icon[data-icon^="${name}"]`));
      // The gesture's own click goes first; the tap the browser sends after the finger lifts is then dropped.
      if (Math.abs(dx) > 60 && Math.abs(dx) > Math.abs(dy) * 1.5) {
        find(dx < 0 ? "skip-forward" : "skip-back")?.click();
        swiped = true;
      } else if (dy < -40 && Math.abs(dy) > Math.abs(dx) * 1.5) {
        dock.querySelector(".music-now-art")?.click();
        swiped = true;
      }
      if (swiped) setTimeout(() => (swiped = false), 400);
    },
    { passive: true },
  );
}

// Lists and cards, the iOS way: a long press opens the song's menu (the desktop's right-click menu, which
// mobile.css shows as a bottom sheet), and a queue row swiped to the left leaves the queue through its own
// remove button.
function wireTouchMenus() {
  let press = null,
    pressed = false;
  const cancel = () => {
    if (press) clearTimeout(press.timer);
    press = null;
  };
  document.addEventListener(
    "touchstart",
    event => {
      cancel();
      const host = event.target.closest?.(".music-track-row, .music-card, .music-queue-track");
      if (!host || event.touches.length !== 1 || event.target.closest("input, select, summary")) return;
      const { clientX, clientY } = event.touches[0];
      const target = event.target;
      press = {
        x: clientX,
        y: clientY,
        timer: setTimeout(() => {
          press = null;
          pressed = true;
          target.dispatchEvent(
            new MouseEvent("contextmenu", { bubbles: true, cancelable: true, clientX, clientY, button: 2 }),
          );
        }, 480),
      };
    },
    { passive: true },
  );
  document.addEventListener(
    "touchmove",
    event => {
      if (press && Math.hypot(event.touches[0].clientX - press.x, event.touches[0].clientY - press.y) > 10)
        cancel();
    },
    { passive: true },
  );
  document.addEventListener("touchend", cancel, { passive: true });
  // The click that ends a long press does not also play the song.
  document.addEventListener(
    "click",
    event => {
      if (!pressed) return;
      pressed = false;
      event.preventDefault();
      event.stopPropagation();
    },
    true,
  );

  let row = null;
  document.addEventListener(
    "touchstart",
    event => {
      const track = event.target.closest?.(".music-queue-track");
      row =
        track && event.touches.length === 1
          ? { track, x: event.touches[0].clientX, y: event.touches[0].clientY, dx: 0, sideways: null }
          : null;
    },
    { passive: true },
  );
  document.addEventListener(
    "touchmove",
    event => {
      if (!row) return;
      const dx = event.touches[0].clientX - row.x,
        dy = event.touches[0].clientY - row.y;
      if (row.sideways === null && Math.hypot(dx, dy) > 8) row.sideways = Math.abs(dx) > Math.abs(dy);
      if (!row.sideways) return;
      row.dx = Math.min(0, dx);
      row.track.style.translate = `${row.dx}px 0`;
    },
    { passive: true },
  );
  document.addEventListener(
    "touchend",
    () => {
      if (!row) return;
      const { track, dx } = row;
      row = null;
      track.style.translate = "";
      if (dx < -90) track.querySelector('.music-queue-actions button:has(.icon[data-icon="x-circle"])')?.click();
    },
    { passive: true },
  );
}

// Bottom sheets (the song menus, the More menu, small windows) close with a swipe down from their top.
function wireSheetSwipe() {
  const SHEETS =
    ".music-dock-menu:popover-open, .music-track-options:popover-open, .music-context-menu:popover-open, dialog[open]:not(.music-stage)";
  let sheet = null;
  document.addEventListener(
    "touchstart",
    event => {
      const found = event.target.closest?.(SHEETS);
      sheet =
        found &&
        event.touches.length === 1 &&
        found.scrollTop <= 0 &&
        !event.target.closest('input[type="range"], select, textarea')
          ? { node: found, y: event.touches[0].clientY, dy: 0 }
          : null;
    },
    { passive: true },
  );
  document.addEventListener(
    "touchmove",
    event => {
      if (!sheet) return;
      sheet.dy = Math.max(0, event.touches[0].clientY - sheet.y);
      sheet.node.style.translate = `0 ${sheet.dy}px`;
    },
    { passive: true },
  );
  document.addEventListener(
    "touchend",
    () => {
      if (!sheet) return;
      const { node, dy } = sheet;
      sheet = null;
      node.style.translate = "";
      if (dy < 90) return;
      if (node.tagName === "DIALOG") node.close();
      else node.hidePopover?.();
    },
    { passive: true },
  );
}

// Large titles: once a page's title has scrolled away, it comes back small in a glass bar at the top, as in
// iPhone apps; a tap on the bar scrolls back up.
function wireCompactTitle(workspace) {
  const scroller = workspace.querySelector(":scope > .music-main-content");
  if (!scroller) return;
  const bar = document.createElement("div"),
    title = document.createElement("button");
  bar.className = "phone-navbar";
  bar.setAttribute("aria-hidden", "true");
  title.type = "button";
  title.className = "phone-navbar-title";
  title.tabIndex = -1;
  bar.append(title);
  document.body.append(bar);
  const text = () => {
    if (document.body.dataset.phoneTab === "search" && workspace.dataset.view === "home") return "";
    const node =
      workspace.dataset.view === "home" ? one(".music-welcome-copy h2") : document.getElementById("music-heading");
    return node?.textContent.trim() || "";
  };
  let shown = false,
    frame = 0;
  const update = () => {
    frame = 0;
    const on = scroller.scrollTop > 72 && !!text();
    if (on === shown) return;
    shown = on;
    if (on) title.textContent = text();
    bar.classList.toggle("is-shown", on);
  };
  scroller.addEventListener("scroll", () => (frame ||= requestAnimationFrame(update)), { passive: true });
  new MutationObserver(() => {
    shown = false;
    bar.classList.remove("is-shown");
    requestAnimationFrame(update);
  }).observe(workspace, { attributes: true, attributeFilter: ["data-view"] });
  title.addEventListener("click", () => scroller.scrollTo({ top: 0, behavior: "smooth" }));
}

// The full player opens on the cover and controls; its Lyrics and Queue buttons switch to the words or the
// queue. A swipe down from the top half or a tap on the grabber closes it. On the lyrics page a round "Aa"
// button opens the lyrics' own tools (text size, find, source, timing, the story card) as a small sheet.
function wireFullPlayer(stage) {
  const layout = stage.querySelector(".music-stage-layout");
  const tools = document.createElement("button"),
    glyph = document.createElement("span");
  tools.type = "button";
  tools.className = "phone-lyrics-tools-toggle";
  glyph.className = "icon";
  glyph.dataset.icon = "text-aa";
  glyph.setAttribute("aria-hidden", "true");
  tools.append(glyph);
  tools.setAttribute("aria-expanded", "false");
  const label = () => (tools.title = tools.ariaLabel = `${t("Lyrics")}: ${t("Settings")}`);
  label();
  onLanguageChange(label);
  layout?.append(tools);
  const toolsOpen = () => stage.classList.contains("phone-tools-open");
  const setTools = open => {
    if (toolsOpen() === open) return;
    stage.classList.toggle("phone-tools-open", open);
    tools.setAttribute("aria-expanded", String(open));
  };
  tools.addEventListener("click", () => setTools(!toolsOpen()));
  // A tap anywhere else closes the sheet; leaving the lyrics page or the player does too.
  stage.addEventListener("click", event => {
    if (toolsOpen() && !event.target.closest(".music-lyrics-tools, .phone-lyrics-tools-toggle")) setTools(false);
  });
  stage.addEventListener("close", () => setTools(false));
  // The artist under the song opens the artist's page; the player steps down so the page is in front.
  stage.addEventListener("click", event => {
    if (event.target.closest(".music-now-info .music-artist-link"))
      setTimeout(() => stage.open && stage.close(), 0);
  });
  new MutationObserver(() => {
    if (!stage.classList.contains("has-lyrics") || stage.classList.contains("showing-stage-queue"))
      setTools(false);
  }).observe(stage, { attributes: true, attributeFilter: ["class"] });
  new MutationObserver(() => {
    if (!stage.open || stage.classList.contains("showing-stage-queue")) return;
    const trigger = stage.querySelector(".music-stage-lyrics-trigger");
    if (trigger?.getAttribute("aria-pressed") === "true") trigger.click();
  }).observe(stage, { attributes: true, attributeFilter: ["open"] });
  let startY = null;
  stage.addEventListener(
    "touchstart",
    event => {
      const touch = event.touches[0];
      startY =
        event.touches.length === 1 &&
        touch.clientY < innerHeight * 0.5 &&
        !event.target.closest("input, .music-stage-lyrics, .music-queue-panel")
          ? touch.clientY
          : null;
    },
    { passive: true },
  );
  stage.addEventListener(
    "touchend",
    event => {
      if (startY !== null && event.changedTouches[0].clientY - startY > 90 && stage.open) stage.close();
      startY = null;
    },
    { passive: true },
  );
}

// The lyrics' "Follow current line" button stays on the page while the other tools wait in the sheet; it has
// no class of its own, so it is marked by its label.
function wireLyricsTools(toolbar) {
  const resume = [...toolbar.children].find(
    node => node.tagName === "BUTTON" && node.title === t("Follow current line"),
  );
  resume?.classList.add("phone-lyrics-resume");
}

// "Saturday, 30 November" over the greeting, in the interface language.
function wireDate(copy) {
  const date = document.createElement("span");
  date.className = "phone-date";
  copy.prepend(date);
  const write = () => {
    try {
      date.textContent = new Intl.DateTimeFormat(locale(), {
        weekday: "long",
        day: "numeric",
        month: "long",
      }).format(new Date());
    } catch {
      date.textContent = "";
    }
  };
  write();
  onLanguageChange(write);
  document.addEventListener("visibilitychange", () => document.hidden || write());
}

export function wirePhoneShell() {
  const workspace = document.getElementById("devil-music");
  wireTabs(workspace);
  wireMiniPlayer();
  wireTouchMenus();
  wireSheetSwipe();
  whenPresent("#devil-music > .music-main-content", () => wireCompactTitle(workspace));
  whenPresent("#music-now-playing", wireFullPlayer);
  whenPresent(".music-welcome-copy", wireDate);
  whenPresent(".music-lyrics-tools", wireLyricsTools);
  whenPresent(".music-sidebar-controls > .music-tabs", wireLibraryPills);
  // The round header buttons (language, settings) sit beside the home greeting.
  whenPresent(".music-welcome", welcome => {
    const actions = one("main > .topbar > .topbar-actions");
    if (actions) welcome.append(actions);
  });
}

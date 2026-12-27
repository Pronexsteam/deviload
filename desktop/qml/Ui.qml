pragma Singleton
import QtQuick
import "kino.mjs" as Sums

// Colours, and where the listener is: a trail of pages to go back through.
QtObject {
    // Each theme is a scene of its own: a sky, what stands round the song, and the colours that go with them.
    readonly property var themes: [
        { id: "eclipse", name: qsTr("Затмение"), note: qsTr("Корона солнца дышит под бас"), accent: "#fa4b5c", deep: "#fa4b5c", high: "#ff8791", panel: "#131315", ink: "#f6f5f3", soft: "#c6c4c4", a: "#a8485a", b: "#5d5aa0", c: "#000000", ring: "#f1eff3", pure: true, clean: true, aura: true },
        { id: "hole", name: qsTr("Чёрная дыра"), note: qsTr("Раскалённый диск гнёт свет звёзд"), accent: "#ffa23a", deep: "#d4560c", high: "#ffc06a", panel: "#14100c", a: "#ffb765", b: "#d5401a", c: "#000000", over: true, dark: true },
        { id: "magnet", lit: true, name: qsTr("Ртуть"), note: qsTr("Жидкий металл перетекает вокруг песни"), accent: "#dfe3ea", deep: "#8d95a3", high: "#ffffff", panel: "#0c0d10", a: "#eef1f6", b: "#ff2436", c: "#000000", over: true, dark: true },
        { id: "polar", name: qsTr("Сияние"), note: qsTr("Северные огни над озером"), accent: "#4cf0b4", deep: "#0f9f8a", high: "#8dffd6", panel: "#07191f", a: "#32f5a2", b: "#8a5cff", c: "#000000", dark: true },
        { id: "rain", name: qsTr("Дождь"), note: qsTr("Ночной город за мокрым стеклом"), accent: "#7fb2d9", deep: "#3f6f99", high: "#a9cfec", panel: "#0d141b", a: "#ffb066", b: "#6f9cc0", c: "#d8503c" },
        { id: "deep", name: qsTr("Глубина"), note: qsTr("Солнце сквозь толщу воды"), accent: "#38d6ff", deep: "#0a7fc4", high: "#86ecff", panel: "#061a28", a: "#5fe3ff", b: "#0a5f8c", c: "#c58cff", dark: true },
        { id: "vinyl", name: qsTr("Винил"), note: qsTr("Пластинка, лампа и тёплое дерево"), accent: "#ffb35c", deep: "#c9651f", high: "#ffd091", panel: "#1c120b", a: "#ffc98a", b: "#8a4a22", c: "#000000", disc: true, dark: true },
        { id: "live", name: "Ambient", note: qsTr("Свет обложки льётся по окну и дышит с песней"), accent: "#ff4262", deep: "#a81e3c", high: "#ff8aa0", panel: "#141014", a: "#ff4262", b: "#6a2338", c: "#101014", live: true, clean: true },
        { id: "xmas", name: qsTr("Рождество"), note: qsTr("Снег, лес и тёплый свет окна"), ring: "#ffb26b", accent: "#e8424a", deep: "#b01f2b", high: "#ff7a7d", panel: "#0c1524", a: "#ffc46b", b: "#c8202c", c: "#0a1830" },
        // Three that feel like other players: the cover is square there, and its colour washes the window.
        { id: "grin", name: qsTr("Грин"), note: qsTr("Ровная и тёмная, цвет обложки льётся сверху"), accent: "#1ed760", deep: "#17a94b", high: "#4be584", panel: "#161616", ink: "#ffffff", soft: "#c4c4c4", a: "#2f6f4a", b: "#1d3d2b", c: "#121212", halo: "plain", plain: 8, wash: true, pure: true, dark: true },
        { id: "cider", name: qsTr("Сидр"), note: qsTr("Размытая обложка плывёт по всему окну"), accent: "#fa2d48", deep: "#d3173a", high: "#ff6076", panel: "#1c1a1e", ink: "#ffffff", soft: "#c9c4ca", a: "#b03a5b", b: "#4a3f8f", c: "#141216", halo: "plain", plain: 14, wash: true, pour: true },
        { id: "air", name: qsTr("Эфир"), note: qsTr("Свет песни медленно плывёт в воздухе"), accent: "#ff4a57", deep: "#c4202f", high: "#ff8088", panel: "#0d0d0d", ink: "#ffffff", soft: "#bebebe", a: "#c9a27c", b: "#6d4a63", c: "#030303", halo: "plain", plain: 14, wash: true, pure: true, clean: true },
        { id: "noon", name: qsTr("Полдень"), note: qsTr("Светлая: солнце сквозь листву"), accent: "#e8552d", deep: "#cf3d18", high: "#ff7d54", panel: "#fffaf3", ink: "#2a211c", soft: "#75665c", a: "#a9bcd6", b: "#ffc83d", c: "#fff3dd", light: true },
        { id: "own", name: qsTr("Своя"), note: qsTr("Ваш фон и ваши цвета"), accent: "#ff4262", deep: "#7a1f3a", high: "#ff8aa0", panel: "#141114", a: "#ff4262", b: "#6a2338", c: "#101014", own: true, soft: "#d3c9ce" },
    ]
    property string themeId: Store.get("theme") ?? "eclipse"
    readonly property var theme: themes.find(one => one.id === themeId) ?? themes[0]
    function wear(id) { themeId = id; Store.set("theme", id); tinted = null; paint() }
    // A living theme wears the song's colours; they are made light enough to read by.
    property var tinted: null
    property string worn: ""
    function readable(c, light) { return Qt.hsla(Math.max(0, c.hslHue), Math.min(1, c.hslSaturation * 1.15), Math.max(light, Math.min(0.76, c.hslLightness)), 1) }
    function paint() {
        const image = Music.song?.image
        if (!image || !(theme.clean || theme.own || theme.wash || theme.lit)) return
        const url = Music.picture(image, 120)
        worn = url
        Tint.of(url, found => { if (worn === url && (theme.clean || theme.own || theme.wash || theme.lit)) tinted = found })
    }
    // ---- The listener's own theme: a picture or a film behind, and colours from the cover, from that file, or picked by hand.
    property string ownFile: Store.get("ownFile") ?? ""
    readonly property bool ownFilm: /\.(mp4|webm|mkv|mov|avi)$/i.test(ownFile)
    // One picture of that film: it stands where the film is not played. The program has one player for it and no more.
    property string stillOf: Store.get("stillOf") ?? ""
    readonly property url still: ownFilm && stillOf === ownFile ? Store.beside("own-film.jpg") : ""
    property var filmIn: null          // the one background that plays it
    property string ownFrom: Store.get("ownFrom") ?? (ownFile ? "file" : "cover")   // cover, file, hand
    property var ownHand: Store.get("ownHand") ?? ["#ff4262", "#7a2be2", "#12101c"]
    property string ownHalo: Store.get("ownHalo") ?? "live"
    property real ownDim: Store.get("ownDim") ?? 0
    property bool dimmed: Store.get("dimmed") ?? false       // the listener set the shade; otherwise it fits the file
    property real glare: Store.get("glare") ?? 0.5            // how light the file is at its lightest so far
    readonly property real shade: dimmed ? ownDim : Math.max(0.3, Math.min(0.85, 1 - 0.24 / Math.max(0.01, glare)))
    property var seen: Store.get("ownSeen") ?? null   // the colours of the file
    property bool trying: false                       // a colour is being dragged: no slow changes
    readonly property bool byHand: theme.own === true && ownFrom === "hand"
    readonly property var ownDyes: ownFrom === "hand" ? ownHand.map(one => Qt.color(one)) : ownFrom === "file" && ownFile ? seen?.map(one => Qt.color(String(one))) ?? null : tinted
    readonly property var dyes: theme.own ? ownDyes : theme.live ? tinted : null
    // Colours for the sky alone: the buttons keep the theme's own.
    readonly property var washes: dyes ?? ((theme.wash || theme.aura) && coverlight ? tinted : null)
    // Less that moves: asked for by the listener, or found out by itself when the computer cannot keep up.
    property bool restful: Store.get("restful") === true
    readonly property int ease: Math.max(Pace.ease, restful ? 2 : 0)
    function choose(name, value) { Ui[name] = value; Store.set(name, value) }
    function behind(file) {
        saw(null); choose("ownFile", file); choose("dimmed", false); choose("glare", 0)
        if (!file) { if (ownFrom === "file") choose("ownFrom", "cover"); return }
        if (ownFrom !== "hand") choose("ownFrom", "file")
        if (!ownFilm) Tint.of(file, found => { if (ownFile === file) saw(found) })
    }
    function dim(value) { choose("ownDim", value); choose("dimmed", true) }
    function saw(found) {
        const light = found?.length > 3 ? Qt.color(String(found[3])).r : 0
        if (light > glare) choose("glare", light)
        seen = found; Store.set("ownSeen", found ? Array.from(found).map(String) : null) }
    function dye(c, light) { return byHand ? Qt.hsla(Math.max(0, c.hslHue), c.hslSaturation, Math.max(light - 0.12, Math.min(0.9, c.hslLightness)), 1) : readable(c, light) }
    readonly property real quiet: Math.max(0.5, Math.min(0.95, (bright(soft) - bright(panel)) / (bright(ink) - bright(panel))))      // ink seen this strongly looks like "soft"
    function bright(c) { return c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722 }
    property Connections turned: Connections { target: Music; function onSongChanged() { Ui.paint() } }
    Component.onCompleted: paint()
    readonly property bool light: !!theme.light
    property color ink: theme.ink ?? "#f4eef0"
    property color soft: theme.soft ?? "#cbc2c7"
    // Where the colours are going. Drawn icons take these at once: a picture for every step in between would be a waste.
    readonly property color redGoal: dyes ? dye(dyes[0], 0.62) : theme.accent
    readonly property color deepGoal: dyes ? Qt.darker(dye(dyes[0], 0.5), 1.5) : theme.deep
    property color red: redGoal
    property color deep: deepGoal
    property color high: dyes ? Qt.lighter(dye(dyes[0], 0.6), 1.15) : theme.high
    function pour(c, light) { return theme.wash || theme.aura ? Qt.hsla(Math.max(0, c.hslHue), Math.min(0.72, c.hslSaturation * 1.1), Math.min(light, Math.max(0.2, c.hslLightness)), 1) : dye(c, light) }
    // The light of the song: its colour, and beside it its cooler neighbour, unless the cover has a second one of its own. It is
    // reckoned the way the eye measures (OKLCH), so every hue shines with one strength and none of them is neon or mud.
    function measure(c) {
        const lin = v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4), r = lin(c.r), g = lin(c.g), b = lin(c.b)
        const l = Math.cbrt(0.41222147 * r + 0.53633254 * g + 0.05144599 * b), m = Math.cbrt(0.2119035 * r + 0.68069955 * g + 0.10739696 * b), s = Math.cbrt(0.08830246 * r + 0.28171884 * g + 0.6299787 * b)
        const x = 1.9779985 * l - 2.42859221 * m + 0.4505937 * s, y = 0.02590404 * l + 0.78277177 * m - 0.80867577 * s
        return { full: Math.hypot(x, y), hue: (Math.atan2(y, x) * 180 / Math.PI + 360) % 360 }
    }
    function lamp(light, full, hue, quiet) {
        // A dim yellow is mud: gold is drawn toward copper, and a yellow green gives up some of its strength.
        hue = (hue + 360) % 360
        if (hue > 45 && hue <= 105) { hue = 45 + (hue - 45) * 0.55; full *= 0.88 } else if (hue > 105 && hue < 130) full *= 0.6
        full = full < 0.022 ? 0.006 : quiet ? full : Math.max(0.075, Math.min(0.14, full))
        const gam = v => v <= 0.0031308 ? 12.92 * v : 1.055 * Math.pow(v, 1 / 2.4) - 0.055, at = hue * Math.PI / 180
        for (;; full *= 0.94) {
            const x = full * Math.cos(at), y = full * Math.sin(at), l = Math.pow(light + 0.39633778 * x + 0.21580376 * y, 3), m = Math.pow(light - 0.10556135 * x - 0.06385417 * y, 3), s = Math.pow(light - 0.08948418 * x - 1.29148555 * y, 3)
            const r = 4.07674166 * l - 3.30771159 * m + 0.23096993 * s, g = -1.268438 * l + 2.6097574 * m - 0.3413194 * s, b = -0.00419609 * l - 0.70341861 * m + 1.7076147 * s
            if (full < 0.004 || Math.min(r, g, b) > -0.002 && Math.max(r, g, b) < 1.002) return Qt.rgba(...[r, g, b].map(v => gam(Math.max(0, Math.min(1, v)))), 1)
        }
    }
    // What a cover is before its picture comes: a few quiet tones of one strength, from the same reckoning. The first is without colour.
    readonly property var tones: [-1, 20, 50, 150, 200, 245, 285, 330].map(hue => lamp(light ? 0.86 : 0.33, hue < 0 ? 0 : 0.05, hue, true))
    readonly property var glowing: {
        if (!(theme.aura || theme.wash || theme.lit) || !coverlight || !tinted) return null
        let one = measure(tinted[0]), two = measure(tinted[1]); const away = (p, q) => (p - q + 540) % 360 - 180
        if (one.full < 0.022 && two.full > 0.05) { one = two; two = { full: 0, hue: 0 } }
        if (two.full < 0.05 || Math.abs(away(two.hue, one.hue)) < 32) two = { full: one.full * 0.9, hue: one.hue + Math.max(-42, Math.min(42, away(275, one.hue))) }
        // Two browns together are mud: beside copper and gold lies wine.
        if (one.full > 0.03 && one.hue > 25 && one.hue < 115 && two.hue > 38 && two.hue < 115) two = { full: Math.max(two.full, 0.10), hue: 12 }
        return [lamp(0.55, one.full, one.hue), lamp(0.50, two.full, two.hue)]
    }
    property color a: glowing ? glowing[0] : washes ? pour(washes[0], 0.4) : theme.aura && !coverlight ? "#000000" : theme.a
    property color b: glowing ? glowing[1] : washes ? pour(washes[1], 0.3) : theme.aura && !coverlight ? "#000000" : theme.b
    property color c: washes ? washes[2] : theme.c
    readonly property color panel: theme.own && dyes ? Qt.hsla(Math.max(0, red.hslHue), Math.min(0.32, red.hslSaturation * 0.5), 0.075, 1) : theme.panel
    // The frame: the column of the programs and the player are one body of one tone, without a line in it. In a clean theme
    // it takes the shade of the cover, dark and quiet; in the others it is the theme's own. The floor is what the stage is made of.
    readonly property color cast: theme.light ? theme.panel : theme.own ? red : (theme.clean || theme.wash) && tinted && (coverlight || theme.live) ? tinted[0] : theme.panel
    readonly property real chroma: theme.light ? 0 : (theme.clean || theme.wash || theme.own) ? Math.min(theme.live ? 0.30 : 0.20, cast.hslSaturation * 0.32) : Math.min(0.42, cast.hslSaturation)
    property color ground: light ? "#efe7da" : Qt.hsla(Math.max(0, cast.hslHue), chroma, 0.092, 1)
    property color floor: light ? "#fbf7ef" : Qt.hsla(Math.max(0, cast.hslHue), chroma, 0.040, 1)
    Behavior on ground { enabled: !Ui.trying; ColorAnimation { duration: 900 } } Behavior on floor { enabled: !Ui.trying; ColorAnimation { duration: 900 } }
    readonly property color sheet: Qt.rgba(panel.r, panel.g, panel.b, 0.96)
    // A pure theme keeps its colour for what is pressed and chosen; its glass and its edges are plain.
    readonly property bool pure: theme.pure === true
    readonly property color line: pure ? "#17ffffff" : light ? Qt.rgba(ink.r, ink.g, ink.b, 0.14) : Qt.rgba(red.r * 0.6 + 0.4, red.g * 0.6 + 0.4, red.b * 0.6 + 0.4, 0.26)
    readonly property color edge: pure ? "#a0ffffff" : light ? Qt.rgba(ink.r, ink.g, ink.b, 0.4) : Qt.rgba(red.r * 0.5 + 0.5, red.g * 0.5 + 0.5, red.b * 0.5 + 0.5, 0.75)
    // The main button: the colour of the words in a clean theme, the theme's own colour in the others. What is written on it is `overKey`.
    readonly property color key: theme.clean ? ink : red
    readonly property color overKey: theme.clean ? "#111113" : overRed
    readonly property color keyLit: theme.clean ? "#14000000" : light ? "#14000000" : "#24ffffff"
    readonly property bool bare: pure || theme.live === true     // nothing painted behind: tones may be clear
    readonly property var digits: ({ tnum: 1 })                 // numbers of one width: a running clock does not tremble
    readonly property color overRed: theme.own ? (bright(redGoal) > 0.58 ? "#17100f" : "#ffffff") : bright(redGoal) < 0.5 ? "#ffffff" : Qt.rgba(deepGoal.r * 0.22, deepGoal.g * 0.22, deepGoal.b * 0.22, 1)
    Behavior on red { enabled: !Ui.trying; ColorAnimation { duration: 450 } } Behavior on deep { enabled: !Ui.trying; ColorAnimation { duration: 700 } } Behavior on high { enabled: !Ui.trying; ColorAnimation { duration: 700 } }
    Behavior on a { enabled: !Ui.trying; ColorAnimation { duration: 1200 } } Behavior on b { enabled: !Ui.trying; ColorAnimation { duration: 1200 } } Behavior on c { enabled: !Ui.trying; ColorAnimation { duration: 1200 } }
    function wash(part) { return Qt.rgba(ink.r, ink.g, ink.b, light ? part * 0.62 : part) }
    function glow(part) { return Qt.rgba(red.r, red.g, red.b, part) }
    function paintOf(name) { return name === "red" ? redGoal : name === "soft" ? soft : name === "white" ? "#ffffff" : name === "on" ? overKey : name === "over" ? overRed : ink }

    // Which of the programs in this window is shown: "music", "loads" or "files". Each stands on its own.
    property string section: Store.get("section") ?? "music"
    property int toward: 1             // which way the next program lies in the title strip
    readonly property var line_: ["music", "cinema", "loads", "files", "cut", "convert"]
    function go_(name) { if (name !== section) toward = line_.indexOf(name) < line_.indexOf(section) ? -1 : 1; view = ""; if (name === "loads") Loads.open(); else if (name === "files") Vault.open(); else if (name === "cut") Cut.open(); else if (name === "convert") Morph.open(); else if (name === "cinema") Kino.open(); section = name; Store.set("section", name) }
    property string nearby: ""       // the song shown as if the pointer were on it
    property bool covered: false   // a window or a menu lies over everything
    property var page: ({ name: "home" })
    property int days: 7           // the stretch of time the story tells
    function tell(stretch) { days = stretch; view = "story" }
    property var storySeen: Array.from(Store.get("storySeen") ?? [])
    function sawStory(stretch) { const key = stretch + ":" + new Date().toDateString(); if (!storySeen.includes(key)) { storySeen = storySeen.concat([key]).slice(-9); Store.set("storySeen", storySeen) } }
    property var trail: []
    // What was looked for in the music: [{ text, when }], the latest first.
    property var asked: Array.from(Store.get("asked") ?? [])
    function note(text) { asked = Sums.noted(asked, text, Date.now()); Store.set("asked", asked) }
    function unask(text) { const had = asked; asked = text ? asked.filter(one => one.text !== text) : []; Store.set("asked", asked); if (!text) Music.undo(qsTr("История поиска очищена"), () => { asked = had; Store.set("asked", had) }) }
    property Item under: null      // the button or the field the pointer is on
    property string side: ""       // "", "queue", "sound"
    // The settings and one's own theme belong to every program: they remember from which one they were asked for.
    readonly property bool common: ["settings", "themes"].includes(page.name)
    property string host: "music"
    readonly property int brow: 40        // the upper row: the way back, the search, what can be done with the page
    readonly property int browY: strip || ladder    // and how far it stands from the edge of the window
    readonly property int head: browY + brow + 24        // where a page begins
    function aside(name) { side = side === name ? "" : name }
    property string view: ""       // "", "words", "clip": what covers the pages
    property int way: 0            // where the page came from: 1 further, -1 back
    // The scene's clock, for the small things that dance with it.
    property real time: 0
    property int eager: 0             // how many things in sight move too fast for the resting clock
    // The strip at the top of the window: the system's own keys stand in it (at the right on Windows, at the left on a Mac) and the window is
    // taken by it. Linux draws a frame of its own, and a window that fills the screen has no keys.
    property string os: Qt.platform.os
    property bool whole: false        // the window fills the screen: no buttons then
    readonly property int strip: (os === "windows" || os === "osx") && !whole ? 40 : 0
    readonly property real corner: margin + 120   // what the languages take of the upper row
    // The two columns at the left stand on one ladder: the same first line, the same step, the same height of a rung.
    // The first rung lies on the line of the search.
    readonly property int rung: 52
    // How the panels are made: "liquid" bends what lies under it, "matte" only blurs it, "off" is a plain plate and costs nothing.
    property string glass: Store.get("glass") ?? "liquid"
    property bool coverlight: Store.get("coverlight") !== false      // the window is lit by the cover of the song
    // The menu at the left may be put away: it comes out when the pointer touches the edge. Pages that are seldom needed go out of it one by one.
    property bool tucked: Store.get("tucked") === true
    property var stowed: Array.from(Store.get("stowed") ?? [])      // "music:history", …
    function stow(key, away) { stowed = away ? stowed.concat([key]) : stowed.filter(one => one !== key); Store.set("stowed", stowed) }
    // ---- The grid. Everything that is read begins at one line and ends at one line: `margin` from the menu and from the
    // right edge of the window. The glass that floats (the player, a panel) stands `frame` from the edges and keeps the
    // rest inside itself, so what lies in the player begins and ends on the same two lines as the page above it.
    readonly property int rail: 84           // the menu at the left
    readonly property int frame: 16          // from the menu and the window's edges to the glass
    readonly property int margin: 28         // from the menu and the right edge to what is read
    readonly property int gap: 12            // between two things that float
    readonly property int bar: 76            // the player
    readonly property int plate: 340         // a panel at the right
    property string middle: Store.get("middle") ?? "window"       // the keys of the player stand in the middle of the "window" or of the "page"
    property bool heroAxis: Store.get("heroAxis") === true      // a trial: in a wide window with a long queue the planet stands over the play key
    /// How cards stand in a row of this width: a whole number of them from the first line to the last, nothing cut.
    function fit(width) {
        const wide = Math.floor(width), many = Math.max(2, Math.floor((wide + 20) / 180))
        for (let gap = 20; gap < 20 + many; gap++) if ((wide - (many - 1) * gap) % many === 0) return { many: many, gap: gap, side: (wide - (many - 1) * gap) / many }
        return { many: many, gap: 20, side: Math.floor((wide - (many - 1) * 20) / many) }
    }
    property real lane: 0             // how wide the column of a page is, or will be when the panel has come to rest
    readonly property int step: 56
    readonly property int ladder: 10
    property int hears: 0             // how many pictures of the sound move the bands themselves
    property real beat: 0
    // One hint for all the buttons: it waits, and then glides from one to the next.
    property var hinted: null
    property bool told: false
    property Timer telling: Timer { interval: 480; onTriggered: Ui.told = true }
    property Timer hushing: Timer { interval: 140; onTriggered: { Ui.told = false; Ui.hinted = null } }
    function hint(button, on) {
        if (on) { hushing.stop(); hinted = button; if (!told) telling.restart() }
        else if (hinted === button) { telling.stop(); hushing.restart() }
    }
    // ---- The guide points at places by their names (Spot).
    property var spots: ({})
    property bool guiding: false
    signal guide(string name)        // of one program, or of all from the beginning
    function spot(name, item, here) { if (here) spots[name] = item; else if (spots[name] === item) delete spots[name] }
    function hush() { telling.stop(); hushing.stop(); told = false; hinted = null }
    property Item pane: null          // the picture of the window that all glass looks through
    signal menu(var item, var about, point where)
    signal search()
    property bool leaving: false  // the program is ending, not only its window
    signal gone()
    function quit() { if (leaving) return; ending(); Qt.quit() }
    /// The computer shuts down, or the system's own menu ends the program: nothing may hold it.
    function ending() { if (leaving) return; leaving = true; gone() }
    property bool tray: Store.get("tray") !== false          // the cross hides the window, the music plays on
    onTrayChanged: Store.set("tray", tray)
    signal remark(string text)      // something worth knowing while the window is not seen
    signal small()                 // the player becomes a small one in the corner
    signal ear()
    signal card()
    signal share(var film, real moment)
    signal news()
    signal commands()
    signal pick(string what)       // "folder" of songs or a "profile" file
    signal keep(string name, string text)   // a file saved where the listener says
    property string living: Store.get("living") ?? "art"      // moving covers: "off", "art" (published ones only), "clip"
    onLivingChanged: Store.set("living", living)
    property bool wide: Store.get("wide") ?? true                 // in the living theme the cover fills the window
    property bool floating: Store.get("floating") === true   // the line being sung, above all windows

    function open(name, about) {
        if (["settings", "themes"].includes(name)) host = section !== "music" ? section : common ? host : "music"
        view = ""; if (section !== "music") go_("music")
        if (page.name === name && JSON.stringify(page.about ?? null) === JSON.stringify(about ?? null)) return
        trail = trail.concat([page]).slice(-40); way = 1
        page = { name: name, about: about }
    }
    /// A new playlist is made at once and named on its own page.
    function begin() { Music.newList(qsTr("Новый плейлист")); open("own", { id: Music.lists[0].id }) }
    // A search being typed is one page, not a page for every letter.
    function swap(name, about) { view = ""; way = 0; page = { name: name, about: about } }
    function back() {
        if (view) { view = ""; return }
        if (!trail.length) return
        way = -1; page = trail[trail.length - 1]; trail = trail.slice(0, -1)
    }
    function go(item) {
        if (item.find) return open("search", { text: item.find, filter: item.kind === "artist" ? "artists" : "albums" })     // known by name only
        if (item.kind === "song") Music.playAlone(item)
        else if (item.kind === "own") open("own", { id: item.id })
        else if (item.kind === "mix") open("list", { kind: "mix", value: JSON.stringify({ playlistId: item.id }), title: item.title, image: item.image, note: item.subtitle })
        else if (item.kind === "category") open("list", { kind: "browse", value: "FEmusic_moods_and_genres_category", params: item.id, title: item.title })
        else open("list", { kind: "browse", value: item.id, title: item.title, image: item.image, note: item.subtitle, sort: item.kind })
    }

    // Pages already read this session open at once; the list forgets the oldest.
    property var kept: ({})
    property var order: []
    // Whoever asks the same thing while the answer is on its way waits for that answer: a second question only makes both slower.
    readonly property var asking: ({})
    function ask(command, args, reply) {
        const key = command + JSON.stringify(args), known = kept[key]
        if (known && Date.now() - known.at < 20 * 60000) return reply(known.data, "")
        if (asking[key]) { asking[key].push(reply); return }
        const waiting = asking[key] = [reply]
        Core.call(command, args, (data, error) => {
            delete asking[key]
            if (data) {
                kept[key] = { at: Date.now(), data: data }
                order.push(key)
                if (order.length > 40) delete kept[order.shift()]
            }
            for (const one of waiting) one(data, error)
        })
    }
    readonly property string language: uiLanguage
    function speak(name) { if (name === language) return; Store.set("language", name); again() }
    function again() { leaving = true; gone(); System.restart() }
    function plural(n, one, few, many) {
        if (language !== "ru") return n + " " + (n === 1 ? one : many)
        const a = n % 100, b = n % 10
        return n + " " + (a > 10 && a < 20 || b > 4 || !b ? many : b === 1 ? one : few)
    }
}

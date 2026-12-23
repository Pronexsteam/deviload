pragma Singleton
import QtQuick

// Colours, and where the listener is: a trail of pages to go back through.
QtObject {
    // Each theme is a scene of its own: a sky, what stands round the song, and the colours that go with them.
    readonly property var themes: [
        { id: "eclipse", name: qsTr("Затмение"), note: qsTr("Корона солнца дышит под бас"), accent: "#ff4262", deep: "#c81a3e", high: "#ff6a84", panel: "#121214", ink: "#f6f6f8", soft: "#a6a6ad", a: "#ff4262", b: "#37061a", c: "#000000", ring: "#f1eff3", pure: true },
        { id: "hole", name: qsTr("Чёрная дыра"), note: qsTr("Раскалённый диск гнёт свет звёзд"), accent: "#ffa23a", deep: "#d4560c", high: "#ffc06a", panel: "#14100c", a: "#ffb765", b: "#d5401a", c: "#000000", over: true, dark: true },
        { id: "magnet", name: qsTr("Магнит"), note: qsTr("Чёрная жидкость встаёт шипами под бас"), accent: "#dfe3ea", deep: "#8d95a3", high: "#ffffff", panel: "#0c0d10", a: "#eef1f6", b: "#ff2436", c: "#000000", over: true, dark: true },
        { id: "polar", name: qsTr("Сияние"), note: qsTr("Северные огни над озером"), accent: "#4cf0b4", deep: "#0f9f8a", high: "#8dffd6", panel: "#07191f", a: "#32f5a2", b: "#8a5cff", c: "#000000", dark: true },
        { id: "rain", name: qsTr("Дождь"), note: qsTr("Ночной город за мокрым стеклом"), accent: "#7fb2d9", deep: "#3f6f99", high: "#a9cfec", panel: "#0d141b", a: "#ffb066", b: "#6f9cc0", c: "#d8503c" },
        { id: "deep", name: qsTr("Глубина"), note: qsTr("Под водой, где плывут медузы"), accent: "#38d6ff", deep: "#0a7fc4", high: "#86ecff", panel: "#061a28", a: "#5fe3ff", b: "#0a5f8c", c: "#c58cff", dark: true },
        { id: "vinyl", name: qsTr("Винил"), note: qsTr("Пластинка, лампа и тёплое дерево"), accent: "#ffb35c", deep: "#c9651f", high: "#ffd091", panel: "#1c120b", a: "#ffc98a", b: "#8a4a22", c: "#000000", disc: true, dark: true },
        { id: "live", name: "Ambient", note: qsTr("Свет обложки льётся по окну и дышит с песней"), accent: "#ff4262", deep: "#a81e3c", high: "#ff8aa0", panel: "#141014", a: "#ff4262", b: "#6a2338", c: "#101014", live: true },
        { id: "xmas", name: qsTr("Рождество"), note: qsTr("Снег, лес и венок с огнями"), accent: "#e8424a", deep: "#b01f2b", high: "#ff7a7d", panel: "#0c1524", a: "#ffc46b", b: "#c8202c", c: "#0a1830", over: true },
        // Three that feel like other players: the cover is square there, and its colour washes the window.
        { id: "grin", name: qsTr("Грин"), note: qsTr("Ровная и тёмная, цвет обложки льётся сверху"), accent: "#1ed760", deep: "#17a94b", high: "#4be584", panel: "#161616", ink: "#ffffff", soft: "#b3b3b3", a: "#2f6f4a", b: "#1d3d2b", c: "#121212", halo: "plain", plain: 8, wash: true, dark: true },
        { id: "cider", name: qsTr("Сидр"), note: qsTr("Размытая обложка плывёт по всему окну"), accent: "#fa2d48", deep: "#d3173a", high: "#ff6076", panel: "#1c1a1e", ink: "#ffffff", soft: "#c9c4ca", a: "#b03a5b", b: "#4a3f8f", c: "#141216", halo: "plain", plain: 14, wash: true, pour: true },
        { id: "air", name: qsTr("Эфир"), note: qsTr("Чёрная с красным, как экран в темноте"), accent: "#ff1a3c", deep: "#d6002a", high: "#ff5a70", panel: "#0d0d0d", ink: "#ffffff", soft: "#aaaaaa", a: "#6b2333", b: "#2a2f55", c: "#030303", halo: "plain", plain: 6, wash: true },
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
        if (!image || !(theme.live || theme.own || theme.wash)) return
        const url = Music.picture(image, 120)
        worn = url
        Tint.of(url, found => { if (worn === url && (theme.live || theme.own || theme.wash)) tinted = found })
    }
    // ---- The listener's own theme: a picture or a film behind, and colours from the cover, from that file, or picked by hand.
    property string ownFile: Store.get("ownFile") ?? ""
    readonly property bool ownFilm: /\.(mp4|webm|mkv|mov|avi)$/i.test(ownFile)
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
    readonly property var washes: dyes ?? (theme.wash ? tinted : null)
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
    function bright(c) { return c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722 }
    property Connections turned: Connections { target: Music; function onSongChanged() { Ui.paint() } }
    Component.onCompleted: paint()
    readonly property bool light: !!theme.light
    property color ink: theme.ink ?? "#f4eef0"
    property color soft: theme.soft ?? "#b9adb3"
    // Where the colours are going. Drawn icons take these at once: a picture for every step in between would be a waste.
    readonly property color redGoal: dyes ? dye(dyes[0], 0.62) : theme.accent
    readonly property color deepGoal: dyes ? Qt.darker(dye(dyes[0], 0.5), 1.5) : theme.deep
    property color red: redGoal
    property color deep: deepGoal
    property color high: dyes ? Qt.lighter(dye(dyes[0], 0.6), 1.15) : theme.high
    property color a: washes ? dye(washes[0], 0.4) : theme.a
    property color b: washes ? dye(washes[1], 0.3) : theme.b
    property color c: washes ? washes[2] : theme.c
    readonly property color panel: theme.own && dyes ? Qt.hsla(Math.max(0, red.hslHue), Math.min(0.32, red.hslSaturation * 0.5), 0.075, 1) : theme.panel
    readonly property color sheet: Qt.rgba(panel.r, panel.g, panel.b, 0.96)
    // A pure theme keeps its colour for what is pressed and chosen; its glass and its edges are plain.
    readonly property bool pure: theme.pure === true
    readonly property color line: pure ? "#24ffffff" : light ? Qt.rgba(ink.r, ink.g, ink.b, 0.14) : Qt.rgba(red.r * 0.6 + 0.4, red.g * 0.6 + 0.4, red.b * 0.6 + 0.4, 0.26)
    readonly property color edge: pure ? "#a0ffffff" : light ? Qt.rgba(ink.r, ink.g, ink.b, 0.4) : Qt.rgba(red.r * 0.5 + 0.5, red.g * 0.5 + 0.5, red.b * 0.5 + 0.5, 0.75)
    readonly property color overRed: theme.own ? (bright(redGoal) > 0.58 ? "#17100f" : "#ffffff") : light || redGoal.hslLightness < 0.66 ? "#ffffff" : Qt.rgba(deepGoal.r * 0.22, deepGoal.g * 0.22, deepGoal.b * 0.22, 1)
    Behavior on red { enabled: !Ui.trying; ColorAnimation { duration: 700 } } Behavior on deep { enabled: !Ui.trying; ColorAnimation { duration: 700 } } Behavior on high { enabled: !Ui.trying; ColorAnimation { duration: 700 } }
    Behavior on a { enabled: !Ui.trying; ColorAnimation { duration: 1200 } } Behavior on b { enabled: !Ui.trying; ColorAnimation { duration: 1200 } } Behavior on c { enabled: !Ui.trying; ColorAnimation { duration: 1200 } }
    function wash(part) { return Qt.rgba(ink.r, ink.g, ink.b, light ? part * 0.62 : part) }
    function glow(part) { return Qt.rgba(red.r, red.g, red.b, part) }
    function paintOf(name) { return name === "red" ? redGoal : name === "soft" ? soft : name === "white" ? "#ffffff" : name === "on" ? overRed : ink }

    // Which of the programs in this window is shown: "music", "loads" or "files". Each stands on its own.
    property string section: Store.get("section") ?? "music"
    property int toward: 1             // which way the next program lies in the title strip
    readonly property var line_: ["music", "cinema", "loads", "files", "cut", "convert"]
    function go_(name) { if (name !== section) toward = line_.indexOf(name) < line_.indexOf(section) ? -1 : 1; view = ""; if (name === "loads") Loads.open(); else if (name === "files") Vault.open(); else if (name === "cut") Cut.open(); else if (name === "convert") Morph.open(); else if (name === "cinema") Kino.open(); section = name; Store.set("section", name) }
    property bool covered: false   // a window or a menu lies over everything
    property var page: ({ name: "home" })
    property int days: 7           // the stretch of time the story tells
    function tell(stretch) { days = stretch; view = "story" }
    property var storySeen: Array.from(Store.get("storySeen") ?? [])
    function sawStory(stretch) { const key = stretch + ":" + new Date().toDateString(); if (!storySeen.includes(key)) { storySeen = storySeen.concat([key]).slice(-9); Store.set("storySeen", storySeen) } }
    property var trail: []
    property string side: ""       // "", "queue", "sound"
    // The side panel: its width when open, and whether it is a narrow strip.
    readonly property real strip: 76
    property real sideWide: Math.max(210, Math.min(360, Store.get("sideWide") ?? 238))
    property bool slim: Store.get("slim") === true
    function fold(on) { slim = on; Store.set("slim", on) }
    /// Its edge is carried: near the strip it falls into it, further out it opens again.
    function carry(width) { slim = width < 150; if (!slim) sideWide = Math.max(210, Math.min(360, width)) }
    function keepSide() { Store.set("slim", slim); Store.set("sideWide", Math.round(sideWide)) }
    function aside(name) { side = side === name ? "" : name }
    property string view: ""       // "", "words", "clip": what covers the pages
    property int way: 0            // where the page came from: 1 further, -1 back
    // The scene's clock, for the small things that dance with it.
    property real time: 0
    property int eager: 0             // how many things in sight move too fast for the resting clock
    // Where the system puts its own window buttons over our picture: at the right on Windows, at the left on a Mac.
    property string os: Qt.platform.os
    property bool whole: false        // the window fills the screen: no buttons then
    readonly property int edgeRight: os === "windows" && !whole ? 138 : 0
    readonly property int edgeLeft: os === "osx" && !whole ? 72 : 0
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
    signal commands()
    signal pick(string what)       // "folder" of songs or a "profile" file
    signal keep(string name, string text)   // a file saved where the listener says
    property string living: Store.get("living") ?? "art"      // moving covers: "off", "art" (published ones only), "clip"
    onLivingChanged: Store.set("living", living)
    property bool wide: Store.get("wide") ?? true                 // in the living theme the cover fills the window
    property bool floating: Store.get("floating") === true   // the line being sung, above all windows

    function open(name, about) {
        view = ""; if (section !== "music") go_("music")
        if (page.name === name && JSON.stringify(page.about ?? null) === JSON.stringify(about ?? null)) return
        trail = trail.concat([page]).slice(-40); way = 1
        page = { name: name, about: about }
    }
    // A search being typed is one page, not a page for every letter.
    function swap(name, about) { view = ""; way = 0; page = { name: name, about: about } }
    function back() {
        if (view) { view = ""; return }
        if (!trail.length) return
        way = -1; page = trail[trail.length - 1]; trail = trail.slice(0, -1)
    }
    function go(item) {
        if (item.kind === "song") Music.playAlone(item)
        else if (item.kind === "own") open("own", { id: item.id })
        else if (item.kind === "mix") open("list", { kind: "mix", value: JSON.stringify({ playlistId: item.id }), title: item.title, image: item.image, note: item.subtitle })
        else if (item.kind === "category") open("list", { kind: "browse", value: "FEmusic_moods_and_genres_category", params: item.id, title: item.title })
        else open("list", { kind: "browse", value: item.id, title: item.title, image: item.image, note: item.subtitle, sort: item.kind })
    }

    // Pages already read this session open at once; the list forgets the oldest.
    property var kept: ({})
    property var order: []
    function ask(command, args, reply) {
        const key = command + JSON.stringify(args)
        const known = kept[key]
        if (known && Date.now() - known.at < 20 * 60000) return reply(known.data, "")
        Core.call(command, args, (data, error) => {
            if (data) {
                kept[key] = { at: Date.now(), data: data }
                order.push(key)
                if (order.length > 40) delete kept[order.shift()]
            }
            reply(data, error)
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

import QtQuick
import QtQuick.Dialogs
import "export.mjs" as Papers
import "kino.mjs" as Sums
import QtQuick.Window
import QtQuick.Effects
import QtQuick.Controls.Basic
import Qt.labs.platform as Native

Window {
    id: home
    width: Math.min(1424, Screen.desktopAvailableWidth); height: Math.min(891, Screen.desktopAvailableHeight - 32); minimumWidth: 1120; minimumHeight: 720
    visible: !(tray.on && startArgs.indexOf("--minimized") >= 0); color: "#050305"; title: Music.song && Music.wanted ? Music.song.title + " · " + Music.byline(Music.song) : "Deviload"
    // The system's own window buttons, over our picture.
    // On Linux the desktop draws the frame in its own way: there the window is an ordinary one.
    flags: Ui.os === "linux" ? Qt.Window : Qt.Window | Qt.CustomizeWindowHint | Qt.WindowMinMaxButtonsHint | Qt.WindowCloseButtonHint | Qt.ExpandedClientAreaHint | Qt.NoTitleBarBackgroundHint
        | (startArgs.indexOf("--do") >= 0 ? Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput : 0)      // a check never takes the listener's keys or clicks
    readonly property bool measured: startArgs.indexOf("--fps") >= 0

    // ---- The clock of everything that moves
    property real time: 0
    property int steps: 0
    property real beat: 0
    property real spin: 0         // how far the record has turned
    property real whirl: 0        // how fast it turns: it gathers speed and runs down like a real one
    readonly property bool whirling: !!Ui.theme.disc && (whirl > 0.004)
    property real now: 0          // the second of the song, smooth between the player's own reports
    // Where the pointer has pulled the scene (-0.5..0.5), how fast it moves there, and where to.
    property point lean: Qt.point(0, 0)
    // Where the planet of the home page stands, and how big it is: the sky of the black hole bends round it.
    property point sun: Qt.point(width - 360, 330)
    property real eye: 170
    property point pull: Qt.point(0, 0)
    property point want: Qt.point(0, 0)
    readonly property bool clip: Ui.view === "clip"
    // Under an open window or menu nothing may hear a click, and handlers do hear it through whatever lies on top.
    Binding { target: Ui; property: "covered"; value: menu.visible || deeds.visible || !!ears.item?.visible || !!cards.item?.visible || !!sheets.item?.visible || !!savers.item?.visible || !!news.item?.visible || !!gifts.item?.visible || Vault.linked }
    readonly property bool viewing: Ui.view === "film" && !!cinema.item
    readonly property bool musical: Ui.section === "music"
    readonly property var shown: front.scene.front      // the song on the planet, playing or only offered
    readonly property bool cutting: Ui.section === "cut" && Cut.editing && !Ui.view       // the keys and the bottom belong to the editor
    readonly property bool canvas: !!(Ui.theme.live || Ui.theme.pour) && Ui.wide      // the moving cover is behind every page
    readonly property bool gazing: scenic || Ui.view === "words" || Ui.view === "dive" || canvas && !clip && Ui.view !== "story" && Ui.view !== "game"
    readonly property alias live: moving
    readonly property bool telling: Ui.view === "story" && !!tale.item
    readonly property bool scenic: !Ui.view && musical && Ui.page.name === "home" && front.sceneSeen
    property bool settled: false   // the first picture stands; from now on things move into place
    Timer { running: true; interval: 600; onTriggered: home.settled = true }
    readonly property bool awake: !mini.visible && visibility !== Window.Minimized && visibility !== Window.Hidden && !buried
    // Under other windows nothing has to move either. In checks many windows lie on each other, so there it is asked for by a word.
    property bool buried: false
    onActiveChanged: { buried = false; tray.pale = System.pale() }
    Timer { interval: 400; repeat: true; running: !home.active && !mini.visible && home.visible && home.visibility !== Window.Minimized && (startArgs.indexOf("--do") < 0 || startArgs.indexOf("--buried") >= 0); onRunningChanged: home.buried = false; onTriggered: home.buried = System.covered(home) }
    readonly property bool leaning: Math.abs(want.x - lean.x) + Math.abs(want.y - lean.y) > 0.0004 || Math.abs(pull.x) + Math.abs(pull.y) > 0.002
    readonly property bool lively: awake && Ui.eager > 0 || awake && pouring || awake && !clip && Ui.view !== "film" && (leaning && (scenic || Ui.view || !musical || Ui.page.name === "map") || scenic && (Music.playing && Ui.ease < 2 || front.scene.flying || whirling) || Ui.view === "words" && (Music.playing || whirling) || Ui.view === "story" || Ui.view === "game" || Ui.view === "dive" || !musical && !Ui.view && Loads.running > 0)
    // ---- What it costs. The glass shows the page under it, so it draws the page once more: every frame while something is touched
    // or changes, a few times a second otherwise. Nobody can see the difference through a blur.
    property bool stirring: true
    property bool asleep: false        // nothing plays and nobody has touched anything for a while: even the sky stands
    property real drift: 1
    property int since: 0              // steps since the glass last looked
    function stir() { stirring = true; hushing.restart(); asleep = false; if (empty.running) empty.restart() }
    Timer { id: hushing; running: true; interval: 1500; onTriggered: home.stirring = false }
    Timer { id: empty; interval: 40000; running: !Music.playing && !home.asleep && !Loads.running && !Ui.view; onTriggered: home.asleep = true }
    Connections { target: Ui; function onPageChanged() { home.stir() } function onSectionChanged() { home.stir() } function onViewChanged() { home.stir() } function onSideChanged() { home.stir() } function onThemeChanged() { home.stir() } function onCoveredChanged() { home.stir() } }
    Connections { target: Pace; function onEaseChanged() { Store.set("ease", Pace.ease) } }
    Connections { target: Music; function onSongChanged() { home.stir() } function onPlayingChanged() { home.stir() } }
    // How many pictures a second does what is seen now need? What a hand moves, what flies and what turns gets all the display can
    // show. A light that breathes with the song and words that fill get about 72: on a display of 144 every second picture is as smooth.
    // The bars of a list are content with 48, a sky at rest with 20.
    property real hertz: System.hertz(home)
    onScreenChanged: Qt.callLater(home.meter)
    function meter() { hertz = System.hertz(home) }
    // The record at its own pace moves the edge of its label less than a dot between two pictures of 72: only a song played faster needs more.
    readonly property bool swift: lively && (leaning || front.scene.flying || whirl > 0.75 || Ui.view === "dive" || Ui.view === "game" || Ui.view === "story") || spun && mini.reach * whirl > 0.6 * 72
    readonly property bool spun: mini.visible && (Music.playing && Ui.ease < 2 || beat > 0 || whirl > 0)       // the small window has the record too
    // A computer that cannot keep up is asked for less: see pace.h.
    readonly property real wish: Ui.ease > 1 ? swift ? 30 : stirring || Ui.view ? 20 : 4 : Ui.ease ? Math.min(fully, swift ? 60 : 30) : fully
    readonly property real fully: swift ? 1000 : spun || lively && (scenic || pouring || Ui.view || !musical) ? 72 : lively ? 48 : clip ? overlay.words ? 30 : 4 : 20
    readonly property int each: Math.max(1, Math.round(hertz / wish))       // every which picture of the display it is
    // The cover's light listens to the whole song, not only to its bass. Whoever else hears the bands moves them itself.
    readonly property bool pouring: (canvas || Ui.theme.id === "magnet" || !!Ui.theme.own && Ui.ownHalo === "magnet") && Music.playing && Ui.ease < 2 && (mini.visible || awake && !clip && Ui.view !== "film")
    property vector3d bands: Qt.vector3d(0, 0, 0)
    Binding { target: Ui; property: "whole"; value: home.visibility === Window.FullScreen }
    Binding { target: Beat; property: "wide"; value: home.pouring || Ui.hears > 0 }
    function step(dt) {
        if (pouring) { if (!Ui.hears) Beat.spread(now, dt); bands = Beat.three() }
        else if (bands.x + bands.y + bands.z > 0) bands = bands.x + bands.y + bands.z < 0.01 ? Qt.vector3d(0, 0, 0) : bands.times(Math.exp(-dt * 3))
        Ui.time += Math.min(dt, 0.5)          // the bars and the line of the song go on also over a sky that stands
        dt = Math.min(dt, 0.1); steps++
        if (asleep || Ui.ease > 1 || drift < 1) drift = asleep || Ui.ease > 1 ? Math.max(0, drift - dt * 0.7) : Math.min(1, drift + dt * 1.5)
        time += dt * drift
        if (!stirring && Ui.ease < 2 && ++since >= (lively ? 3 : 5)) { since = 0; if (Ui.glass !== "off") blurred.scheduleUpdate() }
        else if (stirring && Ui.ease && Ui.glass !== "off") blurred.scheduleUpdate()
        const h = dt / 8
        if (leaning) sway(h); else if (lean.x !== want.x || lean.y !== want.y) { lean = want; pull = Qt.point(0, 0) }
        if (front.scene.flying) front.scene.step(h, 8)
        // One turn in ten seconds: at a record's true 33 a minute the picture on it only flickers.
        whirl += ((Music.playing && Ui.ease < 2 ? 0.63 * Music.pace : 0) - whirl) * Math.min(1, dt * (Music.playing ? 1.6 : 2.6))
        if (whirl < 0.004) whirl = 0
        spin = (spin + dt * whirl) % (2 * Math.PI)
        if (Music.playing) {
            const real = Music.deck.position / 1000, next = now + dt
            now = Math.abs(real - next) > 0.2 ? real : next + (real - next) * 0.08
            // The corona jumps with the kick and falls back slowly.
            beat = Math.max(Ui.ease > 1 ? 0 : Beat.level(now), beat * Math.exp(-dt * 6.5))
        } else { beat = beat < 0.002 ? 0 : beat * Math.exp(-dt * 9); now = Music.position }
        Ui.beat = beat
    }
    function sway(h) {
        let lx = lean.x, ly = lean.y, px = pull.x, py = pull.y
        for (let n = 0; n < 8; n++) {
            px += ((want.x - lx) * 46 - px * 13.6) * h; py += ((want.y - ly) * 46 - py * 13.6) * h
            lx += px * h; ly += py * h
        }
        pull = Qt.point(px, py); lean = Qt.point(lx, ly)
    }
    // What needs every picture asks for the display's own frames, the rest goes by a clock.
    readonly property bool goes: awake && !(asleep && drift === 0) || spun
    property real owed: 0              // the time that passed while the last picture was still on its way
    function tick(dt) { owed += dt; if (!Pace.ready()) return; dt = owed; owed = 0; step(dt) }
    FrameAnimation { running: home.goes && home.each === 1; onTriggered: home.tick(frameTime) }
    Timer { running: home.goes && home.each > 1; interval: Math.round(1000 * home.each / home.hertz); repeat: true; onTriggered: home.tick(interval / 1000) }

    HoverHandler {
        // The measurements must not depend on where the real pointer is.
        enabled: !home.measured && Ui.ease < 2; onEnabledChanged: if (!enabled) home.want = Qt.point(0, 0)
        onPointChanged: if (hovered) home.want = Qt.point(point.position.x / home.width - 0.5, point.position.y / home.height - 0.5)
        onHoveredChanged: if (!hovered) home.want = Qt.point(0, 0)
    }

    // ---- Everything the glass looks through
    Live { id: moving; stage: home }
    Item {
        id: stage
        anchors.fill: parent; enabled: !Ui.covered
        Sky { anchors.fill: parent; visible: !home.clip && !(home.watching && seats.item?.dark === true) && !(Ui.view === "dive" && deep.opacity === 1) && !(Ui.view === "film" && cinema.opacity === 1); stage: home }
        // The picture belongs to the song: it is seen round the planet, and below it, and behind any page of words, lies one even floor.
        Item {
            id: calm
            anchors.fill: parent
            readonly property bool first: home.musical && !Ui.view && Ui.page.name === "home"
            readonly property bool smooth: Ui.pure || !!Ui.theme.live || !!Ui.theme.pour      // no picture, only light
            readonly property real low: front.y + 62 + front.scene.height
            Rectangle { anchors.fill: parent; color: Ui.floor; visible: opacity > 0
                opacity: calm.first ? Math.min(1, front.contentY / 260) * (calm.smooth ? 0.34 : 0.80) : Ui.view ? Ui.view === "words" && !calm.smooth ? 0.5 : 0 : Ui.page.name === "themes" && home.musical ? 0 : Ui.page.name === "map" && home.musical ? calm.smooth ? 0 : 0.6 : calm.smooth ? 0.34 : 0.80
                Behavior on opacity { enabled: !front.moving; NumberAnimation { duration: 280 } } }
            Rectangle { width: parent.width; y: calm.low * 0.5; height: parent.height - y; visible: opacity > 0; opacity: calm.first ? calm.smooth ? 0 : 0.86 : 0; Behavior on opacity { NumberAnimation { duration: 280 } }
                readonly property real turn: Math.min(0.9, (calm.low * 0.5 + 10) / Math.max(1, height))
                gradient: Gradient { GradientStop { position: 0; color: Qt.alpha(Ui.floor, 0) } GradientStop { position: 0.34; color: Qt.alpha(Ui.floor, 0.62) } GradientStop { position: 0.5; color: Ui.floor } GradientStop { position: 1; color: Qt.tint(Ui.floor, Qt.alpha(Ui.light ? "#ffcf9a" : Ui.deep, 0.24)) } } }
        }
        // It goes on under the panel at the right and under the dock, so their glass has something to show.
        // Not cut at the left: the light of a heading runs on under the menu, and the plate of a row reaches past the page's line.
        Item { width: parent.width; height: parent.height; clip: true
        Item {
            id: pages
            x: home.base + Ui.margin; width: parent.width - x - home.shelf; height: parent.height
            visible: opacity > 0; opacity: Ui.view || !home.musical ? 0 : 1; enabled: !Ui.view && home.musical
            Behavior on opacity { NumberAnimation { duration: home.musical ? 240 : 130 } }
            transform: Translate { y: home.musical ? 0 : Ui.toward * -28; Behavior on y { enabled: home.settled; NumberAnimation { duration: home.musical ? 280 : 120; easing.type: home.musical ? Easing.OutQuint : Easing.OutQuad } } }
            scale: Ui.view ? 0.95 : 1; Behavior on scale { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
            HomePage { id: front; height: parent.height; layer.enabled: contentY > 1; layer.effect: Under { from: Ui.head - 8; to: Ui.head + 14 }
                // A start in another section never shows it, and shelves of no width at all are the slowest to lay out.
                Component.onCompleted: { System.calm(front); width = Math.max(600, pages.width) }
                // Out of sight it keeps the width it had, and what a panel covers of it: laying out its shelves at every step of a panel cost more than all the rest.
                Binding { target: front; property: "over"; value: home.shelf - 24; when: front.visible; restoreMode: Binding.RestoreNone }
                Binding { target: front; property: "width"; value: pages.width + front.over; when: front.visible; restoreMode: Binding.RestoreNone }
                stage: home; visible: !page.now; onVisibleChanged: if (visible && home.settled) back.restart()
                transform: Translate { id: slid } }
            ParallelAnimation { id: back; NumberAnimation { target: front; property: "opacity"; from: 0; to: 1; duration: 260 } NumberAnimation { target: slid; property: "x"; from: -46; to: 0; duration: 280; easing.type: Easing.OutCubic } }
            Turn {
                id: page
                anchors.fill: parent; calmly: home.settled
                key: Ui.page.name === "home" ? "" : Ui.page.name === "search" ? "search" : Ui.page.name + JSON.stringify(Ui.page.about ?? null)
                // What the page is about is told to it once: the one that is leaving must not turn into the next.
                readonly property var here: ({ page: null })
                kind: () => { here.page = Ui.page; return { search: searching, list: listing, liked: keeping, history: keeping, own: keeping, library: shelves, today: keeping, saved: stored, themes: wardrobe, hidden: unwanted, more: extras, map: starry, stats: tally, settings: tuning, bring: carriage }[Ui.page.name] ?? null }
                dress: Component { Under { from: Ui.head - 8; to: Ui.head + 14 } }
                onTurned: rise.restart()
                ParallelAnimation {
                    id: rise
                    NumberAnimation { target: page; property: "opacity"; from: 0; to: 1; duration: 240 }
                    // Further pages come from the right, earlier ones from the left.
                    NumberAnimation { target: moved; property: "x"; from: Ui.way * 46; to: 0; duration: 280; easing.type: Easing.OutCubic }
                }
                transform: Translate { id: moved }
                Component { id: searching; SearchPage { text: Ui.page.name === "search" ? Ui.page.about?.text ?? "" : text; Component.onCompleted: if (Ui.page.about?.filter) filter = Ui.page.about.filter } }
                Component { id: listing; ListPage { where: page.here.page.about } }
                Component { id: keeping; KeptPage { which: page.here.page.name; list: page.here.page.about?.id ?? "" } }
                Component { id: stored; SavedPage {} }
                Component { id: shelves; LibraryPage {} }
                Component { id: unwanted; HiddenPage {} }
                Component { id: starry; MapPage { stage: home } }
                Component { id: tally; StatsPage {} }
                Component { id: tuning; SettingsPage { at: page.here.page.about?.at ?? "" } }
                Component { id: extras; MorePage {} }
                Component { id: carriage; BringPage {} }
                Component { id: wardrobe; ThemesPage { stage: home } }
            }
        } }
        // Under the player the page goes out of sight, so no cut pictures stick out below it.
        Rectangle { z: 1; visible: player.on && !Ui.view; anchors.bottom: parent.bottom; width: parent.width; height: Ui.bar + Ui.frame; gradient: Gradient { GradientStop { position: 0; color: Qt.alpha(Ui.floor, 0) } GradientStop { position: 0.72; color: Qt.alpha(Ui.floor, 0.94) } } }
        // One after another, once the window has settled and only while nobody is moving anything.
        Timer { id: warmth; property int n: 0; interval: n ? 700 : 3000; repeat: true; running: home.visible && n < 5; onTriggered: n++ }
        Hall { id: loads; warm: warmth.n > 0; anchors.fill: parent; anchors.leftMargin: home.base; clip: true; anchors.rightMargin: Ui.side ? Ui.frame + Ui.plate : 0; on: Ui.section === "loads" && !Ui.view; sourceComponent: LoadsView { stage: home } }
        Hall { id: vault; warm: warmth.n > 1; anchors.fill: parent; anchors.leftMargin: home.base; clip: true; anchors.rightMargin: Ui.side ? Ui.frame + Ui.plate : 0; on: Ui.section === "files" && !Ui.view; sourceComponent: VaultView { stage: home; onOrganise: keys => { sheets.active = true; sheets.item.show(keys) } } }
        Hall { id: reels; warm: warmth.n > 2; anchors.fill: parent; anchors.leftMargin: home.base; clip: true; anchors.rightMargin: Ui.side ? Ui.frame + Ui.plate : 0; on: Ui.section === "cut" && !Cut.editing && !Ui.view; sourceComponent: CutHome { stage: home } }
        Hall { id: mill; warm: warmth.n > 3; anchors.fill: parent; anchors.leftMargin: home.base; anchors.rightMargin: Ui.side ? Ui.frame + Ui.plate : 0; on: Ui.section === "convert" && !Ui.view; sourceComponent: MorphView { stage: home } }
        Hall { id: foyer; warm: warmth.n > 4 && Kino.advised.length > 0; anchors.fill: parent; anchors.leftMargin: home.base; clip: true; anchors.rightMargin: Ui.side ? Ui.frame + Ui.plate : 0; on: Ui.section === "cinema" && !home.watching && !Ui.view; sourceComponent: KinoView { stage: home } }
        Veil { id: table; anchors.fill: parent; anchors.leftMargin: Cut.full ? 0 : home.base; on: home.cutting; sourceComponent: CutStage { stage: home } }
        Veil {
            id: words
            anchors.fill: parent; anchors.leftMargin: 40; anchors.rightMargin: Ui.side ? Ui.frame + Ui.plate + 24 : 24; on: Ui.view === "words"
            sourceComponent: WordsView { stage: home }
        }
        Veil { id: quiz; anchors.fill: parent; on: Ui.view === "game"; sourceComponent: GameView { stage: home } }
        Veil { id: tale; anchors.fill: parent; on: Ui.view === "story"; sourceComponent: StoryView { stage: home } }
        Veil { id: deep; anchors.fill: parent; far: 1.12; on: Ui.view === "dive"; sourceComponent: Dive { stage: home; onFull: home.fill() } }
        Veil { id: cinema; anchors.fill: parent; on: Ui.view === "film"; sourceComponent: FilmView { onFull: home.fill() } }
        Loader { id: seats; anchors.fill: parent; active: !!Kino.film; sourceComponent: KinoHall { stage: home; onFull: home.fill() } }
        ClipView { id: screen; anchors.fill: parent; visible: opacity > 0; opacity: home.clip ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 300 } } showing: home.clip && !mini.visible }
    }

    // One small copy of the stage for all the glass. Its own smaller copies are the blur: nothing else has to be drawn for it.
    ShaderEffectSource {
        id: blurred
        width: stage.width; height: stage.height; textureSize: Qt.size(Math.ceil(stage.width / 2), Math.ceil(stage.height / 2))
        sourceItem: stage; visible: false; smooth: true; mipmap: true; live: Ui.glass !== "off" && home.stirring && !Ui.ease
        Component.onCompleted: { Ui.pane = blurred; System.calm(blurred) }
    }

    // The window follows only a real drag. Taken at the press, it would swallow the clicks on the buttons that lie above.
    Item { width: parent.width; height: Ui.browY + Ui.brow; enabled: !Ui.under?.pointed
        DragHandler { target: null; dragThreshold: 4; acceptedButtons: Qt.LeftButton; onActiveChanged: if (active) home.startSystemMove() }
        TapHandler { acceptedButtons: Qt.LeftButton; onDoubleTapped: home.visibility === Window.Maximized ? home.showNormal() : home.showMaximized() } }

    // The column at the left: the programs and the playlists. Everything else begins after it.
    readonly property real baseGoal: Ui.tucked ? 0 : Ui.rail
    property real base: baseGoal
    Behavior on base { enabled: home.settled; NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
    property real inset: (tabs.on && !Ui.tucked ? Ui.rail : 0) + Ui.frame
    Behavior on inset { enabled: home.settled; NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
    // The pages keep a lane of 24 for the scroll bar at their right: with it they end at the margin, or the same way short of a panel.
    readonly property real shelfGoal: (Ui.side && (aside.now || !aside.on) ? Ui.frame + Ui.plate : 0) + Ui.margin - 24
    property real shelf: shelfGoal
    Binding { target: Ui; property: "lane"; value: home.width - home.baseGoal - Ui.margin - home.shelfGoal - 24 }
    Behavior on shelf { enabled: home.settled; NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
    // The line the play key and the planet stand on: the middle of the window, or of what is right of the menu.
    readonly property real middle: Ui.middle === "window" ? width / 2 : player.x + player.width / 2
    function fill() { if (visibility === Window.FullScreen) showNormal(); else showFullScreen() }
    readonly property bool vast: clip || Ui.view === "dive" || Ui.view === "film" || cutting && Cut.full || watching
    /// A film is on in the hall: the music's things step aside.
    readonly property bool watching: Ui.section === "cinema" && Kino.big && !!Kino.film && !Ui.view
    readonly property bool taken: cutting || watching
    /// The two labelled buttons beside the search are seen: the player below does not say them again.
    readonly property bool leads: musical && !Ui.view
    onVastChanged: if (!vast && visibility === Window.FullScreen) showNormal()
    ClipBar { id: overlay; enabled: !Ui.covered; anchors.fill: parent; visible: home.clip; film: screen; stage: home; onFull: home.fill(); onLeave: Ui.view = "" }
    Item {
        enabled: !Ui.covered
        id: controls
        anchors.fill: parent
        Row {
            id: seek; x: home.base + Ui.margin; y: Ui.browY; spacing: 8; readonly property bool on: !Ui.view && home.musical && !(Ui.common && Ui.host !== "music"); enabled: on; opacity: on ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 240 } }
            Glass {
                width: Ui.brow; height: Ui.brow; radius: Ui.brow / 2; behind: blurred; opacity: Ui.trail.length ? 1 : 0.55
                Press { anchors.centerIn: parent; name: "left"; tip: qsTr("Назад"); onClicked: Ui.back() }
            }
            Glass {
                id: bar
                width: Math.max(220, Math.min(560, doors.x - seek.x - 2 * Ui.brow - 42)); height: Ui.brow; radius: Ui.brow / 2; behind: blurred
                HoverHandler { id: near; cursorShape: Qt.IBeamCursor }
                Gem { anchors.fill: parent; radius: height / 2; body: 0; hand: near; lit: near.hovered || field.activeFocus; chosen: field.activeFocus }
                Icon { x: 16; anchors.verticalCenter: parent.verticalCenter; name: "search"; ink: field.activeFocus ? "ink" : "soft" }
                Spot { name: "search"; round: Ui.brow / 2 }
                TextField {
                    id: field
                    x: 40; width: parent.width - (text ? 116 : 84); height: parent.height; background: null; color: Ui.ink; font.pixelSize: 14; maximumLength: 120; selectByMouse: true
                    placeholderText: qsTr("Треки, исполнители, альбомы"); placeholderTextColor: Ui.soft; selectionColor: Ui.glow(0.6)
                    onTextEdited: { tips.chosen = -1; tips.whole = false; if (!text.trim()) return tips.open(); tips.mine = Files.near(text, 3); if (text.trim().length > 1) think.restart(); else { think.stop(); tips.found = [] } tips.list = Sums.hints(tips.past, tips.found, text) }
                    onPressed: if (!tips.on) tips.open()
                    onAccepted: { const own = tips.mine.length; if (tips.chosen >= 0 && tips.chosen < own) tips.play(tips.chosen); else home.find(tips.chosen >= own ? tips.list[tips.chosen - own] : text) }
                    Keys.onDownPressed: if (tips.on) tips.chosen = Math.min(tips.mine.length + tips.list.length - 1, tips.chosen + 1); else tips.open()
                    Keys.onUpPressed: tips.chosen = Math.max(-1, tips.chosen - 1)
                    Keys.onEscapePressed: { tips.list = []; tips.mine = []; focus = false }
                    onActiveFocusChanged: if (activeFocus) { selectAll(); Qt.callLater(() => Files.near("  ready  ", 0)) }
                    Timer { id: think; interval: 160; onTriggered: { const asked = field.text.trim(); Core.call("suggest", { value: asked, language: Ui.language }, data => { if (asked === field.text.trim() && field.activeFocus) { tips.found = Array.from(data ?? []); tips.list = Sums.hints(tips.past, tips.found, asked) } }) } }
                }
                // The song that plays around is looked for from the same place as any other.
                Press { id: heard; anchors.right: parent.right; anchors.rightMargin: 3; anchors.verticalCenter: parent.verticalCenter; name: "s-ear-0"; side: 22; ink: "ink"; tip: qsTr("Что играет? Узнать песню на слух"); onClicked: Ui.ear() }
                Press { anchors.right: heard.left; anchors.verticalCenter: parent.verticalCenter; visible: !!field.text; name: "close"; side: 18; tip: qsTr("Очистить"); onClicked: { field.clear(); field.forceActiveFocus(); tips.open() } }
            }
            // A friend to listen with is one press away.
            Glass { width: Ui.brow; height: Ui.brow; radius: Ui.brow / 2; behind: blurred
                Press { anchors.centerIn: parent; name: Room.mode ? "s-room-1" : "s-room-0"; side: 22; ink: "ink"; on: !!Room.mode; tip: Room.mode === "host" ? qsTr("Комната открыта. Слушателей: ") + Room.listeners : qsTr("Слушать вместе"); onClicked: Ui.aside("room") } }
        }
        Item {
            id: tongues
            anchors.right: parent.right; anchors.rightMargin: Ui.margin; y: Ui.browY + 4; width: codes.width + 8; height: Ui.brow - 8; visible: opacity > 0; enabled: tabs.on; opacity: tabs.on && !home.watching && !home.cutting ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 200 } }
            Gem { anchors.fill: parent; radius: height / 2; body: 0.8 }
            Row { id: codes; x: 4; anchors.verticalCenter: parent.verticalCenter
                Repeater { model: [["ru", "Русский"], ["en", "English"], ["es", "Español"]]
                    Item { id: code; required property var modelData; readonly property bool on: Ui.language === modelData[0]; readonly property string tip: modelData[1]
                        width: 32; height: 24; Accessible.role: Accessible.Button; Accessible.name: tip; Accessible.onPressAction: Ui.speak(modelData[0])
                        Rectangle { anchors.fill: parent; radius: 12; color: Ui.ink; opacity: code.on ? 0.16 : pointed.hovered ? 0.08 : 0; Behavior on opacity { NumberAnimation { duration: 140 } } }
                        Text { anchors.centerIn: parent; text: code.modelData[0].toUpperCase(); color: code.on || pointed.hovered ? Ui.ink : Ui.soft; font.pixelSize: 12; font.weight: Font.Medium }
                        HoverHandler { id: pointed; cursorShape: Qt.PointingHandCursor; onHoveredChanged: Ui.hint(code, hovered) }
                        TapHandler { onTapped: { Ui.hint(code, false); Ui.speak(code.modelData[0]) } }
                        Component.onDestruction: Ui.hint(code, false) } } }
        }
        // Signing in stands where people look for it: in the upper corner, on the line of the sections.
        Item {
            id: doors
            // In a narrow window the two signs stay and the word goes.
            readonly property real room: tongues.x - seek.x - 2 * Ui.brow - 298
            anchors.right: tongues.left; anchors.rightMargin: 8; y: Ui.browY + 4; width: pair.width + 14; height: Ui.brow - 8; visible: opacity > 0; opacity: seek.visible && Ui.page.name !== "bring" && room > width ? seek.opacity : 0; Behavior on opacity { NumberAnimation { duration: 200 } }
            Gem { anchors.fill: parent; radius: height / 2; body: 0.8 }
            Spot { name: "doors" }
            Row {
                id: pair
                x: 7; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                // Only while a new version waits and the menu with its sign is put away.
                Text { visible: Fresh.version !== "" && Ui.tucked; anchors.verticalCenter: parent.verticalCenter; leftPadding: 6; rightPadding: 8; text: Fresh.bringing ? Math.round(Fresh.part * 100) + " %" : Fresh.file ? qsTr("Перезапустить") : qsTr("Обновить"); color: Ui.red; font.pixelSize: 13; font.weight: Font.Medium; HoverHandler { cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: Fresh.go() } }
                Text { visible: !Bring.both && doors.room > implicitWidth + 80 + (Fresh.version !== "" && Ui.tucked ? 120 : 0); anchors.verticalCenter: parent.verticalCenter; leftPadding: 6; rightPadding: 4; text: qsTr("Войти"); color: Ui.ink; font.pixelSize: 13; font.weight: Font.Medium; HoverHandler { cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: Ui.open("bring") } }
                Repeater { model: ["youtube", "spotify"]; EnterButton { required property string modelData; service: modelData } }
            }
        }
        Sections { id: tabs; behind: blurred; foot: player.on ? Ui.bar + Ui.frame : 0; calmly: home.settled; taken: home.taken; overFilm: home.watching; readonly property bool on: !Ui.view && !(home.cutting && Cut.full) && !(home.watching && (Kino.wide || home.visibility === Window.FullScreen)); readonly property bool seen: on && (!Ui.tucked || peek); x: seen ? Ui.tucked ? 6 : 0 : -96; height: home.height - y; enabled: seen; opacity: seen ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 240 } } Behavior on x { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } } }
        Timer { id: parting; interval: 460; readonly property bool here: home.cutting; onHereChanged: if (!here) restart() }
        Loader { id: bench; anchors.fill: parent; anchors.leftMargin: Cut.full ? 0 : home.base; active: home.cutting || parting.running; sourceComponent: CutDesk { behind: blurred; stage: home; on: home.cutting } }
        Glass {
            readonly property bool on: Ui.view === "words"
            visible: opacity > 0; opacity: on ? 1 : 0; enabled: on; x: on ? 29 : -20; y: 42; width: 178; height: 40; radius: 20; behind: blurred
            Behavior on opacity { NumberAnimation { duration: 240 } } Behavior on x { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
            Gem { anchors.fill: parent; body: 0; hand: leaving; press: left_ }
            Row { anchors.centerIn: parent; spacing: 9; Icon { name: "left"; side: 18 } Text { text: qsTr("Назад к музыке"); color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium } }
            HoverHandler { id: leaving; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: left_; onTapped: Ui.view = "" }
        }
        Turn { id: aside; readonly property bool on: !!Ui.side && !home.clip && !home.taken && Ui.view !== "dive" && Ui.view !== "film"; property string which: Ui.side || which; key: on || x < home.width ? which : ""; calmly: home.settled; x: home.width - (on && now ? Ui.plate + Ui.frame : -30); Behavior on x { enabled: home.settled; NumberAnimation { duration: 280; easing.type: Easing.OutCubic } } y: Ui.head - 12; width: Ui.plate; height: home.height - y - Ui.bar - Ui.frame - Ui.gap; kind: name => ({ queue: rows, sound: tones, room: rooms, phone: remote, sync: pairing, looks: wardrobe_ })[name] ?? rows
            Component { id: rows; QueuePanel { behind: blurred } }
            Component { id: tones; SoundPanel { behind: blurred; stage: home } }
            Component { id: rooms; RoomPanel { behind: blurred } }
            Component { id: wardrobe_; LooksPanel { behind: blurred; stage: home } }
            Component { id: remote; PhonePanel { behind: blurred } }
            Component { id: pairing; SyncPanel { behind: blurred } } }
        Dock { id: player; readonly property bool on: (home.musical || !!Music.song) && !home.clip && !home.taken && Ui.view !== "story" && Ui.view !== "game" && Ui.view !== "dive" && Ui.view !== "film"; visible: y < parent.height; behind: blurred; x: Ui.frame; width: parent.width - 2 * Ui.frame; y: parent.height - (on ? Ui.bar + Ui.frame : -30); Behavior on y { enabled: home.settled; NumberAnimation { duration: 280; easing.type: Easing.OutCubic } } height: Ui.bar; stage: home }
        Glass {
            id: tips
            property var list: []
            readonly property var past: Ui.asked.map(one => one.text)      // what was looked for before
            property var found: []           // what the network advised last
            property bool whole: false       // only the past is shown
            readonly property bool clears: whole && list.length > 1
            function open() { think.stop(); found = []; mine = []; chosen = -1; whole = true; list = Sums.hints(past, [], "") }
            onPastChanged: if (list.length) list = whole ? Sums.hints(past, [], "") : Sums.hints(past, found, field.text)
            property var mine: []            // songs the listener has: they stand above the network's advice, and a press plays them
            property int chosen: -1
            function play(n) { Music.play(mine, n); list = []; mine = []; field.focus = false }
            readonly property bool on: list.length + mine.length > 0 && field.activeFocus && !Ui.view
            enabled: on; opacity: on ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 160 } }
            clip: true; Behavior on height { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            x: seek.x + Ui.brow + 8; y: Ui.browY + Ui.brow + (on ? 8 : -4); Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } } width: bar.width; height: Math.max(40, list.length * 40 + mine.length * 52 + (clears ? 44 : 0)) + 16; radius: 20; behind: blurred; dark: 1
            Column {
                x: 8; y: 8; width: parent.width - 16
                Repeater {
                    model: tips.mine
                    Item {
                        id: have
                        required property var modelData
                        required property int index
                        width: parent.width; height: 52
                        Gem { anchors.fill: parent; radius: 12; body: 0; hand: haveOver; lit: tips.chosen === have.index || haveOver.hovered }
                        Cover { x: 8; y: 6; width: 40; height: 40; radius: 6; rim: 0; picture: Music.picture(have.modelData.image, 96) }
                        Column { x: 60; width: parent.width - 60 - 44; anchors.verticalCenter: parent.verticalCenter; spacing: 1
                            Text { width: parent.width; elide: Text.ElideRight; text: have.modelData.title; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText }
                            Text { width: parent.width; elide: Text.ElideRight; text: Music.byline(have.modelData); color: Ui.soft; font.pixelSize: 12; textFormat: Text.PlainText } }
                        Icon { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; name: "play"; ink: "soft"; side: 18 }
                        HoverHandler { id: haveOver; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: tips.play(have.index) }
                    }
                }
                Repeater {
                    model: tips.list
                    Rectangle {
                        id: tip
                        required property string modelData
                        required property int index
                        readonly property bool old: tips.past.includes(modelData)
                        width: parent.width; height: 40; color: "transparent"
                        Gem { anchors.fill: parent; radius: 12; body: 0; hand: tipOver; lit: tips.chosen === tip.index + tips.mine.length || tipOver.hovered }
                        Icon { x: 10; anchors.verticalCenter: parent.verticalCenter; name: tip.old ? "clock" : "search"; ink: "soft"; side: 16 }
                        Text { x: 38; width: parent.width - (tip.old ? 78 : 50); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; text: tip.modelData; color: Ui.ink; font.pixelSize: 14; textFormat: Text.PlainText }
                        HoverHandler { id: tipOver; cursorShape: Qt.PointingHandCursor }
                        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: home.find(tip.modelData) }
                        Press { visible: tip.old; anchors.right: parent.right; anchors.rightMargin: 5; anchors.verticalCenter: parent.verticalCenter; name: "close"; side: 14; pad: 16; tip: qsTr("Убрать из истории поиска"); onClicked: Ui.unask(tip.modelData) }
                    }
                }
                Item {
                    visible: tips.clears; width: parent.width; height: 44
                    Rectangle { x: 10; y: 4; width: parent.width - 20; height: 1; color: Ui.line }
                    Gem { y: 8; width: parent.width; height: 36; radius: 12; body: 0; hand: wiping }
                    Text { x: 38; y: 8; height: 36; verticalAlignment: Text.AlignVCenter; text: qsTr("Очистить историю поиска"); color: Ui.soft; font.pixelSize: 13 }
                    HoverHandler { id: wiping; cursorShape: Qt.PointingHandCursor }
                    TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: Ui.unask("") }
                }
            }
        }
    }
    // The field shows the words of the search only on the page of that search.
    Connections { target: Ui; function onPageChanged() { if (field.activeFocus) return; const said = Ui.page.name === "search" ? Ui.page.about?.text ?? "" : ""; if (field.text !== said) { field.text = said; tips.list = [] } } }
    function find(text) {
        text = text.trim()
        if (!text) return
        Ui.note(text); field.text = text; tips.list = []; tips.mine = []; think.stop(); field.focus = false
        if (Ui.page.name === "search") Ui.swap("search", { text: text }); else Ui.open("search", { text: text })
    }

    SongMenu { id: menu }
    // Made at the first question: most evenings nobody asks.
    Loader { id: ears; active: false; anchors.fill: parent; sourceComponent: Ear {} }
    readonly property var ear: ears.item
    readonly property alias tiny: mini.visible
    readonly property var floater: floats.item
    Loader { id: floats; active: Ui.floating; sourceComponent: Float { stage: home; visible: true } }
    Loader { id: sheets; active: false; anchors.fill: parent; sourceComponent: VaultSheet {} }
    Loader { id: news; active: false; anchors.fill: parent; sourceComponent: News {} }
    Loader { id: gifts; active: false; anchors.fill: parent; sourceComponent: KinoShare {} }
    Loader { id: savers; active: false; anchors.fill: parent; sourceComponent: CutSave {} }
    Connections { target: Cut; function onSaver() { savers.active = true; savers.item.show() } }
    Loader { active: Vault.linked || !!Vault.link; anchors.fill: parent; sourceComponent: VaultPhone {} }
    Loader { id: cards; active: false; sourceComponent: CardMaker { stage: home } }
    Commands { id: deeds; onFind: text => home.find(text); onFull: home.fill() }
    /// A photo, a video or a link, however it came: thrown at the window or pasted.
    function take(text) {
        text = String(text).trim()
        if (Ui.section === "loads" && loads.item?.put(text)) return true
        if (Ui.section === "cinema" && Kino.take(text)) return true
        if (Ui.section === "cut") { if (/^file:/.test(text)) return Cut.invite([text]); if (/^https?:/.test(text)) { Ui.go_("loads"); Loads.text = text; return true } }
        if (Ui.section === "convert") { if (/^file:/.test(text)) return Morph.invite([text]); if (/^https?:/.test(text)) { Ui.go_("loads"); Loads.text = text; return true } }
        if (Ui.section === "files") { if (/^file:/.test(text)) return Vault.add([text]); if (/^https?:/.test(text)) { Ui.go_("loads"); Loads.text = text; return true } }
        if (/^file:\/\/\//.test(text) && (System.isFolder(text) || /\.(mp3|flac|wav|m4a|ogg|opus|aac|aiff?|alac|wma)$/i.test(text))) { Files.add([text]); Ui.open("saved"); return true }
        const file = /^file:\/\/\//.test(text), tube = /^https?:\/\/([\w-]+\.)*youtu(be\.com|\.be)\//.test(text)
        if (file && /\.(jpe?g|png|webp|bmp|mp4|webm|mkv|mov)$/i.test(text)) { Ui.behind(text); Ui.wear("own"); Music.said(qsTr("Теперь это ваш фон")) }
        else if (/[?&]list=/.test(text) && tube && !/[?&]v=/.test(text) || /open\.spotify\.com\/([\w-]+\/)?playlist\//.test(text)) Bring.link(text)
        else if (tube && /(?:[?&]v=|youtu\.be\/|shorts\/|live\/)([\w-]{11})/.test(text)) {
            const id = /(?:[?&]v=|youtu\.be\/|shorts\/|live\/)([\w-]{11})/.exec(text)[1]
            Ui.ask("catalog", { kind: "radio", value: id, language: Ui.language }, data => { const songs = Music.songsOf(data?.sections?.[0]?.items), song = songs.find(one => one.id === id) ?? null; if (song) Music.playAlone(song); else Music.said(qsTr("Эту ссылку сыграть не получилось")) })
        } else return false
        return true
    }
    DropArea {
        id: thrown
        anchors.fill: parent
        onDropped: drop => { const all = drop.hasUrls ? drop.urls : [drop.text]; if (drop.hasUrls && /^file:/.test(String(all[0])) && Ui.section === "files" ? Vault.add(all) : drop.hasUrls && /^file:/.test(String(all[0])) && Ui.section === "cut" ? Cut.invite(all) : drop.hasUrls && /^file:/.test(String(all[0])) && Ui.section === "convert" ? Morph.invite(all) : home.take(all[0])) drop.accept(); else Music.said(qsTr("Бросайте музыку, фото, видео или ссылку")) }
    }
    Rectangle {
        anchors.fill: parent; anchors.margins: 14; radius: 34; color: Qt.rgba(Ui.panel.r, Ui.panel.g, Ui.panel.b, 0.86); border.width: 2; border.color: Ui.red; z: 40
        opacity: thrown.containsDrag ? 1 : 0; visible: opacity > 0; scale: thrown.containsDrag ? 1 : 1.03; Behavior on opacity { NumberAnimation { duration: 180 } } Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Column { anchors.centerIn: parent; spacing: 14
            Bars { anchors.horizontalCenter: parent.horizontalCenter; side: 60; heard: false }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: qsTr("Бросайте сюда"); color: Ui.ink; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -0.7 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: Ui.section === "convert" ? qsTr("Видео, музыка, фото и целые папки. Исходные файлы не меняются") : Ui.section === "cut" ? qsTr("Видео встанут в конец проекта, песня станет его музыкой") : Ui.section === "files" ? qsTr("Файлы и папки появятся в этом разделе, с диска они никуда не денутся") : Ui.section === "loads" ? qsTr("Ссылка на видео, песню или плейлист") : qsTr("Папка с музыкой, фото или видео для фона, ссылка на песню или плейлист"); color: Ui.soft; font.pixelSize: 14 } }
    }
    Loader { id: papers; active: false; sourceComponent: Item {
        property string text
        readonly property alias folder: folder; readonly property alias profile: profile; readonly property alias hearing: hearing; readonly property alias paper: paper
        FolderDialog { id: folder; title: qsTr("Папка с музыкой"); onAccepted: Files.add([String(selectedFolder)]) }
        readonly property alias loads: loadsTo; readonly property alias vaultFiles: vaultFiles; readonly property alias vaultFolder: vaultFolder; readonly property alias vaultMove: vaultMove; readonly property alias vaultFind: vaultFind
        readonly property string media: "(*.mp4 *.mkv *.webm *.mov *.m4v *.avi *.ts *.flv *.wmv *.mp3 *.m4a *.opus *.ogg *.flac *.wav *.aac *.wma *.aiff *.jpg *.jpeg *.png *.webp *.gif *.bmp)"
        FileDialog { id: vaultFiles; title: qsTr("Добавить файлы"); fileMode: FileDialog.OpenFiles; nameFilters: [qsTr("Видео, музыка и фото ") + papers.item?.media]; onAccepted: Vault.add(selectedFiles) }
        FolderDialog { id: vaultFolder; title: qsTr("Добавить папку"); onAccepted: Vault.add([selectedFolder]) }
        FolderDialog { id: vaultMove; title: qsTr("Куда перенести"); onAccepted: Vault.moveTo(System.path(String(selectedFolder))) }
        readonly property alias morphFiles: morphFiles; readonly property alias morphFolder: morphFolder; readonly property alias morphTo: morphTo
        FileDialog { id: morphFiles; title: qsTr("Что преобразовать"); fileMode: FileDialog.OpenFiles; nameFilters: [qsTr("Видео, музыка и фото (*.mp4 *.mkv *.webm *.mov *.m4v *.avi *.wmv *.flv *.mpg *.mpeg *.ts *.3gp *.gif *.mp3 *.m4a *.aac *.wav *.flac *.ogg *.opus *.wma *.aiff *.aif *.mka *.jpg *.jpeg *.png *.webp *.bmp *.heic *.heif *.avif *.tif *.tiff *.jxl)"), qsTr("Все файлы (*)")]; onAccepted: Morph.invite(selectedFiles) }
        FolderDialog { id: morphFolder; title: qsTr("Папка с файлами"); onAccepted: Morph.invite([selectedFolder]) }
        FolderDialog { id: morphTo; title: qsTr("Куда сохранять"); onAccepted: Morph.folder = System.path(String(selectedFolder)) }
        readonly property alias cutFiles: cutFiles; readonly property alias cutTo: cutTo
        FileDialog { id: cutFiles; title: qsTr("Видео, фото и музыка для проекта"); fileMode: FileDialog.OpenFiles; nameFilters: [qsTr("Видео, фото и музыка (*.mp4 *.mkv *.webm *.mov *.m4v *.avi *.ts *.flv *.wmv *.jpg *.jpeg *.png *.webp *.bmp *.mp3 *.m4a *.opus *.ogg *.flac *.wav *.aac *.wma *.aiff)")]; onAccepted: Cut.invite(selectedFiles) }
        FolderDialog { id: cutTo; title: qsTr("Куда сохранить"); onAccepted: Cut.prefer({ folder: System.path(String(selectedFolder)) }) }
        FileDialog { id: vaultFind; title: qsTr("Где этот файл теперь?"); nameFilters: [qsTr("Видео, музыка и фото ") + papers.item?.media]; onAccepted: Vault.locate(System.path(String(selectedFile))) }
        FolderDialog { id: loadsTo; title: qsTr("Куда скачивать"); onAccepted: Loads.choose("folder", System.path(String(selectedFolder))) }
        FileDialog { id: hearing; title: qsTr("Что это за песня?"); nameFilters: [qsTr("Музыка и видео (*.mp3 *.m4a *.aac *.flac *.wav *.ogg *.opus *.webm *.mp4 *.mkv *.mov *.avi *.wma *.aiff)")]; onAccepted: home.ear.file(System.path(String(selectedFile))) }
        FileDialog { id: profile; title: qsTr("Копия библиотеки"); nameFilters: [qsTr("Копия библиотеки (*.json)")]; onAccepted: home.unpack(System.read(String(selectedFile))) }
        FileDialog { id: paper; title: qsTr("Сохранить"); fileMode: FileDialog.SaveFile; onAccepted: Music.said(System.write(String(selectedFile), text) ? qsTr("Сохранено") : qsTr("Не получилось сохранить файл")) }
    } }
    function unpack(text) {
        let found = null
        try { found = JSON.parse(text) } catch (error) {}
        if (found?.format !== "devil-music-profile" || !found.saved) return Music.said(qsTr("Это не копия библиотеки"))
        const got = Files.adopt(found); Music.said(got.songs ? qsTr("Добавлено песен: ") + got.songs : qsTr("Всё это уже есть в библиотеке"))
    }
    Connections { target: Ui
        function onPick(what) { papers.active = true; papers.item[what].open() }
        function onKeep(name, text) { papers.active = true; papers.item.text = text; const paper = papers.item.paper, kind = name.split(".").pop(); paper.defaultSuffix = kind; paper.nameFilters = [kind.toUpperCase() + " (*." + kind + ")"]; paper.selectedFile = paper.currentFolder + "/" + encodeURIComponent(name.replace(/[<>:"\/\\|?*]/g, " ")); paper.open() }
    }
    Mini { id: mini; stage: home; onBack: home.appear() }
    // What the room throws into the air: over the film when there is one, over the window otherwise.
    Loader { active: !!Room.mode; anchors.fill: parent; sourceComponent: Waves { area: home.watching && seats.item ? seats.item.screen : Qt.rect(0, 0, home.width, home.height - 60) } }
    Rectangle {
        id: toast
        anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - (shown ? 154 : 134) - (home.cutting && !Cut.full ? Cut.desk - 76 : 0); width: (undo.visible ? undo.x + undo.width + 6 : note.implicitWidth + 40); height: 42; radius: 20; color: "transparent"
        Sheet { anchors.fill: parent; radius: 20; lift: toast }
        property bool shown: false
        opacity: shown ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 180 } } Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        property var taken: null
        property string word: qsTr("Вернуть")
        Item { id: undo; visible: !!toast.taken; x: note.implicitWidth + 34; width: word_.implicitWidth + 26; height: 32; anchors.verticalCenter: parent.verticalCenter
            Gem { anchors.fill: parent; body: 0.9; hand: undoes; press: undoing }
            Text { id: word_; anchors.centerIn: parent; text: toast.word; color: Ui.red; font.pixelSize: 13; font.weight: Font.Medium }
            HoverHandler { id: undoes; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: undoing; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { const back = toast.taken; toast.taken = null; toast.shown = false; back() } } }
        Text { id: note; x: 20; anchors.verticalCenter: parent.verticalCenter; color: Ui.ink; font.pixelSize: 14; textFormat: Text.PlainText }
        Timer { id: gone; interval: 2400; onTriggered: toast.shown = false }
    }
    // A new version, said in every section. Not over a film, an open project, the words of a song or the first steps.
    Loader {
        id: newer
        readonly property bool on: Fresh.due && !Ui.guiding && !Ui.view && !home.cutting && !home.watching && !Ui.covered && !tabs.open
        property real come: on ? 1 : 0; Behavior on come { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        x: (Ui.tucked ? 0 : home.base) + 16 - (1 - come) * 24; anchors.bottom: parent.bottom; anchors.bottomMargin: (player.on ? Ui.bar + Ui.frame : 0) + 20; z: 6
        active: come > 0; opacity: come; enabled: on; sourceComponent: Newer { behind: blurred }
    }
    Guide { id: leader; anchors.fill: parent; z: 60; stage: home; programs: tabs }
    // The one hint of all the buttons.
    Rectangle {
        id: hint
        readonly property Item of: Ui.hinted && Ui.hinted.Window.window === home ? Ui.hinted : null
        readonly property bool on: Ui.told && !!of && !!last
        property real mid: 0
        property real edge: 0
        property real wide: 40
        Behavior on mid { enabled: hint.flows; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        Behavior on wide { enabled: hint.flows; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        property bool flows: false
        onOfChanged: if (of) { last = of.tip; settle() }
        readonly property string tip: of?.tip ?? ""
        onTipChanged: if (tip) { last = tip; settle() }
        function settle() {
            const at = of.mapToItem(null, of.width / 2, 0)
            if (of.beside) { const w = Math.ceil(word.implicitWidth) + 24, y = of.low ? 54 : Math.round(at.y + of.height / 2 - 16); flows = false; lower = false; edge = y; wide = w; mid = at.x + of.width / 2 + 18 + w / 2; return }
            const under = at.y < 90, y = Math.round(under ? at.y + of.height + 8 : at.y - height - 8), w = Math.ceil(word.implicitWidth) + 24
            flows = opacity > 0 && y === edge; lower = under; edge = y
            mid = Math.max(8 + w / 2, Math.min(home.width - 8 - w / 2, at.x)); wide = w
        }
        property string last: ""
        property bool lower: false
        width: Math.round(wide / 2) * 2; clip: true; height: 32; radius: 12; color: Ui.sheet; border.color: Ui.line; z: 50
        x: Math.round(mid - width / 2); y: edge
        opacity: on ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
        Text { id: word; anchors.centerIn: parent; text: hint.last; color: Ui.ink; font.pixelSize: 12; font.weight: Font.Medium; textFormat: Text.PlainText }
    }
    Connections { target: Music; function onSaid(text) { toast.taken = null; note.text = text; toast.shown = true; gone.interval = 2400; gone.restart() } function onOffer(text, word, act) { onUndo(text, act); toast.word = word } function onUndo(text, back) { toast.word = qsTr("Вернуть"); note.text = text; toast.taken = back; toast.shown = true; gone.interval = 6000; gone.restart() } }
    Connections { target: Ui; function onMenu(item, about, where) { menu.show(item, about, where) } function onEar() { ears.active = true; ear.open() } function onNews() { news.active = true; news.item.open() } function onShare(film, moment) { gifts.active = true; gifts.item.show(film, moment) } function onCard() { if (!Music.song) return Music.said(qsTr("Сначала включите песню")); cards.active = true; cards.item.open() } function onCommands() { deeds.open() } function onSmall() { const film = home.clip; mini.show(); if (film && (mini.disc || mini.face !== "clip")) mini.page("clip"); part(home) } function onSearch() { Ui.view = ""; field.forceActiveFocus() } }

    // ---- Keys. A field being typed in keeps its own.
    readonly property bool typing: activeFocusItem instanceof TextField || activeFocusItem instanceof TextInput || activeFocusItem instanceof TextEdit
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Space"]; enabled: !home.typing; onActivated: if (home.telling) tale.item.held = !tale.item.held; else if (home.viewing) cinema.item.toggle(); else if (home.projecting) seats.item.toggle(); else if (home.cutting) Cut.toggle(); else Music.toggle() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Right"]; enabled: !home.typing; onActivated: if (home.telling) tale.item.go(tale.item.at + 1); else if (home.viewing) cinema.item.step(5); else if (home.projecting) seats.item.jump(5); else if (home.cutting) Cut.step(1); else Music.seek(Music.position + 5) }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Left"]; enabled: !home.typing; onActivated: if (home.telling) tale.item.go(tale.item.at - 1); else if (home.viewing) cinema.item.step(-5); else if (home.projecting) seats.item.jump(-5); else if (home.cutting) Cut.step(-1); else Music.seek(Music.position - 5) }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Ctrl+Right"]; onActivated: home.viewing ? cinema.item.go(1) : home.watching ? Kino.next() : Music.next() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Ctrl+Left"]; onActivated: home.viewing ? cinema.item.go(-1) : home.watching ? Kino.before() : Music.back() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Ctrl+F", qsTr("Ctrl+А")]; onActivated: if (Ui.section === "cinema") { if (!home.watching || Kino.wide || home.visibility === Window.FullScreen) Kino.big = false; Ui.view = ""; Qt.callLater(() => Kino.seeking()) } else Ui.search() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Ctrl+K", qsTr("Ctrl+Л")]; onActivated: deeds.opened ? deeds.close() : deeds.open() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Ctrl+V", qsTr("Ctrl+М")]; enabled: !home.typing; onActivated: if (!home.take(System.copied())) Music.said(qsTr("В буфере нет ссылки на песню или плейлист")) }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Alt+Left", "Back"]; onActivated: home.goBack() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Escape"]; enabled: home.cutting && !home.typing && !Ui.covered; onActivated: if (Cut.full) Cut.full = false; else Cut.none() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Escape"]; enabled: !home.taken && !home.typing && (!!Ui.view || !!Ui.side || home.visibility === Window.FullScreen); onActivated: { if (home.visibility === Window.FullScreen) home.showNormal(); else if (Ui.view) Ui.view = ""; else Ui.side = "" } }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Escape"]; enabled: !home.typing && Ui.section === "files" && !Ui.view && !Ui.side && Vault.picked.length > 0 && home.visibility !== Window.FullScreen; onActivated: Vault.picked = [] }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["F11"]; onActivated: home.fill() }
    // The same keys on a Russian keyboard.
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["L", qsTr("Д")]; enabled: !home.typing && !home.taken; onActivated: if (Music.song) Music.like(Music.song) }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["S", qsTr("Ы")]; enabled: !home.typing && !home.taken; onActivated: Music.shuffle() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["R", qsTr("К")]; enabled: !home.typing && !home.taken; onActivated: { Music.turnRepeat(); Music.said(Music.repeat === "one" ? qsTr("Повторяю песню") : Music.repeat === "all" ? qsTr("Повторяю очередь") : qsTr("Без повтора")) } }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Q", qsTr("Й")]; enabled: !home.typing && !home.taken; onActivated: Ui.aside("queue") }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["J", qsTr("О")]; enabled: !home.typing && !home.taken; onActivated: if (!page.item?.locate?.()) Ui.aside("queue") }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["W", qsTr("Ц")]; enabled: !home.typing && !home.taken; onActivated: Ui.ear() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["I", qsTr("Ш")]; enabled: !home.typing && !home.taken; onActivated: Ui.small() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["?"]; enabled: !home.typing; onActivated: deeds.open() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["[", qsTr("Х")]; enabled: !home.typing && !home.taken; onActivated: home.hurry(-1) }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["]", qsTr("Ъ")]; enabled: !home.typing && !home.taken; onActivated: home.hurry(1) }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Ctrl+\\"]; enabled: tabs.on; onActivated: tabs.tuck() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Ctrl+B", qsTr("Ctrl+И")]; enabled: home.cutting; onActivated: Cut.split() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Delete"]; enabled: Ui.section === "convert" && !Ui.view && !home.typing && !Ui.covered && !!Morph.now; onActivated: Morph.drop(Morph.now) }
    // In the hall. The small screen in the corner of the storefront hears the space bar too.
    readonly property bool projecting: watching || Ui.section === "cinema" && !!Kino.film && !Ui.view
    component Seat: Shortcut { context: Qt.ApplicationShortcut; enabled: home.watching && !home.typing && !Ui.covered }
    Seat { sequences: ["K", qsTr("Л")]; onActivated: seats.item.toggle() }
    Seat { sequences: ["J", qsTr("О")]; onActivated: seats.item.jump(-10) }
    Seat { sequences: ["L", qsTr("Д")]; onActivated: seats.item.jump(10) }
    Seat { sequences: ["F", qsTr("А")]; onActivated: home.fill() }
    Seat { sequences: ["T", qsTr("Е")]; onActivated: seats.item.stretch() }
    Seat { sequences: ["C", qsTr("С")]; onActivated: seats.item.words() }
    Seat { sequences: ["N", qsTr("Т")]; onActivated: Kino.next() }
    Seat { sequences: ["P", qsTr("З")]; onActivated: seats.item.float_() }
    Seat { sequences: ["[", qsTr("Х"), "<"]; onActivated: seats.item.hurry(-1) }
    Seat { sequences: ["]", qsTr("Ъ"), ">"]; onActivated: seats.item.hurry(1) }
    Seat { sequences: ["Escape"]; onActivated: seats.item.leave() }
    Repeater { model: 10; Item { required property int index; Seat { sequence: String(parent.index); onActivated: seats.item.deck.seek(seats.item.deck.duration * parent.index / 10) } } }
    component Tool: Shortcut { context: Qt.ApplicationShortcut; enabled: home.cutting && !home.typing && !Ui.covered }
    Tool { sequences: ["S", qsTr("Ы")]; onActivated: Cut.split() }
    Tool { sequences: ["Delete", "Backspace"]; onActivated: Cut.remove() }
    Tool { sequences: ["Ctrl+D", qsTr("Ctrl+В")]; onActivated: Cut.copy() }
    Tool { sequences: ["Ctrl+Z", qsTr("Ctrl+Я")]; onActivated: Cut.undo() }
    Tool { sequences: ["Ctrl+Y", qsTr("Ctrl+Н"), "Ctrl+Shift+Z", qsTr("Ctrl+Shift+Я")]; onActivated: Cut.redo() }
    Tool { sequences: ["Ctrl+A", qsTr("Ctrl+Ф")]; onActivated: { Cut.none(); Cut.picked = Cut.project.clips.map(one => one.id) } }
    Tool { sequences: ["I", qsTr("Ш")]; onActivated: Cut.mark("start") }
    Tool { sequences: ["O", qsTr("Щ")]; onActivated: Cut.mark("end") }
    Tool { sequences: ["J", qsTr("О")]; onActivated: Cut.faster(-1) }
    Tool { sequences: ["K", qsTr("Л")]; onActivated: Cut.rest() }
    Tool { sequences: ["L", qsTr("Д")]; onActivated: Cut.faster(1) }
    Tool { sequences: ["Up"]; onActivated: Cut.leap(-1) }
    Tool { sequences: ["Down"]; onActivated: Cut.leap(1) }
    Tool { sequences: ["Home"]; onActivated: { Cut.rest(); Cut.seek(0) } }
    Tool { sequences: ["End"]; onActivated: { Cut.rest(); Cut.seek(Cut.lasts) } }
    Tool { sequences: ["0"]; onActivated: bench.item.line.fit() }
    Tool { sequences: ["=", "+"]; onActivated: bench.item.line.closer(1.4, home.width / 2) }
    Tool { sequences: ["-"]; onActivated: bench.item.line.closer(1 / 1.4, home.width / 2) }
    Tool { sequences: ["F", qsTr("А")]; onActivated: Cut.full = !Cut.full }
    Tool { sequences: ["Ctrl+S", qsTr("Ctrl+Ы")]; onActivated: if (Cut.project.clips.length) Cut.saver() }
    // For checks: how long each frame of a movement took.
    Corner { anchors.right: parent.right; z: 9500; of: home; visible: Ui.os === "windows" && !Ui.whole; ink: home.vast || opening.item ? "#ffffff" : Ui.ink }
    // The first second and a half: the sign is born to the end and beats once, while the covers of the home page arrive. It catches no click and nothing waits for it.
    Loader {
        id: opening; z: 9000; anchors.fill: parent; active: startArgs.indexOf("--minimized") < 0 && (startArgs.indexOf("--do") < 0 || startArgs.indexOf("--opening") >= 0)
        sourceComponent: Rectangle {
            id: curtain; color: "#08070a"
            property bool begun: false
            Mark { id: born; anchors.centerIn: parent; side: 128; way: 0; lasts: 860; leaf: "#fffaf4" }
            Connections { target: home; enabled: !curtain.begun; function onFrameSwapped() { curtain.begun = true; born.play(); lift.start() } }
            SequentialAnimation { id: lift; PauseAnimation { duration: 1180 } ParallelAnimation { NumberAnimation { target: curtain; property: "opacity"; to: 0; duration: 280; easing.type: Easing.OutCubic } NumberAnimation { target: born; property: "scale"; to: 1.12; duration: 280; easing.type: Easing.InCubic } } ScriptAction { script: opening.active = false } }
        }
    }
    Loader { id: proof; active: false; z: 9999; sourceComponent: OutsideProof {} }
    Timer { id: pull_; property var each; interval: 4; repeat: true; onTriggered: each() }
    FrameAnimation { id: probe; property var times: []; running: false; onTriggered: times.push(frameTime * 1000) }
    component Pick: Shortcut { required property int n; context: Qt.ApplicationShortcut; sequence: String(n + 1); enabled: Ui.view === "game"; onActivated: quiz.item?.answer(n) }
    Pick { n: 0 } Pick { n: 1 } Pick { n: 2 } Pick { n: 3 }
    function hurry(way) { const all = [0.5, 0.75, 1, 1.25, 1.5, 2], n = all.indexOf(Music.rate); if (Music.lentRate) return Music.lead_(); Music.rate = all[Math.max(0, Math.min(all.length - 1, (n < 0 ? 2 : n) + way))]; Music.said(qsTr("Скорость ") + Music.rate + "×") }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["V", qsTr("М")]; enabled: !home.typing && !home.taken; onActivated: Ui.view = Ui.view === "dive" ? "" : "dive" }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["F", qsTr("А")]; enabled: home.vast && !home.taken; onActivated: home.fill() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["C", qsTr("С")]; enabled: home.clip; onActivated: { overlay.words = !overlay.words; Store.set("clipWords", overlay.words) } }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["M", qsTr("Ь")]; enabled: !home.typing; onActivated: Music.muted = !Music.muted }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Up"]; enabled: !home.typing && !home.taken; onActivated: Music.louder(0.05) }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Down"]; enabled: !home.typing && !home.taken; onActivated: Music.louder(-0.05) }
    TapHandler { acceptedButtons: Qt.BackButton; onTapped: home.goBack() }
    function goBack() { if (Ui.section !== "cinema" || Ui.view) Ui.back(); else if (watching) seats.item.leave(); else Kino.back() }
    // The small player is a window too: closing it closes the player.
    Connections { target: mini; function onClosing(close) { if (tray.on && !Ui.leaving) { close.accepted = false; mini.hide() } else Ui.quit() } }
    onClosing: close => {
        if (!tray.on || Ui.leaving) return Ui.quit()
        close.accepted = false; hide()
        if (!Store.get("trayTold")) { Store.set("trayTold", true); tray.showMessage("Deviload", qsTr("Я здесь, рядом с часами. Музыка и загрузки идут дальше. Поменять это можно в настройках")) }
    }
    Connections { target: Ui; function onGone() { Cut.leave(); if (Room.mode) Room.leave(); Music.leave(); Cast.stop(true) }
        function onRemark(text) { if (tray.on && (!home.visible || home.visibility === Window.Minimized) && !mini.visible) tray.showMessage("Deviload", text) } }
    function ending() { Ui.ending() }
    // On a Mac the hidden window comes back when its icon in the Dock is pressed.
    Connections { target: Qt.application; enabled: Qt.platform.os === "osx"; function onStateChanged() { if (Qt.application.state === Qt.ApplicationActive && !home.visible && !mini.visible && !Ui.leaving) home.appear() } }
    // A window that is not seen is not drawn either, and keeps what it drew last: a hundred megabytes of film. So the film leaves it
    // first, and the window goes a few pictures later, when the other one is already there.
    function part(window) { going.window = window; going.restart() }
    Timer { id: going; property var window; interval: 60; onTriggered: window.hide() }
    /// From the tray, from the small player, or when the program is started once more.
    function appear() { if (mini.visible) { Ui.filmIn = null; part(mini) } else going.stop(); if (visibility === Window.Minimized) showNormal(); else show(); raise(); requestActivate() }
    Native.SystemTrayIcon {
        id: tray
        readonly property bool on: Ui.tray && available && (startArgs.indexOf("--do") < 0 || startArgs.indexOf("--tray") >= 0)
        visible: on; tooltip: Music.song && Music.wanted ? home.title : "Deviload"
        // Drawn for every size of the bar; a Mac paints it itself, on Linux nobody knows the colour of the bar and it keeps its tile.
        readonly property real dots: 16 * Screen.devicePixelRatio
        property bool pale: System.pale()
        icon.mask: Ui.os === "osx"
        icon.source: "qrc:/qt/qml/DevilMusic/tray-" + (Ui.os === "linux" ? "tile" : (pale || Ui.os === "osx" ? "ink-" : "") + (dots <= 16 ? 16 : dots <= 20 ? 20 : dots <= 24 ? 24 : 32)) + ".png"
        onActivated: reason => { if (reason !== Native.SystemTrayIcon.Context) home.appear() }
        onMessageClicked: home.appear()
        menu: Native.Menu {
            Native.MenuItem { text: qsTr("Открыть Deviload"); onTriggered: home.appear() }
            Native.MenuSeparator {}
            Native.MenuItem { text: Music.wanted ? qsTr("Пауза") : qsTr("Слушать"); enabled: !!Music.song; onTriggered: Music.toggle() }
            Native.MenuItem { text: qsTr("Следующая песня"); enabled: !!Music.song; onTriggered: Music.next() }
            Native.MenuItem { text: qsTr("Предыдущая песня"); enabled: !!Music.song; onTriggered: Music.back() }
            Native.MenuItem { text: qsTr("Мини-плеер"); onTriggered: Ui.small() }
            Native.MenuSeparator {}
            Native.MenuItem { text: qsTr("Закрыть совсем"); onTriggered: Ui.quit() }
        }
    }
    Shortcut { context: Qt.ApplicationShortcut; sequence: "Ctrl+Q"; onActivated: Ui.quit() }

    // ---- For checks: "--do" and steps such as find:text, play:0, view:words, page:liked, seek:60
    readonly property bool helpers: Perks.skipping || Dj.on || Tone.active || Diary.on || Room.busy || Phone.on   // wakes the parts that only listen
    // The files of this computer, and at the first start what Deviload kept, are looked at right away.
    readonly property bool settling: Files.moving
    Component.onCompleted: { const n = startArgs.indexOf("--do"); if (n >= 0) { doing.steps = startArgs[n + 1].split(";"); doing.start() } }
    // A window that is pressed like by a hand tells here what its clock does.
    Timer { running: startArgs.indexOf("--watch") >= 0; interval: 400; repeat: true; onTriggered: { console.warn("WATCH", JSON.stringify({ at: front.scene.at, ring: Number(front.scene.ring.toFixed(3)), speed: Number(front.scene.speed.toFixed(3)), index: Music.index, song: Music.song?.title, front: front.scene.front?.title, lively: home.lively, swift: home.swift, awake: home.awake, scenic: home.scenic, steps: home.steps, y: Math.round(front.contentY), see: home.visibility, asleep: home.asleep })); home.steps = 0 } }
    // A leader who is not there, to see how a guest keeps up.
    // How evenly the small window goes where it is told, for checks.
    Timer { id: tug; interval: 4; repeat: true; property int n; property int x0; property int y0; property real last; property real off; property var gaps: []; property var took: []
        onTriggered: {
            const t = Date.now(); gaps.push(t - last); last = t; const x = x0 - Math.round(300 * Math.sin(n / 40)), y = y0 - Math.round(100 * (1 - Math.cos(n / 40)))
            System.place(mini, x, y, mini.width, mini.height); took.push(Date.now() - t); off = Math.max(off, Math.abs(mini.x - x) + Math.abs(mini.y - y))
            if (++n === 251) { stop(); const by = list => { const s = list.slice().sort((a, b) => a - b); return "median " + s[125] + " p95 " + s[238] + " max " + s[250] }; console.warn("PULL gap", by(gaps), "| place", by(took), "| off", off) } } }
    Timer { id: host; property string id; property real from; interval: 600; repeat: true; triggeredOnStart: true; onTriggered: Room.mode === "guest" ? Room.follow({ state: { id: id, title: "Test", artists: ["Test"], image: "", position: (Date.now() - from) / 1000, duration: 200, playing: true }, age_ms: 0, transport_ms: 0 }, Date.now()) : stop() }
    Timer {
        id: doing
        property var steps: []
        interval: 100; repeat: true
        onTriggered: {
            if (!steps.length) return stop()
            const [name, ...rest] = steps[0].split(":"), value = rest.join(":")
            if (name === "wait") { if (interval !== 100) { interval = 100; steps = steps.slice(1) } else interval = Math.max(101, Number(value) * 1000); return }
            const at = page.item
            if (name === "play" && !(at?.songs?.length > Number(value))) return
            steps = steps.slice(1)
            if (name === "find") home.find(value)
            else if (name === "play") Music.play(at.songs, Number(value))
            else if (name === "view") Ui.view = value
            else if (name === "panel") Ui.side = value
            else if (name === "page") { const [to, ...about] = value.split("="); Ui.open(to, about.length ? JSON.parse(about.join("=")) : undefined) }
            else if (name === "tone") Tone.set_(value.split(",").map(Number))
            else if (name === "living") Ui.living = value
            else if (name === "lives") console.warn("LIVE", JSON.stringify({ alive: moving.alive, ready: moving.ready, now: moving.now, turning: moving.turning, wished: moving.wished, song: moving.songId }))
            else if (name === "join") Room.join(value)
            else if (name === "wave") Room.wave(Number(value))
            else if (name === "together") seats.item.together()
            else if (name === "near") { const list = page.item?.songs ?? Music.history; Ui.nearby = value === "" ? "" : list[Number(value)]?.id ?? "" }
            else if (name === "savesong") Perks.save(Music.plain((page.item?.songs ?? Music.history)[Number(value)]))
            else if (name === "savepart") { Perks.part = Number(value) }
            else if (name === "savestop") Perks.stop(Perks.saving[0])
            else if (name === "savesay") console.warn("SAVE", JSON.stringify({ now: Perks.saving.map(one => one.title), part: Perks.part, saved: Perks.saved, folder: System.folder() }))
            else if (name === "leave") Room.leave()
            else if (name === "host") Room.host()
            else if (name === "roomsay") console.warn("ROOM", JSON.stringify({ mode: Room.mode, link: Room.link, listeners: Room.listeners, note: Room.note, busy: Room.busy, song: Music.song?.title, at: Music.exact(Music.deck), when: Date.now(), bend: Music.deck.bend, pace: Music.pace, deckRate: Music.deck.playbackRate, mood: Tone.worn, own: Tone.mood, tone: Tone.name, plain: Room.plain, playing: Music.playing, led: Room.led, head: Room.head, film: Kino.film?.id, place: Kino.deck?.place, goes: Kino.deck?.playing, wanted: Kino.deck?.wanted, rate: Kino.deck?.rate, trouble: Kino.deck?.trouble }))
            else if (name === "phone") value ? Phone.stop() : Phone.start()
            else if (name === "phonesay") console.warn("PHONE", Phone.url, Phone.near, Phone.on, Phone.trouble)
            else if (name === "latin") console.warn("LATIN", JSON.stringify(Verse.extras), JSON.stringify(Verse.lines.slice(0, 3).map(line => (Verse.latin[line.text.trim()] ?? "-").length)))
            else if (name === "guest") { const [id, at] = value.split("|"); host.id = id; host.from = Date.now() - Number(at) * 1000; Room.mode = "guest"; host.start() }
            else if (name === "where") console.warn("WHERE", front.contentY, front.contentHeight, front.height)
            else if (name === "mix") Music.mixing = value === "1"
            else if (name === "shuffle") Music.shuffle()
            else if (name === "meet") console.warn("MIX", JSON.stringify({ at: Music.position, plan: Music.plan ? { start: Music.plan.startAt, into: Music.plan.inStart, length: Music.plan.length, ratio: Music.plan.ratio, plain: Music.plan.plain } : null, planned: Music.planned, beating: Music.beating, off: Music.offbeat, bend: Music.deck.bend, parts: [Music.deck.part, Music.fading?.part ?? null], song: Music.song?.title, order: Music.queue.slice(Music.index, Music.index + 8).map(one => (one.fresh ? "*" : "") + one.title) }))
            else if (name === "mood") Tone.feelAs(value)
            else if (name === "rate") Music.rate = Number(value)
            else if (name === "volume") { Music.muted = false; Music.volume = Number(value) }
            else if (name === "sound" && value) { const mine = Files.all.filter(one => one.artists[0] === value).sort((a, b) => a.title < b.title ? -1 : 1); console.warn("CLICK", value, mine.length, Date.now()); if (mine.length) Music.play(mine, 0) }
            else if (name === "sound") console.warn("SOUND", Date.now(), Music.exact(Music.deck).toFixed(4), JSON.stringify(Sound.report()), Tone.name, Music.deck.playbackRate, Music.position.toFixed(1), Beat.hush)
            else if (name === "seek") { console.warn("CLICK seek", value, Date.now()); Music.seek(Number(value)) }
            else if (name === "next") { console.warn("CLICK next", Date.now()); Music.next() }
            else if (name === "toggle") Music.toggle()
            else if (name === "theme") Ui.wear(value)
            else if (name === "shot") home.contentItem.grabToImage(picture => picture.saveToFile(value))
            else if (name === "dj") Dj.toggle()
            else if (name === "cross") Music.cross = Number(value)
            else if (name === "sleep") Perks.sleep(Number(value))
            else if (name === "save") Perks.save(Music.song)
            else if (name === "bring") Bring.link(value)
            else if (name === "bringfake") Bring.unpack(value.split(",")[0], JSON.parse(System.read(System.address(value.split(",")[1]))))
            else if (name === "os") Ui.os = value
            else if (name === "glide") {
                const seek = item => { if (item.objectName === "song line" && item.visible) return item; for (const one of Array.from(item.children ?? [])) { const found = seek(one); if (found) return found } return null }, one = seek(home.contentItem), all = [], when = []
                const watch = () => { all.push(one.shown); when.push(Date.now()); if (all.length === 100) { one.shownChanged.disconnect(watch); const moves = all.slice(1).map((v, n) => (v - all[n]) * one.width); console.warn("GLIDE", value, JSON.stringify({ n: all.length, second: Math.round(99000 / (when[99] - when[0])), rest: Math.max(...when.slice(1).map((v, n) => v - when[n])), wide: Math.round(one.width), from: all[0].toFixed(3), to: all[99].toFixed(3), back: moves.filter(v => v < -0.02).length, most: Math.max(...moves).toFixed(2), least: Math.min(...moves).toFixed(3) })) } }
                one.shownChanged.connect(watch)
                // "hand20": as if a hand drew it at twenty pixels a second, told in whole pixels like by a mouse.
                if (value.startsWith("hand")) { const from = Math.round(one.width * 0.3), since = Date.now(); one.held = true; one.drag = from / one.width; one.shown = one.drag; pull_.each = () => one.drag = (from + Math.floor((Date.now() - since) / 1000 * Number(value.slice(4)))) / one.width; pull_.start() }
                if (Number(value) > 0) { one.drag = Number(value); one.waits = true; one.moved(one.drag) }
            }
            else if (name === "audit") {
                // Texts that are cut, that leave the window or their frame, and that lie on one another.
                const words = [], bad = []
                const walk = (item, frame, seen) => {
                    if (!item || !item.visible || item.opacity < 0.05) return
                    const at = item.mapToItem(home.contentItem, 0, 0), end = item.mapToItem(home.contentItem, item.width, item.height), box = { x: Math.min(at.x, end.x), y: Math.min(at.y, end.y), r: Math.max(at.x, end.x), b: Math.max(at.y, end.y) }
                    if (item.clip) frame = { x: Math.max(frame.x, box.x), y: Math.max(frame.y, box.y), r: Math.min(frame.r, box.r), b: Math.min(frame.b, box.b) }
                    if (item.text !== undefined && item.truncated !== undefined && String(item.text).length > 1) {
                        const wide = Math.min(item.contentWidth, 4000), left = item.horizontalAlignment === Text.AlignHCenter ? box.x + (item.width - wide) / 2 : item.horizontalAlignment === Text.AlignRight ? box.r - wide : box.x, one = { t: String(item.text).slice(0, 60), x: left, y: box.y, r: left + wide, b: box.y + item.contentHeight }
                        const out = one.r < frame.x || one.x > frame.r || one.b < frame.y || one.y > frame.b
                        if (!out) {
                            if (item.truncated) bad.push("CUT " + one.t + " [" + Math.round(item.width) + "<" + Math.round(item.implicitWidth) + "]")
                            else if (item.width > 0 && wide > item.width + 2 && item.width < item.implicitWidth - 2) bad.push("OVER " + one.t + " [" + Math.round(item.width) + "<" + Math.round(wide) + "]")
                            if (one.r > frame.r + 2 || one.x < frame.x - 2) bad.push("EDGE " + one.t)
                            words.push(one)
                        }
                    }
                    for (const child of Array.from(item.children ?? [])) walk(child, frame)
                }
                walk(home.contentItem, { x: 0, y: 0, r: home.width, b: home.height })
                for (let a = 0; a < words.length; a++) for (let b = a + 1; b < words.length; b++) { const p = words[a], q = words[b], w = Math.min(p.r, q.r) - Math.max(p.x, q.x), h = Math.min(p.b, q.b) - Math.max(p.y, q.y); if (w > 3 && h > 5 && p.t !== q.t) bad.push("ON " + p.t + " / " + q.t) }
                console.warn("AUDIT", value, words.length, JSON.stringify([...new Set(bad)]))
            }
            else if (name === "pair") { const all = value.split("|").map((one, n) => ({ id: "local:pair" + n, kind: "song", title: "Pair " + n, subtitle: "", artists: [], image: one.split("#")[1] ?? "", duration: 12, file: one.split("#")[0] })); Files.loose = new Map(all.map(one => [one.id, one])); Music.play(all, 0) }
            else if (name === "loudly") { Music.muted = false; Music.volume = Number(value) }
            else if (name === "shelves") Core.call("catalog", { kind: "browse", value: "FEmusic_moods_and_genres", params: "", filter: "all", language: Ui.language, continuation: "" }, data => { for (const section of Array.from(data?.sections ?? [])) for (const item of Array.from(section.items ?? [])) if (item.title === value) Core.call("catalog", { kind: "browse", value: "FEmusic_moods_and_genres_category", params: item.id, filter: "all", language: Ui.language, continuation: "" }, page => { for (const shelf of Array.from(page?.sections ?? [])) console.warn("SHELF", value, "|", shelf.title, "|", JSON.stringify(Array.from(shelf.items ?? []).slice(0, 9).map(one => one.kind + ": " + one.title + " / " + (one.subtitle ?? "").slice(0, 40)))) }) })
            else if (name === "genre") Core.call("catalog", { kind: "browse", value: "FEmusic_moods_and_genres", params: "", filter: "all", language: Ui.language, continuation: "" }, data => { for (const section of Array.from(data?.sections ?? [])) for (const item of Array.from(section.items ?? [])) if (item.title === value) return Ui.go(item); console.warn("MOOD none") })
            else if (name === "bringgo") Bring.start()
            else if (name === "bringenter") Bring.enter(value)
            else if (name === "bringcancel") Bring.cancel()
            else if (name === "bringpick") Bring.pick(value)
            else if (name === "bringyes") Bring.settleAll()
            else if (name === "bringsay") console.warn("BRING", value, JSON.stringify({ own: Bring.own, opening: Bring.opening, reading: Bring.reading, trouble: Bring.trouble, lists: Bring.shelf?.lists.map(one => one.name + " " + one.songs.length), running: Bring.running, done: Bring.done, total: Bring.total, taken: Bring.taken, spent: Date.now() - Bring.began, doubts: Bring.doubts.map(one => one.want.title + " -> " + one.guess.title + " / " + Music.byline(one.guess)), losses: Bring.losses.map(one => one.title), liked: Music.liked.length, mine: Music.lists.map(one => one.title + " " + one.songs.length) }))
            else if (name === "ear") Ui.ear()
            else if (name === "earfile") { Ui.ear(); ear.file(value) }
            else if (name === "earpast") ear.past = true
            else if (name === "section") Ui.go_(value)
            else if (name === "rail") tabs.press(value)
            else if (name === "enter") tabs.enter(value)
            else if (name === "apps") tabs.open = value === "1"
            else if (name === "tuck") { if (Ui.tucked !== (value === "1")) tabs.tuck() }
            else if (name === "peek") tabs.peek = value === "1"
            else if (name === "stow") Ui.stow(value, true)
            else if (name === "railmenu") tabs.about(value, Qt.point(60, 240))
            else if (name === "link") loads.item.put(value)
            else if (name === "vault") { const [key, to] = value.split("="); Vault[key] = to === "null" ? null : to }
            else if (name === "vaultadd") Vault.add([value])
            else if (name === "tie") { const [where, n, url] = value.split("|"); if (where === "files") Vault.attach(n, url); else Bring.tie(Music.lists[Number(n)].id, url) }
            else if (name === "renew") { const [where, n] = value.split("|"); if (where === "files") Vault.renew(n); else Bring.renew(Music.lists[Number(n)].id) }
            else if (name === "tiesay") console.warn("TIE", value, JSON.stringify({ files: Vault.tied, groups: Vault.groups, bunch: Loads.bunch, busy: Vault.renewing + Bring.renewing, lists: Music.lists.map(one => [one.title, one.songs.length, Bring.sources[one.id]?.url ?? ""]) }))
            else if (name === "vaultcall") { const [what, n, more] = value.split(","); const key = Vault.shown[Number(n)]?.key; if (what === "start") Vault.start(key); else if (what === "put") Vault.put([key], { group: more, tags: [qsTr("проба")] }); else if (what === "love") Vault.love(key); else if (what === "sheet") vault.item.organise([key]); else if (what === "move") { Vault.moving = [key]; Vault.moveTo(more) } else if (what === "pick") Vault.pick(key); else if (what === "ask") vault.item.ask(key, Qt.point(500, 420)); else if (what === "locate") { Vault.seeking = key; Vault.locate(more) } else if (what === "answer") Vault.answer(Vault.phone.offers[0].id, true); else Vault[what]([key]) }
            else if (name === "vaultdo") { const at = Date.now(); Vault[value](); console.warn("TOOK", value, Date.now() - at) }
            else if (name === "vaultpeek") { vault.item.wished = vault.item.peeked = ""; vault.item.hover({ item: Vault.shown[Number(value)], key: Vault.shown[Number(value)].key, gone: false }, true) }
            else if (name === "vaultshow") Vault.show(value)
            else if (name === "cut") { const [what, ...rest] = value.split("="), about = rest.join("="), film = n => Vault.items.filter(one => one.kind === "video" && !one.gone).sort((a, b) => a.title < b.title ? -1 : 1)[Number(n)]?.key, song = n => Vault.items.filter(one => one.kind === "audio" && !one.gone).sort((a, b) => a.title < b.title ? -1 : 1)[Number(n)]?.key
                if (what === "fresh") Cut.fresh(about ? about.split(",").map(film) : null); else if (what === "music") Cut.setMusic(song(about)); else if (what === "sound") Cut.putSound(song(about)); else if (what === "seek") Cut.seek(Number(about)); else if (what === "pick") Cut.pick(Cut.project.clips[Number(about)].id); else if (what === "look") Cut.look(JSON.parse(about)); else if (what === "set") Cut.change(JSON.parse(about)); else if (what === "join") { const [n, kind] = about.split(","); Cut.join(Cut.project.clips[Number(n)].id, kind) }
                else if (what === "dance") Cut.dance(Number(about)); else if (what === "tab") Cut.tab = Number(about); else if (what === "prefer") Cut.prefer(JSON.parse(about)); else if (what === "save") Cut.save(about === "1"); else if (what === "invite") Cut.invite([about]); else if (what === "full") Cut.full = about === "1"; else if (what === "edit") Cut.edit(Cut.list[Number(about)].id); else if (what === "zoom") bench.item.line.closer(Number(about) / bench.item.line.zoom, 300); else if (what === "leave") Cut.leave(); else if (what === "pace") Cut.pace_ = Number(about); else if (about) Cut.trial(what, about); else Cut[what]() }
            else if (name === "morph") { const [what, ...rest] = value.split("="), about = rest.join("=")
                if (what === "add") Morph.invite(about.split(",").map(one => String(System.address(one)))); else if (what === "prefer") Morph.prefer(JSON.parse(about)); else if (what === "wear") Morph.wear(Number(about)); else if (what === "now") Morph.now = Morph.files[Number(about)].id; else if (what === "glance") Morph.glance(Number(about)); else if (what === "folder") Morph.folder = about; else if (what === "fast") Morph.fast = about === "1"; else if (what === "clear") Morph.clear(about === "1"); else if (what === "own") Morph.own(Morph.now, JSON.parse(about)); else Morph[what]() }
            else if (name === "kino") { const [what, ...rest] = value.split("="), about = rest.join("="), deck = seats.item?.deck; if (what === "play") Kino.play({ kind: "video", id: about, title: "" }); else if (what === "star") Kino.play(Kino.stars[Number(about)]); else if (what === "nth") Kino.visit(Kino.items[Number(about)]); else if (what === "go") Kino.go(JSON.parse(about)); else if (what === "find") Kino.search(about); else if (what === "seek") deck.seek(Number(about)); else if (what === "height") deck.choose(Number(about)); else if (what === "rate") deck.rate = Number(about); else if (what === "words") deck.speak(...about.split(">")); else if (what === "voice") deck.speakAs(about); else if (what === "peek") { foyer.item.wished = about; foyer.item.hover({ item: Kino.items[Number(about)] }, true) } else if (what === "scroll") foyer.item.contentY = foyer.item.originY + Number(about); else if (what === "stir") seats.item.stir(); else if (what === "bar") seats.item.bar.menu = about; else if (what === "over") deck.finish(); else if (what === "grab") seats.item.aloft.contentItem.grabToImage(got => got.saveToFile(about)); else if (["wide", "big", "loose"].includes(what)) Kino[what] = about === "1"; else if (what === "follow") Kino.follow(JSON.parse(about)); else if (deck?.[what]) deck[what](); else Kino[what]() }
            else if (name === "kinosay") { const deck = seats.item?.deck; console.warn("KINO", value, JSON.stringify({ now: Date.now() % 1000000, page: Kino.page.name, items: Kino.items.length, stars: Kino.stars.length, reading: Kino.reading, busy: Kino.busy, trouble: Kino.trouble || Kino.failed, film: Kino.film?.id, title: Kino.film?.title?.slice(0, 30), beside: Kino.beside.length, chapters: Kino.info?.chapters?.length, past: Kino.past.map(one => [one.item.id, one.at, one.spent]).slice(0, 3), deck: deck ? deck.report() : null, music: Music.playing })) }
            else if (name === "kinolist") console.warn("KINOLIST", JSON.stringify(Kino.items.slice(0, 14).map(one => [one.title.slice(0, 40), one.channel, one.reason])))
            else if (name === "morphsay") console.warn("MORPH", value, JSON.stringify({ files: Morph.files.map(one => [one.name, one.kind, one.state, one.trouble, one.size ?? 0, Morph.expected(one), (one.made ?? "").split(/[\\/]/).pop()]), can: Morph.can, choice: Morph.choice, probe: Morph.probe, trying: Morph.trying, busy: Morph.busy, part: +Morph.part.toFixed(2), took: Math.round((Date.now() - Morph.since) / 100) / 10 }))
            else if (name === "cutname") Cut.title = value
            else if (name === "cutsay") console.warn("CUT", value, JSON.stringify({ now: Date.now() % 100000, lasts: Cut.lasts, clips: Cut.project.clips.map(one => [one.key, +one.start.toFixed(3), +one.end.toFixed(3), one.look.transition]), sounds: Cut.project.sounds.length, picked: Cut.picked.length, past: Cut.past.length, music: Cut.project.music, pace: Cut.pace, beats: Cut.beats.length, shots: Object.keys(Cut.shots).length, saving: Cut.saving, made: Cut.made, trouble: Cut.trouble, stage: table.item?.report(), list: Cut.list.length }))
            else if (name === "vaultscroll") vault.item.contentY = Number(value)
            else if (name === "film") cinema.item[value.split(",")[0]](Number(value.split(",")[1] ?? 0))
            else if (name === "filmsay") console.warn("FILM", JSON.stringify({ key: cinema.item?.key, playing: cinema.item?.playing, failed: cinema.item?.failed, spoken: cinema.item?.spoken, beside: cinema.item?.beside.length, places: Vault.places, music: Music.playing }))
            else if (name === "vaultsay") console.warn("VAULT", JSON.stringify({ rows: Vault.rows.count, items: Vault.items.length, away: Vault.away.length, lost: Vault.lost, sums: Vault.sums, groups: Vault.groups, twins: Vault.twins, link: !!Vault.link, faces: Object.values(Vault.faces).filter(one => one).length, shown: Vault.shown.slice(0, 12).map(item => [item.key, item.title, item.kind, item.gone, Math.round(item.duration)]) }))
            else if (name === "more") loads.item.more = value === "1"
            else if (name === "load") Loads.add()
            else if (name === "loadset") { const [key, ...rest] = value.split("="), to = rest.join("="); Loads[key] = to === "true" ? true : to === "false" ? false : /^\d+$/.test(to) && typeof Loads[key] === "number" ? Number(to) : to }
            else if (name === "loadact") Loads.act(Loads.jobs[0].id, value)
            else if (name === "loadplay") Loads.play(Loads.flat(Loads.jobs[0]))
            else if (name === "loadclear") Loads.clear()
            else if (name === "loadtab") Loads.page = value
            else if (name === "loadsay") console.warn("LOADS", JSON.stringify({ info: Loads.info ? { title: Loads.info.title, formats: Loads.info.formats.length, sizes: Loads.sizes } : null, looking: Loads.looking, trouble: Loads.trouble, rows: Loads.tasks.count, jobs: Loads.jobs.slice(0, 4).map(one => [one.status, one.percent, one.speed, one.eta, one.name, one.error]) }))
            else if (name === "earsay") console.warn("EAR", JSON.stringify({ state: ear.state_, song: ear.found?.title, by: ear.found?.artist, heard: ear.heard.length, paused: ear.paused }))
            else if (name === "tune") { words.item.tune.open(); words.item.tune.choosing = value === "1"; if (value === "1") Verse.browse("") }
            else if (name === "shift") Verse.move(Number(value))
            else if (name === "wordsize") Verse.size = Number(value)
            else if (name === "text") Verse.pick(value === "" ? null : Verse.others[Number(value)])
            else if (name === "versesay") console.warn("VERSE", JSON.stringify({ lines: Verse.lines.length, source: Verse.source, shift: Verse.shift, picked: Verse.picked, others: Verse.others?.length, active: words.item?.active, at: Math.round(home.now * 10) / 10, line: Math.round((Verse.lines[words.item?.active]?.at ?? 0) * 10) / 10 }))
            else if (name === "others") Core.event("others", value === "1")
            else if (name === "polite") Perks.polite = value === "1"
            else if (name === "devices") console.warn("DEVICES", JSON.stringify({ out: Music.speakers.map(one => one.id.slice(0, 14) + (one.usual ? "*" : "")), ins: Music.mics.map(one => one.id.slice(0, 14) + (one.usual ? "*" : "")), outlet: String(Music.outlet.id).slice(0, 14) }))
            else if (name === "speaker") Music.speaker = Music.speakers[Number(value)].id
            else if (name === "hide") Music.shun([Music.song.id], [], Music.song)
            else if (name === "size") { home.width = Number(value.split("x")[0]); home.height = Number(value.split("x")[1]) }
            else if (name === "hear") { const file = new XMLHttpRequest(); file.onreadystatechange = () => { if (file.readyState === 4) { ears.active = true; ear.hear(file.responseText.trim()) } }; file.open("GET", "file:///" + value); file.send() }
            else if (name === "mini") Ui.small()
            else if (name === "minisize") { const [w, h] = value.split(",").map(Number); mini.size(w, h, false, false) }
            else if (name === "minidisc") mini.shape(value === "1")
            else if (name === "miniface") mini.page(value)
            else if (name === "minidrag") { tug.gaps = []; tug.took = []; tug.off = 0; tug.n = 0; tug.x0 = mini.x; tug.y0 = mini.y; tug.last = Date.now(); tug.start() }
            else if (name === "minihot") mini.trying = value === "1"
            else if (name === "minicheck") mini.check(value)
            else if (name === "minipoint") { const [what, x, y] = value.split(","); System.point(mini, what, mini.width * Number(x), mini.height * Number(y)) }
            else if (name === "minisay") console.warn("MINI", value, JSON.stringify(mini.report()))
            else if (name === "minishot") mini.contentItem.grabToImage(picture => picture.saveToFile(value))
            else if (name === "back") mini.back()
            else if (name === "translate") Verse.wish = true
            else if (name === "tvs") Cast.search()
            else if (name === "move" || name === "down" || name === "up" || name === "click") { const [x, y] = value.split(",").map(Number); System.point(home, "move", x, y); if (name === "click") { System.point(home, "down", x, y); System.point(home, "up", x, y) } else if (name !== "move") System.point(home, name, x, y) }
            else if (name === "tip") { const seek_ = item => { if (item.visible && item.tip === value) return item; for (const one of item.children) { const found = seek_(one); if (found) return found } return null }; Ui.hint(seek_(controls), true) }
            else if (name === "choose") { const [what, to] = value.split("="); Ui.choose(what, to === "true" ? true : to === "false" ? false : to) }
            else if (name === "own") Ui.behind(value ? "file:///" + value : "")
            else if (name === "from") Ui.choose("ownFrom", value)
            else if (name === "halo") Ui.choose("ownHalo", value)
            else if (name === "show") page.item.show()
            else if (name === "card") Ui.card()
            else if (name === "cardsave") cards.item.save()
            else if (name === "cardlook") cards.item.look = Number(value)
            else if (name === "keys") { deeds.open(); deeds.contentItem.children[1].text = value }
            else if (name === "enter") deeds.run(0)
            else if (name === "close") { deeds.close(); cards.item?.close() }
            else if (name === "take") home.take(value)
            else if (name === "floating") Ui.choose("floating", value === "1")
            else if (name === "floatsnap") home.floater.contentItem.grabToImage(picture => picture.saveToFile(value))
            else if (name === "off") { const all = front.contentItem.children[0].children; if (value === "rays") front.scene.children[front.scene.children.length - 2].visible = false; else if (value === "glass") controls.visible = false; else all[Number(value)].opacity = 0 }
            else if (name === "quit") Ui.quit()
            else if (name === "shut") home.close()
            else if (name === "sysquit") Qt.quit()
            else if (name === "watching") { if (value === "say") console.warn("WATCHING", JSON.stringify(Loads.watched), Loads.lasting, Loads.checking); else if (value === "check") Loads.check(); else if (value === "drop") Loads.watched.forEach(one => Loads.unwatch(one.id)); else Loads.watch() }
            else if (name === "appear") home.appear()
            else if (name === "traysay") console.warn("TRAY", tray.on, tray.visible, tray.available, home.visible, mini.visible, home.width, home.height, Screen.desktopAvailableWidth, Screen.desktopAvailableHeight, Screen.devicePixelRatio, "keys", System.keys(Perks.keyNames, !!Music.song))
            else if (name === "adopt") { Files.ask(); console.warn("ADOPT", JSON.stringify(Files.there ? Files.adopt(Files.there.profile).songs : null)) }
            else if (name === "gamesay") console.warn("GAME", JSON.stringify({ state: quiz.item?.state_, round: quiz.item?.round, score: quiz.item?.score, row: quiz.item?.row, left: quiz.item?.rest, names: quiz.item?.now?.names.length }))
            else if (name === "guess") quiz.item.answer(value === "right" ? quiz.item.now.right : (quiz.item.now.right + 1) % 4)
            else if (name === "gameend") quiz.item.finish()
            else if (name === "follow") Follow.turn({ id: value, title: "Tame Impala", image: "" })
            else if (name === "human") Follow.filter()
            else if (name === "followsay") console.warn("FOLLOW", JSON.stringify({ artists: Follow.artists.length, fresh: Follow.fresh.map(one => one.year + " " + one.title.slice(0, 24)).slice(0, 5), reading: Follow.reading, human: Follow.human, made: Follow.made.size }))
            else if (name === "artist") Ui.go({ kind: "artist", id: value, title: "Tame Impala", image: "", subtitle: "" })
            else if (name === "papers") { papers.active = true; console.warn("PAPERS", !!papers.item?.folder, !!papers.item?.profile, !!papers.item?.paper) }
            else if (name === "story") Ui.tell(Number(value))
            else if (name === "slide") { const to = tale.item.slides.findIndex(one => one.kind === value); if (to >= 0) tale.item.go(to); else console.warn("NO SLIDE", value) }
            else if (name === "storykeep") tale.item.keep(false)
            else if (name === "storysay") console.warn("STORY", JSON.stringify({ at: tale.item?.at, kind: tale.item?.slide?.kind, t: tale.item?.t, of: tale.item?.slides.length, playing: tale.item?.lead.playing, song: tale.item?.lead.song, loud: tale.item?.lead.loud, second: tale.item?.lead.position, beat: tale.item?.beat, held: tale.item?.held, kept: tale.item?.kept }))
            else if (name === "reel") { const [to, from, count, fps] = value.split(","); proof.active = true; proof.item.to = to; proof.item.take(0, Number(from), Number(count), Number(fps)) }
            else if (name === "steps") { console.warn("STEPS", value, home.steps, "eager", Ui.eager); home.steps = 0; if (/^round/.test(value)) console.warn("CENSUS", value, System.census()) }
            else if (name === "probe") { page.took = aside.took = 0; probe.times = []; probe.reset(); probe.start() }
            else if (name === "probed") { probe.stop(); const all = probe.times.slice(2).sort((a, b) => a - b); console.warn("FRAMES", value, JSON.stringify({ n: all.length, mid: all[all.length >> 1]?.toFixed(1), p95: all[Math.floor(all.length * 0.95)]?.toFixed(1), most: all[all.length - 1]?.toFixed(1), late: all.filter(one => one > all[all.length >> 1] * 1.6).length, built: page.took + aside.took })) }
            else if (name === "folder") Files.add([value])
            else if (name === "guide") value === "news" ? Ui.news() : Ui.guide(value)
            else if (name === "fresh") { const [version, part, file] = value.split(","); Fresh.version = version; Fresh.notes = version ? "https://github.com/Pronexsteam/deviload/releases/latest" : ""; Fresh.bringing = Number(part) > 0 && !file; Fresh.part = Number(part) || 0; Fresh.file = file ?? "" }
            else if (name === "freshsay") console.warn("FRESH", JSON.stringify({ version: Fresh.version, due: Fresh.due, card: newer.on, come: newer.come, at: [newer.x, newer.y, newer.width, newer.height].map(Math.round) }))
            else if (name === "freshlater") Fresh.later()
            else if (name === "freshcan") Fresh.can = value === "1"
            else if (name === "guidenext") for (let n = Number(value); n > 0; n--) leader.next()
            else if (name === "repeat") Music.repeat = value
            else if (name === "press") { if (value === "?") console.warn("TYPED", home.typing, JSON.stringify(home.activeFocusItem?.text ?? "")); else System.press(home, value) }
            else if (name === "kept") console.warn("KEPT", JSON.stringify({ rate: Music.rate, order: Music.liked.slice(0, 4).map(one => one.title.slice(0, 12)), liked: Music.liked.length, lists: Music.lists.map(list => list.songs.length), kept: Files.kept.length, theirs: Files.theirs.length, local: Files.local.length, roots: Files.roots.length, scanning: Files.scanning, homely: Music.homely, source: String(Music.deck.source).slice(0, 8), hidden: Music.hidden.size, blocked: Music.blocked.size, first: Music.liked[0]?.id }))
            else if (name === "export") { const text = Papers.exportLibrary({ favorites: Music.liked, playlists: Music.lists.map(list => ({ name: list.title, items: list.songs })) }, value.split("|")[0], { likedName: qsTr("Избранное") }); console.warn("EXPORT", value, text.length, System.write("file:///" + value.split("|")[1], text)) }
            else if (name === "profile") console.warn("PROFILE", System.write("file:///" + value, JSON.stringify(Files.profile())))
            else if (name === "unpack") home.unpack(System.read("file:///" + value))
            else if (name === "arrange") { const [a, b] = value.split(",").map(Number); Music.arrange("liked", a, b) }
            else if (name === "shun") Music.shun([], [value])
            else if (name === "own" + "list") Ui.open("own", { id: Music.lists[Number(value)].id })
            else if (name === "quality") screen.choose(Number(value))
            else if (name === "stir") { overlay.stir(); overlay.menu = value }
            else if (name === "like") Music.like(Music.song)
            else if (name === "type") { field.forceActiveFocus(); field.text = value; field.textEdited() }
            else if (name === "scroll") (at ?? front).contentY = Number(value)
            else if (name === "open") Ui.go(at.entries.map(entry => entry.section?.items ?? [entry.item]).reduce((all, items) => all.concat(items), []).filter(item => item && item.kind !== "song")[Number(value)])
            else if (name === "say") console.warn("STATE", JSON.stringify({ pace: Pace.told(), song: Music.song?.title, at: Music.position, playing: Music.playing, loading: Music.loading, trouble: Music.trouble, queue: Music.queue.length, index: Music.index, spare: Music.spareId, level: Music.deck.loud, beat: home.beat, waiting: Beat.waiting(), lively: home.lively, flying: front.scene.flying, gap: screen.gap, clip: screen.height_, heights: screen.heights, bar: overlay.up, order: Music.queue.slice(0, 5).map(one => one.title), theme: Ui.themeId, made: cards.item?.made, red: String(Ui.red), shade: Ui.shade, hand: Ui.ownHand, seen: Ui.seen, barMenu: overlay.menu, full: home.visibility === Window.FullScreen, volume: Music.volume, rate: Music.rate, view: Ui.view, dj: Dj.last, duck: Music.duck, skips: Music.skips.length, sleeping: Perks.sleeping, today: Perks.todayName, saved: Perks.saved, ear: ear?.state_, heard: ear?.found?.title, tvs: Cast.devices.length, one: Music.fading ? "blend" : "", russian: Object.keys(Verse.russian).length, lists: Music.lists.map(list => list.title + list.songs.length), stars: at?.stars?.length, page: Ui.page.name, entries: at?.entries?.length, liked: Music.liked.length, history: Music.history.length, now: home.now }))
        }
    }
}

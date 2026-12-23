import QtQuick
import QtQuick.Dialogs
import "export.mjs" as Papers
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
    Binding { target: Ui; property: "covered"; value: menu.visible || deeds.visible || !!ears.item?.visible || !!cards.item?.visible || !!sheets.item?.visible || !!savers.item?.visible || Vault.linked }
    readonly property bool viewing: Ui.view === "film" && !!cinema.item
    readonly property bool musical: Ui.section === "music"
    readonly property bool cutting: Ui.section === "cut" && Cut.editing && !Ui.view       // the keys and the bottom belong to the editor
    readonly property bool canvas: !!(Ui.theme.live || Ui.theme.pour) && Ui.wide      // the moving cover is behind every page
    readonly property bool gazing: scenic || Ui.view === "words" || Ui.view === "dive" || canvas && !clip && Ui.view !== "story" && Ui.view !== "game"
    readonly property alias live: moving
    readonly property bool telling: Ui.view === "story" && !!tale.item
    readonly property bool scenic: !Ui.view && musical && Ui.page.name === "home" && front.sceneSeen
    property bool settled: false   // the first picture stands; from now on things move into place
    Timer { running: true; interval: 600; onTriggered: home.settled = true }
    readonly property bool awake: !mini.visible && visibility !== Window.Minimized && visibility !== Window.Hidden
    readonly property bool leaning: Math.abs(want.x - lean.x) + Math.abs(want.y - lean.y) > 0.0004 || Math.abs(pull.x) + Math.abs(pull.y) > 0.002
    readonly property bool lively: awake && Ui.eager > 0 || awake && pouring || awake && !clip && Ui.view !== "film" && (leaning && (scenic || Ui.view || !musical || Ui.page.name === "map") || scenic && (Music.playing || front.scene.flying || whirling) || Ui.view === "words" && (Music.playing || whirling) || Ui.view === "story" || Ui.view === "game" || Ui.view === "dive" || !musical && !Ui.view && Loads.running > 0)
    // The cover's light listens to the whole song, not only to its bass. Whoever else hears the bands moves them itself.
    readonly property bool pouring: (canvas || Ui.theme.id === "magnet" || !!Ui.theme.own && Ui.ownHalo === "magnet") && Music.playing && (mini.visible || awake && !clip && Ui.view !== "film")
    property vector3d bands: Qt.vector3d(0, 0, 0)
    Binding { target: Ui; property: "whole"; value: home.visibility === Window.FullScreen }
    Binding { target: Beat; property: "wide"; value: home.pouring || Ui.hears > 0 }
    function step(dt) {
        if (pouring) { if (!Ui.hears) Beat.spread(now, dt); bands = Beat.three() }
        else if (bands.x + bands.y + bands.z > 0) bands = bands.x + bands.y + bands.z < 0.01 ? Qt.vector3d(0, 0, 0) : bands.times(Math.exp(-dt * 3))
        dt = Math.min(dt, 0.1); time += dt; Ui.time = time; steps++
        const h = dt / 8
        if (leaning) sway(h); else if (lean.x !== want.x || lean.y !== want.y) { lean = want; pull = Qt.point(0, 0) }
        if (front.scene.flying) front.scene.step(h, 8)
        // One turn in ten seconds: at a record's true 33 a minute the picture on it only flickers.
        whirl += ((Music.playing ? 0.63 * Music.rate : 0) - whirl) * Math.min(1, dt * (Music.playing ? 1.6 : 2.6))
        if (whirl < 0.004) whirl = 0
        spin = (spin + dt * whirl) % (2 * Math.PI)
        if (Music.playing) {
            const real = Music.deck.position / 1000, next = now + dt
            now = Math.abs(real - next) > 0.2 ? real : next + (real - next) * 0.08
            // The corona jumps with the kick and falls back slowly.
            beat = Math.max(Beat.level(now), beat * Math.exp(-dt * 6.5))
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
    // What moves asks for the display's own frames; at rest only the sky drifts, twenty times a second.
    FrameAnimation { running: home.lively; onTriggered: home.step(frameTime) }
    Timer { running: !home.lively && home.awake; interval: home.clip ? overlay.words ? 33 : 250 : 50; repeat: true; onTriggered: home.step(interval / 1000) }

    HoverHandler {
        // The measurements must not depend on where the real pointer is.
        enabled: !home.measured
        onPointChanged: if (hovered) home.want = Qt.point(point.position.x / home.width - 0.5, point.position.y / home.height - 0.5)
        onHoveredChanged: if (!hovered) home.want = Qt.point(0, 0)
    }

    // ---- Everything the glass looks through
    Live { id: moving; stage: home }
    Item {
        id: stage
        anchors.fill: parent; enabled: !Ui.covered
        Sky { anchors.fill: parent; visible: !home.clip && !(home.watching && seats.item?.dark === true) && !(Ui.view === "dive" && deep.opacity === 1) && !(Ui.view === "film" && cinema.opacity === 1); stage: home }
        // Behind a page of words the sky steps back a little; behind the planet it shines in full.
        Rectangle { readonly property bool on: home.musical && !Ui.view && Ui.page.name !== "home" && Ui.page.name !== "map" && !Ui.light; readonly property bool scene: Ui.theme.id === "xmas" && !Ui.view && !home.musical; anchors.fill: parent; color: "black"; opacity: on ? Ui.theme.id === "eclipse" ? 0.12 : Ui.theme.id === "xmas" ? 0.66 : 0.42 : scene ? 0.5 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 320 } } }
        // Cut inside the dock, so nothing looks out from under it; at the right the planet's light may reach the edge of the window.
        Item { x: 53 + home.rail; width: parent.width - x - home.shelf + 24; height: parent.height - 40; clip: true
        Item {
            id: pages
            width: parent.width - 24; height: parent.height
            visible: opacity > 0; opacity: Ui.view || !home.musical ? 0 : 1; enabled: !Ui.view && home.musical
            Behavior on opacity { NumberAnimation { duration: home.musical ? 240 : 130 } }
            transform: Translate { x: home.musical ? 0 : Ui.toward * -28; Behavior on x { enabled: home.settled; NumberAnimation { duration: home.musical ? 420 : 130; easing.type: home.musical ? Easing.OutQuint : Easing.OutQuad } } }
            scale: Ui.view ? 0.95 : 1; Behavior on scale { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
            HomePage { id: front; anchors.fill: parent; layer.enabled: contentY > 1; layer.effect: Under {}
                stage: home; visible: Ui.page.name === "home"; onVisibleChanged: if (visible && home.settled) back.restart()
                transform: Translate { id: slid } }
            ParallelAnimation { id: back; NumberAnimation { target: front; property: "opacity"; from: 0; to: 1; duration: 260 } NumberAnimation { target: slid; property: "x"; from: -46; to: 0; duration: 420; easing.type: Easing.OutCubic } }
            Loader {
                id: page
                anchors.fill: parent; active: Ui.page.name !== "home"
                layer.enabled: (item?.contentY ?? 0) - (item?.originY ?? 0) > 1; layer.effect: Under {}
                readonly property string key: Ui.page.name === "search" ? "search" : Ui.page.name + JSON.stringify(Ui.page.about ?? null)
                onKeyChanged: { sourceComponent = null; sourceComponent = kind(); rise.restart() }
                function kind() { return { search: searching, list: listing, liked: keeping, history: keeping, own: keeping, library: shelves, today: keeping, saved: stored, themes: wardrobe, hidden: unwanted, more: extras, map: starry, stats: tally, settings: tuning, bring: carriage }[Ui.page.name] ?? null }
                Component.onCompleted: sourceComponent = kind()
                ParallelAnimation {
                    id: rise
                    NumberAnimation { target: page; property: "opacity"; from: 0; to: 1; duration: 240 }
                    // Further pages come from the right, earlier ones from the left.
                    NumberAnimation { target: moved; property: "x"; from: Ui.way * 46; to: 0; duration: 420; easing.type: Easing.OutCubic }
                }
                transform: Translate { id: moved }
                Component { id: searching; SearchPage { text: Ui.page.about?.text ?? ""; Component.onCompleted: if (Ui.page.about?.filter) filter = Ui.page.about.filter } }
                Component { id: listing; ListPage { where: Ui.page.about } }
                Component { id: keeping; KeptPage { which: Ui.page.name; list: Ui.page.about?.id ?? "" } }
                Component { id: stored; SavedPage {} }
                Component { id: shelves; LibraryPage {} }
                Component { id: unwanted; HiddenPage {} }
                Component { id: starry; MapPage { stage: home } }
                Component { id: tally; StatsPage {} }
                Component { id: tuning; SettingsPage { at: Ui.page.about?.at ?? "" } }
                Component { id: extras; MorePage {} }
                Component { id: carriage; BringPage {} }
                Component { id: wardrobe; ThemesPage { stage: home } }
            }
        } }
        // One after another, once the window has settled and only while nobody is moving anything.
        Timer { id: warmth; property int n: 0; interval: n ? 700 : 3000; repeat: true; running: home.visible && n < 5; onTriggered: n++ }
        Hall { id: loads; warm: warmth.n > 0; anchors.fill: parent; anchors.bottomMargin: 40; clip: true; anchors.rightMargin: Ui.side ? 380 : 0; on: Ui.section === "loads" && !Ui.view; sourceComponent: LoadsView { stage: home } }
        Hall { id: vault; warm: warmth.n > 1; anchors.fill: parent; anchors.bottomMargin: 40; clip: true; anchors.rightMargin: Ui.side ? 380 : 0; on: Ui.section === "files" && !Ui.view; sourceComponent: VaultView { stage: home; onOrganise: keys => { sheets.active = true; sheets.item.show(keys) } } }
        Hall { id: reels; warm: warmth.n > 2; anchors.fill: parent; anchors.bottomMargin: 40; clip: true; anchors.rightMargin: Ui.side ? 380 : 0; on: Ui.section === "cut" && !Cut.editing && !Ui.view; sourceComponent: CutHome { stage: home } }
        Hall { id: mill; warm: warmth.n > 3; anchors.fill: parent; anchors.rightMargin: Ui.side ? 380 : 0; on: Ui.section === "convert" && !Ui.view; sourceComponent: MorphView { stage: home } }
        Hall { id: foyer; warm: warmth.n > 4 && Kino.advised.length > 0; anchors.fill: parent; anchors.bottomMargin: 40; clip: true; anchors.rightMargin: Ui.side ? 380 : 0; on: Ui.section === "cinema" && !home.watching && !Ui.view; sourceComponent: KinoView { stage: home } }
        Veil { id: table; anchors.fill: parent; on: home.cutting; sourceComponent: CutStage { stage: home } }
        Veil {
            id: words
            anchors.fill: parent; anchors.leftMargin: 40; anchors.rightMargin: Ui.side ? 380 : 24; on: Ui.view === "words"
            sourceComponent: WordsView { stage: home }
        }
        Veil { id: quiz; anchors.fill: parent; on: Ui.view === "game"; sourceComponent: GameView { stage: home } }
        Veil { id: tale; anchors.fill: parent; on: Ui.view === "story"; sourceComponent: StoryView { stage: home } }
        Veil { id: deep; anchors.fill: parent; far: 1.12; on: Ui.view === "dive"; sourceComponent: Dive { stage: home; onFull: home.fill() } }
        Veil { id: cinema; anchors.fill: parent; on: Ui.view === "film"; sourceComponent: FilmView { onFull: home.fill() } }
        Loader { id: seats; anchors.fill: parent; active: !!Kino.film; sourceComponent: KinoHall { stage: home; onFull: home.fill() } }
        ClipView { id: screen; anchors.fill: parent; visible: opacity > 0; opacity: home.clip ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 300 } } showing: home.clip && !mini.visible }
    }

    // One small blurred copy of the stage for all the glass.
    ShaderEffectSource { id: small; sourceItem: stage; width: stage.width; height: stage.height; textureSize: Qt.size(stage.width / 3, stage.height / 3); visible: false }
    MultiEffect {
        id: blurred
        width: Math.round(stage.width / 3); height: Math.round(stage.height / 3)
        source: small; autoPaddingEnabled: false; blurEnabled: true; blur: 1; blurMax: 24
        visible: false; layer.enabled: true; layer.smooth: true
    }

    // The window follows only a real drag. Taken at the press, it would swallow the clicks on the buttons that lie above.
    Item { width: parent.width; height: 40
        DragHandler { target: null; dragThreshold: 4; acceptedButtons: Qt.LeftButton; onActiveChanged: if (active) home.startSystemMove() }
        TapHandler { acceptedButtons: Qt.LeftButton; onDoubleTapped: home.visibility === Window.Maximized ? home.showNormal() : home.showMaximized() } }

    // A narrow window with a panel open keeps only the signs of the side bar.
    readonly property bool tight: width < 1300 && !!Ui.side
    // One number moves the side panel and the page beside it, so nothing between them trembles; the right side likewise.
    property real rail: Ui.slim || tight ? Ui.strip : Ui.sideWide
    property real shelf: Ui.side ? 380 : 24
    Behavior on rail { enabled: home.settled; NumberAnimation { duration: panel.carried && !Ui.slim ? 70 : 380; easing.type: Easing.OutCubic } }
    Behavior on shelf { enabled: home.settled; NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
    function fill() { if (visibility === Window.FullScreen) showNormal(); else showFullScreen() }
    readonly property bool vast: clip || Ui.view === "dive" || Ui.view === "film" || cutting && Cut.full || watching
    /// A film is on in the hall: the music's things step aside.
    readonly property bool watching: Ui.section === "cinema" && Kino.big && !!Kino.film && !Ui.view
    readonly property bool taken: cutting || watching
    onVastChanged: if (!vast && visibility === Window.FullScreen) showNormal()
    ClipBar { id: overlay; enabled: !Ui.covered; anchors.fill: parent; visible: home.clip; film: screen; stage: home; onFull: home.fill(); onLeave: Ui.view = "" }
    Item {
        enabled: !Ui.covered
        id: controls
        anchors.fill: parent
        Row {
            id: seek; x: 29; y: 42; spacing: 10; enabled: !Ui.view && home.musical; opacity: !Ui.view && home.musical ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 240 } }
            Glass {
                width: 42; height: 42; radius: 21; behind: blurred; opacity: Ui.trail.length ? 1 : 0.55
                Press { anchors.centerIn: parent; name: "left"; tip: qsTr("Назад"); onClicked: Ui.back() }
            }
            Glass {
                id: bar
                width: Math.min(790, home.width - 330); height: 42; radius: 21; behind: blurred
                HoverHandler { id: near; cursorShape: Qt.IBeamCursor }
                Gem { anchors.fill: parent; body: 0; hand: near; lit: near.hovered || field.activeFocus; chosen: field.activeFocus }
                Icon { x: 16; anchors.verticalCenter: parent.verticalCenter; name: "search"; ink: field.activeFocus ? "red" : "soft" }
                TextField {
                    id: field
                    x: 38; width: parent.width - 86; height: parent.height; background: null; color: Ui.ink; font.pixelSize: 15; maximumLength: 120; selectByMouse: true
                    placeholderText: qsTr("Треки, исполнители, альбомы"); placeholderTextColor: Ui.soft; selectionColor: Ui.glow(0.6)
                    onTextEdited: { tips.chosen = -1; if (text.trim().length > 1) think.restart(); else { think.stop(); tips.list = [] } }
                    onAccepted: home.find(tips.chosen >= 0 ? tips.list[tips.chosen] : text)
                    Keys.onDownPressed: tips.chosen = Math.min(tips.list.length - 1, tips.chosen + 1)
                    Keys.onUpPressed: tips.chosen = Math.max(-1, tips.chosen - 1)
                    Keys.onEscapePressed: { tips.list = []; focus = false }
                    onActiveFocusChanged: if (activeFocus) selectAll()
                    Timer { id: think; interval: 160; onTriggered: { const asked = field.text.trim(); Core.call("suggest", { value: asked, language: Ui.language }, data => { if (asked === field.text.trim() && field.activeFocus) tips.list = (data ?? []).slice(0, 8) }) } }
                }
                Press { anchors.right: parent.right; anchors.rightMargin: 5; anchors.verticalCenter: parent.verticalCenter; visible: !!field.text; name: "close"; side: 18; tip: qsTr("Очистить"); onClicked: { field.clear(); tips.list = []; field.forceActiveFocus() } }
            }
            // Two things one looks for in a hurry: what is playing around, and a friend to listen with. In a narrow window the words go.
            component Lead: Glass {
                id: lead
                property string name; property string label; property bool on: false
                readonly property bool wide: home.width >= 1330
                signal clicked()
                width: wide ? word.x + word.implicitWidth + 17 : 42; height: 42; radius: 21; behind: blurred
                Accessible.role: Accessible.Button; Accessible.name: label; Accessible.onPressAction: clicked()
                Gem { anchors.fill: parent; body: 0; hand: above; press: push; chosen: lead.on }
                Icon { x: lead.wide ? 14 : 11; anchors.verticalCenter: parent.verticalCenter; name: lead.name; side: 20; ink: lead.on ? "red" : above.hovered ? "ink" : "soft"; stir: above.hovered }
                Text { id: word; visible: lead.wide; x: 42; anchors.verticalCenter: parent.verticalCenter; text: lead.label; color: Ui.ink; font.pixelSize: 14; textFormat: Text.PlainText }
                HoverHandler { id: above; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (!lead.wide) Ui.hint(lead, hovered) }
                readonly property string tip: label
                TapHandler { id: push; onTapped: { Ui.hint(lead, false); lead.clicked() } }
                Component.onDestruction: Ui.hint(lead, false)
            }
            Lead { name: "ear"; label: qsTr("Что играет?"); onClicked: Ui.ear() }
            Lead { name: "room"; label: qsTr("Слушать вместе"); on: !!Room.mode; onClicked: Ui.aside("room") }
        }
        Item {
            id: tongues
            anchors.right: parent.right; anchors.rightMargin: Math.max(30, Ui.edgeRight + 14); y: 7; width: codes.width + 8; height: 28; visible: opacity > 0; enabled: tabs.on; opacity: tabs.on && !home.watching && !home.cutting ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 200 } }
            Gem { anchors.fill: parent; body: 0.8 }
            Row { id: codes; x: 4; anchors.verticalCenter: parent.verticalCenter
                Repeater { model: [["ru", "Русский"], ["en", "English"], ["es", "Español"]]
                    Item { id: code; required property var modelData; readonly property bool on: Ui.language === modelData[0]; readonly property string tip: modelData[1]
                        width: 29; height: 22; Accessible.role: Accessible.Button; Accessible.name: tip; Accessible.onPressAction: Ui.speak(modelData[0])
                        Rectangle { anchors.fill: parent; radius: 11; color: Ui.ink; opacity: code.on ? 0.16 : pointed.hovered ? 0.08 : 0; Behavior on opacity { NumberAnimation { duration: 140 } } }
                        Text { anchors.centerIn: parent; text: code.modelData[0].toUpperCase(); color: code.on || pointed.hovered ? Ui.ink : Ui.soft; font.pixelSize: 12; font.weight: Font.DemiBold }
                        HoverHandler { id: pointed; cursorShape: Qt.PointingHandCursor; onHoveredChanged: Ui.hint(code, hovered) }
                        TapHandler { onTapped: { Ui.hint(code, false); Ui.speak(code.modelData[0]) } }
                        Component.onDestruction: Ui.hint(code, false) } } }
        }
        // Signing in stands where people look for it: in the upper corner, on the line of the sections.
        Item {
            id: doors
            // In a narrow window the two signs stay and the word goes.
            readonly property real room: tongues.x - tabs.x - tabs.width - 22
            anchors.right: tongues.left; anchors.rightMargin: 8; y: 7; width: pair.width + 14; height: 28; visible: opacity > 0; opacity: seek.visible && Ui.page.name !== "bring" && room > width ? seek.opacity : 0; Behavior on opacity { NumberAnimation { duration: 200 } }
            Gem { anchors.fill: parent; body: 0.8 }
            Row {
                id: pair
                x: 7; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                // Only while a new version waits.
                Text { visible: Fresh.version !== ""; anchors.verticalCenter: parent.verticalCenter; leftPadding: 6; rightPadding: 8; text: Fresh.bringing ? Math.round(Fresh.part * 100) + " %" : Fresh.file ? qsTr("Перезапустить") : qsTr("Обновить"); color: Ui.red; font.pixelSize: 13; font.weight: Font.DemiBold; HoverHandler { cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: Fresh.go() } }
                Text { visible: !Bring.both && doors.room > implicitWidth + 80 + (Fresh.version !== "" ? 120 : 0); anchors.verticalCenter: parent.verticalCenter; leftPadding: 6; rightPadding: 4; text: qsTr("Войти"); color: Ui.ink; font.pixelSize: 13; font.weight: Font.DemiBold; HoverHandler { cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: Ui.open("bring") } }
                Repeater { model: ["youtube", "spotify"]; EnterButton { required property string modelData; service: modelData } }
            }
        }
        // What scrolls away goes under a glass, so the names of the sections stay readable.
        Glass { readonly property var under: Ui.section === "loads" ? loads.item : Ui.section === "files" ? vault.item : Ui.section === "cinema" && !home.watching ? foyer.item : Ui.section === "cut" && !Cut.editing ? reels.item : null; readonly property bool on: !!under && !Ui.view && under.contentY - under.originY > 24
            x: tabs.x - 9; y: on ? 1 : -44; width: tabs.width + 18; height: 40; radius: 20; behind: blurred; dark: 1; opacity: on ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 200 } } Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } } }
        Sections { id: tabs; overFilm: home.watching; readonly property bool on: !Ui.view && !(home.cutting && Cut.full) && !(home.watching && (Kino.wide || home.visibility === Window.FullScreen)); x: 29 + Ui.edgeLeft; y: 6; enabled: on; opacity: on ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 240 } } }
        Timer { id: parting; interval: 460; readonly property bool here: home.cutting; onHereChanged: if (!here) restart() }
        Loader { id: bench; anchors.fill: parent; active: home.cutting || parting.running; sourceComponent: CutDesk { behind: blurred; stage: home; on: home.cutting } }
        SideBar {
            id: panel
            readonly property bool on: !Ui.view && home.musical
            y: 99; x: on ? 29 : -260; width: home.rail; height: home.height - 212; behind: blurred; visible: x > -250
            Behavior on x { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
        }
        Glass {
            readonly property bool on: Ui.view === "words"
            visible: opacity > 0; opacity: on ? 1 : 0; enabled: on; x: on ? 29 : -20; y: 42; width: 178; height: 43; radius: 21; behind: blurred
            Behavior on opacity { NumberAnimation { duration: 240 } } Behavior on x { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
            Gem { anchors.fill: parent; body: 0; hand: leaving; press: left_ }
            Row { anchors.centerIn: parent; spacing: 9; Icon { name: "left"; side: 18 } Text { text: qsTr("Назад к музыке"); color: Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold } }
            HoverHandler { id: leaving; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: left_; onTapped: Ui.view = "" }
        }
        Loader { id: aside; readonly property bool on: !!Ui.side && !home.clip && !home.taken && Ui.view !== "dive" && Ui.view !== "film"; property string which: Ui.side || which; active: on || x < home.width; x: home.width - (on ? 369 : -20); Behavior on x { enabled: home.settled; NumberAnimation { duration: 400; easing.type: Easing.OutCubic } } y: 99; width: 340; height: home.height - 212; sourceComponent: ({ queue: rows, sound: tones, room: rooms, phone: remote, sync: pairing })[which] ?? rows
            Component { id: rows; QueuePanel { behind: blurred } }
            Component { id: tones; SoundPanel { behind: blurred; stage: home } }
            Component { id: rooms; RoomPanel { behind: blurred } }
            Component { id: remote; PhonePanel { behind: blurred } }
            Component { id: pairing; SyncPanel { behind: blurred } } }
        Dock { readonly property bool on: !home.clip && !home.taken && Ui.view !== "story" && Ui.view !== "game" && Ui.view !== "dive" && Ui.view !== "film"; visible: y < parent.height; x: 29; width: parent.width - 58; y: parent.height - (on ? 99 : -24); Behavior on y { enabled: home.settled; NumberAnimation { duration: 420; easing.type: Easing.OutCubic } } height: 86; behind: blurred; stage: home }
        Glass {
            id: tips
            property var list: []
            property int chosen: -1
            readonly property bool on: list.length > 0 && field.activeFocus && !Ui.view
            enabled: on; opacity: on ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 160 } }
            clip: true; Behavior on height { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            x: 81; y: on ? 92 : 80; Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } } width: bar.width; height: Math.max(1, list.length) * 40 + 16; radius: 22; behind: blurred; dark: 1
            Column {
                x: 8; y: 8; width: parent.width - 16
                Repeater {
                    model: tips.list
                    Rectangle {
                        id: tip
                        required property string modelData
                        required property int index
                        width: parent.width; height: 40; color: "transparent"
                        Gem { anchors.fill: parent; radius: 14; body: 0; hand: tipOver; lit: tips.chosen === tip.index || tipOver.hovered }
                        Icon { x: 10; anchors.verticalCenter: parent.verticalCenter; name: "search"; ink: "soft"; side: 16 }
                        Text { x: 38; anchors.verticalCenter: parent.verticalCenter; text: tip.modelData; color: Ui.ink; font.pixelSize: 14; textFormat: Text.PlainText }
                        HoverHandler { id: tipOver; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: home.find(tip.modelData) }
                    }
                }
            }
        }
    }
    function find(text) {
        text = text.trim()
        if (!text) return
        field.text = text; tips.list = []; think.stop(); field.focus = false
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
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: qsTr("Бросайте сюда"); color: Ui.ink; font.pixelSize: 34; font.weight: Font.Light }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: Ui.section === "convert" ? qsTr("Видео, музыка, фото и целые папки. Исходные файлы не меняются") : Ui.section === "cut" ? qsTr("Видео встанут в конец проекта, песня станет его музыкой") : Ui.section === "files" ? qsTr("Файлы и папки появятся в этом разделе, с диска они никуда не денутся") : Ui.section === "loads" ? qsTr("Ссылка на видео, песню или плейлист") : qsTr("Папка с музыкой, фото или видео для фона, ссылка на песню или плейлист"); color: Ui.soft; font.pixelSize: 15 } }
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
        FileDialog { id: cutFiles; title: qsTr("Видео и музыка для проекта"); fileMode: FileDialog.OpenFiles; nameFilters: [qsTr("Видео и музыка (*.mp4 *.mkv *.webm *.mov *.m4v *.avi *.ts *.flv *.wmv *.mp3 *.m4a *.opus *.ogg *.flac *.wav *.aac *.wma *.aiff)")]; onAccepted: Cut.invite(selectedFiles) }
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
    Rectangle {
        id: toast
        anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - (shown ? 154 : 134) - (home.cutting && !Cut.full ? Cut.desk - 76 : 0); width: (undo.visible ? undo.x + undo.width + 6 : note.implicitWidth + 40); height: 42; radius: 21; color: Ui.sheet; border.color: Ui.line
        property bool shown: false
        opacity: shown ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 180 } } Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        property var taken: null
        property string word: qsTr("Вернуть")
        Item { id: undo; visible: !!toast.taken; x: note.implicitWidth + 34; width: word_.implicitWidth + 26; height: 32; anchors.verticalCenter: parent.verticalCenter
            Gem { anchors.fill: parent; body: 0.9; hand: undoes; press: undoing }
            Text { id: word_; anchors.centerIn: parent; text: toast.word; color: Ui.red; font.pixelSize: 13; font.weight: Font.DemiBold }
            HoverHandler { id: undoes; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: undoing; onTapped: { const back = toast.taken; toast.taken = null; toast.shown = false; back() } } }
        Text { id: note; x: 20; anchors.verticalCenter: parent.verticalCenter; color: Ui.ink; font.pixelSize: 14; textFormat: Text.PlainText }
        Timer { id: gone; interval: 2400; onTriggered: toast.shown = false }
    }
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
            if (of.beside) { const w = Math.ceil(word.implicitWidth) + 24, y = Math.round(at.y + of.height / 2 - 16); flows = false; lower = false; edge = y; wide = w; mid = at.x + of.width / 2 + 18 + w / 2; return }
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
    Connections { target: Ui; function onMenu(item, about, where) { menu.show(item, about, where) } function onEar() { ears.active = true; ear.open() } function onCard() { if (!Music.song) return Music.said(qsTr("Сначала включите песню")); cards.active = true; cards.item.open() } function onCommands() { deeds.open() } function onSmall() { const film = home.clip; mini.show(); if (film && (mini.disc || mini.face !== "clip")) mini.page("clip"); home.hide() } function onSearch() { Ui.view = ""; field.forceActiveFocus() } }

    // ---- Keys. A field being typed in keeps its own.
    readonly property bool typing: activeFocusItem instanceof TextField || activeFocusItem instanceof TextInput
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Space"]; enabled: !home.typing; onActivated: if (home.telling) tale.item.held = !tale.item.held; else if (home.viewing) cinema.item.toggle(); else if (home.projecting) seats.item.toggle(); else if (home.cutting) Cut.toggle(); else Music.toggle() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Right"]; enabled: !home.typing; onActivated: if (home.telling) tale.item.go(tale.item.at + 1); else if (home.viewing) cinema.item.step(5); else if (home.projecting) seats.item.jump(5); else if (home.cutting) Cut.step(1); else Music.seek(Music.position + 5) }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Left"]; enabled: !home.typing; onActivated: if (home.telling) tale.item.go(tale.item.at - 1); else if (home.viewing) cinema.item.step(-5); else if (home.projecting) seats.item.jump(-5); else if (home.cutting) Cut.step(-1); else Music.seek(Music.position - 5) }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Ctrl+Right"]; onActivated: home.viewing ? cinema.item.go(1) : home.watching ? Kino.next() : Music.next() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Ctrl+Left"]; onActivated: home.viewing ? cinema.item.go(-1) : home.watching ? Kino.before() : Music.back() }
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Ctrl+F", qsTr("Ctrl+А")]; onActivated: if (Ui.section === "cinema") { Kino.big = false; Ui.view = ""; Qt.callLater(() => Kino.seeking()) } else Ui.search() }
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
    Shortcut { context: Qt.ApplicationShortcut; sequences: ["Ctrl+B", qsTr("Ctrl+И")]; onActivated: home.cutting ? Cut.split() : Ui.fold(!Ui.slim) }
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
    Loader { id: proof; active: false; z: 9999; sourceComponent: OutsideProof {} }
    FrameAnimation { id: probe; property var times: []; running: false; onTriggered: times.push(frameTime * 1000) }
    component Pick: Shortcut { required property int n; context: Qt.ApplicationShortcut; sequence: String(n + 1); enabled: Ui.view === "game"; onActivated: quiz.item?.answer(n) }
    Pick { n: 0 } Pick { n: 1 } Pick { n: 2 } Pick { n: 3 }
    function hurry(way) { const all = [0.5, 0.75, 1, 1.25, 1.5, 2], n = all.indexOf(Music.rate); Music.rate = all[Math.max(0, Math.min(all.length - 1, (n < 0 ? 2 : n) + way))]; Music.said(qsTr("Скорость ") + Music.rate + "×") }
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
    /// From the tray, from the small player, or when the program is started once more.
    function appear() { mini.hide(); if (visibility === Window.Minimized) showNormal(); else show(); raise(); requestActivate() }
    Native.SystemTrayIcon {
        id: tray
        readonly property bool on: Ui.tray && available && (startArgs.indexOf("--do") < 0 || startArgs.indexOf("--tray") >= 0)
        visible: on; icon.source: "qrc:/qt/qml/DevilMusic/tray.png"; tooltip: Music.song && Music.wanted ? home.title : "Deviload"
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
    // A leader who is not there, to see how a guest keeps up.
    // How evenly the small window goes where it is told, for checks.
    Timer { id: pull; interval: 4; repeat: true; property int n; property int x0; property int y0; property real last; property real off; property var gaps: []; property var took: []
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
            else if (name === "page") Ui.open(value)
            else if (name === "tone") Tone.set_(value.split(",").map(Number))
            else if (name === "living") Ui.living = value
            else if (name === "lives") console.warn("LIVE", JSON.stringify({ alive: moving.alive, ready: moving.ready, now: moving.now, turning: moving.turning, wished: moving.wished, song: moving.songId }))
            else if (name === "join") Room.join(value)
            else if (name === "leave") Room.leave()
            else if (name === "host") Room.host()
            else if (name === "roomsay") console.warn("ROOM", JSON.stringify({ mode: Room.mode, link: Room.link, listeners: Room.listeners, note: Room.note, busy: Room.busy, song: Music.song?.title, at: Music.exact(Music.deck), when: Date.now(), bend: Music.deck.bend, playing: Music.playing }))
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
            else if (name === "sound") console.warn("SOUND", JSON.stringify(Sound.report()), Tone.name, Music.deck.playbackRate, Music.position.toFixed(1), Beat.hush)
            else if (name === "seek") Music.seek(Number(value))
            else if (name === "next") Music.next()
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
                const seek = item => { if (item.objectName === "song line") return item; for (const one of Array.from(item.children ?? [])) { const found = seek(one); if (found) return found } return null }, one = seek(home.contentItem), all = []
                const watch = () => { all.push(one.shown); if (all.length === 100) { one.shownChanged.disconnect(watch); const moves = all.slice(1).map((v, n) => (v - all[n]) * one.width); console.warn("GLIDE", value, JSON.stringify({ n: all.length, from: all[0].toFixed(3), to: all[99].toFixed(3), back: moves.filter(v => v < -0.02).length, most: Math.max(...moves).toFixed(2), least: Math.min(...moves).toFixed(3) })) } }
                one.shownChanged.connect(watch)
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
            else if (name === "link") loads.item.put(value)
            else if (name === "vault") { const [key, to] = value.split("="); Vault[key] = to === "null" ? null : to }
            else if (name === "vaultadd") Vault.add([value])
            else if (name === "vaultcall") { const [what, n, more] = value.split(","); const key = Vault.shown[Number(n)]?.key; if (what === "start") Vault.start(key); else if (what === "put") Vault.put([key], { group: more, tags: [qsTr("проба")] }); else if (what === "love") Vault.love(key); else if (what === "sheet") vault.item.organise([key]); else if (what === "move") { Vault.moving = [key]; Vault.moveTo(more) } else if (what === "pick") Vault.pick(key); else if (what === "ask") vault.item.ask(key, Qt.point(500, 420)); else if (what === "locate") { Vault.seeking = key; Vault.locate(more) } else if (what === "answer") Vault.answer(Vault.phone.offers[0].id, true); else Vault[what]([key]) }
            else if (name === "vaultdo") { const at = Date.now(); Vault[value](); console.warn("TOOK", value, Date.now() - at) }
            else if (name === "vaultpeek") { vault.item.wished = vault.item.peeked = ""; vault.item.hover({ item: Vault.shown[Number(value)], key: Vault.shown[Number(value)].key, gone: false }, true) }
            else if (name === "vaultshow") Vault.show(value)
            else if (name === "cut") { const [what, ...rest] = value.split("="), about = rest.join("="), film = n => Vault.items.filter(one => one.kind === "video" && !one.gone).sort((a, b) => a.title < b.title ? -1 : 1)[Number(n)]?.key, song = n => Vault.items.filter(one => one.kind === "audio" && !one.gone).sort((a, b) => a.title < b.title ? -1 : 1)[Number(n)]?.key
                if (what === "fresh") Cut.fresh(about ? about.split(",").map(film) : null); else if (what === "music") Cut.setMusic(song(about)); else if (what === "sound") Cut.putSound(song(about)); else if (what === "seek") Cut.seek(Number(about)); else if (what === "pick") Cut.pick(Cut.project.clips[Number(about)].id); else if (what === "look") Cut.look(JSON.parse(about)); else if (what === "set") Cut.change(JSON.parse(about)); else if (what === "join") { const [n, kind] = about.split(","); Cut.join(Cut.project.clips[Number(n)].id, kind) }
                else if (what === "dance") Cut.dance(Number(about)); else if (what === "tab") Cut.tab = Number(about); else if (what === "prefer") Cut.prefer(JSON.parse(about)); else if (what === "save") Cut.save(about === "1"); else if (what === "invite") Cut.invite([about]); else if (what === "full") Cut.full = about === "1"; else if (what === "edit") Cut.edit(Cut.list[Number(about)].id); else if (what === "zoom") bench.item.line.closer(Number(about) / bench.item.line.zoom, 300); else if (what === "leave") Cut.leave(); else if (what === "pace") Cut.pace_ = Number(about); else Cut[what]() }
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
            else if (name === "loadset") { const [key, to] = value.split("="); Loads[key] = to === "true" ? true : to === "false" ? false : /^\d+$/.test(to) && typeof Loads[key] === "number" ? Number(to) : to }
            else if (name === "loadact") Loads.act(Loads.jobs[0].id, value)
            else if (name === "loadplay") Loads.play(Loads.flat(Loads.jobs[0]))
            else if (name === "loadclear") Loads.clear()
            else if (name === "loadtab") Loads.tab = value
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
            else if (name === "minidrag") { pull.gaps = []; pull.took = []; pull.off = 0; pull.n = 0; pull.x0 = mini.x; pull.y0 = mini.y; pull.last = Date.now(); pull.start() }
            else if (name === "minihot") mini.trying = value === "1"
            else if (name === "minifling") { const [x, y] = value.split(",").map(Number); mini.fling(x, y) }
            else if (name === "minipoint") { const [what, x, y] = value.split(","); System.point(mini, what, mini.width * Number(x), mini.height * Number(y)) }
            else if (name === "minisay") console.warn("MINI", value, JSON.stringify(mini.report()))
            else if (name === "minishot") mini.contentItem.grabToImage(picture => picture.saveToFile(value))
            else if (name === "back") mini.back()
            else if (name === "translate") Verse.wish = true
            else if (name === "tvs") Cast.search()
            else if (name === "move" || name === "down" || name === "up" || name === "click") { const [x, y] = value.split(",").map(Number); System.point(home, "move", x, y); if (name === "click") { System.point(home, "down", x, y); System.point(home, "up", x, y) } else if (name !== "move") System.point(home, name, x, y) }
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
            else if (name === "world") deep.item.pick = value
            else if (name === "off") { const all = front.contentItem.children[0].children; if (value === "rays") front.scene.children[front.scene.children.length - 2].visible = false; else if (value === "glass") controls.visible = false; else all[Number(value)].opacity = 0 }
            else if (name === "quit") Ui.quit()
            else if (name === "shut") home.close()
            else if (name === "sysquit") Qt.quit()
            else if (name === "watching") { if (value === "say") console.warn("WATCHING", JSON.stringify(Loads.watched), Loads.lasting, Loads.checking); else if (value === "check") Loads.check(); else if (value === "drop") Loads.watched.forEach(one => Loads.unwatch(one.id)); else Loads.watch() }
            else if (name === "appear") home.appear()
            else if (name === "traysay") console.warn("TRAY", tray.on, tray.visible, tray.available, home.visible, mini.visible, home.width, home.height, Screen.desktopAvailableWidth, Screen.desktopAvailableHeight, Screen.devicePixelRatio)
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
            else if (name === "fold") Ui.fold(value === "1")
            else if (name === "reel") { const [to, from, count, fps] = value.split(","); proof.active = true; proof.item.to = to; proof.item.take(0, Number(from), Number(count), Number(fps)) }
            else if (name === "steps") { console.warn("STEPS", value, home.steps, "eager", Ui.eager); home.steps = 0 }
            else if (name === "probe") { probe.times = []; probe.reset(); probe.start() }
            else if (name === "probed") { probe.stop(); const all = probe.times.slice(2).sort((a, b) => a - b); console.warn("FRAMES", value, JSON.stringify({ n: all.length, mid: all[all.length >> 1]?.toFixed(1), p95: all[Math.floor(all.length * 0.95)]?.toFixed(1), most: all[all.length - 1]?.toFixed(1), late: all.filter(one => one > all[all.length >> 1] * 1.6).length })) }
            else if (name === "folder") Files.add([value])
            else if (name === "press") System.press(home, value)
            else if (name === "kept") console.warn("KEPT", JSON.stringify({ rail: Math.round(home.rail), slim: Ui.slim, rate: Music.rate, order: Music.liked.slice(0, 4).map(one => one.title.slice(0, 12)), liked: Music.liked.length, lists: Music.lists.map(list => list.songs.length), kept: Files.kept.length, theirs: Files.theirs.length, local: Files.local.length, roots: Files.roots.length, scanning: Files.scanning, homely: Music.homely, source: String(Music.deck.source).slice(0, 8), hidden: Music.hidden.size, blocked: Music.blocked.size, first: Music.liked[0]?.id }))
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
            else if (name === "say") console.warn("STATE", JSON.stringify({ song: Music.song?.title, at: Music.position, playing: Music.playing, loading: Music.loading, trouble: Music.trouble, queue: Music.queue.length, index: Music.index, spare: Music.spareId, level: Music.deck.audioOutput.volume, beat: home.beat, waiting: Beat.waiting(), lively: home.lively, flying: front.scene.flying, gap: screen.gap, clip: screen.height_, heights: screen.heights, bar: overlay.up, order: Music.queue.slice(0, 5).map(one => one.title), theme: Ui.themeId, made: cards.item?.made, red: String(Ui.red), shade: Ui.shade, hand: Ui.ownHand, seen: Ui.seen, barMenu: overlay.menu, full: home.visibility === Window.FullScreen, volume: Music.volume, rate: Music.rate, view: Ui.view, dj: Dj.last, duck: Music.duck, skips: Music.skips.length, sleeping: Perks.sleeping, today: Perks.todayName, saved: Perks.saved, ear: ear?.state_, heard: ear?.found?.title, tvs: Cast.devices.length, one: Music.fading ? "blend" : "", russian: Object.keys(Verse.russian).length, lists: Music.lists.map(list => list.title + list.songs.length), stars: at?.stars?.length, page: Ui.page.name, entries: at?.entries?.length, liked: Music.liked.length, history: Music.history.length, now: home.now }))
        }
    }
}

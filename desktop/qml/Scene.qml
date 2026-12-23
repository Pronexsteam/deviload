import QtQuick
// The eclipse: the song is the planet in the middle, its neighbours in the queue stand around it as sleeves.
Item {
    id: scene
    required property var stage       // the window: time, lean, beat
    readonly property var pool: Music.queue.length ? Music.queue : starters ?? []
    property var starters: []
    property real at: 0
    property real ring: 0
    property real speed: 0
    readonly property real d: Math.min(340, height - 122, width * 0.37)
    // A record is wide: the song in it is smaller, so its neighbours still look out from behind.
    readonly property real core: d * (({ vinyl: 0.68 })[crown.name] ?? 1)
    // Nothing of it is cut by the window: the last sleeve at the right ends on the line where the page ends.
    // A trial (Ui.heroAxis): in a wide window with five songs or more waiting, the planet stands over the play key of the
    // player, on one line with it, and what plays next goes off to the right behind it like records on a shelf.
    readonly property real reach: 1.25                    // where the second sleeve at the right ends, in planets
    readonly property real over: stage.middle - stage.base - Ui.margin
    readonly property int after: Math.max(0, Math.min(8, pool.length - 1 - Math.round(at)))
    readonly property bool axis: Ui.heroAxis && after > 4 && over - d * 0.5 - 40 >= 520 && over + d * reach <= width
    property real held: axis ? 1 : 0
    Behavior on held { enabled: scene.stage.settled; NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
    readonly property real mx: (width - d * reach) * (1 - held) + over * held
    // The sleeves after the second stand closer or wider, so that those there are fill the room there is.
    readonly property real spread: Math.max(0.15, Math.min(0.3, ((width - mx) / d - reach) / Math.max(1, after - 2)))
    readonly property real tail: Math.min(8, 2 + ((width - mx) / d - reach) / spread)
    // The song before stands at the left only where it does not press on the title.
    readonly property bool past: axis ? over - d * 1.12 >= 560 : width > 800
    readonly property real room: axis && !past ? over - d * 0.5 - 40 : mx - d * 1.12
    readonly property real my: height / 2 + 10
    readonly property var front: pool[Math.max(0, Math.min(pool.length - 1, Math.round(at)))] ?? null
    readonly property bool flying: Math.abs(at - ring) > 0.001 || Math.abs(speed) > 0.01
    readonly property int places: 12

    Connections { target: Music; function onIndexChanged() { scene.aim() } function onQueueChanged() { scene.aim() } }
    onStartersChanged: aim()
    Component.onCompleted: { aim(); tell() }
    function tell() { const at = mapToItem(null, mx, my); stage.sun = Qt.point(at.x, at.y); stage.eye = core / 2 }
    onMxChanged: tell()
    onMyChanged: tell()
    onCoreChanged: tell()
    onYChanged: tell()
    Connections { target: Ui; function onThemeIdChanged() { scene.tell() } }
    function aim() {
        const to = Music.queue.length ? Math.max(0, Music.index) : Math.min(2, Math.max(0, starters.length - 1))
        // A far jump flies in from close by, not through the whole queue.
        if (Math.abs(to - ring) > 5) ring = to - Math.sign(to - ring) * 3
        at = to; sure.restart()
    }
    // Whatever stopped the flight, a hidden window or a clock at rest, the planet ends as the song that plays.
    Timer { id: sure; interval: 1200; onTriggered: if (scene.flying) { scene.ring = scene.at; scene.speed = 0 } }
    function choose(n) { if (Music.queue.length) Music.jump(n); else Music.play(pool, n) }
    function step(h, times) {
        let r = ring, v = speed
        for (let n = 0; n < times; n++) { v += ((at - r) * 95 - v * 16) * h; r += v * h }
        if (Math.abs(at - r) < 0.001 && Math.abs(v) < 0.01) { r = at; v = 0 }
        ring = r; speed = v
    }

    Repeater {
        model: scene.places
        Item {
            id: sleeve
            required property int index
            // Each sleeve walks along the queue and takes the song whose turn it is, out of sight.
            readonly property int n: Math.round((scene.ring - index) / scene.places) * scene.places + index
            readonly property var item: scene.pool[n] ?? null
            readonly property real s: n - scene.ring
            readonly property real far: Math.abs(s)
            readonly property real side: s < 0 ? -1 : 1
            readonly property real near: Math.min(far, 1)
            readonly property real small: scene.d * 0.59
            // From the middle to the first place it shrinks, loses its roundness and turns, all at once.
            readonly property real edge: far < 1 ? scene.core + (small - scene.core) * near : small * Math.max(0.7, 1 - (far - 1) * 0.10)
            readonly property real shift: far < 1 ? far * 0.79 : far < 2 ? 0.79 + (far - 1) * 0.25 : 1.04 + (far - 2) * (side < 0 ? 0.15 : scene.spread)
            readonly property real depth: Math.min(far, 2)
            width: edge; height: edge
            x: scene.mx + side * shift * scene.d - scene.stage.lean.x * (22 + depth * 30) - edge / 2
            y: scene.my - scene.stage.lean.y * (14 + depth * 17) - edge / 2
            z: far < 0.5 ? 20 : 10 - far
            opacity: Math.max(0, Math.min(1, (side < 0 ? 1.9 : scene.tail + 0.9) - far)) * (far > 1 ? Math.max(0.34, 1 - (far - 1) * 0.14) : 1)
            visible: !!item && opacity > 0.01 && (s > -0.5 || scene.past)
            scale: tap.pressed ? 0.96 : hover.hovered && far > 0.5 ? 1.05 : 1
            Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            transform: Rotation {
                origin.x: sleeve.edge / 2; origin.y: sleeve.edge / 2; axis { x: 0; y: 1; z: 0 }
                angle: -sleeve.side * sleeve.near * 44 + scene.stage.lean.x * 10 * sleeve.near
            }
            Cover {
                id: face
                anchors.fill: parent; picture: Music.picture(sleeve.item?.image, 720); deep: true
                dots: Math.ceil(scene.core * 1.25 * Music.density / 32) * 32
                ball: Ui.theme.plain ? 0 : Math.pow(1 - sleeve.near, 1.5)
                radius: Ui.theme.plain ? Ui.theme.plain : 14 + (sleeve.edge / 2 - 14) * Math.pow(1 - sleeve.near, 0.6)
                lit: -sleeve.side * sleeve.near; lean: scene.stage.lean
                film: sleeve.near < 0.5 && sleeve.item?.id === Music.song?.id ? scene.stage.live.sheet : null; alive: scene.stage.live.alive * (1 - Math.min(1, sleeve.near * 2))
                disc: !!Ui.theme.disc && sleeve.far < 0.5; spin: disc ? scene.stage.spin : 0
            }
            Cover {
                y: parent.height + 6; width: parent.width; height: parent.height
                texture: face.texture; mirror: true; radius: face.radius; lit: face.lit; rim: 0
                visible: sleeve.near > 0.1; opacity: sleeve.near
            }
            HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: tap; onTapped: sleeve.far > 0.5 || !Music.queue.length ? scene.choose(sleeve.n) : Music.toggle() }
        }
    }
    Halo {
        id: crown
        z: Ui.theme.over ? 21 : 15
        stage: scene.stage; square: true; width: scene.core * 2.3; height: width
        x: scene.mx - width / 2 - scene.stage.lean.x * (Ui.theme.disc ? 22 : 17); y: scene.my - height / 2 - scene.stage.lean.y * (Ui.theme.disc ? 14 : 11)
    }
    Column {
        z: 30; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 14; width: Math.max(250, Math.min(560, scene.room)); spacing: 10
        Text { text: Music.trouble ? qsTr("Не получилось") : Music.loading && Music.wanted ? qsTr("Включаю…") : Music.playing ? qsTr("Сейчас играет") : Music.song ? qsTr("Продолжайте слушать") : qsTr("С чего начать"); color: Music.trouble ? Ui.red : Ui.soft; font.pixelSize: 14; font.weight: Font.Medium }
        Text {
            readonly property int letters: text.length
            width: parent.width; text: scene.front?.title ?? "DevilMusic"; color: Ui.ink; textFormat: Text.PlainText
            readonly property int size_: letters > 44 ? 28 : letters > 22 ? 36 : 48
            font.pixelSize: size_; font.weight: Font.DemiBold; font.letterSpacing: size_ * -0.028; lineHeight: 1.02
            wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
        }
        Text { width: parent.width; text: Music.byline(scene.front); color: Ui.soft; font.pixelSize: 16; elide: Text.ElideRight; textFormat: Text.PlainText }
        // The line being sung now, lit word by word. A song without words takes no room for them.
        Item {
            id: verse
            readonly property bool on: Music.playing && Verse.lines.length > 0 && Verse.songId === Music.song?.id
            width: parent.width; height: on ? 40 : 0; opacity: on ? 1 : 0
            Behavior on height { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } } Behavior on opacity { NumberAnimation { duration: 280 } }
            WordLine { y: 12; width: parent.width; stage: scene.stage; plain: true; boxed: false; size: 20; visible: !!Music.song && scene.stage.scenic }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { enabled: verse.on; onTapped: Ui.view = "words" }
        }
        Flow {
            width: parent.width; spacing: 8; topPadding: 10
            Pill { id: first; name: Music.wanted ? "pause" : "play"; label: Music.wanted ? qsTr("Пауза") : qsTr("Слушать"); main: true; onClicked: Music.song ? Music.toggle() : scene.choose(Math.round(scene.at)) }
            Pill { id: second; visible: !!Music.song; name: "words"; label: qsTr("Текст песни"); onClicked: Ui.view = "words" }
            // The third key only where the three stand in one row and stay clear of the sleeve beside them.
            Pill { visible: !!Music.song && first.width + second.width + implicitWidth + 16 <= parent.width - 24; name: "film"; label: qsTr("Клип"); onClicked: Ui.view = "clip" }
        }
    }
}

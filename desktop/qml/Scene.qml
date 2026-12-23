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
    // A record and a wreath are wide: the song in them is smaller, so its neighbours still look out from behind.
    readonly property real core: d * (({ vinyl: 0.68, xmas: 0.80 })[crown.name] ?? 1)
    // In a narrow window the planet stands further to the right, so its ring stays off the buttons.
    readonly property real mx: width - d * (1.06 - 0.26 * Math.max(0, Math.min(1, (1000 - width) / 180)))
    readonly property real my: height / 2 + 10
    readonly property var front: pool[Math.max(0, Math.min(pool.length - 1, Math.round(at)))] ?? null
    readonly property bool flying: Math.abs(at - ring) > 0.001 || Math.abs(speed) > 0.01
    readonly property int places: 9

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
        at = to
    }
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
            readonly property real edge: far < 1 ? scene.core + (small - scene.core) * near : small * (1 - (far - 1) * 0.10)
            readonly property real shift: far < 1 ? far * 0.79 : far < 2 ? 0.79 + (far - 1) * 0.25 : 1.04 + (far - 2) * 0.15
            readonly property real depth: Math.min(far, 2)
            width: edge; height: edge
            x: scene.mx + side * shift * scene.d - scene.stage.lean.x * (22 + depth * 30) - edge / 2
            y: scene.my - scene.stage.lean.y * (14 + depth * 17) - edge / 2
            z: far < 0.5 ? 20 : 10 - far
            opacity: Math.max(0, Math.min(1, (side < 0 ? 1.9 : 3.05) - far)) * (far > 1 ? 1 - (far - 1) * 0.2 : 1)
            visible: !!item && opacity > 0.01 && (s > -0.5 || scene.width > 800)
            scale: tap.pressed ? 0.96 : hover.hovered && far > 0.5 ? 1.05 : 1
            Behavior on scale { SpringAnimation { spring: 4; damping: 0.4 } }
            transform: Rotation {
                origin.x: sleeve.edge / 2; origin.y: sleeve.edge / 2; axis { x: 0; y: 1; z: 0 }
                angle: -sleeve.side * sleeve.near * 44 + scene.stage.lean.x * 10 * sleeve.near
            }
            Cover {
                id: face
                anchors.fill: parent; picture: Music.picture(sleeve.item?.image, 720)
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
        z: 30; anchors.verticalCenter: parent.verticalCenter; width: Math.max(250, Math.min(430, scene.mx - scene.d * (0.62 + 0.48 * Math.min(1, scene.width / 900)))); spacing: 10
        Text { text: Music.trouble ? qsTr("НЕ ПОЛУЧИЛОСЬ") : Music.loading && Music.wanted ? qsTr("ВКЛЮЧАЮ…") : Music.playing ? qsTr("СЕЙЧАС ИГРАЕТ") : Music.song ? qsTr("ПРОДОЛЖАЙТЕ СЛУШАТЬ") : qsTr("С ЧЕГО НАЧАТЬ"); color: Ui.red; font.pixelSize: 12; font.weight: Font.Bold }
        Text {
            readonly property int letters: text.length
            width: parent.width; text: scene.front?.title ?? "DevilMusic"; color: Ui.ink; textFormat: Text.PlainText
            font.pixelSize: letters > 44 ? 30 : letters > 22 ? 38 : 50; font.weight: Font.Light
            wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
        }
        Text { width: parent.width; text: Music.byline(scene.front); color: Ui.soft; font.pixelSize: 16; elide: Text.ElideRight; textFormat: Text.PlainText }
        Flow {
            width: parent.width + 24; spacing: 8; topPadding: 8
            Pill { name: Music.wanted ? "pause" : "play"; label: Music.wanted ? qsTr("Пауза") : qsTr("Слушать"); main: true; onClicked: Music.song ? Music.toggle() : scene.choose(Math.round(scene.at)) }
            Pill { visible: !!Music.song; name: "note"; label: qsTr("Текст песни"); onClicked: Ui.view = "words" }
            Pill { visible: !!Music.song; name: "film"; label: qsTr("Клип"); onClicked: Ui.view = "clip" }
        }
    }
}

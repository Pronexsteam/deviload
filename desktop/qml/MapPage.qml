import QtQuick
import "taste.mjs" as Taste
import "stats.mjs" as Stats
// The taste map: the artists heard on this computer as stars; the near ones sing together or follow each other.
Item {
    id: root
    required property var stage
    property var stars: []
    property var links: []
    property var chosen: null
    readonly property var tints: ["#ff5470", "#ffb347", "#4cd9ff", "#9d7bff", "#5ff0a8", "#ff8ad8", "#ffe066", "#7fa8ff"]
    Component.onCompleted: build()
    function build() {
        const profile = Stats.profile(Music.history), entries = Object.keys(profile).map(key => profile[key])
        for (const item of Music.liked) if (!profile[item.id]) entries.push({ item: item, plays: 1, score: 1, lastPlayed: 0 })
        const graph = Taste.tasteGraph({ entries: entries, recent: Music.history.slice(0, 300), maxNodes: 45, maxLinks: 110 })
        if (!graph.nodes.length) return
        const most = graph.nodes[0].weight, byKey = {}
        const all = graph.nodes.map((node, n) => { const seat = Taste.seedPosition(node.key, n, graph.nodes.length); return byKey[node.key] = { key: node.key, name: node.name, image: node.image, weight: node.weight, group: node.group, size: 20 + 38 * Math.sqrt(node.weight / most), x: seat.x, y: seat.y, dx: 0, dy: 0 } })
        const strong = Math.max(...graph.links.map(link => link.weight), 1), edges = graph.links.map(link => ({ a: byKey[link.a], b: byKey[link.b], strength: link.weight / strong }))
        let heat = 0.14
        for (let n = 0; n < 160; n++) heat = Taste.settleStars(all, edges, heat)
        const half = Math.min(width * 0.62, height - 250) * 0.5
        for (let n = 0; n < 60 && Taste.separateStars(all, star => ({ x: star.x * half * 1.25, y: star.y * half }), half, 26); n++);
        stars = all.map(star => ({ name: star.name, image: star.image, group: star.group, size: star.size, weight: star.weight, x: star.x * half * 1.25, y: star.y * half }))
        links = edges.map(edge => ({ ax: edge.a.x * half * 1.25, ay: edge.a.y * half, bx: edge.b.x * half * 1.25, by: edge.b.y * half, tint: tints[edge.a.group % 8], strength: edge.strength }))
        web.requestPaint()
        // The whole galaxy in sight, below the heading and above the dock.
        const side = pick => [Math.min(...stars.map(star => pick(star) - star.size - 14)), Math.max(...stars.map(star => pick(star) + star.size + 24))]
        const [l, r] = side(star => star.x), [t, b] = side(star => star.y), high = height - 190 - 66
        sky.fit = Math.min(1.25, (width - 30) / (r - l), high / (b - t)); sky.cx = -(l + r) / 2 * sky.fit; sky.cy = 190 + high / 2 - (t + b) / 2 * sky.fit
    }
    Text { z: 3; y: 104; text: qsTr("Карта вкуса"); color: Ui.ink; font.pixelSize: 40; font.weight: Font.Light }
    Text { z: 3; y: 158; text: root.stars.length ? qsTr("Чем больше звезда, тем чаще слушаете. Рядом те, кого включаете вместе") : qsTr("Послушайте несколько песен, и здесь зажгутся звёзды"); color: Ui.soft; font.pixelSize: 14 }
    Item {
        anchors.fill: parent; clip: false
        DragHandler { id: drag; target: null; onActiveTranslationChanged: { sky.dx = sky.sx + activeTranslation.x; sky.dy = sky.sy + activeTranslation.y } onActiveChanged: if (active) { sky.sx = sky.dx; sky.sy = sky.dy } }
        WheelHandler { onWheel: event => sky.zoom = Math.max(0.5, Math.min(3, sky.zoom * (event.angleDelta.y > 0 ? 1.12 : 0.89))) }
        TapHandler { onTapped: root.chosen = null }
        Item {
            id: sky
            property real zoom: 1
            property real fit: 1
            property real cx: 0
            property real cy: 0
            property real dx: 0
            property real dy: 0
            property real sx: 0
            property real sy: 0
            Behavior on zoom { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            x: root.width / 2 + cx * zoom + dx - root.stage.lean.x * 46; y: cy + dy - root.stage.lean.y * 30; scale: zoom * fit; transformOrigin: Item.TopLeft
            Canvas {
                id: web
                width: 2400; height: 1600; x: -1200; y: -800; renderTarget: Canvas.Image
                onPaint: {
                    const pen = getContext("2d"); pen.reset(); pen.translate(1200, 800)
                    for (const link of root.links) { pen.strokeStyle = link.tint; pen.globalAlpha = 0.10 + 0.4 * link.strength; pen.lineWidth = 1 + 1.6 * link.strength; pen.beginPath(); pen.moveTo(link.ax, link.ay); pen.lineTo(link.bx, link.by); pen.stroke() }
                }
            }
            Repeater {
                model: root.stars
                Item {
                    id: star
                    required property var modelData
                    required property int index
                    readonly property color tint: root.tints[modelData.group % 8]
                    readonly property bool on: root.chosen?.name === modelData.name
                    // The big ones stand nearer: they answer the pointer more.
                    x: modelData.x - root.stage.lean.x * modelData.size * 0.9; y: modelData.y - root.stage.lean.y * modelData.size * 0.6
                    opacity: root.chosen && !on ? 0.45 : 1
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                    scale: 0; NumberAnimation on scale { from: 0; to: 1; duration: 520 + star.index * 14; easing.type: Easing.OutBack }
                    ShaderEffect { width: star.modelData.size * 4.4; height: width; x: -width / 2; y: -width / 2; property color tint: star.tint; opacity: over.hovered || star.on ? 1 : 0.6; fragmentShader: "/shaders/star.frag.qsb"; Behavior on opacity { NumberAnimation { duration: 160 } } }
                    Cover { width: star.modelData.size * 2 * (over.hovered || star.on ? 1.1 : 1); height: width; x: -width / 2; y: -width / 2; radius: width / 2; ball: 1; lean: root.stage.lean; accent: star.tint; picture: Music.picture(star.modelData.image, 160); Behavior on width { SpringAnimation { spring: 4; damping: 0.4 } }
                        HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: root.chosen = star.modelData } }
                    Text { y: star.modelData.size + 5; anchors.horizontalCenter: parent.left; text: star.modelData.name; color: Ui.ink; font.pixelSize: star.modelData.size > 34 ? 14 : 11; font.weight: Font.DemiBold; opacity: star.modelData.size > 30 || over.hovered || star.on || sky.zoom > 1.3 ? 1 : 0.55; textFormat: Text.PlainText }
                }
            }
        }
    }
    Rectangle {
        visible: !!root.chosen; z: 4; anchors.right: parent.right; anchors.rightMargin: 20; y: 104; width: 300; height: about.height + 40; radius: 26; color: Ui.sheet; border.color: Ui.line
        TapHandler { gesturePolicy: TapHandler.WithinBounds }
        Column {
            id: about
            readonly property var songs: { const name = root.chosen?.name, seen = new Set(); return name ? Music.history.concat(Music.liked).filter(item => item.artists.includes(name) && !seen.has(item.id) && seen.add(item.id)) : [] }
            x: 20; y: 20; width: 260; spacing: 10
            Text { width: parent.width; text: root.chosen?.name ?? ""; color: Ui.ink; font.pixelSize: 24; font.weight: Font.DemiBold; elide: Text.ElideRight; textFormat: Text.PlainText }
            Text { text: Ui.plural(about.songs.length, qsTr("ваша песня"), qsTr("ваши песни"), qsTr("ваших песен")); color: Ui.soft; font.pixelSize: 13 }
            Flow { width: parent.width; spacing: 8
                Pill { name: "play"; label: qsTr("Слушать"); main: true; onClicked: Music.play(about.songs, 0) }
                Pill { name: "wave"; label: qsTr("Похожее"); onClicked: Music.playAlone(about.songs[0]) }
                Pill { name: "person"; label: qsTr("Об артисте"); onClicked: Ui.open("search", { text: root.chosen.name, filter: "artists" }) } }
        }
    }
}

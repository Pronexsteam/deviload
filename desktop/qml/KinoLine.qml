import QtQuick
import QtQuick.Shapes
import "kino.mjs" as Sums
import "hand.mjs" as Hand
// The line of a film: its chapters, what is ready, where it is rewatched most, the advertising, and a picture of the
// place under the pointer.
Item {
    id: root
    required property var deck
    property bool slim: false
    readonly property real length: deck.duration
    readonly property var chapters: Kino.info?.chapters?.length > 1 ? Array.from(Kino.info.chapters) : []
    readonly property var heat: Kino.info?.heat?.length > 20 ? Sums.smooth(Array.from(Kino.info.heat)) : []
    readonly property bool held: touch.pressed
    readonly property bool hot: near.hovered || held
    property real drag: 0
    // The place glides: between two reports of the player it keeps moving, a jump is a quick slide, and after a drag the
    // head waits where it was let go.
    property bool waits: false
    readonly property real goal: length > 0 ? Math.max(0, Math.min(1, held || waits ? drag : deck.place / length)) : 0
    property real part: 0
    property var way: null       // the head on its way after the hand (see Slide.qml)
    onVisibleChanged: part = goal
    onLengthChanged: { waits = false; part = goal }
    Timer { id: patience; interval: 2500; onTriggered: root.waits = false }
    FrameAnimation {
        running: root.visible && (root.deck.playing || root.held || Math.abs(root.goal - root.part) > 0.00002)
        onTriggered: {
            const dt = Math.min(0.05, frameTime), rate = root.deck.playing && !root.held && !root.waits && root.length > 1 ? 1 / root.length : 0, next = root.part + rate * dt, off = root.goal - next
            if (root.held) { if (!root.way) root.way = Hand.begin(root.part * root.width, root.drag * root.width); root.part = Hand.follow(root.way, root.drag * root.width, dt) / Math.max(1, root.width); return }
            root.way = null
            if (root.waits && Math.abs(root.deck.place / root.length - root.drag) < 0.004) root.waits = false
            root.part = Math.abs(off) < 0.00002 ? root.goal : next + off * (1 - Math.exp(-dt * (!rate || Math.abs(off) > rate * 1.2 ? 15 : 1.5)))
        }
    }
    property real pointed: 0
    readonly property real at: (held ? drag : pointed) * length
    // The pieces between the chapters; without them the line is one piece.
    readonly property var pieces: { if (!chapters.length || !(length > 0)) return [[0, 1]]; const all = chapters.map(one => one.at / length).filter(one => one < 1); if (all[0] > 0) all.unshift(0); return all.map((one, n) => [one, all[n + 1] ?? 1]) }
    height: 22
    // Where it is watched again and again.
    Shape {
        id: hill
        visible: opacity > 0; opacity: root.hot && root.heat.length ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 200 } }
        width: root.width; height: 34; y: -height + 7; preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"; fillGradient: LinearGradient { y1: 0; y2: 34; GradientStop { position: 0; color: "#70ffffff" } GradientStop { position: 1; color: "#20ffffff" } }
            startX: 0; startY: 34
            PathPolyline { path: { const n = root.heat.length, all = [Qt.point(0, 34)]; for (let k = 0; k < n; k++) all.push(Qt.point((k + 0.5) / n * root.width, 34 - root.heat[k] * 30)); all.push(Qt.point(root.width, 34), Qt.point(0, 34)); return all } }
        }
    }
    Repeater {
        model: root.pieces
        Rectangle {
            id: piece
            required property var modelData
            required property int index
            readonly property real from: modelData[0]
            readonly property real to: modelData[1]
            readonly property bool here: root.hot && root.pointed >= from && root.pointed < to
            x: from * root.width; width: Math.max(1, (to - from) * root.width - (to < 1 ? 2.5 : 0)); height: here ? 8 : root.hot ? 5 : 3.5; anchors.verticalCenter: parent.verticalCenter; radius: Math.min(height, width) / 2; color: "#42ffffff"
            Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            function share(value) { return Math.max(0, Math.min(1, (value - from) / Math.max(0.000001, to - from))) * width }
            Rectangle { width: piece.share(root.length > 0 ? (root.deck.place + root.deck.ahead) / root.length : 0); height: parent.height; radius: parent.radius; color: "#4cffffff" }
            Rectangle { width: piece.share(root.part); height: parent.height; radius: parent.radius; color: Ui.red }
        }
    }
    Repeater { model: root.length > 0 ? root.deck.ads : []; Rectangle { required property var modelData; anchors.verticalCenter: parent?.verticalCenter; x: root.width * modelData.start / root.length; width: Math.max(3, root.width * (modelData.end - modelData.start) / root.length); height: root.hot ? 5 : 3.5; radius: 2; color: "#f0c94a" } }
    Rectangle { visible: !root.slim; x: root.part * root.width - width / 2; anchors.verticalCenter: parent.verticalCenter; width: root.held ? 18 : root.hot ? 15 : 0; height: width; radius: width / 2; color: "white"; Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 1.4 } } }
    // The picture of that place.
    Item {
        id: peep
        readonly property var cut: root.hot && root.length > 0 ? Sums.still(root.deck.boards, root.at, root.length, 150) : null
        property var last: null
        onCutChanged: if (cut) last = cut
        readonly property real big: last ? 200 / last.wide : 1
        readonly property var chapter: root.chapters[Sums.chapterAt(root.chapters, root.at)] ?? null
        opacity: root.hot && root.length > 0 && !root.slim ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 130 } }
        width: 208; height: frame.visible ? frame.height + 48 : 46; x: Math.max(0, Math.min(root.width - width, (root.held ? root.drag : root.pointed) * root.width - width / 2)); y: -height - (root.heat.length ? 32 : 6)
        Rectangle {
            id: frame
            visible: !!peep.last; width: 208; height: peep.last ? Math.round(peep.last.tall * peep.big) + 8 : 0; radius: 12; color: "#f0100b0d"; border.color: "#40ffffff"
            Item { x: 4; y: 4; width: 200; height: parent.height - 8; clip: true
                Image { source: peep.last?.url ?? ""; x: -(peep.last?.x ?? 0) * peep.big; y: -(peep.last?.y ?? 0) * peep.big; width: (peep.last?.across ?? 0) * peep.big; height: implicitWidth > 0 ? implicitHeight * width / implicitWidth : 0; asynchronous: true; retainWhileLoading: true; smooth: true } }
        }
        Text { anchors.horizontalCenter: parent.horizontalCenter; y: (frame.visible ? frame.height : 0) + 5; width: Math.min(implicitWidth, 230); elide: Text.ElideRight; text: peep.chapter?.title ?? ""; color: "white"; font.pixelSize: 13; font.weight: Font.Medium; textFormat: Text.PlainText; style: Text.Outline; styleColor: "#80000000" }
        Text { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 2; text: Sums.clock(root.at); color: "white"; font.pixelSize: 13; style: Text.Outline; styleColor: "#80000000" }
    }
    HoverHandler { id: near; enabled: root.length > 0; margin: 4; cursorShape: Qt.PointingHandCursor; onPointChanged: if (hovered) root.pointed = Math.max(0, Math.min(1, point.position.x / Math.max(1, root.width))) }
    MouseArea {
        id: touch
        anchors.fill: parent; anchors.topMargin: -4; anchors.bottomMargin: -4; enabled: root.length > 0; preventStealing: true
        function part(x) { return Math.max(0, Math.min(1, x / width)) }
        onPressed: mouse => { root.way = null; root.drag = part(mouse.x) }
        onPositionChanged: mouse => { if (pressed) root.drag = part(mouse.x) }
        onReleased: { root.pointed = root.drag; root.waits = true; patience.restart(); root.deck.seek(root.drag * root.length) }
        onCanceled: root.waits = false
        onWheel: event => root.deck.step(event.angleDelta.y > 0 ? 5 : -5)
    }
}

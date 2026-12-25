import QtQuick
import "cut.mjs" as Sums
// The hands on a chosen layer, right on the picture: drag it, pull a corner to make it larger, turn it by the knob above.
// The middle of the frame and its edges hold it a little.
Item {
    id: root
    property var piece: null            // the CutPiece of the chosen layer
    property real k: 1                  // dots of the screen in one dot of the frame's own count
    property point pointed: Qt.point(-1, -1)
    property bool held: false
    readonly property bool busy: pointed.x >= 0 && !!under(pointed)
    readonly property var leaf: Cut.leaf
    readonly property bool on: !!piece && !!leaf && piece.here && !Cut.playing
    property real guideX: -1
    property real guideY: -1
    function under(at) { return "" }
    function holdOn() { Cut.rest(); held = true; Cut.begin() }
    function letGo() { held = false; guideX = -1; guideY = -1; Cut.end() }
    component Guide: Rectangle { color: Ui.high; opacity: 0.9; visible: root.held }
    Guide { visible: root.held && root.guideX >= 0; x: root.guideX * root.width - 0.5; width: 1; height: parent.height }
    Guide { visible: root.held && root.guideY >= 0; y: root.guideY * root.height - 0.5; height: 1; width: parent.width }
    // Any layer can be taken at once: the press chooses it, the movement carries it.
    MouseArea {
        id: grab
        anchors.fill: parent; enabled: root.busy || pressed; preventStealing: true; cursorShape: root.busy ? Qt.SizeAllCursor : Qt.ArrowCursor
        property point from
        property point was
        property bool moved: false
        onPressed: mouse => { const id = root.under(Qt.point(mouse.x, mouse.y)); if (!id) { mouse.accepted = false; return } if (Cut.pickedLayer !== id) Cut.pickLayer(id); from = Qt.point(mouse.x, mouse.y); was = Qt.point(Cut.leaf.x, Cut.leaf.y); moved = false }
        onPositionChanged: mouse => {
            if (!pressed || !Cut.leaf) return
            if (!moved) { if (Math.abs(mouse.x - from.x) + Math.abs(mouse.y - from.y) < 4) return; moved = true; root.holdOn() }
            let x = was.x + (mouse.x - from.x) / root.width, y = was.y + (mouse.y - from.y) / root.height
            const near = 7, half = root.piece ? Qt.size(root.piece.width * root.k / 2 / root.width, root.piece.height * root.k / 2 / root.height) : Qt.size(0, 0), a = Sums.snap(x, [0.5], near / root.width), b = Sums.snap(y, [0.5], near / root.height), free = mouse.modifiers & Qt.ControlModifier
            root.guideX = -1; root.guideY = -1
            if (!free && a.hit) { x = 0.5; root.guideX = 0.5 } else if (!free) for (const edge of [0.05, 0.95]) for (const side of [-1, 1]) if (Math.abs(x + side * half.width - edge) < near / root.width) { x = edge - side * half.width; root.guideX = edge }
            if (!free && b.hit) { y = 0.5; root.guideY = 0.5 } else if (!free) for (const edge of [0.05, 0.95]) for (const side of [-1, 1]) if (Math.abs(y + side * half.height - edge) < near / root.height) { y = edge - side * half.height; root.guideY = edge }
            Cut.tuneLayer({ x: Math.max(-0.3, Math.min(1.3, x)), y: Math.max(-0.3, Math.min(1.3, y)) }, true)
        }
        onReleased: if (moved) root.letGo()
        onCanceled: if (moved) root.letGo()
        onWheel: wheel => { if (!Cut.leaf) { wheel.accepted = false; return } Cut.begin(); Cut.tuneLayer({ size: Math.max(0.1, Math.min(6, Cut.leaf.size * Math.pow(1.0008, wheel.angleDelta.y))) }, true); Cut.typed() }
    }
    Item {
        id: box
        visible: root.on
        width: root.piece ? root.piece.width * root.k : 0; height: root.piece ? root.piece.height * root.k : 0
        x: root.leaf ? root.leaf.x * root.width - width / 2 : 0; y: root.leaf ? root.leaf.y * root.height - height / 2 : 0; rotation: root.leaf?.turn ?? 0
        Rectangle { anchors.fill: parent; anchors.margins: -4; radius: 8; color: "transparent"; border.width: 1.5; border.color: "white"; antialiasing: true }
        Rectangle { anchors.fill: parent; anchors.margins: -5; radius: 9; color: "transparent"; border.width: 1; border.color: "#60000000"; antialiasing: true }
        component Dot: Rectangle { id: dot; width: 14; height: 14; radius: 7; color: "white"; border.color: "#50000000"; scale: area.containsMouse || area.pressed ? 1.25 : 1; Behavior on scale { NumberAnimation { duration: 120 } }
            property alias area: area
            property int shape: Qt.SizeFDiagCursor
            signal pulled(real x, real y)
            signal taken(real x, real y)
            MouseArea { id: area; anchors.fill: parent; anchors.margins: -7; hoverEnabled: true; preventStealing: true; cursorShape: dot.shape
                onPressed: mouse => { root.holdOn(); const at = mapToItem(root, mouse.x, mouse.y); dot.taken(at.x, at.y) }
                onPositionChanged: mouse => { if (pressed) { const at = mapToItem(root, mouse.x, mouse.y); dot.pulled(at.x, at.y) } }
                onReleased: root.letGo()
                onCanceled: root.letGo() } }
        Repeater { model: 4
            Dot { id: corner; required property int index; property real far; property real size
                x: (index % 2 ? box.width + 4 : -4) - 7; y: (index > 1 ? box.height + 4 : -4) - 7; shape: index === 0 || index === 3 ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor
                function off(x, y) { return Math.max(6, Math.hypot(x - root.leaf.x * root.width, y - root.leaf.y * root.height)) }
                onTaken: (x, y) => { far = off(x, y); size = root.leaf.size }
                onPulled: (x, y) => Cut.tuneLayer({ size: Math.max(0.05, Math.min(8, size * off(x, y) / far)) }, true) } }
        Rectangle { x: box.width / 2 - 0.75; y: -30; width: 1.5; height: 26; color: "white" }
        Dot { x: box.width / 2 - 7; y: -42; shape: Qt.PointingHandCursor
            onPulled: (x, y) => { let turn = Math.atan2(y - root.leaf.y * root.height, x - root.leaf.x * root.width) * 180 / Math.PI + 90; if (turn > 180) turn -= 360; const hold = Math.round(turn / 45) * 45; Cut.tuneLayer({ turn: Math.abs(turn - hold) < 4 ? hold : Math.round(turn * 10) / 10 }, true) } }
    }
}

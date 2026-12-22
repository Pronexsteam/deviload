import QtQuick
// The sound of a piece on the line. Only the part in sight is drawn, however long the piece is.
Item {
    id: root
    property var sound: null         // what the helper heard: { file, bins, rows }
    property real from: 0            // the second of the file at the left edge
    property real rate: 1
    property real gain: 1
    property bool rise: false
    property bool fall: false
    property real low: 0             // where the piece stands on the line
    property real near: 0
    property real far: 0
    property real zoom: 1
    property color ink: Ui.red
    readonly property real a: Math.max(0, near - low)
    readonly property real b: Math.min(width, far - low)
    readonly property real fade: Math.min(0.5 * zoom, width / 4)
    Image { id: sheet; visible: false; source: root.sound?.file ? System.address(root.sound.file) : ""; smooth: false }
    ShaderEffect {
        visible: sheet.status === Image.Ready && root.b > root.a && root.gain > 0
        x: root.a; width: Math.max(1, root.b - root.a); height: root.height
        property var src: sheet
        property real from: (root.from + root.a / root.zoom * root.rate) * 100
        property real to: (root.from + root.b / root.zoom * root.rate) * 100
        property real bins: root.sound?.bins || 1
        property real rows: root.sound?.rows || 1
        property real gain: root.gain
        property size box: Qt.size(width, height)
        property real rise: root.rise && root.a === 0 ? root.fade : 0
        property real fall: root.fall && root.b === root.width ? root.fade : 0
        property color ink: root.ink
        fragmentShader: "/shaders/wave.frag.qsb"
    }
}

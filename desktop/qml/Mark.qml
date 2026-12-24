import QtQuick
// The sign of Deviload. play(): the dot falls, cuts the stem of the letter, opens its bowl and gives one beat.
ShaderEffect {
    id: root
    property real side: 48
    property real way: 1          // 0 the leaf is whole, 1 the letter stands
    property real beat: 0
    property color leaf: Ui.light ? "#1b181d" : "#fffaf4"
    property color seed: "#ff4058"
    readonly property bool busy: birth.running
    property int lasts: 620       // how long the birth takes, without the beat after it
    function spring(u) { return u >= 1 ? 1 : u > 0 ? 1 - Math.exp(-5.2 * u) * Math.cos(8.5 * u) * (1 - u * u * u) : 0 }
    readonly property real fall: Math.pow(Math.min(1, way / 0.36), 2.2)
    readonly property real late: Math.max(0, (way - 0.36) / 0.64)
    property vector4d cut: way >= 1 ? Qt.vector4d(1, 0, 0, 1) : late > 0 ? Qt.vector4d(spring(late), 0, Math.max(0, 1 - spring(late * 1.3)), Math.min(1.1, spring(late))) : Qt.vector4d(-0.2, 0.8 * (1 - fall), 1, 0)
    width: side; height: side; blending: true; fragmentShader: "qrc:/shaders/mark.frag.qsb"
    function play() { birth.restart() }
    SequentialAnimation {
        id: birth
        NumberAnimation { target: root; property: "way"; from: 0; to: 1; duration: root.lasts }
        NumberAnimation { target: root; property: "beat"; from: 0; to: 1; duration: 90; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "beat"; to: 0; duration: 300; easing.type: Easing.OutCubic }
    }
}

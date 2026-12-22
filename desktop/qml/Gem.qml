import QtQuick
// The stone of the buttons. It follows its owner's pointer and answers its owner's press by itself.
ShaderEffect {
    id: root
    property HoverHandler hand: null
    property TapHandler press: null
    property bool main: false        // a coloured stone
    property bool lit: hand?.hovered ?? false
    property bool chosen: false      // tinted, for things that are switched on
    property real body: 1            // how much of the clear stone is seen at rest
    property real radius: height / 2
    property size box: Qt.size(width, height)
    property point spot: Qt.point(width / 2, height / 2)
    property point from: spot
    property real wave: 1
    property real glow: lit ? 1 : 0
    property real fill: main ? 1 : 0
    property real on: chosen ? 1 : 0
    property real light: Ui.light ? 1 : 0
    property color high: Ui.high
    property color deep: Ui.deep
    property color accent: Ui.red
    property color ink: Ui.ink
    Behavior on glow { NumberAnimation { duration: 190 } }
    Behavior on fill { NumberAnimation { duration: 240 } }
    Behavior on on { NumberAnimation { duration: 240 } }
    function ring(at) { from = at; splash.restart() }
    NumberAnimation { id: splash; target: root; property: "wave"; from: 0; to: 1; duration: 620; easing.type: Easing.OutCubic }
    Connections { target: root.hand; function onPointChanged() { if (root.hand.hovered) root.spot = root.hand.point.position } }
    Connections { target: root.press; function onPressedChanged() { if (root.press.pressed) root.ring(root.press.point.pressPosition) } }
    visible: body > 0 || glow > 0 || fill > 0 || on > 0 || wave < 1
    fragmentShader: "/shaders/gem.frag.qsb"
}

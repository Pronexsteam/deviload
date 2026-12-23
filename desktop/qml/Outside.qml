import QtQuick
// The music out of its window: the theme's world behind the desktop's icons, waves of the bass and the words.
Item {
    id: root
    property var stage
    property real awake: 1            // 0 the usual desktop, 1 the world
    property real flash: 0
    property vector4d ages: Qt.vector4d(-1, -1, -1, -1)
    property vector4d powers: Qt.vector4d(0, 0, 0, 0)
    property string line: ""
    property real said: 0             // how much of the line has been sung
    property real lineShown: 1
    readonly property real side: height * 0.5
    readonly property point sun: Qt.point(width * 0.5, height * 0.42)
    Sky { anchors.fill: parent; stage: root.stage; opacity: root.awake; around: true; sun: root.sun; eye: root.side / 2 }
    Halo { width: root.side * 2.3; height: width; x: root.sun.x - width / 2; y: root.sun.y - height / 2; stage: root.stage; opacity: root.awake; scale: 0.72 + 0.28 * root.awake + root.stage.beat * 0.025 + root.flash * 0.05 }
    ShaderEffect {
        anchors.fill: parent; opacity: root.awake
        property vector4d ages: root.ages
        property vector4d powers: root.powers
        property size box: Qt.size(width, height)
        property point sun: root.sun
        property real beat: root.stage.beat
        property real flash: root.flash
        property real pad: 0
        property color accent: Ui.red
        property color high: Ui.high
        fragmentShader: "/shaders/outside.frag.qsb"
    }
    Item {
        anchors.horizontalCenter: parent.horizontalCenter; y: root.height * 0.79; width: dim.width; height: dim.height; opacity: root.lineShown * root.awake
        transform: Translate { y: (1 - root.lineShown) * 18 }
        Text { id: dim; text: root.line; color: "white"; opacity: 0.32; font.pixelSize: root.height * 0.058; font.weight: Font.DemiBold }
        Item { clip: true; width: parent.width * root.said; height: parent.height; Text { text: root.line; color: "white"; font: dim.font; style: Text.Outline; styleColor: Ui.glow(0.35) } }
    }
}

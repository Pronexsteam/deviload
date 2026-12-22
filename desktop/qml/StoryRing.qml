import QtQuick
// A round cover that opens the stories of a stretch of time.
Item {
    id: root
    property int days: 7
    property url picture
    property string label
    readonly property string key: days + ":" + new Date().toDateString()
    readonly property bool seen: Ui.storySeen.includes(key)
    property real side: 60
    width: side; height: side + (label ? 24 : 0)
    scale: tap.pressed ? 0.92 : hover.hovered ? 1.05 : 1; Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    Accessible.role: Accessible.Button; Accessible.name: qsTr("Сторис: ") + (label || qsTr("неделя"))
    ShaderEffect {
        width: root.side; height: root.side
        property real turn: hover.hovered ? 1 : 0; Behavior on turn { NumberAnimation { duration: 900; easing.type: Easing.OutCubic } }
        property real seen: root.seen ? 1 : 0
        property real side: root.side
        property color a: Ui.red
        property color b: Ui.high.hslLightness > 0.8 ? "#ffb03a" : Qt.hsla((Ui.red.hslHue + 0.11) % 1, 1, 0.62, 1)
        fragmentShader: "/shaders/ring.frag.qsb"
    }
    Cover { x: 6; y: 6; width: root.side - 12; height: width; radius: width / 2; rim: 0; picture: root.picture }
    Text { visible: !!root.label; y: root.side + 6; width: root.side; horizontalAlignment: Text.AlignHCenter; text: root.label; color: Ui.ink; font.pixelSize: 12 }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    MouseArea { id: tap; anchors.fill: parent; onClicked: Ui.tell(root.days) }
}

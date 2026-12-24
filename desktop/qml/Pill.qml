import QtQuick
Item {
    id: root
    property string name
    required property string label
    property bool main: false
    signal clicked()
    implicitWidth: row.width + (name ? 30 : 32) + (tall ? 16 : 0); implicitHeight: 40
    readonly property bool tall: height > 44         // one of the upper row
    // A new word on the button moves its edge, not jumps it.
    property bool ready: false
    Component.onCompleted: Qt.callLater(() => { root.ready = true })
    Behavior on implicitWidth { enabled: root.ready; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    opacity: enabled || Ui.covered ? 1 : 0.45
    readonly property bool down: tap.pressed
    onDownChanged: { spring.duration = down ? 70 : 300; spring.easing.type = down ? Easing.OutQuad : Easing.OutBack; size = down ? 0.955 : 1 }
    property real size: 1; Behavior on size { NumberAnimation { id: spring; easing.overshoot: 2 } }
    scale: size
    Accessible.role: Accessible.Button; Accessible.name: label; Accessible.onPressAction: clicked()
    Gem { anchors.fill: parent; main: root.main; radius: root.height / 2; hand: hover; press: tap }
    Row {
        id: row
        anchors.centerIn: parent; spacing: 8
        Icon { visible: root.name; stir: hover.hovered; name: root.name || "play"; ink: root.main ? "on" : "ink"; side: root.tall ? 22 : 18; anchors.verticalCenter: parent.verticalCenter; }
        Text { text: root.label; color: root.main ? Ui.overKey : Ui.ink; font.pixelSize: root.tall ? 16 : 14; font.weight: Font.Medium; textFormat: Text.PlainText; Behavior on color { ColorAnimation { duration: 200 } } }
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: root.clicked() }
}

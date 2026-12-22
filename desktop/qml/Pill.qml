import QtQuick
import QtQuick.Effects
Item {
    id: root
    property string name
    required property string label
    property bool main: false
    signal clicked()
    implicitWidth: row.width + 34; implicitHeight: 43
    // A new word on the button moves its edge, not jumps it.
    property bool ready: false
    Component.onCompleted: Qt.callLater(() => { root.ready = true })
    Behavior on implicitWidth { enabled: root.ready; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    opacity: enabled || Ui.covered ? 1 : 0.45
    scale: tap.pressed ? 0.965 : 1
    Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
    Accessible.role: Accessible.Button; Accessible.name: label; Accessible.onPressAction: clicked()
    RectangularShadow { visible: root.main; anchors.fill: parent; radius: height / 2; color: "black"; blur: 16; offset.y: 4; opacity: Ui.light ? 0.16 : hover.hovered ? 0.42 : 0.30; Behavior on opacity { NumberAnimation { duration: 200 } } }
    Gem { anchors.fill: parent; main: root.main; hand: hover; press: tap }
    Row {
        id: row
        anchors.centerIn: parent; spacing: 9
        Icon { visible: root.name; stir: hover.hovered; name: root.name || "play"; ink: root.main ? "on" : "ink"; side: 18; anchors.verticalCenter: parent.verticalCenter; }
        Text { text: root.label; color: root.main ? Ui.overRed : Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold; textFormat: Text.PlainText; Behavior on color { ColorAnimation { duration: 200 } } }
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: root.clicked() }
}

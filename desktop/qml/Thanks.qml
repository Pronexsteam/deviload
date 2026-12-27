import QtQuick
import "thanks.mjs" as Data
// A line that thanks those who support Deviload, by name, and the way to join them.
Item {
    id: root
    property bool bare: false          // on a card of the settings the card itself is the pane
    height: Math.max(56, names.height + 22)
    Gem { visible: !root.bare; anchors.fill: parent; body: 0.7 }
    Rectangle { id: sign; x: root.bare ? 12 : 8; anchors.verticalCenter: parent.verticalCenter; width: 40; height: 40; radius: root.bare ? 12 : 8; color: Ui.wash(0.08); Icon { anchors.centerIn: parent; name: "loved"; ink: "red"; side: 21; stir: over.hovered } }
    Text { id: said; x: sign.x + 54; anchors.verticalCenter: parent.verticalCenter; text: qsTr("Спасибо за поддержку"); color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText }
    Flow {
        id: names
        x: said.x + said.width + 16; width: join.x - x - 12; anchors.verticalCenter: parent.verticalCenter; spacing: 6
        Repeater { model: Data.THANKS
            Rectangle {
                required property string modelData
                width: Math.min(names.width, who.implicitWidth + 24); height: 30; radius: 15; color: Ui.wash(0.08)
                Text { id: who; x: 12; width: parent.width - 24; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: parent.modelData; color: Ui.ink; font.pixelSize: 13; font.weight: Font.Medium; textFormat: Text.PlainText }
            } }
    }
    Pill { id: join; anchors.right: parent.right; anchors.rightMargin: root.bare ? 18 : 11; anchors.verticalCenter: parent.verticalCenter; implicitHeight: 34; label: qsTr("Поддержать"); onClicked: Qt.openUrlExternally("https://ko-fi.com/pronexsteam") }
    HoverHandler { id: over }
}

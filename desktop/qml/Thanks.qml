import QtQuick
import "thanks.mjs" as Data
// A line that thanks those who support Deviload, by name, and the way to join them. The names are what is seen first.
Item {
    id: root
    property bool bare: false          // on a card of the settings the card itself is the pane
    height: Math.max(bare ? 56 : 60, names.height + 28)
    Gem { visible: !root.bare; anchors.fill: parent; body: 0.7 }
    Rectangle { visible: !root.bare; anchors.fill: parent; radius: 12; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Qt.rgba(Ui.red.r, Ui.red.g, Ui.red.b, Ui.light ? 0.16 : 0.26) } GradientStop { position: 0.7; color: Qt.rgba(Ui.red.r, Ui.red.g, Ui.red.b, 0) } } }
    Rectangle { id: sign; x: root.bare ? 12 : 10; anchors.verticalCenter: parent.verticalCenter; width: 40; height: 40; radius: root.bare ? 12 : 8; color: Ui.red; Icon { anchors.centerIn: parent; name: "loved"; ink: "on"; side: 21; stir: over.hovered } }
    Text { id: said; x: sign.x + sign.width + 14; anchors.verticalCenter: parent.verticalCenter; text: qsTr("Спасибо за поддержку"); color: Ui.ink; font.pixelSize: root.bare ? 14 : 15; font.weight: Font.DemiBold; textFormat: Text.PlainText }
    Flow {
        id: names
        x: said.x + said.width + 16; width: join.x - x - 12; anchors.verticalCenter: parent.verticalCenter; spacing: 8
        Repeater { model: Data.THANKS
            Rectangle {
                required property string modelData
                width: Math.min(names.width, who.implicitWidth + 28); height: root.bare ? 30 : 32; radius: height / 2; color: Ui.key
                Text { id: who; x: 14; width: parent.width - 28; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: parent.modelData; color: Ui.overKey; font.pixelSize: 14; font.weight: Font.DemiBold; textFormat: Text.PlainText }
            } }
    }
    Pill { id: join; anchors.right: parent.right; anchors.rightMargin: root.bare ? 18 : 13; anchors.verticalCenter: parent.verticalCenter; implicitHeight: 34; label: qsTr("Поддержать"); onClicked: Qt.openUrlExternally("https://ko-fi.com/pronexsteam") }
    HoverHandler { id: over }
}

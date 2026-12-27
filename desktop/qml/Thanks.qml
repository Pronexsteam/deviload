import QtQuick
import "thanks.mjs" as Data
// A thin line that thanks those who support Deviload, by name, and the way to join them. It is there to be seen, not to be in the way.
Item {
    id: root
    property bool bare: false          // on a card of the settings it stands like the other rows
    height: Math.max(bare ? 56 : 24, names.height + (bare ? 28 : 0))
    Icon { id: sign; x: root.bare ? 22 : 2; anchors.verticalCenter: parent.verticalCenter; name: "loved"; ink: "red"; side: 16; stir: over.hovered }
    Text { id: said; x: sign.x + 24; anchors.verticalCenter: parent.verticalCenter; text: qsTr("Спасибо за поддержку"); color: Ui.soft; font.pixelSize: 13; textFormat: Text.PlainText }
    Flow {
        id: names
        x: said.x + said.width + 12; width: join.x - x - 12; anchors.verticalCenter: parent.verticalCenter; spacing: 12
        Repeater { model: Data.THANKS
            Text { required property string modelData; width: Math.min(names.width, implicitWidth); elide: Text.ElideRight; text: modelData; color: Ui.ink; font.pixelSize: 13; font.weight: Font.DemiBold; textFormat: Text.PlainText } }
    }
    Text {
        id: join
        anchors.right: parent.right; anchors.rightMargin: root.bare ? 22 : 2; anchors.verticalCenter: parent.verticalCenter
        text: qsTr("Поддержать"); color: press.containsMouse || activeFocus ? Ui.ink : Ui.soft; font.pixelSize: 13; font.weight: Font.Medium; textFormat: Text.PlainText
        activeFocusOnTab: true; Accessible.role: Accessible.Button; Accessible.name: text; Accessible.onPressAction: open()
        function open() { Qt.openUrlExternally("https://ko-fi.com/pronexsteam") }
        Keys.onReturnPressed: open(); Keys.onSpacePressed: open()
        MouseArea { id: press; anchors.fill: parent; anchors.margins: -8; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: join.open() }
    }
    HoverHandler { id: over }
}

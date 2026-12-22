import QtQuick
import QtQuick.Controls.Basic
// A panel at the right edge: a name, a way to close it, and a column of things.
Item {
    id: root
    required property Item behind
    property string title
    property alias tools: tools.data
    default property alias rows: column.data
    Glass { anchors.fill: parent; behind: root.behind; mover: root.parent; radius: 26; dark: 0.8 }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: event => event.accepted = true }
    Text { x: 20; y: 18; text: root.title; color: Ui.ink; font.pixelSize: 18; font.weight: Font.Bold }
    Row { anchors.right: parent.right; anchors.rightMargin: 12; y: 12
        Row { id: tools }
        Press { name: "close"; tip: qsTr("Закрыть"); onClicked: Ui.side = "" } }
    Flickable {
        x: 0; y: 56; width: parent.width; height: parent.height - 66; contentHeight: column.height + 14; clip: true; boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: Scroll {}
        Column { id: column; x: 16; width: parent.width - 32; spacing: 12 }
    }
    component Head: Text { color: Ui.soft; font.pixelSize: 12; font.weight: Font.Bold; topPadding: 6 }
    component Tile: Item {
        id: tile
        property string name
        property string note
        property bool on: false
        signal clicked()
        height: 58; scale: tap.pressed ? 0.975 : 1; Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Accessible.role: Accessible.RadioButton; Accessible.name: name; Accessible.checked: on; Accessible.onPressAction: clicked()
        Gem { anchors.fill: parent; radius: 17; body: 0.7; chosen: tile.on; hand: over; press: tap }
        Rectangle { anchors.fill: parent; radius: 17; color: "transparent"; border.width: 1.5; border.color: Ui.red; opacity: tile.on ? 0.9 : 0; Behavior on opacity { NumberAnimation { duration: 200 } } }
        Column { x: 13; width: parent.width - 20; anchors.verticalCenter: parent.verticalCenter; spacing: 1
            Text { width: parent.width; elide: Text.ElideRight; text: tile.name; color: tile.on ? Ui.red : Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold; textFormat: Text.PlainText }
            Text { visible: !!tile.note; width: parent.width; elide: Text.ElideRight; text: tile.note; color: Ui.soft; font.pixelSize: 12; textFormat: Text.PlainText } }
        HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: tap; onTapped: tile.clicked() }
    }
    component Turn: Item {
        id: turn
        property string name
        property string note
        property bool on: false
        signal flipped()
        width: parent?.width ?? 0; height: Math.max(52, said.height + 16)
        Accessible.role: Accessible.CheckBox; Accessible.name: name; Accessible.checked: on; Accessible.onPressAction: flipped()
        Gem { anchors.fill: parent; radius: 17; body: 0.5; hand: hand; press: press }
        Column { id: said; x: 13; width: parent.width - 80; anchors.verticalCenter: parent.verticalCenter; spacing: 1
            Text { text: turn.name; color: Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold }
            Text { visible: !!turn.note; width: parent.width; wrapMode: Text.Wrap; text: turn.note; color: Ui.soft; font.pixelSize: 12 } }
        Item { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; width: 46; height: 26
            Rectangle { visible: !turn.on; anchors.fill: parent; radius: 13; color: Ui.wash(Ui.light ? 0.3 : 0.06) }
            Gem { anchors.fill: parent; main: turn.on; body: 1.4; radius: 13 }
            Rectangle { y: 3; x: turn.on ? 43 - width : 3; width: press.pressed ? 26 : 20; height: 20; radius: 10; color: "white"; Behavior on x { SpringAnimation { spring: 4.6; damping: 0.38 } } Behavior on width { NumberAnimation { duration: 120 } } } }
        HoverHandler { id: hand; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: press; onTapped: turn.flipped() }
    }
}

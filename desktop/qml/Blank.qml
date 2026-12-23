import QtQuick
// A place with nothing in it yet: what will be here, and what to press for it.
Column {
    id: root
    property string name: "note"
    property string title
    property string note
    default property alias deeds: row.data
    width: 460; spacing: 8
    Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 64; height: 64; radius: 18; color: Ui.wash(0.07); Icon { anchors.centerIn: parent; name: root.name; ink: "ink"; side: 28 } }
    Item { width: 1; height: 8 }
    Text { visible: !!text; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: root.title; color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold; textFormat: Text.PlainText }
    Text { visible: !!text; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; lineHeight: 1.25; text: root.note; color: root.title ? Ui.soft : Ui.ink; font.pixelSize: 14; textFormat: Text.PlainText }
    Row { id: row; anchors.horizontalCenter: parent.horizontalCenter; topPadding: 12; spacing: 10 }
}

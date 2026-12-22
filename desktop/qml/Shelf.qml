import QtQuick
// One named row of cards that scrolls sideways.
Column {
    id: root
    required property var section
    readonly property var items: section.items
    spacing: 14
    // Qt draws what lies outside the window too: a shelf out of sight is not drawn, and gets its covers when it comes near.
    property Flickable port: null
    property real above: 0
    readonly property bool near: !port || above + y + height > port.contentY - 200 && above + y < port.contentY + port.height + 200
    property bool met: near
    onNearChanged: if (near) met = true
    opacity: near ? 1 : 0
    Item {
        width: parent.width; height: 28
        Text { text: root.section.title; color: Ui.ink; font.pixelSize: 20; font.weight: Font.Bold; width: parent.width - 180; elide: Text.ElideRight; textFormat: Text.PlainText }
        Row {
            anchors.right: parent.right; spacing: 4
            Text {
                visible: !!root.section.more; text: qsTr("Все"); color: all.hovered ? Ui.ink : Ui.soft; font.pixelSize: 13; height: 34; width: 44; verticalAlignment: Text.AlignVCenter
                HoverHandler { id: all; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: Ui.open("list", { kind: "browse", value: root.section.more.id, params: root.section.more.params, title: root.section.title }) }
            }
            Press { name: "left"; tip: qsTr("Назад"); opacity: row.atXBeginning ? 0.35 : 1; onClicked: slide(-1) }
            Press { name: "right"; tip: qsTr("Дальше"); opacity: row.atXEnd ? 0.35 : 1; onClicked: slide(1) }
        }
    }
    function slide(way) {
        glide.stop(); glide.from = row.contentX
        glide.to = Math.max(0, Math.min(row.contentWidth - row.width, row.contentX + way * Math.floor(row.width / 184) * 184)); glide.start()
    }
    NumberAnimation { id: glide; target: row; property: "contentX"; duration: 420; easing.type: Easing.OutCubic }
    ListView {
        id: row
        width: parent.width; height: root.items[0]?.kind === "category" ? 50 : 222
        orientation: ListView.Horizontal; spacing: 20; clip: true; model: root.met ? root.items : []; boundsBehavior: Flickable.StopAtBounds
        delegate: Loader {
            id: place
            required property var modelData
            required property int index
            sourceComponent: modelData.kind === "category" ? mood : card
            Component { id: card; Card { item: place.modelData; onChosen: item.kind === "song" ? Music.play(root.items, Music.songsOf(root.items).findIndex(one => one.id === item.id)) : Ui.go(item) } }
            Component { id: mood; Pill { label: place.modelData.title; onClicked: Ui.go(place.modelData) } }
        }
    }
}

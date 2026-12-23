import QtQuick
import "halls.mjs" as Sums
// A row of cards of one size that scrolls sideways: whole cards from the first line of the page to the last. Only the cards
// that are seen exist; each of them reads its size from the row it lies in.
Column {
    id: root
    property string title
    property string more              // the word for all of them, when there is such a page
    property var items: []
    property real want: 236           // about how wide a card is
    property real under: 48           // what is written under the picture
    property real tall: Math.round(fit.side * 9 / 16) + under
    property alias delegate: row.delegate
    property alias head: beside.data  // what stands beside the name
    signal all()
    readonly property var fit: Sums.frames(width, want)
    readonly property real side: fit.side
    onFitChanged: Qt.callLater(() => row.positionViewAtBeginning())
    visible: items.length > 0
    spacing: 14
    Item {
        width: parent.width; height: 28
        Text { id: name; anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, parent.width - keys.width - 20); elide: Text.ElideRight; text: root.title; color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold; textFormat: Text.PlainText }
        Row { id: beside; x: name.width + 16; anchors.verticalCenter: parent.verticalCenter; spacing: 8 }
        Row {
            id: keys
            // The arrow itself, not the room round it, ends on the line of the page.
            anchors.right: parent.right; anchors.rightMargin: arrows ? -10 : 0; anchors.verticalCenter: parent.verticalCenter; spacing: 4
            readonly property bool arrows: root.items.length > root.fit.many
            Text { visible: !!root.more; height: 34; rightPadding: keys.arrows ? 10 : 0; verticalAlignment: Text.AlignVCenter; text: root.more; color: every.hovered ? Ui.ink : Ui.soft; font.pixelSize: 13
                Accessible.role: Accessible.Button; Accessible.name: text; Accessible.onPressAction: root.all()
                HoverHandler { id: every; cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: root.all() } }
            Press { visible: keys.arrows; name: "left"; tip: qsTr("Назад"); opacity: row.atXBeginning ? 0.35 : 1; onClicked: root.slide(-1) }
            Press { visible: keys.arrows; name: "right"; tip: qsTr("Дальше"); opacity: row.atXEnd ? 0.35 : 1; onClicked: root.slide(1) }
        }
    }
    function slide(way) { glide.stop(); glide.from = row.contentX; glide.to = Math.max(0, Math.min(row.contentWidth - row.width, row.contentX + way * fit.many * (fit.side + fit.gap))); glide.start() }
    NumberAnimation { id: glide; target: row; property: "contentX"; duration: 300; easing.type: Easing.OutCubic }
    ListView { id: row; readonly property real side: root.fit.side; width: parent.width; height: root.tall; orientation: ListView.Horizontal; spacing: root.fit.gap; clip: true; boundsBehavior: Flickable.StopAtBounds; cacheBuffer: 0; model: root.visible ? root.items : [] }
}

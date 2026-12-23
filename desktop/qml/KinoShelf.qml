import QtQuick
import "halls.mjs" as Halls
// A row of the storefront that scrolls sideways: films, channels, or one's own files. Whole cards from the first line of the
// page to the last. A card is built on its own time, so a row that comes into sight does not stop the picture.
Column {
    id: root
    required property var view
    property string title
    property string note
    property var items: []
    property bool people: false
    property bool files: false
    signal all()
    readonly property var fit: Halls.frames(width, people ? 104 : 236, 16, people ? 4 : 2)
    readonly property bool more: items.length > fit.many
    onFitChanged: Qt.callLater(() => row.positionViewAtBeginning())
    spacing: 14
    Item {
        width: parent.width; height: 28
        Text { anchors.verticalCenter: parent.verticalCenter; text: root.title; color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold; width: parent.width - 220; elide: Text.ElideRight; textFormat: Text.PlainText }
        Row { anchors.right: parent.right; anchors.rightMargin: root.more ? -10 : 0; anchors.verticalCenter: parent.verticalCenter; spacing: 4
            Text { visible: !!root.note; text: root.note; color: every.hovered ? Ui.ink : Ui.soft; font.pixelSize: 13; height: 34; rightPadding: root.more ? 10 : 0; verticalAlignment: Text.AlignVCenter; Accessible.role: Accessible.Button; Accessible.name: text; Accessible.onPressAction: root.all(); HoverHandler { id: every; cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: root.all() } }
            Press { visible: root.more; name: "left"; tip: qsTr("Назад"); opacity: row.atXBeginning ? 0.35 : 1; onClicked: root.slide(-1) }
            Press { visible: root.more; name: "right"; tip: qsTr("Дальше"); opacity: row.atXEnd ? 0.35 : 1; onClicked: root.slide(1) } }
    }
    function slide(way) { glide.stop(); glide.from = row.contentX; glide.to = Math.max(0, Math.min(row.contentWidth - row.width, row.contentX + way * fit.many * (fit.side + fit.gap))); glide.start() }
    NumberAnimation { id: glide; target: row; property: "contentX"; duration: 333; easing.type: Easing.OutCubic }
    ListView {
        id: row
        width: parent.width; height: root.people ? root.fit.side + 30 : Math.round(root.fit.side * 9 / 16) + (root.files ? 48 : 92); orientation: ListView.Horizontal; spacing: root.fit.gap; clip: true; boundsBehavior: Flickable.StopAtBounds; model: root.items; cacheBuffer: 0
        delegate: Loader {
            id: place
            required property var modelData
            asynchronous: true
            width: root.fit.side; height: row.height; sourceComponent: root.people ? person : root.files ? file : film
            opacity: status === Loader.Ready ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 120 } }
            Component { id: film; KinoCard { item: place.modelData; view: root.view; wide: width } }
            Component { id: file; Still { side: place.width; picture: Vault.face(place.modelData); title: place.modelData.title; note: place.modelData.channel || Halls.size(place.modelData.bytes); badge: place.modelData.duration > 0 ? Halls.clock(place.modelData.duration) : ""; deed: "play"; onChosen: Vault.start(place.modelData.key) } }
            Component { id: person; Item { id: who
                Cover { x: 8; width: parent.width - 16; height: width; radius: width / 2; picture: place.modelData.image; rim: 0 }
                Rectangle { x: 8; width: parent.width - 16; height: width; radius: width / 2; color: "black"; opacity: hit.pressed ? 0.3 : here.hovered ? 0.16 : 0; Behavior on opacity { NumberAnimation { duration: 110 } } }
                Text { y: parent.height - 18; width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: place.modelData.title; color: Ui.ink; font.pixelSize: 12; font.weight: Font.Medium; textFormat: Text.PlainText }
                HoverHandler { id: here; cursorShape: Qt.PointingHandCursor } TapHandler { id: hit; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: Kino.visit(place.modelData) } TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => Kino.menu(place.modelData, who.mapToItem(null, point.position)) } } }
        }
    }
}

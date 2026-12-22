import QtQuick
// A row of the storefront that scrolls sideways: films, channels, or one's own files.
Column {
    id: root
    required property var view
    property string title
    property string note
    property var items: []
    property bool people: false
    property bool files: false
    signal all()
    spacing: 12
    Item {
        width: parent.width - 18; height: 28
        Text { text: root.title; color: Ui.ink; font.pixelSize: 21; font.weight: Font.Bold; width: parent.width - 220; elide: Text.ElideRight }
        Row { anchors.right: parent.right; spacing: 4
            Text { visible: !!root.note; text: root.note; color: every.hovered ? Ui.ink : Ui.soft; font.pixelSize: 13; height: 34; rightPadding: 10; verticalAlignment: Text.AlignVCenter; HoverHandler { id: every; cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: root.all() } }
            Press { visible: row.contentWidth > row.width; name: "left"; opacity: row.atXBeginning ? 0.35 : 1; onClicked: root.slide(-1) }
            Press { visible: row.contentWidth > row.width; name: "right"; opacity: row.atXEnd ? 0.35 : 1; onClicked: root.slide(1) } }
    }
    readonly property real cell: people ? 116 : 262
    function slide(way) { glide.stop(); glide.from = row.contentX; glide.to = Math.max(0, Math.min(row.contentWidth - row.width, row.contentX + way * Math.max(1, Math.floor(row.width / cell)) * cell)); glide.start() }
    NumberAnimation { id: glide; target: row; property: "contentX"; duration: 440; easing.type: Easing.OutCubic }
    ListView {
        id: row
        // The cards lean out of the row a little; there is room for it.
        x: -8; width: parent.width; height: root.people ? 128 : Math.round((root.cell - 18) * 9 / 16) + (root.files ? 40 : 98); leftMargin: 8; topMargin: 6; orientation: ListView.Horizontal; clip: true; boundsBehavior: Flickable.StopAtBounds; model: root.items; cacheBuffer: 300
        delegate: Loader {
            id: place
            required property var modelData
            width: root.cell; height: row.height; sourceComponent: root.people ? person : root.files ? file : film
            Component { id: film; KinoCard { item: place.modelData; view: root.view } }
            Component { id: file; Item { id: own
                Cover { id: art; width: parent.width - 18; height: width * 9 / 16; radius: 18; picture: Vault.face(place.modelData); rim: over.hovered ? 1 : 0.35; scale: over.hovered ? 1.03 : 1; Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } } }
                Text { y: art.height + 10; width: art.width; elide: Text.ElideRight; text: place.modelData.title; color: Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold; textFormat: Text.PlainText }
                HoverHandler { id: over; cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: Vault.start(place.modelData.key) } } }
            Component { id: person; Item {
                Cover { x: 14; width: 78; height: 78; radius: 39; picture: place.modelData.image; rim: 0.6; scale: here.hovered ? 1.07 : 1; Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutBack } } }
                Text { y: 88; width: 106; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: place.modelData.title; color: Ui.ink; font.pixelSize: 12; font.weight: Font.DemiBold; textFormat: Text.PlainText }
                HoverHandler { id: here; cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: Kino.visit(place.modelData) } TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => Kino.menu(place.modelData, parent.mapToItem(null, point.position)) } } }
        }
    }
}

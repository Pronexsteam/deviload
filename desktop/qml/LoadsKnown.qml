import QtQuick
// Channels followed in the cinema: what they put out can come down by itself. A press puts the channel into the slot.
Item {
    id: root
    property bool active: false
    property bool empty: false
    // First the channels one subscribed to there, then those whose films were watched or are on the storefront now.
    readonly property var known: { const had = new Set(Loads.watched.map(one => (one.title || "").toLowerCase())); return Kino.subs.concat(Kino.around).filter(one => one.id && one.image && !had.has((one.title || "").toLowerCase())).slice(0, 24) }
    height: active ? inner.height : 1
    Loader { id: inner; width: parent.width; active: root.active; sourceComponent: Column {
        spacing: 24
        Blank { visible: root.empty; anchors.horizontalCenter: parent.horizontalCenter; topPadding: 60; bottomPadding: 30; name: "s-bell-0"; note: qsTr("Вставьте ссылку на канал или плейлист и нажмите «Следить за новым». Новые видео скачаются сами"); Pill { main: true; name: "link"; label: qsTr("Вставить ссылку"); onClicked: { Loads.want("follow"); Loads.page = "new" } } }
        Strip { width: parent.width; title: qsTr("Каналы из DevilCinema"); items: root.known; want: 160; under: 40; tall: 132
            delegate: Item { id: one; required property var modelData; width: ListView.view.side; height: 132
                Accessible.role: Accessible.Button; Accessible.name: modelData.title; Accessible.onPressAction: pick()
                function pick() { Loads.want("follow"); Loads.page = "new"; Loads.text = "https://www.youtube.com/channel/" + modelData.id }
                Gem { anchors.fill: parent; radius: 14; body: 0.7; hand: over; press: tap }
                Cover { x: (parent.width - 64) / 2; y: 16; width: 64; height: 64; radius: 32; rim: 0; picture: one.modelData.image }
                Text { x: 10; y: 92; width: parent.width - 20; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: one.modelData.title; color: Ui.ink; font.pixelSize: 13; font.weight: Font.Medium; textFormat: Text.PlainText }
                HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: one.pick() } } }
    } }
}

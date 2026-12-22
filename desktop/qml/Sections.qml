import QtQuick
// The programs in this window, each on its own; the title bar is where one goes from one to another.
Item {
    id: root
    readonly property var all: [["music", "note", "Devil", "Music"], ["cinema", "tv", "Devil", "Cinema"], ["loads", "load", "Devi", "load"], ["files", "folder", "Devil", "Files"], ["cut", "cut", "Devil", "Cut"], ["convert", "morph", "Devil", "Convert"]]
    property bool overFilm: false       // the hall is dark in every theme, and coloured by its film
    readonly property int at: all.findIndex(one => one[0] === Ui.section)
    width: row.width; height: 30
    onAtChanged: settle()
    function settle() { const tab = tabs.itemAt(at); if (tab) mark.go(tab.x, tab.x + tab.width) }
    Rectangle { x: -10; y: -1; width: parent.width + 20; height: parent.height + 2; radius: height / 2; color: "#59000000"; opacity: root.overFilm ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 260 } } }
    Marker { id: mark; main: false; body: 1.3; chosen: true }
    Row {
        id: row
        height: parent.height; spacing: 2
        onWidthChanged: Qt.callLater(root.settle)
        Repeater {
            id: tabs
            model: root.all
            Item {
                id: tab
                required property var modelData
                required property int index
                readonly property bool on: index === root.at
                width: inner.width + 26; height: row.height
                Accessible.role: Accessible.PageTab; Accessible.name: modelData[2] + modelData[3]; Accessible.onPressAction: Ui.go_(modelData[0])
                Gem { anchors.fill: parent; body: 0; hand: over; press: tap }
                Row { id: inner; anchors.centerIn: parent; spacing: 7
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: tab.modelData[1]; side: 16; ink: root.overFilm ? "white" : tab.on ? "red" : "soft"; stir: over.hovered }
                    // One family of names: the common part is quiet, the part that tells them apart is bright.
                    Row { anchors.verticalCenter: parent.verticalCenter
                        component Part: Text { property bool main: false; readonly property bool lit: tab.on || over.hovered; color: root.overFilm ? (main || lit ? "white" : "#a6ffffff") : main || lit ? Ui.ink : Ui.soft; opacity: main ? (lit ? 1 : 0.88) : lit ? 0.72 : 0.8; font.pixelSize: 13; font.weight: main ? Font.DemiBold : Font.Normal; Behavior on color { ColorAnimation { duration: 180 } } Behavior on opacity { NumberAnimation { duration: 180 } } }
                        Part { text: tab.modelData[2] } Part { text: tab.modelData[3]; main: true } }
                    // How far the downloads are, seen from anywhere.
                    Rectangle { visible: tab.modelData[0] === "cut" && Cut.saving; anchors.verticalCenter: parent.verticalCenter; width: 34; height: 4; radius: 2; color: Ui.wash(0.18); Rectangle { width: parent.width * Cut.part; height: 4; radius: 2; color: Ui.red } }
                    Rectangle { visible: tab.modelData[0] === "convert" && Morph.busy; anchors.verticalCenter: parent.verticalCenter; width: 34; height: 4; radius: 2; color: Ui.wash(0.18); Rectangle { width: parent.width * Morph.part; height: 4; radius: 2; color: Ui.red } }
                    Rectangle { visible: tab.modelData[0] === "loads" && Loads.running > 0; anchors.verticalCenter: parent.verticalCenter; width: 34; height: 4; radius: 2; color: Ui.wash(0.18); Rectangle { width: parent.width * Loads.part; height: 4; radius: 2; color: Ui.red; Behavior on width { NumberAnimation { duration: 400 } } } } }
                HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: tap; onTapped: Ui.go_(tab.modelData[0]) }
            }
        }
    }
}

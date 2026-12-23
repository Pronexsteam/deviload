import QtQuick
import "halls.mjs" as Sums
// Things a section can do, each ready to be pressed: what comes out of it, and in small what it is made of.
Grid {
    id: root
    property var items: []            // { sign, name, note, … }
    property int at: -1               // the one that is chosen, where a choice stays
    property string spot: ""          // what the guide calls them
    property real least: 236
    signal picked(int index)
    readonly property var fit: Sums.even(items.length, width, least)
    columns: fit.many; spacing: fit.gap
    Repeater {
        model: root.items
        Item {
            Loader { active: index === 0 && !!root.spot; width: root.width; height: root.height; sourceComponent: Spot { name: root.spot; round: 18 } }
            id: one
            required property var modelData
            required property int index
            width: root.fit.side; height: 72
            Accessible.role: Accessible.Button; Accessible.name: modelData.name; Accessible.description: modelData.note; Accessible.onPressAction: root.picked(index)
            Gem { anchors.fill: parent; radius: 14; body: 0.8; chosen: root.at === one.index; hand: over; press: tap }
            Rectangle { x: 14; anchors.verticalCenter: parent.verticalCenter; width: 44; height: 44; radius: 12; color: root.at === one.index ? Ui.key : Ui.wash(0.07); Behavior on color { ColorAnimation { duration: 83 } } Icon { anchors.centerIn: parent; name: one.modelData.sign; ink: root.at === one.index ? "on" : over.hovered ? "ink" : "soft"; side: 21; stir: over.hovered } }
            Column { x: 72; width: parent.width - x - 14; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                Text { width: parent.width; elide: Text.ElideRight; text: one.modelData.name; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText }
                Text { width: parent.width; elide: Text.ElideRight; text: one.modelData.note; color: Ui.soft; font.pixelSize: 12; textFormat: Text.PlainText } }
            HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.picked(one.index) }
        }
    }
}

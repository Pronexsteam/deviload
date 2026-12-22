import QtQuick
// A line of the settings: what it is, what it means, and a switch.
Item {
    id: root
    property string icon
    property string label
    property string note
    property bool on: false
    default property alias more: tail.data
    property bool plain: false        // something else than a switch stands at the end
    signal flipped()
    width: parent?.width ?? 0; height: Math.max(72, words.height + 28)
    Accessible.role: Accessible.CheckBox; Accessible.name: label; Accessible.checked: on; Accessible.onPressAction: flipped()
    Gem { anchors.fill: parent; radius: 20; body: 0.6; hand: over; press: root.plain ? null : tap }
    Rectangle { x: 12; anchors.verticalCenter: parent.verticalCenter; width: 40; height: 40; radius: 14; color: root.on ? Ui.glow(0.2) : Ui.wash(0.08); Behavior on color { ColorAnimation { duration: 200 } }
        Icon { anchors.centerIn: parent; name: root.icon; ink: root.on ? "red" : "ink"; side: 22; stir: over.hovered } }
    Column { id: words; x: 66; width: parent.width - 66 - tail.width - 40; anchors.verticalCenter: parent.verticalCenter; spacing: 2
        Text { text: root.label; color: Ui.ink; font.pixelSize: 15; font.weight: Font.DemiBold }
        Text { width: parent.width; text: root.note; color: Ui.soft; font.pixelSize: 13; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight; textFormat: Text.PlainText } }
    Row {
        id: tail
        anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 10
        Item {
            id: flip
            visible: !root.plain; width: visible ? 52 : 0; height: 30; anchors.verticalCenter: parent.verticalCenter
            Rectangle { visible: !root.on; anchors.fill: parent; radius: 15; color: Ui.wash(Ui.light ? 0.3 : 0.06) }
            Gem { anchors.fill: parent; main: root.on; body: 1.4; radius: 15 }
            // The bead stretches under the finger and flies over.
            Rectangle { id: bead; y: 4; x: root.on ? 48 - width : 4; width: tap.pressed ? 29 : 22; height: 22; radius: 11; color: "white"
                Behavior on x { SpringAnimation { spring: 4.6; damping: 0.38 } } Behavior on width { NumberAnimation { duration: 120 } } }
        }
    }
    HoverHandler { id: over; cursorShape: root.plain ? Qt.ArrowCursor : Qt.PointingHandCursor }
    TapHandler { id: tap; enabled: !root.plain; onTapped: root.flipped() }
}

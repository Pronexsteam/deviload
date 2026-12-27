import QtQuick
// One choice out of a few, on one rail.
Item {
    id: root
    property var labels: []
    property int at: -1
    property real side: 34
    property real pad: 28              // the air of a button, both sides together
    property bool dark: false          // over a picture: white on black, whatever the theme is
    readonly property real round_: side / 2
    signal picked(int index)
    implicitWidth: row.width + 6; implicitHeight: side; width: implicitWidth; height: side
    Gem { visible: !root.dark; anchors.fill: parent; radius: root.round_; body: 0.7 }
    Rectangle { visible: root.dark; anchors.fill: parent; radius: root.round_; color: "#80000000"; border.color: "#30ffffff" }
    Item {
        x: 3; y: 3; width: row.width; height: root.side - 6
        Marker { id: mark; radius: root.round_ - 2; body: root.dark ? 2.4 : 1.8; ink: root.dark ? "white" : Ui.ink; light: !root.dark && Ui.light ? 1 : 0; opacity: root.at >= 0 ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 180 } } }
        Lamp { id: light; round: root.round_ - 2; ink: root.dark ? "white" : Ui.ink }
        Row {
            id: row
            height: parent.height
            Repeater {
                id: all
                model: root.labels
                onItemAdded: root.come++       // a page built bit by bit gets its buttons after their number is known
                Item {
                    id: chip
                    required property string modelData
                    required property int index
                    readonly property bool on: root.at === index
                    width: word.implicitWidth + root.pad; height: row.height
                    Accessible.role: Accessible.RadioButton; Accessible.name: modelData; Accessible.checked: on; Accessible.onPressAction: root.picked(index)
                    Gem { anchors.fill: parent; radius: root.round_ - 2; body: 0; hand: hover; lit: false; press: tap; main: false }
                    Text { id: word; anchors.centerIn: parent; text: chip.modelData; color: root.dark ? (chip.on ? "white" : "#b8ffffff") : chip.on || hover.hovered ? Ui.ink : Ui.soft; font.pixelSize: 13; font.weight: Font.Medium; Behavior on color { ColorAnimation { duration: 180 } } }
                    scale: tap.pressed ? 0.965 : 1; Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor; onHoveredChanged: light.go(chip, hovered) }
                    TapHandler { id: tap; onTapped: root.picked(chip.index) }
                }
            }
        }
    }
    property int come: 0
    readonly property Item now: come >= 0 && all.count > at && at >= 0 ? all.itemAt(at) : null
    readonly property point span: now ? Qt.point(now.x, now.x + now.width) : Qt.point(0, 0)
    onSpanChanged: if (now && span.y > span.x) mark.go(span.x, span.y)
    Component.onCompleted: if (now && span.y > span.x) mark.go(span.x, span.y)
}

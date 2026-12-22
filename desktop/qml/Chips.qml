import QtQuick
// One choice out of a few, on one rail.
Item {
    id: root
    property var labels: []
    property int at: -1
    property real side: 34
    property bool dark: false          // over a picture: white on black, whatever the theme is
    signal picked(int index)
    implicitWidth: row.width + 6; implicitHeight: side; width: implicitWidth; height: side
    Gem { visible: !root.dark; anchors.fill: parent; body: 0.75 }
    Rectangle { visible: root.dark; anchors.fill: parent; radius: height / 2; color: "#80000000"; border.color: "#30ffffff" }
    Item {
        x: 3; y: 3; width: row.width; height: root.side - 6
        Marker { id: mark; opacity: root.at >= 0 ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 180 } } }
        Row {
            id: row
            height: parent.height
            Repeater {
                id: all
                model: root.labels
                Item {
                    id: chip
                    required property string modelData
                    required property int index
                    readonly property bool on: root.at === index
                    width: word.implicitWidth + 28; height: row.height
                    Accessible.role: Accessible.RadioButton; Accessible.name: modelData; Accessible.checked: on; Accessible.onPressAction: root.picked(index)
                    Gem { anchors.fill: parent; body: 0; hand: hover; press: tap; main: false }
                    Text { id: word; anchors.centerIn: parent; text: chip.modelData; color: chip.on ? Ui.overRed : root.dark ? "white" : Ui.ink; font.pixelSize: 13; font.weight: Font.DemiBold; Behavior on color { ColorAnimation { duration: 180 } } }
                    scale: tap.pressed ? 0.965 : 1; Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: tap; onTapped: root.picked(chip.index) }
                }
            }
        }
    }
    readonly property Item now: all.count > at && at >= 0 ? all.itemAt(at) : null
    readonly property point span: now ? Qt.point(now.x, now.x + now.width) : Qt.point(0, 0)
    onSpanChanged: if (now && span.y > span.x) mark.go(span.x, span.y)
    Component.onCompleted: if (now && span.y > span.x) mark.go(span.x, span.y)
}

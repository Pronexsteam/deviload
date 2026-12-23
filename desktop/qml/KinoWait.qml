import QtQuick
import "halls.mjs" as Halls
// Films that are being asked for: quiet panes in the very places where their pictures will stand. Nothing moves in them.
Grid {
    id: root
    property int lines: 2
    property real want: 286
    readonly property var fit: Halls.frames(width, want, 18)
    columns: fit.many; columnSpacing: fit.gap; rowSpacing: 0
    Repeater {
        model: root.visible ? root.fit.many * root.lines : 0
        Item {
            required property int index
            width: root.fit.side; height: Math.round(width * 9 / 16) + 108; opacity: index < root.fit.many ? 1 : 0.55
            Rectangle { width: parent.width; height: Math.round(width * 9 / 16); radius: 10; color: Ui.wash(0.07) }
            Rectangle { x: 0; y: parent.height - 95; width: 34; height: 34; radius: 17; color: Ui.wash(0.07) }
            Rectangle { x: 44; y: parent.height - 93; width: (parent.width - 44) * (0.9 - (parent.index * 7 % 5) * 0.08); height: 12; radius: 6; color: Ui.wash(0.07) }
            Rectangle { x: 44; y: parent.height - 73; width: (parent.width - 44) * 0.45; height: 10; radius: 5; color: Ui.wash(0.05) }
        }
    }
}

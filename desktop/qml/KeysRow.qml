import QtQuick
// A row of keys with one light for all of them (Lamp). Its parent must not place its children itself: the light lies beside the row.
Row {
    id: root
    property color ink: Ui.ink
    readonly property Item lamp: light
    z: 1
    Lamp { id: light; parent: root.parent; ink: root.ink }
}

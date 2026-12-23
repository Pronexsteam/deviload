import QtQuick
// What menus and sheets lie on: the same glass as the panels, dark enough to read on over anything.
Item {
    id: root
    property real radius: 20
    property Item lift: parent       // what carries it about
    Loader { anchors.fill: parent; active: !!Ui.pane; sourceComponent: Glass { behind: Ui.pane; mover: root.lift; radius: root.radius; dark: 1 } }
    Rectangle { visible: !Ui.pane; anchors.fill: parent; radius: root.radius; color: Ui.sheet; border.color: Ui.line }
}

import QtQuick
import QtQuick.Window
// Fold, open and close at the upper right of a window without a title. Only the picture is ours: the press belongs to the system,
// and Qt answers it at the same three places, 46 by 31 each.
Item {
    id: root
    required property Window of
    property color ink: Ui.ink
    readonly property bool open: of.visibility === Window.Maximized
    width: 138; height: 31
    opacity: of.active || of.visibility === Window.Hidden ? 1 : 0.6
    Behavior on opacity { NumberAnimation { duration: 160 } }
    component Key: Item {
        id: key
        required property string name
        property bool leaves: false
        readonly property color line: leaves && near.hovered ? "#ffffff" : root.ink
        default property alias sign: middle.data
        width: 46; height: 31
        Accessible.role: Accessible.Button; Accessible.name: name
        Rectangle {
            anchors.fill: parent; anchors.leftMargin: 3; anchors.rightMargin: 3; anchors.topMargin: 3; anchors.bottomMargin: 1
            radius: 8; antialiasing: true; color: key.leaves ? "#c42c1e" : root.ink
            opacity: near.hovered ? (key.leaves ? 1 : 0.14) : 0
            Behavior on opacity { NumberAnimation { duration: near.hovered ? 90 : 180 } }
        }
        Item { id: middle; x: 18; y: 11; width: 10; height: 10 }
        HoverHandler { id: near; blocking: true }
    }
    Key { id: fold; name: qsTr("Свернуть"); Accessible.onPressAction: root.of.showMinimized()
        Rectangle { y: 5; width: 10; height: 1; color: fold.line } }
    Key { id: wide; x: 46; name: root.open ? qsTr("Вернуть размер") : qsTr("Развернуть"); Accessible.onPressAction: root.open ? root.of.showNormal() : root.of.showMaximized()
        Rectangle { y: root.open ? 2 : 0; width: root.open ? 8 : 10; height: width; radius: 1.5; color: "transparent"; border.width: 1; border.color: wide.line }
        // The window behind, as far as it looks out.
        Rectangle { visible: root.open; x: 3; width: 7; height: 1; color: wide.line }
        Rectangle { visible: root.open; x: 9; width: 1; height: 7; color: wide.line } }
    Key { id: shut; x: 92; leaves: true; name: qsTr("Закрыть"); Accessible.onPressAction: root.of.close()
        Rectangle { anchors.centerIn: parent; width: 13; height: 1.1; rotation: 45; antialiasing: true; color: shut.line }
        Rectangle { anchors.centerIn: parent; width: 13; height: 1.1; rotation: -45; antialiasing: true; color: shut.line } }
}

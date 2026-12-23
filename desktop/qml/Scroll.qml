import QtQuick
import QtQuick.Controls.Basic
// Thin while the page moves, wider under the pointer, gone at rest.
ScrollBar {
    id: root
    minimumSize: 0.06
    contentItem: Item {
        implicitWidth: 10
        Rectangle {
            anchors.right: parent.right; height: parent.height; radius: width / 2; color: root.pressed ? Ui.soft : Ui.wash(0.28)
            width: root.hovered || root.pressed ? 8 : 4; opacity: root.size >= 1 ? 0 : root.active || root.hovered ? 0.9 : 0.18
            Behavior on width { NumberAnimation { duration: 140 } } Behavior on opacity { NumberAnimation { duration: 320 } } Behavior on color { ColorAnimation { duration: 140 } }
        }
    }
}

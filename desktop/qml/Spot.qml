import QtQuick
// A place the guide can point at. It lies in the thing it names and takes nothing from the pointer.
Item {
    id: root
    required property string name
    property real round: 16          // its corners
    property real air: 6             // how far the light goes past it
    anchors.fill: parent
    Component.onCompleted: Ui.spot(name, root, true)
    Component.onDestruction: Ui.spot(name, root, false)
}

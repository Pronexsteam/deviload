import QtQuick
// A whole view that comes nearer as it appears and stays until it has faded.
Loader {
    id: root
    property bool on: false
    property real far: 1.05
    active: on || opacity > 0; enabled: on; visible: opacity > 0
    opacity: on ? 1 : 0; scale: on ? 1 : far
    Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
}

import QtQuick
// A whole view that comes nearer as it appears and stays until it has faded. It is built first, bit by bit, and moves when it is whole.
Loader {
    id: root
    property bool on: false
    property real far: 1.05
    readonly property bool here: on && status === Loader.Ready
    asynchronous: true; active: on || opacity > 0; enabled: here; visible: opacity > 0 || on
    opacity: here ? 1 : 0; scale: here ? 1 : far
    Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
}

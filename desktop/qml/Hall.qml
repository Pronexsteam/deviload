import QtQuick
// One of the programs of this window. It is built once, bit by bit and before it is asked for, and then only comes and goes:
// built at the click, it cost the movement its first frames.
Item {
    id: root
    property bool on: false
    property bool warm: false          // may be built while nothing happens
    property bool kept: false
    property alias sourceComponent: made.sourceComponent
    readonly property alias item: made.item
    readonly property bool built: made.status === Loader.Ready
    readonly property bool here: on && built
    onOnChanged: if (on) kept = true
    Component.onCompleted: if (on) kept = true
    enabled: on; visible: opacity > 0; opacity: 0
    Loader { id: made; anchors.fill: parent; asynchronous: true; active: root.kept || root.warm; transform: Translate { id: slid } }
    onHereChanged: { if (here) { go.stop(); slid.y = Ui.toward * 56; come.restart() } else { come.stop(); go.restart() } }
    ParallelAnimation { id: come
        NumberAnimation { target: root; property: "opacity"; to: 1; duration: 240; easing.type: Easing.OutCubic }
        NumberAnimation { target: slid; property: "y"; to: 0; duration: 420; easing.type: Easing.OutQuint } }
    ParallelAnimation { id: go
        NumberAnimation { target: root; property: "opacity"; to: 0; duration: 130; easing.type: Easing.OutQuad }
        NumberAnimation { target: slid; property: "y"; to: Ui.toward * -28; duration: 130; easing.type: Easing.OutQuad } }
}

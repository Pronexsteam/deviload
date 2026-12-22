import QtQuick
import QtQuick.Effects
// A pane of glass: all of them look through the same blurred picture of the scene, so one blur serves them all.
Item {
    id: root
    required property Item behind
    property real radius: 22
    property real dark: 0
    property Item mover: parent       // what carries the glass about, when it is not the glass itself
    property point place: { mover?.x; mover?.y; x; y; width; height; return parent ? mapToItem(null, 0, 0) : Qt.point(0, 0) }
    RectangularShadow { anchors.fill: parent; radius: root.radius; blur: 34; offset.y: 14; spread: -6; color: Ui.light ? "#30402010" : Ui.pure ? "#80000000" : "#8c08040a"; cached: true }
    ShaderEffect {
        anchors.fill: parent
        property var behind: root.behind
        property real radius: root.radius
        property size box: Qt.size(width, height)
        property size stage: Qt.size(root.Window.width, root.Window.height)
        property point place: root.place
        property real dark: root.dark
        property color accent: Ui.pure ? "#77777d" : Ui.red
        property color tint: Ui.panel
        property real light: Ui.light ? 1 : 0
        fragmentShader: "/shaders/glass.frag.qsb"
    }
}

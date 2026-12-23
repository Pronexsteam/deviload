import QtQuick
import QtQuick.Effects
// A pane of glass: all of them look through the same blurred picture of the scene, so one blur serves them all.
Item {
    id: root
    required property Item behind
    property real radius: 20
    property real dark: 0
    property real lens: Math.min(radius, 22, height * 0.42)      // how wide the rounded rim is
    property Item mover: parent       // what carries the glass about, when it is not the glass itself
    property point place: { const moved = (mover ? mover.x + mover.y : 0) + x + y + width + height; return parent && !isNaN(moved) ? mapToItem(null, 0, 0) : Qt.point(0, 0) }
    RectangularShadow { anchors.fill: parent; radius: root.radius; blur: 36; offset.y: 12; spread: -10; visible: root.radius > 0; color: Ui.light ? "#38402010" : "#80000000"; cached: true }
    Rectangle { anchors.fill: parent; visible: Ui.glass === "off"; radius: root.radius; color: Ui.light ? "#fffdf9" : Qt.tint(Ui.ground, "#0bffffff"); border.color: Ui.wash(0.07) }
    Loader { anchors.fill: parent; active: Ui.glass !== "off"; sourceComponent: ShaderEffect {
        property var behind: root.behind
        property real lens: Ui.glass === "liquid" ? Math.max(1, root.lens) : 1
        property real shine: Ui.glass === "liquid" ? 1 : 0.3
        property real radius: root.radius
        property size box: Qt.size(width, height)
        property size stage: Qt.size(root.Window.width, root.Window.height)
        property point place: root.place
        property real dark: root.dark
        property color tint: Ui.light ? Ui.panel : Ui.ground
        property real light: Ui.light ? 1 : 0
        fragmentShader: "/shaders/glass.frag.qsb"
    } }
}

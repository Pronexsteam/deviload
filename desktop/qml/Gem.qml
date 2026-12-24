import QtQuick
// The ground of every button, row and card: one flat tone, a step lighter under the pointer and a step more when pressed.
// No rims, no gradients, no shader: a plain rectangle, so hundreds of them cost nothing.
Rectangle {
    id: root
    property HoverHandler hand: null
    property TapHandler press: null
    property bool main: false        // the one main thing on a screen
    property bool lit: hand?.hovered ?? false
    property bool chosen: false      // switched on
    property real body: 1            // how much of it is seen at rest
    property real light: Ui.light ? 1 : 0
    property color accent: Ui.key
    property color ink: Ui.ink
    // The window is not dragged by what can be pressed or typed in.
    readonly property bool pointed: hand?.hovered ?? false
    onPointedChanged: if (pointed) Ui.under = root; else if (Ui.under === root) Ui.under = null
    readonly property bool down: press?.pressed ?? false
    // It answers at once and lets go slowly. The length is set before the tone changes, or it would be the one of the state before.
    readonly property int asked: (lit ? 1 : 0) + (down ? 2 : 0)
    property int felt: 0
    onAskedChanged: { fade.duration = asked > felt ? 90 : 240; felt = asked }
    readonly property real step: (felt & 1 ? 0.045 : 0) + (felt & 2 ? 0.03 : 0)
    readonly property real tone: Math.max(chosen ? 0.12 : 0, body * 0.075) + step
    readonly property bool night: Ui.light && !light && ink.hslLightness > 0.8      // white words in a light theme: it stands on what is dark
    property bool wet: false         // a drop: light runs along its rim
    radius: height <= 44 ? height / 2 : 14
    Loader { anchors.fill: parent; active: root.wet && Ui.glass === "liquid"; sourceComponent: ShaderEffect { property size box: Qt.size(width, height); property real radius: root.radius; property real power: Ui.light ? 1.4 : 1; fragmentShader: "/shaders/rim.frag.qsb" } }
    antialiasing: true
    color: main ? (felt & 2 ? Qt.darker(accent, 1.16) : felt ? Qt.tint(accent, Ui.keyLit) : accent)
        : light && (wet || chosen) ? Qt.rgba(ink.r, ink.g, ink.b, 0.11 + step)      // white on white would not be seen
        : light && body > 0 ? Qt.rgba(1 - step, 1 - step * 1.1, 1 - step * 1.3, 0.34 + 0.34 * Math.min(1.2, body))
        : light ? Qt.rgba(ink.r, ink.g, ink.b, tone * 0.8)
        : Ui.bare || night || body <= 0 ? Qt.rgba(ink.r, ink.g, ink.b, tone)
        : Qt.rgba(Ui.panel.r + (ink.r - Ui.panel.r) * tone, Ui.panel.g + (ink.g - Ui.panel.g) * tone, Ui.panel.b + (ink.b - Ui.panel.b) * tone, 0.5 + Math.min(0.32, body * 0.28))
    Behavior on color { enabled: !Ui.trying; ColorAnimation { id: fade; duration: 160; easing.type: Easing.OutQuad } }
    visible: main || tone > 0 || color.a > 0
}

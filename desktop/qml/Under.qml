import QtQuick
// The effect of a layer whose content goes softly out of sight: between `from` and `to` above, and over `low` pixels below.
ShaderEffect {
    property real from: 80
    property real to: 102
    property real low: 0
    property real tall: height
    fragmentShader: "/shaders/under.frag.qsb"
}

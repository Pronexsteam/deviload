import QtQuick
// A cover for a song that has none: a record cut from its own sound, before a wall in a colour that is always the same for its name.
// It is drawn once and then stands as a picture. "key" is the file's key in DevilFiles; without it the grooves are even.
Item {
    id: root
    property string key: ""
    property string title: ""
    property real radius: 10
    readonly property var sound: Grooves.known[key] ?? null
    readonly property real hue: Array.from(title || key).reduce((sum, sign) => (sum * 31 + sign.charCodeAt(0)) % 9973, 7) % 12 * 30 + 15
    onKeyChanged: Grooves.ask(key)
    Component.onCompleted: Grooves.ask(key)
    Image { id: sheet; visible: false; smooth: false; source: root.sound?.file ? System.address(root.sound.file) : "" }
    ShaderEffect {
        anchors.fill: parent; layer.enabled: true; layer.textureSize: Qt.size(width * Music.density, height * Music.density)
        property var src: sheet
        property real bins: sheet.status === Image.Ready ? root.sound.bins : 0
        property real rows: root.sound?.rows || 1
        property size box: Qt.size(width, height)
        property real radius: root.radius
        property color a: Ui.lamp(0.60, 0.13, root.hue)
        property color b: Ui.lamp(0.52, 0.13, root.hue + (root.hue > 60 && root.hue < 240 ? 45 : -45))
        fragmentShader: "/shaders/song.frag.qsb"
    }
}

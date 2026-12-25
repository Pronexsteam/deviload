import QtQuick
import "cut.mjs" as Sums
// Words in one of the ready looks. The letters are written white on nothing, and the shader dresses them.
Item {
    id: root
    property string words
    property string rich: Sums.written(words, 1, false)     // while they are being written: the same words with a part unseen
    property var style: Sums.STYLES[0]
    property string ink                                     // the listener's own colour instead of the look's
    property string font
    property real unit: 60                                  // the height of the letters
    property real wide: 0                                   // where the lines break; 0 for never
    property int align: 1
    property real mist: 0
    property real sharp: 1                                  // how much larger it is drawn in the end
    readonly property real air: Math.ceil(unit * (style.glow ? 0.75 : 0.32))
    readonly property real pad: style.plate ? unit * 0.34 : 0
    implicitWidth: said.width + pad * 2; implicitHeight: said.height + pad * 1.1
    Rectangle { visible: !!root.style.plate; anchors.fill: parent; radius: Math.min(height / 2, root.unit * 0.32); color: root.style.plate ?? "transparent"; opacity: 1 - root.mist; antialiasing: true }
    Item {
        id: sheet
        anchors.centerIn: parent; width: said.width + root.air * 2; height: said.height + root.air * 2
        Text {
            id: said
            x: root.air; y: root.air; width: root.wide > 0 ? Math.min(root.wide, bare.implicitWidth + 1) : bare.implicitWidth + 1
            text: root.rich; textFormat: Text.StyledText; color: "white"; wrapMode: root.wide > 0 ? Text.Wrap : Text.NoWrap; horizontalAlignment: [Text.AlignLeft, Text.AlignHCenter, Text.AlignRight][root.align]; lineHeight: 1.02
            font.family: root.font || "Onest"; font.weight: Font.Bold; font.pixelSize: Math.max(4, root.unit); font.hintingPreference: Font.PreferNoHinting
        }
        // The width of the words on one line, whatever is unseen in them.
        Text { id: bare; visible: false; text: root.words; textFormat: Text.PlainText; font: said.font }
    }
    ShaderEffectSource { id: white; sourceItem: sheet; hideSource: true; visible: false; smooth: true; mipmap: true; textureSize: Qt.size(Math.max(1, Math.min(4096, Math.ceil(sheet.width * root.sharp))), Math.max(1, Math.min(4096, Math.ceil(sheet.height * root.sharp)))) }
    ShaderEffect {
        anchors.centerIn: parent; width: sheet.width; height: sheet.height
        property var src: white
        property size box: Qt.size(width, height)
        property color ink: root.style.id === "hollow" ? "#00000000" : root.ink || root.style.ink
        property color low: root.style.id === "hollow" ? "#00000000" : root.ink || (root.style.low ?? root.style.ink)
        property color edge: root.style.id === "hollow" && root.ink ? root.ink : root.style.edge ?? "transparent"
        property color glow: root.style.glow ? root.ink || root.style.glow : "transparent"
        property real wide: root.style.wide ?? 0
        property real shade: root.style.shade ?? 0
        property real unit: root.unit
        property real mist: root.mist
        property real detail: root.sharp
        fragmentShader: "/shaders/letters.frag.qsb"
    }
}

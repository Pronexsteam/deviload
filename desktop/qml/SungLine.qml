import QtQuick
// One line, filled word by word as it is sung.
Flow {
    id: root
    property var words: []
    property real now: 0
    property font font
    property color ink: Ui.ink
    Repeater {
        model: root.words
        Item {
            id: word
            required property var modelData
            readonly property real part: Math.max(0, Math.min(1, (root.now - modelData.at) / Math.max(0.05, modelData.end - modelData.at)))
            width: dim.width; height: dim.height
            Text { id: dim; y: word.part > 0 && word.part < 1 ? -2 * Math.sin(word.part * Math.PI) : 0; text: word.modelData.text; color: root.ink; opacity: 0.42; font: root.font; textFormat: Text.PlainText }
            Item { y: dim.y; width: Math.ceil(dim.width * word.part); height: dim.height; clip: true; Text { text: word.modelData.text; color: root.ink; font: root.font; textFormat: Text.PlainText } }
        }
    }
}

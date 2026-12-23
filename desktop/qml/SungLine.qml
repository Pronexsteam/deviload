import QtQuick
// One line, filled word by word as it is sung.
Flow {
    id: root
    property var words: []
    property real now: 0
    property font font
    property color ink: Ui.ink
    // A line that needs two rows stands in the middle, row by row: Flow itself knows only the left edge.
    property bool middle: false
    property var aside: ({})
    onPositioningComplete: if (middle) {
        const ends = {}, off = {}
        for (const one of children) if (one.modelData) ends[one.y] = Math.max(ends[one.y] ?? 0, one.x + one.width)
        for (const row in ends) off[row] = Math.round(Math.max(0, width - ends[row]) / 2)
        aside = off
    }
    Repeater {
        model: root.words
        Item {
            id: word
            required property var modelData
            readonly property real part: Math.max(0, Math.min(1, (root.now - modelData.at) / Math.max(0.05, modelData.end - modelData.at)))
            width: dim.width; height: dim.height
            transform: Translate { x: root.middle ? root.aside[word.y] ?? 0 : 0 }
            Text { id: dim; y: word.part > 0 && word.part < 1 ? -2 * Math.sin(word.part * Math.PI) : 0; text: word.modelData.text; color: root.ink; opacity: 0.42; font: root.font; textFormat: Text.PlainText }
            Item { y: dim.y; width: Math.ceil(dim.width * word.part); height: dim.height; clip: true; Text { text: word.modelData.text; color: root.ink; font: root.font; textFormat: Text.PlainText } }
        }
    }
}

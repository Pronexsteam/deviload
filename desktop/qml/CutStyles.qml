import QtQuick
import "cut.mjs" as Sums
// The looks a text can have, each written in itself.
Grid {
    id: root
    property string at
    property string ink
    property string font
    property real tall: 46
    signal picked(string id)
    columns: 4; spacing: 7
    Repeater {
        model: Sums.STYLES
        Item {
            id: tile
            required property var modelData
            readonly property bool on: root.at === modelData.id
            width: (root.width - root.spacing * (root.columns - 1)) / root.columns; height: root.tall
            Accessible.role: Accessible.RadioButton; Accessible.name: modelData.name; Accessible.checked: on; Accessible.onPressAction: root.picked(modelData.id)
            scale: tap.pressed ? 0.95 : 1; Behavior on scale { NumberAnimation { duration: 140 } }
            // The film they will lie on is neither black nor white.
            Rectangle { anchors.fill: parent; radius: 12; border.width: tile.on ? 2 : 1; border.color: tile.on ? Ui.key : hand.hovered ? Ui.edge : Ui.wash(0.16); gradient: Gradient { GradientStop { position: 0; color: hand.hovered ? "#6d7386" : "#5a6072" } GradientStop { position: 1; color: hand.hovered ? "#474b5b" : "#383c4a" } } }
            CutLetters { anchors.centerIn: parent; words: qsTr("Абв"); style: tile.modelData; ink: root.ink; font: root.font; unit: root.tall * 0.44; sharp: 2 }
            HoverHandler { id: hand; cursorShape: Qt.PointingHandCursor; onHoveredChanged: Ui.hint(tile, hovered) }
            readonly property string tip: modelData.name
            TapHandler { id: tap; onTapped: root.picked(tile.modelData.id) }
        }
    }
}

import QtQuick
import "cut.mjs" as Sums
// The project worked on last, as it lies on the table: its picture, its clips in their true lengths and its music under them.
Item {
    id: root
    property var entry: null
    readonly property var project: entry?.data ?? null
    readonly property var laid: project ? Sums.layout(project.clips) : []
    readonly property real lasts: Sums.total(laid)
    readonly property bool narrow: width < 760
    height: Math.round(art.height)
    Accessible.role: Accessible.Button; Accessible.name: project?.name ?? ""; Accessible.onPressAction: open()
    function open() { if (entry) Cut.edit(entry.id) }
    Item {
        id: art
        width: Math.round(root.narrow ? root.width * 0.46 : Math.min(root.width * 0.42, 620)); height: Math.round(width * 9 / 16)
        Rectangle { anchors.fill: parent; radius: 14; color: Ui.wash(0.07); Icon { anchors.centerIn: parent; name: "film"; ink: "soft"; side: 36 } }
        Cover { anchors.fill: parent; radius: 14; rim: 0; picture: root.project ? Vault.face(Vault.map.get(root.project.clips[0].key) ?? null) : "" }
        Rectangle { anchors.fill: parent; radius: 14; color: "black"; opacity: tap.pressed ? 0.34 : over.hovered ? 0.18 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 110 } } }
        Rectangle { anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 10; width: clock_.implicitWidth + 14; height: 23; radius: 6; color: "#b8000000"; Text { id: clock_; anchors.centerIn: parent; text: Sums.clock(root.lasts); color: "white"; font.pixelSize: 12; font.weight: Font.Medium; font.features: Ui.digits } }
        HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.open() }
    }
    Item {
        x: art.width + 28; width: parent.width - x; height: parent.height
        Column {
            width: parent.width; y: root.narrow ? 0 : 6; spacing: 8
            Text { text: qsTr("Продолжить"); color: Ui.soft; font.pixelSize: 13; font.weight: Font.Medium }
            Text { width: parent.width; elide: Text.ElideRight; text: root.project?.name || qsTr("Без названия"); color: Ui.ink; font.pixelSize: root.narrow ? 24 : 32; font.weight: Font.DemiBold; font.letterSpacing: -0.7; textFormat: Text.PlainText }
            Text { width: parent.width; elide: Text.ElideRight; text: root.entry ? Cut.about(root.entry) : ""; color: Ui.soft; font.pixelSize: 14; textFormat: Text.PlainText }
            Item { width: 1; height: 2 }
            Row { spacing: 10
                Pill { main: true; name: "cut"; label: qsTr("Открыть"); onClicked: root.open() }
                Press { visible: root.entry?.theirs === false; anchors.verticalCenter: parent.verticalCenter; name: "trash"; tip: qsTr("Удалить проект"); onClicked: Cut.forget(root.entry.id) } }
        }
        // The line of the film, as it is in the editor: a clip is as wide as it is long.
        Item {
            id: strip
            width: parent.width; height: 76; anchors.bottom: parent.bottom; visible: art.height > 250
            Repeater {
                model: strip.visible ? root.laid.slice(0, 24) : []
                Item {
                    id: part
                    required property var modelData
                    required property int index
                    readonly property var piece: root.project.clips[index] ?? null
                    x: Math.round(modelData.at / root.lasts * strip.width); width: Math.max(3, Math.round((modelData.at + modelData.lasts) / root.lasts * strip.width) - x - 3); height: 52; clip: true
                    readonly property real each: 92
                    Rectangle { anchors.fill: parent; radius: 6; color: Ui.wash(0.09) }
                    Row { Repeater { model: part.piece ? Math.min(12, Math.ceil(part.width / part.each)) : 0
                        Image { required property int index; width: part.each; height: 52; fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.height: 104
                            source: { const own = Vault.map.get(part.piece.key); if (!own || own.gone) return ""; const pace = (part.piece.end - part.piece.start) * part.each / Math.max(part.each, part.width); return Cut.shot(part.piece.key, part.piece.start + (index + 0.5) * pace, true) || Vault.face(own) } } } }
                }
            }
            Rectangle { visible: !!root.project?.music; y: 58; width: parent.width; height: 18; radius: 5; color: Ui.glow(0.22)
                Text { x: 8; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 16; elide: Text.ElideRight; text: { Vault.map; return root.project?.music ? Cut.name(root.project.music.key) : "" } color: Ui.ink; font.pixelSize: 12; textFormat: Text.PlainText } }
        }
    }
}

import QtQuick
import QtQuick.Controls.Basic
import "cut.mjs" as Sums
// The projects of DevilCut, the latest first. Each is shown as the film it will be.
GridView {
    id: root
    required property var stage
    readonly property real wide: Math.min(1180, width - 72)
    readonly property int across: Math.max(2, Math.round(wide / 380))
    readonly property real side: (width - wide) / 2
    leftMargin: side; rightMargin: side; bottomMargin: 150; cellWidth: Math.floor(wide / across); cellHeight: Math.round((cellWidth - 20) * 9 / 16) + 72
    boundsBehavior: Flickable.StopAtBounds; cacheBuffer: 600
    ScrollBar.vertical: Scroll {}
    Component.onCompleted: if (Ui.section === "cut") Cut.open()
    model: Cut.list
    header: Item {
        width: root.wide; height: 330
        Column { y: 104; width: Math.min(620, parent.width * 0.6); spacing: 10
            transform: Translate { x: root.stage.lean.x * -14; y: root.stage.lean.y * -8 }
            Text { text: "DevilCut"; color: Ui.ink; font.pixelSize: 46; font.weight: Font.Light }
            Text { width: parent.width; wrapMode: Text.Wrap; lineHeight: 1.3; color: Ui.ink; opacity: 0.8; font.pixelSize: 15; text: qsTr("Склейте видео, положите под них песню, и склейки сами встанут под её удары.") }
            Item { width: 1; height: 8 }
            Row { spacing: 10; Pill { main: true; name: "plus"; label: qsTr("Новый проект"); onClicked: Cut.fresh() } Pill { name: "folder"; label: qsTr("Начать с файлов"); onClicked: Ui.pick("cutFiles") } }
        }
        // A strip of film goes off into the distance.
        Item { x: parent.width * 0.62; y: 84; width: parent.width * 0.38; height: 200
            Repeater { model: Vault.items.filter(one => one.kind === "video" && !one.gone).slice(0, 5)
                Item { id: shot; required property var modelData; required property int index; readonly property real turn: index + root.stage.lean.x * 0.5
                    z: 10 - index; width: 250; height: 141; x: 20 + turn * 62; y: 24 + index * 5 + root.stage.lean.y * -8; scale: 1 - index * 0.11; opacity: 1 - index * 0.16
                    transform: Rotation { origin.x: 0; origin.y: 70; axis { x: 0; y: 1; z: 0 } angle: -28 - root.stage.lean.x * 10 }
                    Cover { anchors.fill: parent; radius: 18; picture: Vault.face(shot.modelData); rim: 0.8 } } } }
    }
    delegate: Item {
        id: card
        required property var modelData
        readonly property var project: modelData.data
        width: root.cellWidth; height: root.cellHeight
        Accessible.role: Accessible.ListItem; Accessible.name: project.name || qsTr("Без названия"); Accessible.onPressAction: Cut.edit(modelData.id)
        Item {
            id: art
            width: parent.width - 20; height: Math.round(width * 9 / 16)
            property real tx: over.hovered ? (over.point.position.x / width - 0.5) * 9 : 0
            property real ty: over.hovered ? (0.5 - Math.min(1, over.point.position.y / height)) * 7 : 0
            Behavior on tx { SmoothedAnimation { velocity: -1; duration: 220 } } Behavior on ty { SmoothedAnimation { velocity: -1; duration: 220 } }
            transform: [Rotation { origin.x: art.width / 2; origin.y: art.height / 2; axis { x: 0; y: 1; z: 0 } angle: art.tx }, Rotation { origin.x: art.width / 2; origin.y: art.height / 2; axis { x: 1; y: 0; z: 0 } angle: art.ty }]
            scale: tap.pressed ? 0.97 : over.hovered ? 1.02 : 1; Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
            readonly property var keys: card.project.clips.map(one => one.key).filter((key, n, all) => all.indexOf(key) === n).slice(0, 3)
            // The first film large, the next ones look out from behind it.
            Repeater { model: art.keys
                Cover { required property string modelData; required property int index; readonly property int back: index; z: -index; x: back * 16; y: back * -9; width: art.width - (art.keys.length - 1) * 16; height: art.height; scale: 1 - back * 0.06; transformOrigin: Item.Right; radius: 18; picture: Vault.face(Vault.map.get(modelData) ?? null); rim: 0.5; opacity: 1 - back * 0.3 } }
            Rectangle { anchors.right: parent.right; anchors.rightMargin: 12 + (art.keys.length - 1) * 16; anchors.bottom: parent.bottom; anchors.bottomMargin: 10; width: lasting.width + 14; height: 21; radius: 8; color: "#b0000000"; Text { id: lasting; anchors.centerIn: parent; text: Sums.clock(Sums.total(Sums.layout(card.project.clips))); color: "white"; font.pixelSize: 12 } }
        }
        Column { x: 2; y: art.height + 11; width: parent.width - 64; spacing: 3
            Text { width: parent.width; elide: Text.ElideRight; text: card.project.name || qsTr("Без названия"); color: Ui.ink; font.pixelSize: 15; font.weight: Font.DemiBold; textFormat: Text.PlainText }
            Text { width: parent.width; elide: Text.ElideRight; color: Ui.soft; font.pixelSize: 13; text: Ui.plural(card.project.clips.length, qsTr("клип"), qsTr("клипа"), qsTr("клипов")) + (card.project.music ? qsTr(" · с музыкой") : "") + (card.modelData.theirs ? qsTr(" · из Deviload") : "") } }
        HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: point => { if (trash.visible && trash.contains(trash.mapFromItem(card, point.position))) return; Cut.edit(card.modelData.id) } }
        Press { id: trash; visible: !card.modelData.theirs; opacity: over.hovered ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 150 } } x: parent.width - 60; y: art.height + 12; name: "trash"; tip: qsTr("Удалить проект"); onClicked: Cut.forget(card.modelData.id) }
    }
}

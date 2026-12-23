import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import "morph.mjs" as Sums
// The converter's page. Empty, it is a ring of formats turning around the place where files are thrown.
Item {
    id: root
    required property var stage
    readonly property real wide: Math.min(1360, width - 72)
    readonly property real side: (width - wide) / 2
    readonly property bool full: Morph.files.length > 0
    Component.onCompleted: if (Ui.section === "convert") Morph.open()

    // ---- Nothing yet
    Item {
        id: hall
        anchors.fill: parent; opacity: root.full ? 0 : 1; visible: opacity > 0; enabled: !root.full; Behavior on opacity { NumberAnimation { duration: 260 } }
        scale: root.full ? 0.94 : 1; Behavior on scale { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
        readonly property real middle: (height - 110) / 2 + 10
        // The ring has its own clock, in step with the display: the window's one rests at twenty a second.
        property real turn: 0
        FrameAnimation { running: hall.visible && !root.full && root.stage.awake; onTriggered: hall.turn = (hall.turn + Math.min(frameTime, 0.05) * 0.12) % 6.2831853 }
        Repeater {
            model: ["MP4", "MP3", "GIF", "MOV", "FLAC", "WebP", "MKV", "WAV", "JPG", "WebM", "M4A", "AVIF"]
            Item {
                id: tile
                required property string modelData
                required property int index
                readonly property real angle: index / 12 * 6.2831853 + hall.turn + root.stage.lean.x * 0.25
                readonly property real deep: Math.sin(angle)          // 1 is nearest
                width: 108; height: 68; z: deep > 0 ? 3 : 1
                x: hall.width / 2 + Math.cos(angle) * Math.min(560, hall.width * 0.41) - width / 2
                y: hall.middle + deep * (Math.min(212, hall.height * 0.27) + root.stage.lean.y * 22) - height / 2 + 6
                scale: 0.8 + deep * 0.24; opacity: 0.6 + deep * 0.36
                RectangularShadow { anchors.fill: parent; radius: 20; blur: 30; offset.y: 12; color: Ui.light ? "#30402010" : "#70000000" }
                Rectangle { anchors.fill: parent; radius: 20; color: Qt.tint(Ui.panel, Qt.alpha(tile.index % 3 === 0 ? Ui.red : tile.index % 3 === 1 ? Ui.high : Ui.deep, Ui.light ? 0.16 : 0.24)); border.color: Ui.line }
                Text { anchors.centerIn: parent; text: tile.modelData; color: Ui.ink; font.pixelSize: 19; font.weight: Font.DemiBold }
            }
        }
        Column {
            z: 2; anchors.horizontalCenter: parent.horizontalCenter; y: hall.middle - height / 2; spacing: 12; width: Math.min(560, parent.width - 80)
            transform: Translate { x: root.stage.lean.x * -14; y: root.stage.lean.y * -8 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: Morph.reading ? qsTr("Смотрю файлы…") : "DevilConvert"; color: Ui.ink; font.pixelSize: 46; font.weight: Font.Light }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; lineHeight: 1.3; color: Ui.ink; opacity: 0.8; font.pixelSize: 15; text: qsTr("Бросьте сюда видео, музыку или фото. Исходные файлы не меняются.") }
            Item { width: 1; height: 6 }
            Row { anchors.horizontalCenter: parent.horizontalCenter; spacing: 10; Pill { main: true; name: "plus"; label: qsTr("Выбрать файлы"); onClicked: Ui.pick("morphFiles") } Pill { name: "folder"; label: qsTr("Целую папку"); onClicked: Ui.pick("morphFolder") } }
        }
    }

    // ---- The work table
    Item {
        id: table
        x: root.side; y: 58; width: root.wide; height: root.height - 58 - 124
        opacity: root.full ? 1 : 0; visible: opacity > 0; enabled: root.full; Behavior on opacity { NumberAnimation { duration: 300 } }
        readonly property real left_: width - panel.width - 26
        MorphSide { id: look; stage: root.stage; width: parent.left_; height: Math.round(Math.min(width * 9 / 16, parent.height * 0.54)) }
        Item {
            y: look.height + 16; width: parent.left_; height: 36
            Text { anchors.verticalCenter: parent.verticalCenter; text: Morph.reading ? qsTr("Смотрю файлы…") : Ui.plural(Morph.files.length, qsTr("файл"), qsTr("файла"), qsTr("файлов")); color: Ui.ink; font.pixelSize: 17; font.weight: Font.DemiBold }
            Row { anchors.right: parent.right; spacing: 4
                Press { name: "plus"; tip: qsTr("Добавить файлы"); onClicked: Ui.pick("morphFiles") }
                Press { name: "folder"; tip: qsTr("Добавить папку"); onClicked: Ui.pick("morphFolder") }
                Press { visible: !Morph.busy && Morph.broken.length > 0; name: "loop"; tip: qsTr("Повторить неудачные"); onClicked: { Morph.retry(); Morph.start() } }
                Press { visible: Morph.files.some(one => one.state === "done"); name: "check"; tip: qsTr("Убрать готовые из списка"); onClicked: Morph.clear(true) }
                Press { enabled: !Morph.busy; name: "trash"; tip: qsTr("Очистить список. Файлы останутся на диске"); onClicked: Morph.clear(false) } }
        }
        ListView {
            id: list
            y: look.height + 58; width: parent.left_; height: parent.height - y; clip: true; spacing: 8; bottomMargin: 8; boundsBehavior: Flickable.StopAtBounds; cacheBuffer: 400
            model: Morph.rows
            ScrollBar.vertical: Scroll {}
            delegate: MorphRow { required property var model; key: model.file; width: list.width - 14 }
            add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 240 } NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: 320; easing.type: Easing.OutCubic } }
            remove: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 160 } }
            displaced: Transition { NumberAnimation { property: "y"; duration: 320; easing.type: Easing.OutCubic } NumberAnimation { properties: "opacity,scale"; to: 1; duration: 120 } }
        }
        MorphPanel { id: panel; anchors.right: parent.right; width: Math.max(372, Math.min(430, parent.width * 0.33)); height: parent.height }
    }
}

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import "morph.mjs" as Sums
// The converter's page: a home while there is nothing to do, and then a work table with the files, the look and the choice.
Item {
    id: root
    required property var stage
    readonly property real wide: width - 2 * Ui.margin
    readonly property bool full: Morph.seen_ > 0
    Component.onCompleted: if (Ui.section === "convert") Morph.open()

    Row {
        x: Ui.margin; y: Ui.browY; spacing: 10; z: 1
        Pill { height: Ui.brow; main: !root.full; name: "plus"; label: root.full ? qsTr("Добавить файлы") : qsTr("Выбрать файлы"); onClicked: Ui.pick("morphFiles") }
        Pill { height: Ui.brow; name: "folder"; label: qsTr("Целую папку"); onClicked: Ui.pick("morphFolder") }
    }
    // Nothing yet: what can be made here, of what, and what was made last
    Loader { id: empty; anchors.fill: parent; active: !root.full || opacity > 0; opacity: root.full ? 0 : 1; visible: opacity > 0; enabled: !root.full; Behavior on opacity { NumberAnimation { duration: 167 } } sourceComponent: MorphHome {} }

    // ---- The work table
    Item {
        id: table
        x: Ui.margin; y: Ui.head - 8; width: root.wide; height: root.height - y - Ui.bar - 2 * Ui.frame - 8
        opacity: root.full ? 1 : 0; visible: opacity > 0; enabled: root.full; Behavior on opacity { NumberAnimation { duration: 300 } }
        readonly property real left_: width - panel.width - 26
        MorphSide { id: look; stage: root.stage; width: parent.left_; height: Math.round(Math.min(width * 9 / 16, parent.height * 0.54)) }
        Item {
            y: look.height + 16; width: parent.left_; height: 36
            Text { anchors.verticalCenter: parent.verticalCenter; text: Morph.reading ? qsTr("Смотрю файлы…") : Ui.plural(Morph.seen_, qsTr("файл"), qsTr("файла"), qsTr("файлов")); color: Ui.ink; font.pixelSize: 16; font.weight: Font.DemiBold }
            Row { anchors.right: parent.right; spacing: 4
                Press { visible: !Morph.busy && Morph.broken.length > 0; name: "loop"; tip: qsTr("Повторить неудачные"); onClicked: { Morph.retry(); Morph.start() } }
                Press { visible: Morph.files.some(one => one.state === "done"); name: "check"; tip: qsTr("Убрать готовые из списка"); onClicked: Morph.clear(true) }
                Press { enabled: !Morph.busy; name: "trash"; tip: qsTr("Очистить список. Файлы останутся на диске"); onClicked: Morph.clear(false) } }
        }
        ListView {
            id: list
            y: look.height + 58; width: parent.left_; height: parent.height - y; clip: true; bottomMargin: 8; boundsBehavior: Flickable.StopAtBounds; cacheBuffer: 400
            model: Morph.rows
            ScrollBar.vertical: Scroll {}
            delegate: Item { required property var model; readonly property bool on: !Morph.only || Morph.byId[model.file]?.kind === Morph.only; visible: on; width: list.width - 14; height: on ? line_.height + 8 : 0; MorphRow { id: line_; key: parent.model.file; width: parent.width } }
            add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 240 } NumberAnimation { property: "scale"; from: 0.97; to: 1; duration: 250; easing.type: Easing.OutCubic } }
            remove: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 160 } }
            displaced: Transition { NumberAnimation { property: "y"; duration: 250; easing.type: Easing.OutCubic } NumberAnimation { properties: "opacity,scale"; to: 1; duration: 120 } }
        }
        MorphPanel { id: panel; anchors.right: parent.right; width: Math.max(372, Math.min(430, parent.width * 0.33)); height: parent.height }
    }
}

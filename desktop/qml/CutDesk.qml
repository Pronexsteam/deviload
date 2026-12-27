import QtQuick
// Everything around the picture: the project's name and tools above, the shelf, the panel and the line.
Item {
    id: root
    required property Item behind
    required property var stage
    property bool on: false
    // The panes slide out to their own sides when only the picture is wanted.
    readonly property bool up: on && !Cut.full
    property real gone: up ? 0 : 1
    Behavior on gone { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
    visible: gone < 1; enabled: up; opacity: 1 - gone * 0.6
    readonly property alias line: line
    Row {
        x: 16; y: Ui.browY - root.gone * 70; spacing: 8
        Glass { width: Ui.brow; height: Ui.brow; radius: Ui.brow / 2; behind: root.behind; Press { anchors.centerIn: parent; name: "left"; tip: qsTr("К проектам"); onClicked: Cut.leave() } }
        Glass { width: 250; height: Ui.brow; radius: Ui.brow / 2; behind: root.behind
            Entry { id: name; anchors.fill: parent; hint: qsTr("Название проекта"); limit: 60; readonly property string now: Cut.project.name; onNowChanged: if (text !== now) text = now; Component.onCompleted: text = now; onTyped: value => { Cut.begin(); Cut.set_({ name: value }); Cut.typed() } onAccepted: { Cut.end(); root.forceActiveFocus() } } }
        Glass { width: 84; height: Ui.brow; radius: Ui.brow / 2; behind: root.behind
            Row { anchors.centerIn: parent; spacing: 4
                Press { name: "undo"; tip: qsTr("Отменить (Ctrl+Z)"); enabled: Cut.past.length > 0; opacity: enabled || Ui.covered ? 1 : 0.35; onClicked: Cut.undo() }
                Press { name: "redo"; tip: qsTr("Вернуть (Ctrl+Y)"); enabled: Cut.ahead.length > 0; opacity: enabled || Ui.covered ? 1 : 0.35; onClicked: Cut.redo() } } }
        Glass { visible: Cut.lost > 0; width: lost.width + 32; height: Ui.brow; radius: Ui.brow / 2; behind: root.behind
            Text { id: lost; anchors.centerIn: parent; text: qsTr("Файлов нет на месте: ") + Cut.lost; color: Ui.high; font.pixelSize: 13; font.weight: Font.Medium } }
    }
    Pill { anchors.right: parent.right; anchors.rightMargin: 16; y: Ui.browY - root.gone * 70; height: Ui.brow; main: true; name: "load"; enabled: Cut.project.clips.length > 0; label: Cut.saving ? qsTr("Сохраняю ") + Math.round(Cut.part * 100) + "%" : qsTr("Сохранить видео"); onClicked: Cut.saver() }
    Glass { x: 16 - root.gone * 320; y: Ui.head - 12; width: 250; height: root.height - Cut.desk - 20 - 14 - y; radius: 20; behind: root.behind; dark: 0.5
        CutShelf { anchors.fill: parent; onDropped: { const got = Cut.carry, at = line.place, spot = got && Cut.scene ? Cut.scene.mapFromItem(null, got.x, got.y) : null; Cut.carry = null; if (got && at < 0 && spot && Cut.scene.contains(spot) && Vault.map.get(got.key)?.kind !== "audio") { Cut.project.clips.length ? Cut.putLayer(got.key, { x: spot.x / Cut.scene.width, y: spot.y / Cut.scene.height }) : Cut.put([got.key]); return } if (got && at >= 0) Vault.map.get(got.key)?.kind === "audio" ? Cut.setMusic(got.key) : Cut.put([got.key], at) } } }
    Glass { x: root.width - 16 - 310 + root.gone * 380; y: Ui.head - 12; width: 310; height: root.height - Cut.desk - 20 - 14 - y; radius: 20; behind: root.behind; dark: 0.5; CutPanel { anchors.fill: parent } }
    Glass { x: 16; y: root.height - Cut.desk - 20 + root.gone * (Cut.desk + 60); width: root.width - 32; height: Cut.desk; radius: 20; behind: root.behind; dark: 0.7
        CutLine { id: line; anchors.fill: parent }
        MouseArea { width: parent.width; height: 8; y: -4; cursorShape: Qt.SizeVerCursor; preventStealing: true; property real from; property real tall
            onPressed: mouse => { from = mapToItem(null, 0, mouse.y).y; tall = Cut.desk }
            onPositionChanged: mouse => { if (pressed) Cut.desk = Math.max(236, Math.min(root.height * 0.55, tall + from - mapToItem(null, 0, mouse.y).y)) }
            onReleased: Store.set("cutDesk", Cut.desk) } }
    // A file in the hand.
    Rectangle { visible: !!Cut.carry; x: (Cut.carry?.x ?? 0) - 44 - (root.parent?.x ?? 0); y: (Cut.carry?.y ?? 0) - 26; width: 88; height: 52; radius: 10; color: Ui.sheet; border.color: Ui.key; opacity: 0.94
        Cover { anchors.fill: parent; anchors.margins: 3; radius: 7; picture: Cut.carry ? Vault.face(Vault.map.get(Cut.carry.key)) : "" } }
}

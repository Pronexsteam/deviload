import QtQuick
// How far the download of a song is. It stands where the artist's name was, so nothing in the row moves.
Item {
    id: root
    property var item: null
    property real longest: 200
    readonly property int turn: item && Perks.saving.length ? Perks.saving.findIndex(one => one.id === item.id) : -1
    readonly property bool on: turn >= 0
    readonly property real part: turn === 0 ? Perks.part : -1
    visible: on; height: 17
    Accessible.role: Accessible.ProgressBar; Accessible.name: word.text
    Rectangle {
        id: groove
        visible: root.turn === 0; anchors.verticalCenter: parent.verticalCenter
        width: Math.max(40, Math.min(root.longest, root.width - 96)); height: 4; radius: 2; color: Ui.wash(0.16)
        // Before the first number and after the last one nobody knows how long it takes: a light walks along instead.
        readonly property bool blind: root.part < 0 || root.part >= 1
        clip: true
        Rectangle { id: walker; visible: groove.blind; width: groove.width * 0.34; height: 4; radius: 2; color: Ui.red
            NumberAnimation on x { running: root.turn === 0 && groove.blind; from: -groove.width * 0.34; to: groove.width; duration: 1100; loops: Animation.Infinite; easing.type: Easing.InOutQuad } }
        Rectangle { visible: !groove.blind; height: 4; radius: 2; color: Ui.red; width: root.part <= 0 ? 0 : Math.max(4, parent.width * Math.min(1, root.part)); Behavior on width { enabled: root.on; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } } }
    }
    Text { id: word; x: groove.visible ? groove.width + 10 : 0; width: root.width - x; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; color: Ui.soft; font.pixelSize: 12; font.features: Ui.digits
        text: root.turn > 0 ? qsTr("Ждёт очереди") : root.part < 0 ? qsTr("Начинаю") : root.part >= 1 ? qsTr("Готовлю файл") : Math.round(root.part * 100) + " %" }
}

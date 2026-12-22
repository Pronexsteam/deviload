import QtQuick
// Where to go, and the listener's playlists. It narrows to a strip of signs and covers: by its button, by its edge
// carried with the mouse, or by Ctrl+B. Its width is given from outside, one number for the panel and the page beside it.
Glass {
    id: root
    radius: 26
    readonly property real open: Math.max(0, Math.min(1, (width - 130) / 80))      // the words are gone before the edge reaches them
    readonly property real room: Ui.sideWide - 24 - 10
    readonly property var places: [["home", "home", qsTr("Главная")], ["library", "list", qsTr("Библиотека")], ["liked", "heart", qsTr("Избранное")], ["saved", "load", qsTr("Скачанное")], ["history", "clock", qsTr("История")], ["more", "more", qsTr("Возможности")], ["themes", "theme", qsTr("Темы")], ["settings", "gear", qsTr("Настройки")]]
    readonly property int at: places.findIndex(one => one[0] === Ui.page.name)
    property bool carried: grip.active
    onAtChanged: mark.settle()
    Item {
        x: 12; y: 12; width: root.width - 24; height: 332; clip: true
        Marker {
            id: mark
            vertical: true; radius: 19; opacity: root.at >= 0 ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 200 } }
            function settle() { if (root.at >= 0) go(root.at * 42, root.at * 42 + 38) }
            Component.onCompleted: settle()
        }
        Column { width: parent.width; spacing: 4; Repeater { model: root.places; SideRow { required property var modelData; own: false; said: root.open; room: root.room; icon: modelData[1]; label: modelData[2]; on: Ui.page.name === modelData[0]; onClicked: Ui.open(modelData[0]) } } }
    }
    Rectangle { x: 20; y: 354; width: root.width - 40; height: 1; color: Ui.line }
    Text { x: 24; y: 370; visible: opacity > 0; opacity: root.open; text: qsTr("Плейлисты"); color: Ui.soft; font.pixelSize: 12; font.weight: Font.DemiBold }
    Press { x: root.width - width - 12 - (1 - root.fold) * 9; y: 361; name: "panel"; side: 20; tip: Ui.slim ? qsTr("Развернуть") : qsTr("Свернуть"); onClicked: Ui.fold(!Ui.slim) }
    readonly property real fold: Math.max(0, Math.min(1, (width - 76) / 120))
    ListView {
        id: list
        x: 12; y: 402; width: root.width - 24; height: parent.height - y - 12; clip: true; spacing: 4; model: Music.lists; layer.enabled: contentHeight > height && !atYEnd; layer.effect: Under { from: 0; to: 0; low: 34 }
        boundsBehavior: Flickable.StopAtBounds
        delegate: SideRow {
            id: one
            required property var modelData
            width: ListView.view.width; said: root.open; room: root.room; label: modelData.title; note: Ui.plural(modelData.songs.length, qsTr("песня"), qsTr("песни"), qsTr("песен"))
            images: Music.faces(modelData.songs)
            on: Ui.page.name === "own" && Ui.page.about?.id === modelData.id
            onClicked: Ui.open("own", { id: modelData.id })
            onAsked: at => Ui.menu(null, { choices: () => root.deeds(one.modelData) }, at)
        }
    }
    function deeds(list) {
        return [["play", qsTr("Слушать"), () => { Music.shuffled = false; Music.play(list.songs, 0) }], ["shuffle", qsTr("Вперемешку"), () => { Music.shuffled = true; Music.play(list.songs, Math.floor(Math.random() * list.songs.length)) }],
            ["list", qsTr("В конец очереди"), () => Music.playLast(list.songs)], ["load", qsTr("Скачать"), () => Perks.saveAll(list.songs)],
            ["trash", qsTr("Удалить плейлист"), () => { Music.dropList(list.id); if (Ui.page.name === "own" && Ui.page.about?.id === list.id) Ui.open("library"); Music.undo(qsTr("Плейлист «") + list.title + qsTr("» удалён"), () => Music.putList(list)) }]]
    }
    // The edge itself.
    Item {
        x: root.width - 5; width: 16; y: 26; height: root.height - 52
        Rectangle { anchors.centerIn: parent; width: 4; height: grip.active ? 74 : 46; radius: 2; color: grip.active ? Ui.red : Ui.wash(0.5); opacity: edge.hovered || grip.active ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 180 } } Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } } }
        HoverHandler { id: edge; margin: 2; cursorShape: Qt.SizeHorCursor }
        DragHandler {
            id: grip
            target: null; yAxis.enabled: false; cursorShape: Qt.SizeHorCursor
            property real from: 0
            onActiveChanged: { if (active) from = root.width; else Ui.keepSide() }
            onActiveTranslationChanged: if (active) Ui.carry(from + (centroid.scenePosition.x - centroid.scenePressPosition.x))
        }
        TapHandler { onDoubleTapped: Ui.fold(!Ui.slim) }
    }
}

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
// What can be done with a song, by its dots or the right button.
Popup {
    id: root
    property var item: null
    property var about: ({})
    property bool lists: false
    property bool hides: false
    padding: 8; width: 268; modal: true; dim: false; focus: true
    background: Item {
        RectangularShadow { anchors.fill: parent; radius: 22; blur: 40; offset.y: 14; color: "#90000000"; cached: true }
        Rectangle { anchors.fill: parent; color: Ui.sheet; radius: 22; border.color: Ui.line }
        Gem { anchors.fill: parent; radius: 22; body: 0.35 }
    }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 } NumberAnimation { property: "scale"; from: 0.82; to: 1; duration: 300; easing.type: Easing.OutBack; easing.overshoot: 0.9 } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 110 } NumberAnimation { property: "scale"; to: 0.94; duration: 110 } }
    function show(song, where, at) { item = song; about = where ?? {}; lists = hides = false; x = Math.min(at.x, parent.width - width - 12); y = Math.max(12, Math.min(at.y, parent.height - Math.min(476, choices.length * 40 + 28)))
        // It grows out of the place that was pressed.
        transformOrigin = at.y > y + 40 ? (at.x > x + 40 ? Popup.BottomRight : Popup.BottomLeft) : at.x > x + 40 ? Popup.TopRight : Popup.TopLeft; list.currentIndex = -1; open() }
    readonly property var choices: about.choices ? about.choices() : !item ? [] : hides
        ? [["left", qsTr("Назад"), () => { hides = false; return true }], ["note", qsTr("Эту песню"), () => { Music.shun([item.id], [], item); Music.undo(qsTr("Эту песню больше не предложу"), () => Music.forgive(item.id)) }]]
            .concat(Array.from(item.artists ?? []).slice(0, 3).map(name => ["person", name, () => { Music.shun([], [name]); Music.undo(name + qsTr(": больше не предложу"), () => Music.forgive(name.toLowerCase())) }]))
        : lists
        ? [["left", qsTr("Назад"), () => { lists = false; return true }]].concat(Music.lists.map(list => ["list", list.title, () => Music.addTo(list.id, item)]), [["plus", qsTr("Новый плейлист"), () => Music.addTo(Music.newList(qsTr("Мой плейлист ") + (Music.lists.length + 1)), item)]])
        : [
            ["after", qsTr("Сыграть следующей"), () => Music.playNext([item])],
            ["list", qsTr("В конец очереди"), () => Music.playLast([item])],
            [Music.isLiked(item) ? "loved" : "heart", Music.isLiked(item) ? qsTr("Убрать из избранного") : qsTr("В избранное"), () => Music.like(item)],
            ["plus", qsTr("В плейлист…"), () => { lists = true; return true }],
            Files.has(item) ? ["folder", qsTr("Показать файл"), () => System.reveal(Files.twin(item).file)] : ["load", qsTr("Скачать MP3"), () => Perks.save(item)],
        ].concat(Files.own(item) ? [] : [["wave", qsTr("Похожие песни"), () => Music.playAlone(item)], ["hide", qsTr("Не предлагать"), () => { hides = true; return true }]], about.list ? [["trash", qsTr("Убрать из плейлиста"), () => Music.takeFrom(about.list, item)]] : [],
            Files.own(item) ? [] : [["link", qsTr("Скопировать ссылку"), () => { System.copyText("https://music.youtube.com/watch?v=" + item.id); Music.said(qsTr("Ссылка скопирована")) }]],
            item.artists?.length ? [["person", item.artists[0], () => Ui.open("search", { text: item.artists[0], filter: "artists" })]] : [])
    contentItem: ListView {
        id: list
        highlightFollowsCurrentItem: false; currentIndex: -1
        highlight: Gem { body: 0.8; radius: 14; width: 252; height: 40; y: list.currentItem?.y ?? 0; opacity: list.currentIndex >= 0 ? 1 : 0; Behavior on y { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } } }
        implicitHeight: Math.min(contentHeight, 460); model: root.choices; clip: true; boundsBehavior: Flickable.StopAtBounds
        delegate: Item {
            id: entry
            required property var modelData
            required property int index
            width: 252; height: 40
            transform: Translate { id: lift }
            Component.onCompleted: { opacity = 0; lift.x = -14; come.start() }
            SequentialAnimation { id: come; PauseAnimation { duration: 30 + entry.index * 22 } ParallelAnimation { NumberAnimation { target: entry; property: "opacity"; to: 1; duration: 160 } NumberAnimation { target: lift; property: "x"; to: 0; duration: 280; easing.type: Easing.OutCubic } } }
            Gem { anchors.fill: parent; radius: 14; body: 0; hand: over; press: tap; lit: false }
            Icon { x: 12; anchors.verticalCenter: parent.verticalCenter; visible: !!name; name: entry.modelData[0]; side: 18; ink: over.hovered ? "ink" : "soft" }
            Text { x: 42; width: 200; anchors.verticalCenter: parent.verticalCenter; text: entry.modelData[1]; color: Ui.ink; font.pixelSize: 14; elide: Text.ElideRight; textFormat: Text.PlainText }
            HoverHandler { id: over; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) list.currentIndex = entry.index }
            TapHandler { id: tap; onTapped: { if (entry.modelData[2]() !== true) root.close() } }
        }
    }
}

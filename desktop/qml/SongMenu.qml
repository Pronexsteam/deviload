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
        RectangularShadow { anchors.fill: parent; radius: 14; blur: 40; offset.y: 14; color: "#80000000"; cached: true }
        Sheet { anchors.fill: parent; lift: parent.parent; radius: 14 }
    }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140 } NumberAnimation { property: "scale"; from: 0.82; to: 1; duration: 300; easing.type: Easing.OutBack; easing.overshoot: 0.9 } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 110 } NumberAnimation { property: "scale"; to: 0.94; duration: 110 } }
    function show(song, where, at) { item = song; about = where ?? {}; lists = about.lists === true; hides = false; x = Math.min(at.x, parent.width - width - 12); y = Math.max(12, Math.min(at.y, parent.height - Math.min(516, choices.filter(one => one).length * 40 + choices.filter(one => !one).length * 13 + 28)))
        // It grows out of the place that was pressed.
        transformOrigin = at.y > y + 40 ? (at.x > x + 40 ? Popup.BottomRight : Popup.BottomLeft) : at.x > x + 40 ? Popup.TopRight : Popup.TopLeft; list.currentIndex = -1; open() }
    readonly property var choices: about.choices ? about.choices() : !item ? [] : hides
        ? [["left", qsTr("Назад"), () => { hides = false; return true }], ["note", qsTr("Эту песню"), () => { Music.shun([item.id], [], item); Music.undo(qsTr("Эту песню больше не предложу"), () => Music.forgive(item.id)) }]]
            .concat(Array.from(item.artists ?? []).slice(0, 3).map(name => ["person", name, () => { Music.shun([], [name]); Music.undo(name + qsTr(": больше не предложу"), () => Music.forgive(name.toLowerCase())) }]))
        : lists
        ? (about.lists ? [] : [["left", qsTr("Назад"), () => { lists = false; return true }]]).concat(Music.lists.map(list => list.songs.some(song => song.id === item.id) ? ["check", list.title, () => { Music.takeFrom(list.id, item); Music.said(qsTr("Убрано из «") + list.title + "»") }] : ["list", list.title, () => Music.addTo(list.id, item)]), [["plus", qsTr("Новый плейлист"), () => Music.addTo(Music.newList(qsTr("Мой плейлист ") + (Music.lists.length + 1)), item)]])
        : [
            ["after", qsTr("Сыграть следующей"), () => Music.playNext([item])],
            ["list", qsTr("В конец очереди"), () => Music.playLast([item])],
            null,
            [Music.isLiked(item) ? "loved" : "heart", Music.isLiked(item) ? qsTr("Убрать из избранного") : qsTr("В избранное"), () => Music.like(item)],
            ["plus", qsTr("В плейлист…"), () => { lists = true; return true }],
            Perks.saving.some(one => one.id === item.id) ? ["close", qsTr("Остановить скачивание"), () => Perks.stop(item)] : Files.has(item) ? ["folder", qsTr("Показать файл"), () => System.reveal(Files.twin(item).file)] : ["load", Perks.kind === "m4a" ? qsTr("Скачать") : qsTr("Скачать MP3"), () => Perks.save(item)],
        ].concat(!Files.own(item) && Files.has(item) && !Files.own(Files.twin(item)) ? [["trash", qsTr("Удалить файл"), () => Files.erase(item)]] : [], [null], Files.own(item) ? [] : [["wave", qsTr("Похожие песни"), () => Music.playAlone(item)], ["hide", qsTr("Не предлагать"), () => { hides = true; return true }]], about.list ? [["trash", qsTr("Убрать из плейлиста"), () => Music.takeFrom(about.list, item)]] : [],
            Files.own(item) ? [] : [["link", qsTr("Скопировать ссылку"), () => { System.copyText("https://music.youtube.com/watch?v=" + item.id); Music.said(qsTr("Ссылка скопирована")) }]],
            item.artists?.length ? [["person", item.artists[0], () => Ui.open("search", { text: item.artists[0], filter: "artists" })]] : [], Music.release(item) && !Files.own(item) ? [["disc", Music.release(item), () => Ui.open("search", { text: (item.artists?.[0] ?? "") + " " + Music.release(item), filter: "albums" })]] : [])
    contentItem: ListView {
        id: list
        highlightFollowsCurrentItem: false; currentIndex: -1
        highlight: Gem { body: 1; radius: 12; width: 252; height: 40; y: list.currentItem?.y ?? 0; opacity: list.currentIndex >= 0 ? 1 : 0; Behavior on y { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } } }
        implicitHeight: Math.min(contentHeight, 500); model: root.choices; clip: true; boundsBehavior: Flickable.StopAtBounds
        delegate: Item {
            id: entry
            required property var modelData
            required property int index
            width: 252; height: modelData ? 40 : index === list.count - 1 ? 0 : 13
            Rectangle { visible: !entry.modelData; x: 12; width: parent.width - 24; height: 1; anchors.verticalCenter: parent.verticalCenter; color: Ui.wash(0.10) }
            transform: Translate { id: lift }
            Component.onCompleted: { opacity = 0; lift.x = -14; come.start() }
            SequentialAnimation { id: come; PauseAnimation { duration: 30 + entry.index * 22 } ParallelAnimation { NumberAnimation { target: entry; property: "opacity"; to: 1; duration: 160 } NumberAnimation { target: lift; property: "x"; to: 0; duration: 280; easing.type: Easing.OutCubic } } }
            Gem { visible: !!entry.modelData; anchors.fill: parent; radius: 12; body: 0; hand: over; press: tap; lit: false }
            Icon { x: 12; anchors.verticalCenter: parent.verticalCenter; visible: !!name; name: entry.modelData?.[0] ?? ""; side: 18; ink: over.hovered ? "ink" : "soft" }
            Text { x: 42; width: 200; anchors.verticalCenter: parent.verticalCenter; text: entry.modelData?.[1] ?? ""; color: Ui.ink; font.pixelSize: 14; elide: Text.ElideRight; textFormat: Text.PlainText }
            HoverHandler { id: over; enabled: !!entry.modelData; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) list.currentIndex = entry.index }
            TapHandler { id: tap; enabled: !!entry.modelData; onTapped: { const menu = root; if (entry.modelData[2]() !== true) menu.close() } }
        }
    }
}

import QtQuick
import QtQuick.Controls.Basic
Flickable {
    id: root
    property bool later: false
    Component.onCompleted: Files.ask()
    contentHeight: body.height + 240; boundsBehavior: Flickable.StopAtBounds
    readonly property var cards: [{ id: "liked", kind: "liked", title: qsTr("Избранное"), subtitle: Ui.plural(Music.liked.length, qsTr("песня"), qsTr("песни"), qsTr("песен")), image: Music.liked[0]?.image ?? "", images: Music.faces(Music.liked) }]
        .concat(Music.lists.map(list => ({ id: list.id, kind: "own", title: list.title, subtitle: Ui.plural(list.songs.length, qsTr("песня"), qsTr("песни"), qsTr("песен")), image: Music.faces(list.songs)[0] ?? "", images: Music.faces(list.songs) })))
    Column {
        id: body
        y: 104; width: root.width - 24; spacing: 24
        Text { text: qsTr("Библиотека"); color: Ui.ink; font.pixelSize: 40; font.weight: Font.Light }
        Row { spacing: 10
        Pill { name: "link"; label: Bring.running ? qsTr("Переношу ") + Bring.done + qsTr(" из ") + Bring.total : qsTr("Перенос музыки"); onClicked: Ui.open("bring") }
            Pill { name: "phone"; label: qsTr("Синхронизация с iPhone"); onClicked: Ui.aside("sync") } }
        Item {
            visible: !!Files.waiting && (Files.waiting.songs > 0 || Files.waiting.lists.length > 0) && !root.later
            width: Math.min(parent.width, 860); height: 92
            Gem { anchors.fill: parent; radius: 24; body: 0.8; accent: Ui.red }
            Icon { x: 24; anchors.verticalCenter: parent.verticalCenter; name: "heart"; ink: "red"; side: 28 }
            Column { x: 70; width: parent.width - 330; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                Text { text: qsTr("Ваша музыка из Deviload"); color: Ui.ink; font.pixelSize: 16; font.weight: Font.DemiBold }
                Text { width: parent.width; elide: Text.ElideRight; color: Ui.soft; font.pixelSize: 13; text: Files.waiting ? [Files.waiting.liked.length ? Ui.plural(Files.waiting.liked.length, qsTr("лайк"), qsTr("лайка"), qsTr("лайков")) : "", Files.waiting.lists.length ? Ui.plural(Files.waiting.lists.length, qsTr("плейлист"), qsTr("плейлиста"), qsTr("плейлистов")) : ""].filter(one => one).join(qsTr(" и ")) + qsTr(", копия от ") + new Date(Files.there.at * 1000).toLocaleDateString(Qt.locale("ru_RU"), "d MMMM") : "" } }
            Row { anchors.right: parent.right; anchors.rightMargin: 20; anchors.verticalCenter: parent.verticalCenter; spacing: 10
                Pill { name: "load"; label: qsTr("Перенести"); main: true; onClicked: { const got = Files.adopt(Files.there.profile); Music.said(qsTr("Перенесено песен: ") + got.songs) } }
                Press { name: "close"; tip: qsTr("Не сейчас"); anchors.verticalCenter: parent.verticalCenter; onClicked: root.later = true } }
        }
        Flow {
            width: parent.width; spacing: 20
            Repeater { model: root.cards; Card { required property var modelData; item: modelData; onChosen: item.kind === "liked" ? Ui.open("liked") : Ui.go(item) } }
        }
        Shelf { visible: Follow.fresh.length > 0; width: parent.width; section: ({ title: qsTr("Новое у ваших артистов"), items: Follow.fresh }) }
        Shelf { visible: Follow.artists.length > 0; width: parent.width; section: ({ title: qsTr("Вы следите"), items: Follow.artists }) }
        Text { text: qsTr("Добавить и сохранить"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.Bold; topPadding: 8 }
        Row {
            spacing: 10
            Entry { id: name; width: 280; hint: qsTr("Название нового плейлиста"); limit: 80; onAccepted: make.clicked() }
            Pill { id: make; name: "plus"; label: qsTr("Создать"); onClicked: { const title = name.text.trim(); if (!title) { name.focus_(); return } Music.newList(title); name.clear() } }
        }
        Row {
            spacing: 10
            Pill { name: "load"; label: qsTr("Сохранить копию библиотеки"); onClicked: Ui.keep("devil-music-profile.json", JSON.stringify(Files.profile())) }
            Pill { name: "folder"; label: qsTr("Открыть копию"); onClicked: Ui.pick("profile") }
        }
    }
}

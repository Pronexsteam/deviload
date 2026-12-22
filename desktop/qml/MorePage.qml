import QtQuick
// Everything the player can do besides playing, in four shelves by what it is for.
Flickable {
    id: root
    contentHeight: body.height + 240; boundsBehavior: Flickable.StopAtBounds
    readonly property real each: (body.width - 52) / 5
    function song(view) { if (Music.song) Ui.view = view; else Music.said(qsTr("Сначала включите песню")) }
    component Name: Text { color: Ui.ink; font.pixelSize: 22; font.weight: Font.Light; topPadding: 20; bottomPadding: 2 }
    component Line: Row { property real hue: 0; width: body.width; spacing: 13 }
    component One: Door { width: root.each; shift: parent?.hue ?? 0 }
    Column {
        id: body
        y: 104; width: root.width - 24; spacing: 10
        Text { text: qsTr("Возможности"); color: Ui.ink; font.pixelSize: 40; font.weight: Font.Light }
        Name { text: qsTr("Как звучит"); topPadding: 6 }
        Line {
            One { name: qsTr("Звук"); note: Tone.active ? Tone.name : qsTr("Эквалайзер, 8D, slowed"); drawing: "sound"; on: Tone.active; onClicked: Ui.aside("sound") }
            One { name: qsTr("Умная очередь"); note: Music.smart ? qsTr("Включена") : qsTr("Новое среди любимого"); drawing: "smart"; on: Music.smart; onClicked: { if (!Music.smart) Music.shuffled = true; Music.shuffle() } }
            One { name: qsTr("Диджей-микс"); note: Music.mixing ? qsTr("Включён") : qsTr("Песни сходятся в такт"); drawing: "mix"; on: Music.mixing; onClicked: { Music.mixing = !Music.mixing; Music.said(Music.mixing ? qsTr("Песни будут сходиться в такт") : qsTr("Диджей-микс выключен")) } }
            One { name: qsTr("Диджей"); note: Dj.on ? qsTr("В эфире") : qsTr("Голос между песнями"); drawing: "dj"; on: Dj.on; onClicked: Dj.toggle() }
            One { id: nap; name: qsTr("Таймер сна"); note: Perks.sleeping || qsTr("Музыка сама затихнет"); drawing: "sleep"; on: !!Perks.sleeping; onClicked: Ui.menu(null, { choices: () => Perks.naps() }, nap.mapToItem(null, 0, 60)) }
        }
        Name { text: qsTr("Как выглядит") }
        Line { hue: 0.09
            One { name: qsTr("Погружение"); note: qsTr("Мир из звука"); drawing: "dive"; onClicked: root.song("dive") }
            One { name: qsTr("Клип"); note: qsTr("Видео к этой песне"); drawing: "clip"; onClicked: root.song("clip") }
            One { name: qsTr("Текст песни"); note: qsTr("Слово за словом"); drawing: "words"; onClicked: root.song("words") }
            One { name: qsTr("Слова на столе"); note: Ui.floating ? qsTr("Сейчас включены") : qsTr("Поверх всех окон"); drawing: "desk"; on: Ui.floating; onClicked: Ui.choose("floating", !Ui.floating) }
            One { name: qsTr("Свои цвета"); note: qsTr("Фото, видео и палитра"); drawing: "paint"; onClicked: { Ui.wear("own"); Ui.open("themes") } }
        }
        Name { text: qsTr("С друзьями и на других экранах") }
        Line { hue: -0.10
            One { name: qsTr("Слушать вместе"); note: Room.mode ? qsTr("Вы в комнате") : qsTr("С другом, секунда в секунду"); drawing: "room"; on: !!Room.mode; onClicked: Ui.aside("room") }
            One { name: qsTr("Карточка песни"); note: qsTr("Красивая картинка другу"); drawing: "card"; onClicked: Ui.card() }
            One { name: qsTr("Пульт"); note: Phone.near ? qsTr("Телефон на связи") : qsTr("Управляйте с телефона"); drawing: "phone"; on: Phone.on; onClicked: Ui.aside("phone") }
            One { id: tv; name: qsTr("На телевизор"); note: Cast.device ? Cast.device.name : qsTr("И на колонку"); drawing: "tv"; on: !!Cast.device; onClicked: { Cast.search(); Ui.menu(null, { choices: () => Cast.choices }, tv.mapToItem(null, 0, 60)) } }
            One { name: qsTr("Мини-плеер"); note: qsTr("Пластинка поверх окон"); drawing: "mini"; onClicked: Ui.small() }
        }
        Name { text: qsTr("Поиграть и найти") }
        Line { hue: -0.15
            One { name: qsTr("Угадай песню"); note: Store.get("gameBest") ? qsTr("Ваш рекорд ") + Store.get("gameBest") : qsTr("Десять ваших песен, двенадцать секунд"); drawing: "game"; onClicked: { if (Room.mode === "guest") Music.said(qsTr("Сначала выйдите из комнаты")); else Ui.view = "game" } }
            One { name: qsTr("Без интернета"); note: Files.all.length ? Ui.plural(Files.all.length, qsTr("песня"), qsTr("песни"), qsTr("песен")) + qsTr(" на компьютере") : qsTr("Скачанное и ваши папки"); drawing: "saved"; onClicked: Ui.open("saved") }
            One { name: qsTr("Новые релизы"); note: Follow.artists.length ? qsTr("Слежу: ") + Follow.artists.length : qsTr("Следите за артистами"); drawing: "bell"; onClicked: Ui.open("library") }
            One { name: qsTr("Только люди"); note: Follow.asking ? qsTr("Читаю список…") : Follow.human ? qsTr("Музыка ИИ скрыта") : qsTr("Не предлагать музыку ИИ"); drawing: "human"; on: Follow.human; onClicked: Follow.filter() }
            One { name: qsTr("Тайный сеанс"); note: Music.secret ? qsTr("Ничего не запоминаю") : qsTr("Без истории и друзей"); drawing: "secret"; on: Music.secret; onClicked: { Music.secret = !Music.secret; Music.said(Music.secret ? qsTr("История, счётчик и Discord этого не увидят") : qsTr("Снова запоминаю, что вы слушаете")) } }
        }
        Name { text: qsTr("О вас и вашей музыке") }
        Line { hue: -0.20
            One { name: qsTr("Карта вкуса"); note: qsTr("Ваши артисты как звёзды"); drawing: "map"; onClicked: Ui.open("map") }
            One { name: qsTr("Итоги"); note: qsTr("Ваша неделя в сторис"); drawing: "stats"; onClicked: Ui.open("stats") }
            One { name: qsTr("Счётчик песен"); note: Diary.status.listenbrainz || Diary.status.lastfm || qsTr("ListenBrainz и лайки"); drawing: "diary"; on: Diary.on; onClicked: Ui.open("settings", { at: "diary" }) }
            One { name: qsTr("Что играет?"); note: qsTr("Узнать песню на слух"); drawing: "ear"; onClicked: Ui.ear() }
            One { name: qsTr("Команды"); note: qsTr("Ctrl+K: всё сразу"); drawing: "keys"; onClicked: Ui.commands() }
        }
    }
}

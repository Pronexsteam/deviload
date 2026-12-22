import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
// Ctrl+K: type what you want, a song or a deed.
Popup {
    id: root
    signal find(string text)
    signal full()
    parent: Overlay.overlay; x: (parent.width - width) / 2; y: Math.round(parent.height * 0.16); width: 640; padding: 10; modal: true
    height: Math.min(parent.height * 0.66, 74 + list.contentHeight + 12)
    Behavior on height { enabled: root.opened; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    onAboutToShow: { field.clear(); list.currentIndex = 0 }
    onOpened: field.forceActiveFocus()
    focus: true
    Overlay.modal: Rectangle { color: "#80000000" }
    background: Item {
        RectangularShadow { anchors.fill: parent; radius: 28; blur: 60; offset.y: 20; color: "#b0000000"; cached: true }
        Rectangle { anchors.fill: parent; radius: 28; color: Ui.sheet; border.color: Ui.line }
        Gem { anchors.fill: parent; radius: 28; body: 0.35 }
    }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 130 } NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: 260; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 100 } }
    readonly property var deeds: [
        ["play", Music.wanted ? qsTr("Пауза") : qsTr("Слушать"), qsTr("Пробел"), () => Music.toggle(), qsTr("играть стоп")], ["next", qsTr("Следующая песня"), "Ctrl+→", () => Music.next(), qsTr("дальше")], ["back", qsTr("Предыдущая песня"), "Ctrl+←", () => Music.back(), qsTr("назад")],
        [Music.isLiked(Music.song) ? "loved" : "heart", Music.isLiked(Music.song) ? qsTr("Убрать из избранного") : qsTr("В избранное"), "", () => Music.like(Music.song), qsTr("лайк нравится")],
        ["dive", qsTr("Погружение"), "V", () => Ui.view = "dive", qsTr("визуализация весь экран тоннель город")], ["note", qsTr("Текст песни"), "", () => Ui.view = "words", qsTr("слова караоке")], ["film", qsTr("Клип"), "", () => Ui.view = "clip", qsTr("видео")],
        ["desk", Ui.floating ? qsTr("Убрать слова с рабочего стола") : qsTr("Слова на рабочем столе"), "", () => Ui.choose("floating", !Ui.floating), qsTr("караоке поверх окон")], ["card", qsTr("Карточка песни"), "", () => Ui.card(), qsTr("картинка поделиться")],
        ["mini", qsTr("Мини-плеер"), "", () => Ui.small(), qsTr("маленький")], ["list", qsTr("Очередь"), "", () => Ui.aside("queue"), ""], ["tone", qsTr("Эквалайзер"), "", () => Ui.aside("sound"), qsTr("звук бас настроение slowed nightcore 8d")], ["more", qsTr("Возможности"), "", () => Ui.open("more"), qsTr("функции всё")], ["room", qsTr("Слушать вместе"), "", () => Ui.aside("room"), qsTr("комната друг")], ["phone", qsTr("Пульт с телефона"), "", () => Ui.aside("phone"), qsTr("qr код управление")], ["stats", qsTr("Счётчик песен"), "", () => Ui.open("settings", { at: "diary" }), qsTr("listenbrainz last.fm скробблинг")], [Music.smart ? "shuffle" : Music.shuffled ? "smart" : "shuffle", Music.smart ? qsTr("Играть по порядку") : Music.shuffled ? qsTr("Умное перемешивание") : qsTr("Вперемешку"), "", () => Music.shuffle(), qsTr("перемешать новое")], ["blend", Music.mixing ? qsTr("Выключить диджей-микс") : qsTr("Включить диджей-микс"), "", () => Music.mixing = !Music.mixing, qsTr("переход бит темп")],
        ["ear", qsTr("Что играет?"), "", () => Ui.ear(), qsTr("узнать песню шазам")], ["voice", Dj.on ? qsTr("Выключить диджея") : qsTr("Включить диджея"), "", () => Dj.toggle(), ""], ["globe", Verse.wish ? qsTr("Выключить перевод слов") : qsTr("Перевод слов"), "", () => Verse.wish = !Verse.wish, ""],
        [Music.muted ? "sound" : "silent", Music.muted ? qsTr("Включить звук") : qsTr("Без звука"), "M", () => Music.muted = !Music.muted, qsTr("тишина")], ["grow", qsTr("Весь экран"), "F11", () => root.full(), ""],
        ["home", qsTr("Главная"), "", () => Ui.open("home"), ""], ["panel", Ui.slim ? qsTr("Развернуть левую панель") : qsTr("Свернуть левую панель"), "Ctrl+B", () => Ui.fold(!Ui.slim), qsTr("узкая боковая")], ["list", qsTr("Библиотека"), "", () => Ui.open("library"), qsTr("плейлисты")], ["heart", qsTr("Избранное"), "", () => Ui.open("liked"), qsTr("лайки")], ["clock", qsTr("История"), "", () => Ui.open("history"), ""], ["map", qsTr("Карта вкуса"), "", () => Ui.open("map"), qsTr("звёзды")], ["stats", qsTr("Итоги"), "", () => Ui.open("stats"), qsTr("статистика")], ["gear", qsTr("Настройки"), "", () => Ui.open("settings"), ""]
    ].concat(Ui.themes.map(one => ["theme", qsTr("Тема «") + one.name + "»", "", () => Ui.wear(one.id), qsTr("цвет фон")]), [15, 30, 60].map(one => ["moon", qsTr("Уснуть через ") + one + qsTr(" минут"), "", () => Perks.sleep(one), qsTr("таймер сна")]), Tone.presets.map(one => ["tone", qsTr("Звук: ") + one[1], "", () => Tone.set_(one[2].slice()), qsTr("эквалайзер")]), Tone.moods.map(one => ["tone", qsTr("Настроение: ") + one[1], "", () => Tone.feelAs(one[0]), qsTr("эффект")]), Music.lists.map(one => ["disc", one.title, qsTr("плейлист"), () => Ui.open("own", { id: one.id }), ""]))
    readonly property var known: { if (!visible) return []; const seen = new Set(), out = []; for (const song of [].concat(Music.liked, ...Music.lists.map(one => one.songs), Music.history)) if (!seen.has(song.id)) { seen.add(song.id); out.push([song, (song.title + " " + Music.byline(song)).toLowerCase().replace(/ё/g, qsTr("е"))]) } return out }
    readonly property var rows: {
        if (!visible) return []
        const text = field.text.trim().toLowerCase().replace(/ё/g, qsTr("е")), parts = text.split(/\s+/), fits = line => parts.every(part => line.includes(part))
        const found = deeds.filter(one => !text || fits((one[1] + " " + one[4]).toLowerCase().replace(/ё/g, qsTr("е"))))
        if (!text) return found.slice(0, 14)
        // What begins with the typed word comes first.
        const first = one => one[1].toLowerCase().replace(/ё/g, qsTr("е")).startsWith(text) ? 0 : 1
        const songs = known.filter(one => fits(one[1])).slice(0, 7).map(one => ["", one[0].title, Music.byline(one[0]), () => Music.playAlone(one[0]), "", one[0].image])
        return found.filter(one => !first(one)).concat(found.filter(first)).slice(0, 7).concat(songs, [["search", qsTr("Искать «") + field.text.trim() + "»", qsTr("в каталоге"), () => root.find(field.text), ""]])
    }
    onRowsChanged: list.currentIndex = 0
    function run(index) { const one = rows[index]; if (!one) return; close(); one[3]() }
    contentItem: Item {
        Icon { x: 16; y: 14; name: "keys"; ink: "red"; side: 22 }
        TextField {
            id: field
            x: 48; width: parent.width - 60; height: 50; focus: true; background: null; color: Ui.ink; font.pixelSize: 18; placeholderText: qsTr("Песня, тема, действие…"); placeholderTextColor: Ui.soft; selectionColor: Ui.glow(0.6); maximumLength: 120
            Keys.onDownPressed: list.currentIndex = Math.min(root.rows.length - 1, list.currentIndex + 1)
            Keys.onUpPressed: list.currentIndex = Math.max(0, list.currentIndex - 1)
            onAccepted: root.run(list.currentIndex)
        }
        ListView {
            id: list
            y: 56; width: parent.width; height: parent.height - y; clip: true; model: root.rows; boundsBehavior: Flickable.StopAtBounds
            highlightFollowsCurrentItem: false; onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
            highlight: Gem { radius: 15; width: list.width; height: 46; body: 0.9; chosen: true; y: list.currentItem?.y ?? 0; Behavior on y { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } } }
            ScrollBar.vertical: Scroll {}
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                width: list.width; height: 46
                Icon { visible: !!row.modelData[0]; x: 15; anchors.verticalCenter: parent.verticalCenter; name: row.modelData[0] || "note"; ink: list.currentIndex === row.index ? "red" : "soft"; side: 20 }
                Loader { active: !!row.modelData[5]; x: 9; y: 7; sourceComponent: Cover { width: 32; height: 32; radius: 8; picture: Music.picture(row.modelData[5], 96) } }
                Text { x: 52; width: parent.width - 52 - tail.implicitWidth - 40; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: row.modelData[1]; color: Ui.ink; font.pixelSize: 15; textFormat: Text.PlainText }
                Text { id: tail; anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter; text: row.modelData[2].slice(0, 40); color: Ui.soft; font.pixelSize: 13; textFormat: Text.PlainText }
                HoverHandler { id: over; cursorShape: Qt.PointingHandCursor; onPointChanged: if (hovered) list.currentIndex = row.index }
                TapHandler { onTapped: root.run(row.index) }
            }
        }
    }
}

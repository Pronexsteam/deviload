import QtQuick
import "loads.mjs" as Sums
// The finer choices of a download. They are built when they are asked for.
Column {
    id: root
    spacing: 8
    SettingRow { icon: "folder"; label: qsTr("Папка"); note: Loads.place; plain: true; Pill { implicitHeight: 34; label: qsTr("Выбрать"); onClicked: Ui.pick("loads") } }
    SettingRow { visible: !Loads.sound; icon: "film"; label: qsTr("Файл"); note: Loads.container === "mp4" ? qsTr("Играет везде") : Loads.container === "mkv" ? qsTr("Лучшее качество без пересборки") : qsTr("Открытый формат для браузеров"); plain: true
        Chips { readonly property var all: ["mp4", "mkv", "webm"]; labels: ["MP4", "MKV", "WebM"]; at: all.indexOf(Loads.container); onPicked: index => Loads.choose("container", all[index]) } }
    SettingRow { visible: !Loads.sound; icon: "words"; label: qsTr("Субтитры"); note: qsTr("Русские и английские, если они есть"); on: Loads.subtitles; onFlipped: Loads.choose("subtitles", !Loads.subtitles) }
    SettingRow { icon: "skip"; label: qsTr("Без рекламных вставок"); note: qsTr("Вырезает спонсоров по отметкам зрителей SponsorBlock"); on: Loads.clean; onFlipped: Loads.choose("clean", !Loads.clean) }
    SettingRow { visible: (Loads.info?.chapterCount ?? 0) > 1; icon: "list"; label: qsTr("Разделить по главам"); note: Ui.plural(Loads.info?.chapterCount ?? 0, qsTr("отдельный файл"), qsTr("отдельных файла"), qsTr("отдельных файлов")); on: Loads.chapters; onFlipped: Loads.chapters = !Loads.chapters }
    SettingRow { visible: Loads.whole; icon: "loop"; label: qsTr("Скачать и то, что уже есть"); note: qsTr("Обычно из списка берётся только новое"); on: Loads.again; onFlipped: Loads.again = !Loads.again }
    SettingRow { visible: Loads.info?.live === true; icon: "film"; label: qsTr("Сколько записывать"); note: Loads.limit ? Loads.daily ? qsTr("И завтра в это же время") : qsTr("Запись остановится сама") : qsTr("Пока не остановите"); plain: true
        Chips { readonly property var all: [0, 30, 60, 180]; labels: [qsTr("Сам остановлю"), qsTr("30 мин"), qsTr("Час"), qsTr("3 часа")]; at: all.indexOf(Loads.limit); onPicked: index => { Loads.limit = all[index]; if (!index) Loads.daily = false } }
        Pill { visible: Loads.limit > 0; implicitHeight: 34; anchors.verticalCenter: parent.verticalCenter; label: qsTr("Каждый день"); main: Loads.daily; onClicked: Loads.daily = !Loads.daily } }
    SettingRow { icon: "clock"; label: qsTr("Когда начать"); note: Loads.later ? Qt.formatDateTime(new Date(Loads.later * 1000), "d MMMM, HH:mm") + qsTr(". Плеер должен быть открыт") : qsTr("Сразу"); plain: true
        Chips { labels: [qsTr("Сейчас"), qsTr("Через час"), qsTr("Ночью")]; at: !Loads.later ? 0 : new Date(Loads.later * 1000).getHours() === 3 && new Date(Loads.later * 1000).getMinutes() === 0 ? 2 : 1
            onPicked: index => { const night = new Date(); night.setHours(3, 0, 0, 0); if (night.getTime() < Date.now()) night.setDate(night.getDate() + 1); Loads.later = index === 0 ? 0 : index === 1 ? Math.floor(Date.now() / 1000) + 3600 : Math.floor(night.getTime() / 1000) } }
        Entry { width: 76; height: 36; hint: "21:30"; limit: 5; Component.onCompleted: typed.connect(value => { const clock = /^([01]?\d|2[0-3])[:.]([0-5]\d)$/.exec(value); if (!clock) return; const day = new Date(); day.setHours(Number(clock[1]), Number(clock[2]), 0, 0); if (day.getTime() <= Date.now()) day.setDate(day.getDate() + 1); Loads.later = Math.floor(day.getTime() / 1000) }) } }
    SettingRow { icon: "speed"; label: qsTr("Скорость"); note: Loads.rate ? qsTr("Не быстрее ") + Loads.rate + qsTr(" МБ/с на файл") : qsTr("Без ограничений"); plain: true
        Chips { readonly property var all: [0, 1, 3, 10]; labels: [qsTr("Вся"), "1", "3", qsTr("10 МБ/с")]; at: all.indexOf(Loads.rate); onPicked: index => Loads.choose("rate", all[index]) } }
    SettingRow { icon: "list"; label: qsTr("Одновременно"); note: qsTr("Сколько файлов качать сразу. Песни из плейлиста тоже идут вместе"); plain: true
        Chips { labels: ["1", "2", "3", "4"]; at: Loads.together - 1; onPicked: index => { Loads.choose("together", index + 1); Core.call("loadsKeep", { options: {}, parallel: index + 1 }) } } }
}

import QtQuick
import QtQuick.Controls.Basic
import "cut.mjs" as Sums
import "vault.mjs" as Vaults
// How the finished video is saved, how far it is, and where it lies.
Popup {
    id: root
    anchors.centerIn: parent; width: 660; height: body.height + 56; modal: true; padding: 0; focus: true
    Overlay.modal: Rectangle { color: "#80000000" }
    background: Sheet { radius: 20 }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 } NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: 220; easing.type: Easing.OutCubic } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 120 } }
    readonly property var choice: Cut.choice
    readonly property var sizes: [[0, qsTr("Как в видео")], [2160, "4K"], [1440, "1440p"], [1080, "1080p"], [720, "720p"], [480, "480p"], [360, "360p"]]
    readonly property var films: ["mp4", "mov", "mkv", "webm", "gif"]
    readonly property var tunes: ["mp3", "m4a", "wav", "flac"]
    readonly property var codecs: Sums.FORMATS[choice.format].filter(one => one !== "h265" || Cut.hevc)
    readonly property bool film: codecs.length > 0
    readonly property bool graded: choice.format !== "wav" && choice.format !== "flac"
    readonly property var rates: [24, 25, 30, 50, 60]
    function show() { title.text = Cut.title || Cut.project.name; Cut.trouble = ""; open() }
    component Head: Text { color: Ui.soft; font.pixelSize: 13; font.weight: Font.Medium }
    contentItem: Item {
        Column {
            id: body
            x: 28; y: 28; width: parent.width - 56; spacing: 18
            Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; text: Cut.saving ? qsTr("Сохраняю видео") : Cut.made ? qsTr("Готово") : qsTr("Сохранить видео"); color: Ui.ink; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -0.7 }
            // ---- What it will be
            Column { visible: !Cut.saving && !Cut.made; width: parent.width; spacing: 18
                Column { width: parent.width; spacing: 8; Head { text: qsTr("Имя файла") }
                    Item { width: parent.width; height: 43
                        Entry { id: title; anchors.fill: parent; hint: Cut.project.name || "DevilCut"; limit: 120; onTyped: value => Cut.title = value; onAccepted: Cut.save() }
                        Text { anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter; text: "." + root.choice.format; color: Ui.soft; font.pixelSize: 14 } }
                    Text { visible: wrong; readonly property bool wrong: /[<>:"\/\\|?*]/.test(title.text); text: qsTr("Знаки < > : \" / \\ | ? * заменю пробелами"); color: Ui.soft; font.pixelSize: 12 } }
                Row { width: parent.width; spacing: 10
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: "folder"; ink: "soft" }
                    Text { width: parent.width - 30 - other.width - 20; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideMiddle; textFormat: Text.PlainText; text: root.choice.folder || qsTr("Рядом с первым видео"); color: Ui.ink; font.pixelSize: 14 }
                    Pill { id: other; implicitHeight: 34; label: qsTr("Другая папка"); onClicked: Ui.pick("cutTo") } }
                Row { width: parent.width; spacing: 26
                    Column { spacing: 8; Head { text: qsTr("Видео") } Chips { labels: ["MP4", "MOV", "MKV", "WebM", "GIF"]; at: root.films.indexOf(root.choice.format); onPicked: index => Cut.prefer({ format: root.films[index] }) } }
                    Column { spacing: 8; Head { text: qsTr("Только звук") } Chips { labels: ["MP3", "M4A", "WAV", "FLAC"]; at: root.tunes.indexOf(root.choice.format); onPicked: index => Cut.prefer({ format: root.tunes[index] }) } } }
                Column { visible: root.film; width: parent.width; spacing: 8; Head { text: qsTr("Размер кадра") } Chips { labels: root.sizes.map(one => one[1]); at: root.sizes.findIndex(one => one[0] === root.choice.quality); onPicked: index => Cut.prefer({ quality: root.sizes[index][0] }) } }
                Column { visible: root.graded; width: parent.width; spacing: 8; Head { text: qsTr("Качество") } Chips { labels: Sums.GRADES.map(one => one[1]); at: Sums.GRADES.findIndex(one => one[0] === root.choice.grade); onPicked: index => Cut.prefer({ grade: Sums.GRADES[index][0] }) } }
                Row { visible: root.film; spacing: 26
                    Column { spacing: 8; Head { text: qsTr("Кодек") } Chips { labels: root.codecs.map(one => Sums.CODECS[one]); at: root.codecs.indexOf(root.choice.codec); onPicked: index => Cut.prefer({ codec: root.codecs[index] }) } }
                    Column { spacing: 8; Head { text: qsTr("Кадров в секунду") } Chips { labels: root.rates.map(String); at: root.rates.indexOf(root.choice.fps); onPicked: index => Cut.prefer({ fps: root.rates[index] }) } } }
                Text { width: parent.width; wrapMode: Text.Wrap; text: Sums.told(root.choice); color: Ui.soft; font.pixelSize: 13 }
                Text { visible: !!Cut.trouble; width: parent.width; wrapMode: Text.Wrap; text: Cut.trouble; color: Ui.high; font.pixelSize: 13; textFormat: Text.PlainText }
                Item { width: parent.width; height: 43
                    Text { anchors.verticalCenter: parent.verticalCenter; color: Ui.soft; font.pixelSize: 13; text: Sums.clock(Cut.lasts) + qsTr(" · примерно ") + Vaults.bytes(Sums.guess(Cut.lasts, root.choice, Math.min(Cut.infos[Cut.project.clips[0]?.key]?.width ?? 1080, Cut.infos[Cut.project.clips[0]?.key]?.height ?? 1080))) }
                    Pill { anchors.right: parent.right; main: true; name: "load"; label: qsTr("Сохранить"); onClicked: Cut.save() } }
            }
            // ---- On its way
            Column { visible: Cut.saving; width: parent.width; spacing: 18
                Item { width: parent.width; height: 12
                    Rectangle { anchors.fill: parent; radius: 6; color: Ui.wash(0.14) }
                    Rectangle { height: parent.height; radius: 6; width: Math.max(12, parent.width * Cut.part); Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } } gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Ui.deep } GradientStop { position: 1; color: Ui.red } } } }
                Item { width: parent.width; height: 43
                    Text { anchors.verticalCenter: parent.verticalCenter; color: Ui.ink; font.pixelSize: 14; text: Math.round(Cut.part * 100) + "%" + (Cut.remains > 1 ? qsTr(" · ещё ") + Sums.clock(Cut.remains) : "") }
                    Row { anchors.right: parent.right; spacing: 10; Pill { label: qsTr("Остановить"); onClicked: Cut.stop() } Pill { label: qsTr("Свернуть"); onClicked: root.close() } } } }
            // ---- Done
            Column { visible: !Cut.saving && !!Cut.made; width: parent.width; spacing: 18
                Text { width: parent.width; elide: Text.ElideMiddle; textFormat: Text.PlainText; text: Cut.made; color: Ui.ink; font.pixelSize: 14 }
                Row { spacing: 10
                    Pill { main: true; name: "play"; label: qsTr("Смотреть"); onClicked: { root.close(); Vault.show(Cut.made) } }
                    Pill { name: "folder"; label: qsTr("Показать файл"); onClicked: System.reveal(Cut.made) }
                    Pill { label: qsTr("Сохранить ещё раз"); onClicked: { Cut.made = ""; root.show() } } } }
        }
    }
}

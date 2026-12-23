import QtQuick
import QtQuick.Controls.Basic
import "loads.mjs" as Sums
// The downloads section: a slot that light falls into, and below it everything that is on its way.
ListView {
    id: root
    required property var stage
    readonly property real wide: Math.min(980, width - 40)
    property real flow: Loads.running ? 1 : 0
    Behavior on flow { NumberAnimation { duration: 1400; easing.type: Easing.InOutQuad } }
    property string offer: ""          // a link waiting in the clipboard
    property bool more: false
    property bool list_: false         // the followed channels are open
    // The clock of the falling light: it gathers speed instead of jumping.
    property real fallen: 0
    property real seen: stage.time
    onSeenChanged: { if (!visible) return void (last = seen); const step = seen - last; last = seen; if (step > 0 && step < 0.5) fallen += step * (1 + flow * 5) }
    property real last: stage.time
    Component.onCompleted: if (Ui.section === "loads") { Loads.open(); peek() }
    onEnabledChanged: if (enabled) peek()
    function peek() { const all = Sums.links(System.copied()); offer = all.length === 1 && !Loads.text && !Loads.jobs.some(one => one.url === all[0]) ? all[0] : "" }
    Connections { target: root.Window.window; function onActiveChanged() { if (root.Window.window.active) root.peek() } }
    function put(text) { const all = Sums.links(text); if (!all.length) return false; Loads.text = all.join("\n"); offer = ""; return true }
    boundsBehavior: Flickable.StopAtBounds; bottomMargin: 150; spacing: 10; cacheBuffer: 1200
    model: Loads.tasks
    ScrollBar.vertical: Scroll {}
    add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 260 } NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: 340; easing.type: Easing.OutCubic } }
    remove: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 180 } NumberAnimation { property: "scale"; to: 0.94; duration: 180 } }
    displaced: Transition { NumberAnimation { property: "y"; duration: 340; easing.type: Easing.OutCubic } NumberAnimation { properties: "opacity,scale"; to: 1; duration: 120 } }
    header: Item {
        id: head
        width: root.width; height: form.y + form.height + 26
        ShaderEffect {
            width: parent.width; height: 330; opacity: Math.max(0, 1 - root.contentY / 900)
            property real time: root.fallen
            property real flow: root.flow
            property real light: Ui.light ? 1 : 0
            property size box: Qt.size(width, height)
            property point lean: root.stage.lean
            property size slot: Qt.size(root.wide / 2, line.y + form.y + 4)
            property color accent: Ui.red
            property color high: Ui.high
            property color deep: Ui.deep
            fragmentShader: "/shaders/fall.frag.qsb"
        }
        Column {
            y: 96; width: parent.width; spacing: 8
            transform: Translate { x: root.stage.lean.x * -16; y: root.stage.lean.y * -8 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: Loads.running ? Loads.running > 1 ? qsTr("Качаю: ") + Loads.running : qsTr("Качаю") : qsTr("Что скачать?"); color: Ui.ink; font.pixelSize: 46; font.weight: Font.Light }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: Loads.running ? qsTr("Окно можно свернуть, прогресс виден на панели задач") : qsTr("Видео, музыка и плейлисты с YouTube, TikTok, Instagram, VK и ещё тысячи сайтов"); color: Ui.ink; opacity: 0.8; font.pixelSize: 15 }
        }
        Column {
            id: form
            y: 206; width: root.wide; anchors.horizontalCenter: parent.horizontalCenter; spacing: 16
            // ---- The slot itself
            Item {
                id: line
                width: parent.width; height: 68
                Gem { anchors.fill: parent; radius: 24; body: 1.2; hand: over; lit: over.hovered || field.activeFocus; chosen: field.activeFocus }
                HoverHandler { id: over; cursorShape: Qt.IBeamCursor }
                Icon { x: 24; anchors.verticalCenter: parent.verticalCenter; name: "link"; ink: field.activeFocus ? "red" : "soft"; side: 24 }
                TextField {
                    id: field
                    x: 54; width: go.x - 54 - (wipe.visible ? 40 : 8); height: parent.height; background: null; color: Ui.ink; font.pixelSize: 18; selectByMouse: true; maximumLength: 20000
                    placeholderText: qsTr("Вставьте ссылку"); placeholderTextColor: Qt.alpha(Ui.ink, 0.65); selectionColor: Ui.glow(0.6)
                    text: Loads.text.replace(/\n/g, " ")
                    onTextEdited: Loads.text = text
                    onAccepted: Loads.add()
                    Keys.onEscapePressed: focus = false
                }
                Press { id: wipe; visible: !!field.text; x: go.x - 42; anchors.verticalCenter: parent.verticalCenter; name: "close"; side: 18; tip: qsTr("Очистить"); onClicked: Loads.text = "" }
                Pill { id: go; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; implicitHeight: 48; main: true; name: Loads.links.length ? "load" : "link"; label: Loads.links.length > 1 ? qsTr("Скачать ") + Loads.links.length : Loads.links.length ? qsTr("Скачать") : qsTr("Вставить")
                    onClicked: Loads.links.length ? Loads.add() : root.put(System.copied()) || Music.said(qsTr("В буфере нет ссылки")) }
            }
            Item {
                visible: !!root.offer && !Loads.text; width: parent.width; height: 36
                Pill { anchors.horizontalCenter: parent.horizontalCenter; implicitHeight: 36; name: "link"; label: qsTr("Из буфера: ") + Sums.site(root.offer) + (root.offer.length > 60 ? "…" : root.offer.replace(/^https?:\/\/[^\/]+/, "")); onClicked: root.put(root.offer) }
            }
            // ---- What is behind the link
            Item {
                id: card
                readonly property bool on: Loads.links.length === 1
                width: parent.width; height: on ? 118 : 0; visible: height > 0; clip: true; opacity: on ? 1 : 0
                Behavior on height { NumberAnimation { duration: 340; easing.type: Easing.OutCubic } } Behavior on opacity { NumberAnimation { duration: 220 } }
                Gem { width: parent.width; height: 118; radius: 24; body: 0.7 }
                Rectangle { visible: !face.visible; x: 12; y: 12; width: 167; height: 94; radius: 16; color: Ui.wash(0.07); Icon { anchors.centerIn: parent; name: Loads.whole ? "list" : "film"; ink: "soft"; side: 34 } }
                Cover { id: face; visible: String(picture) !== ""; x: 12; y: 12; width: 167; height: 94; radius: 16; picture: Loads.info?.thumbnail || (Sums.videoId(Loads.links[0] ?? "") ? "https://i.ytimg.com/vi/" + Sums.videoId(Loads.links[0]) + "/mqdefault.jpg" : "") }
                Rectangle { visible: (Loads.info?.duration ?? 0) > 0; x: 171 - width; y: 100 - height; width: clocked.implicitWidth + 12; height: 20; radius: 8; color: "#b0000000"; Text { id: clocked; anchors.centerIn: parent; text: Sums.clock(Loads.info?.duration ?? 0); color: "white"; font.pixelSize: 12; font.weight: Font.DemiBold } }
                Column {
                    x: 198; width: parent.width - x - 20; y: 59 - height / 2; spacing: 6
                    Text { width: parent.width; elide: Text.ElideRight; wrapMode: Text.Wrap; maximumLineCount: 2; textFormat: Text.PlainText; font.pixelSize: 18; font.weight: Font.DemiBold; color: Loads.trouble ? Ui.high : Ui.ink; text: Loads.info ? Loads.info.title || qsTr("Без названия") : Loads.trouble || qsTr("Смотрю, что там…") }
                    Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; font.pixelSize: 14; color: Ui.soft
                        text: Loads.info ? [Loads.info.channel, Loads.info.isList && !/youtube\.com\/(@|channel\/|c\/|user\/)[^/?#]+\/?$/.test(Loads.links[0] ?? "") ? Ui.plural(Loads.info.itemCount ?? 0, qsTr("видео"), qsTr("видео"), qsTr("видео")) : "", Loads.info.chapterCount ? Ui.plural(Loads.info.chapterCount, qsTr("глава"), qsTr("главы"), qsTr("глав")) : ""].filter(one => one).join(" · ") : Loads.trouble ? qsTr("Всё равно можно попробовать скачать") : Sums.site(Loads.links[0] ?? "") }
                    Row { visible: !!Loads.info?.isList || /[?&]list=/.test(Loads.links[0] ?? ""); spacing: 10
                        Chips { labels: [qsTr("Одно видео"), qsTr("Весь список")]; at: Loads.whole ? 1 : 0; onPicked: index => Loads.whole = index === 1 }
                        Entry { visible: Loads.whole; width: 210; height: 34; hint: qsTr("Все или 1-10,15"); limit: 80; text: Loads.only; onAccepted: Loads.add(); Component.onCompleted: typed.connect(value => Loads.only = value) } }
                }
                // Looking: a light runs along the lower edge.
                Rectangle { visible: Loads.looking; y: 115; height: 3; radius: 1.5; width: parent.width * 0.25; color: Ui.red; NumberAnimation on x { running: Loads.looking; loops: Animation.Infinite; from: -card.width * 0.25; to: card.width; duration: 1300; easing.type: Easing.InOutQuad } }
            }
            // ---- What to make of it
            Flow {
                width: parent.width; spacing: 12
                Chips { side: 40; labels: [qsTr("Видео"), qsTr("Музыка")]; at: Loads.sound ? 1 : 0; onPicked: index => Loads.choose("sound", index === 1) }
                Chips {
                    id: qualities
                    side: 40
                    readonly property var all: Loads.sound ? Sums.AUDIO : Sums.VIDEO.filter(one => one[0] === "best" || !Loads.info?.formats?.length || !Loads.sizes.best || Number(one[0]) <= Loads.sizes.best.height)
                    readonly property int near: all.findIndex(one => one[0] === Loads.quality)
                    labels: all.map(one => { const size = Loads.sizes[one[0]]; return (one[0] === "best" && size?.height ? size.height + "p" : one[1]) + (size?.bytes ? " · " + Sums.bytes(size.bytes) : "") })
                    at: near < 0 ? 0 : near; onPicked: index => Loads.choose(Loads.sound ? "song" : "film", all[index][0])
                }
                Pill { visible: Loads.lasting; implicitHeight: 40; name: "bell"; label: Loads.watching ? qsTr("Смотрю список…") : qsTr("Следить за новым"); onClicked: Loads.watch() }
                Pill { visible: Loads.watched.length > 0; implicitHeight: 40; name: "bell"; label: qsTr("Слежу: ") + Loads.watched.length; main: root.list_; onClicked: root.list_ = !root.list_ }
                Pill { implicitHeight: 40; name: "tone"; label: root.more ? qsTr("Меньше") : qsTr("Ещё"); main: root.more; onClicked: root.more = !root.more }
            }
            Item {
                width: parent.width; height: root.list_ && Loads.watched.length ? follows.height : 0; clip: true; visible: height > 0; opacity: root.list_ ? 1 : 0
                Behavior on height { NumberAnimation { duration: 340; easing.type: Easing.OutCubic } } Behavior on opacity { NumberAnimation { duration: 240 } }
                Column { id: follows; width: parent.width; spacing: 8
                    Repeater { model: Loads.watched
                        SettingRow { required property var modelData; icon: modelData.kind === "artist" ? "person" : "bell"; label: modelData.title; plain: true
                            note: modelData.error ? qsTr("В прошлый раз не открылось") : qsTr("Проверено ") + Qt.formatDateTime(new Date(modelData.checkedAt * 1000), "d MMMM, HH:mm") + (modelData.queued ? qsTr(" · скачано ") + modelData.queued : "")
                            Pill { implicitHeight: 34; label: Loads.checking === modelData.id ? qsTr("Проверяю…") : qsTr("Проверить"); onClicked: Loads.check(modelData.id) }
                            Press { anchors.verticalCenter: parent.verticalCenter; name: "close"; tip: qsTr("Не следить"); onClicked: Loads.unwatch(modelData.id) } } } }
            }
            Item {
                width: parent.width; height: root.more ? extra.height : 0; clip: true; visible: height > 0; opacity: root.more ? 1 : 0
                Behavior on height { NumberAnimation { duration: 340; easing.type: Easing.OutCubic } } Behavior on opacity { NumberAnimation { duration: 240 } }
                Column {
                    id: extra
                    width: parent.width; spacing: 8
                    SettingRow { icon: "folder"; label: qsTr("Папка"); note: Loads.place; plain: true; Pill { implicitHeight: 34; label: qsTr("Выбрать"); onClicked: Ui.pick("loads") } }
                    SettingRow { icon: "skip"; label: qsTr("Только кусок"); note: Loads.piece?.error ?? (Loads.piece ? qsTr("Длина ") + Sums.clock(Loads.piece.end - Loads.piece.start) : qsTr("С какой по какую минуту. Пусто: целиком")); plain: true; visible: !Loads.whole
                        Entry { width: 86; height: 36; hint: "0:00"; limit: 9; text: Loads.from; Component.onCompleted: typed.connect(value => Loads.from = value) }
                        Entry { width: 86; height: 36; hint: Loads.info?.duration ? Sums.clock(Loads.info.duration) : qsTr("конец"); limit: 9; text: Loads.to; Component.onCompleted: typed.connect(value => Loads.to = value) }
                        Pill { implicitHeight: 34; anchors.verticalCenter: parent.verticalCenter; visible: !Loads.sound; label: "GIF"; main: Loads.gif; onClicked: Loads.gif = !Loads.gif } }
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
                    SettingRow { icon: "list"; label: qsTr("Одновременно"); note: qsTr("Сколько файлов качать сразу"); plain: true
                        Chips { labels: ["1", "2", "3", "4"]; at: Loads.together - 1; onPicked: index => { Loads.choose("together", index + 1); Core.call("loadsKeep", { options: {}, parallel: index + 1 }) } } }
                }
            }
            Text { visible: !Loads.jobs.length && !Loads.text && !root.more; width: parent.width; topPadding: 60; horizontalAlignment: Text.AlignHCenter; color: Ui.ink; opacity: 0.7; font.pixelSize: 14; lineHeight: 1.5; text: qsTr("Ссылку можно бросить прямо в окно или вставить через Ctrl+V. Можно несколько сразу") }
            // ---- The queue's own line
            Item {
                visible: Loads.jobs.length > 0; width: parent.width; height: 46
                Chips { anchors.bottom: parent.bottom; readonly property var all: ["all", "now", "done", "bad"]; labels: [qsTr("Все"), qsTr("В работе") + (Loads.waiting ? " · " + Loads.waiting : ""), qsTr("Готово") + (Loads.ready ? " · " + Loads.ready : ""), qsTr("Не вышло") + (Loads.broken ? " · " + Loads.broken : "")]; at: all.indexOf(Loads.tab); onPicked: index => Loads.tab = all[index] }
                Row { anchors.right: parent.right; anchors.bottom: parent.bottom; spacing: 8
                    Press { visible: Loads.running > 1; name: "pause"; tip: qsTr("Всё на паузу"); onClicked: Loads.pauseAll() }
                    Press { visible: Loads.jobs.some(one => one.status === "paused" || one.status === "interrupted"); name: "play"; tip: qsTr("Продолжить всё"); onClicked: Loads.resumeAll() }
                    Press { visible: Loads.ready > 0; name: "trash"; tip: qsTr("Убрать готовые из списка. Файлы останутся"); onClicked: Loads.clear() } }
            }
            Text { visible: !Loads.tasks.count && Loads.jobs.length > 0; width: parent.width; topPadding: 24; horizontalAlignment: Text.AlignHCenter; text: qsTr("Здесь пусто"); color: Ui.ink; opacity: 0.7; font.pixelSize: 15 }
        }
    }
    delegate: Item { id: place; required property var model; width: root.width; height: 96; LoadRow { anchors.horizontalCenter: parent.horizontalCenter; width: root.wide; model: place.model; list: root } }
}

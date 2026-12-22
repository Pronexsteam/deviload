import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import "morph.mjs" as Sums
// What the files become: ready choices first, every detail under them, and the button that starts it all.
Item {
    id: root
    readonly property var choice: Morph.choice
    readonly property string kind: Morph.kind
    readonly property var file: Morph.file
    readonly property var codecs: Sums.codecsOf(choice.format, Morph.can?.hevc)
    readonly property bool film: codecs.length > 0
    readonly property bool sound: Sums.isSound(choice.format)
    property bool more: Store.get("morphMore") === true
    onMoreChanged: Store.set("morphMore", more)
    readonly property bool locked: choice.copy || choice.limit > 0
    component Head: Text { color: Ui.soft; font.pixelSize: 12; font.weight: Font.DemiBold }
    // A few answers to one question; they go on to the next line when they do not fit.
    component Pick: Column {
        id: pick
        property string label
        property var all: []          // [value, word, icon]
        property var value
        signal picked(var value)
        width: parent?.width ?? 0; spacing: 8
        Head { visible: !!pick.label; text: pick.label }
        Flow { width: parent.width; spacing: 6
            Repeater { model: pick.all
                Item { id: one; required property var modelData; readonly property bool on: modelData[0] === pick.value
                    width: inner.width + 24; height: 34
                    Accessible.role: Accessible.RadioButton; Accessible.name: modelData[1]; Accessible.checked: on; Accessible.onPressAction: pick.picked(modelData[0])
                    Gem { anchors.fill: parent; radius: 13; body: 0.8; main: one.on; hand: hand; press: tap }
                    Row { id: inner; anchors.centerIn: parent; spacing: 7
                        Icon { visible: !!one.modelData[2]; anchors.verticalCenter: parent.verticalCenter; name: one.modelData[2] || "play"; side: 16; ink: one.on ? "on" : "ink"; stir: hand.hovered }
                        Text { text: one.modelData[1]; color: one.on ? Ui.overRed : Ui.ink; font.pixelSize: 13; font.weight: Font.DemiBold; Behavior on color { ColorAnimation { duration: 180 } } } }
                    scale: tap.pressed ? 0.96 : 1; Behavior on scale { NumberAnimation { duration: 150 } }
                    HoverHandler { id: hand; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: tap; onTapped: pick.picked(one.modelData[0]) } } } }
    }
    RectangularShadow { anchors.fill: parent; radius: 28; blur: 40; offset.y: 14; spread: -6; color: Ui.light ? "#30402010" : "#8c08040a" }
    Rectangle { anchors.fill: parent; radius: 28; color: Qt.alpha(Ui.panel, Ui.light ? 0.86 : 0.7); border.color: Ui.line }
    Flickable {
        id: scroll
        x: 22; y: 2; width: parent.width - 44; height: foot.y - 2; clip: true; contentHeight: all.height + 40; boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: Scroll { parent: root; x: root.width - 14; y: 24; height: scroll.height - 34 }
        Column {
            id: all
            y: 20; width: parent.width; spacing: 18
            Chips { visible: Morph.kinds.length > 1; labels: Morph.kinds.map(one => one[1] + " · " + Morph.counts[one[0]]); at: Morph.kinds.findIndex(one => one[0] === root.kind); onPicked: index => Morph.now = Morph.files.find(one => one.kind === Morph.kinds[index][0]).id }
            Pick { label: qsTr("Для чего"); all: Sums.READY[root.kind].map((one, n) => [n, one[0], one[1]]); value: Sums.readyAt(root.kind, root.choice); onPicked: value => Morph.wear(value) }
            Pick { label: root.kind === "video" && root.sound ? qsTr("Формат звука") : qsTr("Формат"); all: (root.sound ? Sums.TUNE : root.kind === "video" ? Sums.FILM : Sums.STILL).map(one => [one, Sums.shown(one)]); value: root.choice.format; onPicked: value => Morph.prefer({ format: value, limit: 0 }) }
            Text { width: parent.width; wrapMode: Text.Wrap; lineHeight: 1.25; text: Sums.told(root.kind, root.choice) ?? ""; color: Ui.ink; opacity: 0.8; font.pixelSize: 13 }
            Pick { visible: !root.locked && !["wav", "flac", "png"].includes(root.choice.format); label: qsTr("Качество"); all: Sums.GRADES; value: root.choice.grade; onPicked: value => Morph.prefer({ grade: value }) }
            Pill { visible: root.kind !== "photo"; implicitHeight: 36; name: "tone"; label: root.more ? qsTr("Меньше") : qsTr("Подробнее"); onClicked: root.more = !root.more }
            Pick { visible: root.more && !root.locked && root.film; label: qsTr("Кодек"); all: root.codecs.map(one => [one, Sums.CODECS[one]]); value: root.choice.codec; onPicked: value => Morph.prefer({ codec: value }) }
            Pick { visible: !root.choice.copy && (root.more && root.film || root.kind === "photo"); label: root.kind === "photo" ? qsTr("Короткая сторона, не больше") : qsTr("Размер кадра, не больше"); value: root.choice.size; onPicked: value => Morph.prefer({ size: value })
                readonly property string p: root.kind === "photo" ? "" : "p"
                all: [[0, qsTr("Как есть")], [2160, p ? "4K" : "2160"], [1440, "1440" + p], [1080, "1080" + p], [720, "720" + p], [480, "480" + p], [360, "360" + p]] }
            Pick { visible: root.more && !root.locked && root.film; label: qsTr("Кадров в секунду, не больше"); all: [[0, qsTr("Как есть")], [60, "60"], [50, "50"], [30, "30"], [25, "25"], [24, "24"]]; value: root.choice.fps; onPicked: value => Morph.prefer({ fps: value }) }
            Column { visible: root.more && root.kind !== "photo"; width: parent.width; spacing: 8
                Pick { label: qsTr("Размер файла, не больше"); all: [[0, qsTr("Любой")], [10, qsTr("10 МБ")], [25, qsTr("25 МБ")], [50, qsTr("50 МБ")], [100, qsTr("100 МБ")]]; value: root.choice.limit; onPicked: value => Morph.prefer({ limit: value }) }
                Row { spacing: 10
                    Entry { id: amount; width: 116; height: 36; hint: qsTr("Свой"); limit: 4; onAccepted: set(); function set() { const n = Math.round(Number(text)); if (n >= 1 && n <= 4000) Morph.prefer({ limit: n }); else Music.said(qsTr("Размер пишется числом, от 1 до 4000 МБ")) } }
                    Pill { visible: !!amount.text; implicitHeight: 36; label: qsTr("МБ, применить"); onClicked: amount.set() } } }
            // ---- The tracks of this very file
            Column { visible: root.more && !!root.file && root.kind === "video" && (tunes.length > 1 || words.length > 0) && root.choice.format !== "gif"; width: parent.width; spacing: 8
                readonly property var tunes: Sums.tracks(root.file, "audio")
                readonly property var words: Sums.tracks(root.file, "subtitle")
                readonly property var use: root.file ? Sums.taken(root.file, root.choice.format) : ({ sounds: [], words: [] })
                Head { text: qsTr("Дорожки этого файла") }
                Repeater { model: parent.tunes.map(one => [one, "sounds"]).concat(root.sound || root.choice.limit ? [] : parent.words.map(one => [one, "words"]))
                    Item { id: track; required property var modelData; required property int index; readonly property var one: modelData[0]; readonly property bool on: parent.use[modelData[1]].includes(one.index); width: parent.width; height: 40
                        function flip() { const now = parent.use[modelData[1]], next = {}; next[modelData[1]] = root.sound || root.choice.limit && modelData[1] === "sounds" ? [one.index] : on ? now.filter(n => n !== one.index) : now.concat([one.index]); Morph.own(root.file.id, next) }
                        Gem { anchors.fill: parent; radius: 14; body: 0.6; chosen: track.on; hand: reach; press: touch }
                        Icon { x: 12; anchors.verticalCenter: parent.verticalCenter; name: track.modelData[1] === "words" ? "words" : "sound"; side: 18; ink: track.on ? "red" : "soft" }
                        Text { x: 40; width: parent.width - 76; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; textFormat: Text.PlainText; color: Ui.ink; font.pixelSize: 13
                            text: [track.one.title || (track.modelData[1] === "words" ? qsTr("Субтитры ") : qsTr("Звук ")) + (track.index + 1), track.one.language && track.one.language !== "und" ? track.one.language : "", track.one.channels > 2 ? "5.1" : ""].filter(one => one).join(" · ") }
                        Icon { visible: track.on; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; name: "check"; side: 16; ink: "red" }
                        HoverHandler { id: reach; cursorShape: Qt.PointingHandCursor }
                        TapHandler { id: touch; onTapped: track.flip() } } } }
            Column { width: parent.width; spacing: 8; visible: root.more && root.kind !== "photo"
                SettingRow { visible: root.kind === "video" && ["mp4", "mov", "mkv"].includes(root.choice.format); height: 60; icon: "bolt"; label: qsTr("Не пережимать"); note: qsTr("Меняется только обёртка"); on: root.choice.copy; onFlipped: Morph.prefer({ copy: !root.choice.copy, limit: 0 }) }
                SettingRow { visible: root.film && !root.locked && Morph.can?.[root.choice.codec] === true; height: 60; icon: "speed"; label: qsTr("Видеокартой"); note: qsTr("В разы быстрее"); on: Morph.fast; onFlipped: Morph.fast = !Morph.fast }
                SettingRow { visible: !root.locked && root.choice.format !== "gif"; height: 60; icon: "tone"; label: qsTr("Ровная громкость"); note: qsTr("Все файлы звучат одинаково"); on: root.choice.level; onFlipped: Morph.prefer({ level: !root.choice.level }) } }
            Column { width: parent.width; spacing: 8
                Head { text: qsTr("Куда") }
                Item { width: parent.width; height: 36
                    Text { width: parent.width - doors.width - 12; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideMiddle; textFormat: Text.PlainText; text: Morph.folder || qsTr("Рядом с исходным файлом"); color: Ui.ink; font.pixelSize: 13 }
                    Row { id: doors; anchors.right: parent.right; spacing: 4
                        Press { visible: !!Morph.folder; name: "close"; side: 18; tip: qsTr("Рядом с исходным файлом"); onClicked: Morph.folder = "" }
                        Pill { implicitHeight: 34; label: qsTr("Выбрать"); onClicked: Ui.pick("morphTo") } } }
                Item { visible: !!root.file && !root.file.error; width: parent.width; height: 43
                    Entry { id: title; anchors.fill: parent; limit: 120; hint: qsTr("Имя файла"); onTyped: value => Morph.change(root.file.id, { title: value })
                        readonly property string of: root.file?.id ?? ""
                        onOfChanged: text = root.file ? root.file.title ?? Sums.stem(root.file.name) : "" }
                    Text { anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter; text: "." + root.choice.format; color: Ui.soft; font.pixelSize: 14 } } }
        }
    }
    Rectangle { x: 1; width: parent.width - 2; y: foot.y; height: 1; color: Ui.line }
    Item {
        id: foot
        anchors.bottom: parent.bottom; width: parent.width; height: 96
        Text { x: 22; y: 12; width: parent.width - 44; elide: Text.ElideRight; color: Ui.soft; font.pixelSize: 13; font.features: { "tnum": 1 }
            text: Morph.busy ? qsTr("Готово ") + Math.min(Morph.finished, Morph.asked) + qsTr(" из ") + Morph.asked + remains() : Morph.todo.length ? Ui.plural(Morph.todo.length, qsTr("файл"), qsTr("файла"), qsTr("файлов")) + " · " + Sums.bytes(Morph.sums.before) + " → ~" + Sums.bytes(Morph.sums.after) : Morph.broken.length ? qsTr("Не вышло: ") + Morph.broken.length : qsTr("Всё готово")
            function remains() { const seconds = Morph.part > 0.03 ? (Date.now() - Morph.since) / 1000 * (1 - Morph.part) / Morph.part : 0; return seconds > 2 ? qsTr(" · ещё ") + Sums.clock(seconds) : "" } }
        Item { x: 18; y: 38; width: parent.width - 36; height: 44; scale: hit.pressed ? 0.98 : 1; opacity: Morph.busy || Morph.todo.length || Morph.broken.length || Ui.covered ? 1 : 0.45; Behavior on scale { NumberAnimation { duration: 150 } }
            Accessible.role: Accessible.Button; Accessible.name: word.text; Accessible.onPressAction: act()
            function act() { if (Morph.busy) Morph.stop(); else Morph.start() }
            RectangularShadow { visible: !Morph.busy; anchors.fill: parent; radius: 22; color: "black"; blur: 16; offset.y: 4; opacity: Ui.light ? 0.16 : aim.hovered ? 0.42 : 0.30; Behavior on opacity { NumberAnimation { duration: 200 } } }
            Gem { anchors.fill: parent; main: !Morph.busy; hand: aim; press: hit }
            Item { visible: Morph.busy; anchors.fill: parent; clip: true; Rectangle { width: Math.max(44, parent.width * Morph.part); height: parent.height; radius: 22; opacity: 0.5; color: Ui.red; Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } } } }
            Text { id: word; anchors.centerIn: parent; text: Morph.busy ? qsTr("Остановить · ") + Math.round(Morph.part * 100) + "%" : !Morph.todo.length && Morph.broken.length ? qsTr("Повторить неудачные") : qsTr("Преобразовать"); color: Morph.busy ? Ui.ink : Ui.overRed; font.pixelSize: 15; font.weight: Font.DemiBold; font.features: { "tnum": 1 } }
            HoverHandler { id: aim; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: hit; onTapped: parent.act() } }
    }
}

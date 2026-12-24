import QtQuick
import QtQuick.Controls.Basic
import QtMultimedia
import "vault.mjs" as Sums
import "halls.mjs" as Halls
// The file library: a wall of the latest files that turns after the pointer, and all of them below.
GridView {
    id: root
    required property var stage
    readonly property real wide: width - 2 * Ui.margin
    readonly property bool rows_: Vault.look === "list"
    readonly property var fit: Halls.frames(wide, Vault.look === "large" ? 236 : 172)
    readonly property real gap: rows_ ? 0 : fit.gap       // a card has the room to its right in its own cell
    leftMargin: Ui.margin; rightMargin: Ui.margin - gap; bottomMargin: 130
    cellWidth: rows_ ? wide : fit.side + gap; cellHeight: rows_ ? 80 : Math.round(fit.side * 9 / 16) + 66
    boundsBehavior: Flickable.StopAtBounds; cacheBuffer: 400
    // A width that changed while nobody saw the page is laid out when it is seen: a hidden view lets it be.
    onVisibleChanged: if (visible) forceLayout()
    model: Vault.rows
    ScrollBar.vertical: Scroll {}
    Component.onCompleted: if (Ui.section === "files") Vault.open()
    add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 240 } NumberAnimation { property: "scale"; from: 0.97; to: 1; duration: 250; easing.type: Easing.OutCubic } }
    remove: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 160 } NumberAnimation { property: "scale"; to: 0.97; duration: 160 } }
    displaced: Transition { NumberAnimation { properties: "x,y"; duration: 250; easing.type: Easing.OutCubic } NumberAnimation { properties: "opacity,scale"; to: 1; duration: 120 } }
    move: Transition { NumberAnimation { properties: "x,y"; duration: 250; easing.type: Easing.OutCubic } }
    delegate: Item { id: place; required property string key; width: root.cellWidth; height: root.cellHeight; VaultCard { anchors.fill: parent; key: place.key; view: root } }

    // ---- The film under the pointer: one player for all the cards, silent, from a fifth of the way
    property string wished: ""
    property string peeked: ""
    readonly property bool living: !!peeked && peep.item?.moving === true
    readonly property var sheet: peep.item?.sheet ?? null
    function hover(card, on) {
        if (on) { if (card.item?.kind !== "video" || card.gone || Vault.look === "list") return; wished = card.key; dwell.restart() }
        else if (wished === card.key) { wished = ""; dwell.stop(); peeked = "" }
    }
    onMovementStarted: { top_ = false; wished = ""; dwell.stop(); peeked = "" }
    Timer { id: dwell; interval: 420; onTriggered: if (root.enabled) { peep.active = true; root.peeked = root.wished } }
    onEnabledChanged: if (!enabled) { wished = peeked = ""; peep.active = false }
    Loader {
        id: peep
        active: false; parent: root; z: -1
        sourceComponent: Item {
            id: small
            property bool moving: false
            property alias sheet: paper
            readonly property string key: root.peeked
            width: 320; height: 320
            onKeyChanged: { moving = false; player.stop(); const item = Vault.map.get(key); player.source = item ? System.address(item.file) : "" }
            Component.onCompleted: keyChanged()
            Item { id: scene; width: 320; height: 320; VideoOutput { id: screen; y: 70; width: 320; height: 180; fillMode: VideoOutput.PreserveAspectCrop } }
            MediaPlayer { id: player; videoOutput: screen; loops: MediaPlayer.Infinite
                onMediaStatusChanged: if (player.mediaStatus === MediaPlayer.LoadedMedia) { if (player.duration > 20000) player.position = player.duration * 0.2; player.play() }
                onPositionChanged: if (player.playing && player.position > (player.duration > 20000 ? player.duration * 0.2 : 0) + 60) small.moving = true }
            ShaderEffectSource { id: paper; sourceItem: scene; hideSource: true; live: small.moving; textureSize: Qt.size(480, 480); smooth: true; visible: false }
        }
    }

    // ---- What is chosen, and what to do with all of it
    Rectangle {
        id: chosen
        readonly property bool on: Vault.picked.length > 0
        property int count: 0
        parent: root; z: 5; anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - (on ? 176 : 150); width: deeds.width + 28; height: 56; radius: 20; color: Ui.sheet; border.color: Ui.line
        opacity: on ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 180 } } Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        onOnChanged: if (on) count = Vault.picked.length
        Connections { target: Vault; function onPickedChanged() { if (Vault.picked.length) chosen.count = Vault.picked.length } }
        MouseArea { anchors.fill: parent; hoverEnabled: true }
        Row { id: deeds; x: 20; anchors.verticalCenter: parent.verticalCenter; spacing: 6
            Text { anchors.verticalCenter: parent.verticalCenter; rightPadding: 10; text: qsTr("Выбрано: ") + chosen.count; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium }
            Press { name: "tag"; side: 22; tip: qsTr("Коллекция и метки"); onClicked: root.organise(Vault.picked) }
            Press { name: "heart"; side: 22; tip: qsTr("В избранное"); onClicked: { Vault.put(Vault.picked, { fav: true }); Vault.picked = [] } }
            Press { name: "phone"; side: 22; tip: qsTr("На телефон"); onClicked: { Vault.toPhone(Vault.picked); Vault.picked = [] } }
            Press { visible: Vault.picked.some(key => key[0] === "o"); name: "folder"; side: 22; tip: qsTr("Перенести в папку"); onClicked: { Vault.moving = Vault.picked; Ui.pick("vaultMove") } }
            Press { name: "hide"; side: 22; tip: qsTr("Убрать из раздела"); onClicked: Vault.hide(Vault.picked) }
            Press { name: "trash"; side: 22; tip: qsTr("Удалить в корзину"); onClicked: Vault.trash(Vault.picked) }
            Press { name: "close"; side: 22; tip: qsTr("Снять выбор (Esc)"); onClicked: Vault.picked = [] } }
    }

    // ---- What a file can be asked
    signal organise(var keys)
    signal moveAway()
    function ask(key, at) {
        const item = Vault.map.get(key), many = Vault.picked.includes(key) && Vault.picked.length > 1, keys = many ? Vault.picked : [key]
        if (!item) return
        const mine = keys.filter(one => one[0] === "o").length
        Ui.menu(null, { choices: () => many ? several(keys, mine) : item.gone
            ? (key[0] === "o" ? [["search", qsTr("Указать, где файл"), () => { Vault.seeking = key; Ui.pick("vaultFind") }]].concat(item.again ? [["load", qsTr("Скачать заново"), () => Vault.again(key)]] : []) : []).concat([["hide", qsTr("Убрать из раздела"), () => Vault.hide(keys)]])
            : [[item.kind === "audio" ? "play" : item.kind === "photo" ? "photo" : "film", item.kind === "audio" ? qsTr("Слушать") : qsTr("Смотреть"), () => Vault.start(key)],
                item.kind === "audio" ? ["after", qsTr("Сыграть следующей"), () => Music.playNext([Vault.song(item)])] : ["tv", qsTr("Открыть в другой программе"), () => Qt.openUrlExternally(System.address(item.file))],
                [Vault.marks.get(key)?.fav ? "loved" : "heart", Vault.marks.get(key)?.fav ? qsTr("Убрать из избранного") : qsTr("В избранное"), () => Vault.love(key)],
                ["tag", qsTr("Коллекция, метки, сведения"), () => root.organise([key])],
                ["phone", qsTr("На телефон"), () => Vault.toPhone([key])],
                ["morph", qsTr("Преобразовать"), () => { Ui.go_("convert"); Morph.invite([System.address(item.file)]) }],
                ["folder", qsTr("Показать в папке"), () => System.reveal(item.file)]]
                .concat(mine ? [["right", qsTr("Перенести в папку…"), () => { Vault.moving = keys; Ui.pick("vaultMove") }]] : [], item.url ? [["link", qsTr("Скопировать ссылку"), () => { System.copyText(item.url); Music.said(qsTr("Ссылка скопирована")) }]] : [],
                    [["check", qsTr("Выбрать"), () => Vault.pick(key)], ["hide", qsTr("Убрать из раздела"), () => Vault.hide(keys)], ["trash", qsTr("Удалить файл"), () => Vault.trash(keys)]]) }, at)
    }
    function several(keys, mine) {
        return [["morph", qsTr("Преобразовать"), () => { Ui.go_("convert"); Morph.invite(keys.map(key => Vault.map.get(key)).filter(one => one && !one.gone).map(one => System.address(one.file))) }], ["tag", qsTr("Коллекция и метки"), () => root.organise(keys)], ["heart", qsTr("В избранное"), () => { Vault.put(keys, { fav: true }); Vault.picked = [] }], ["phone", qsTr("На телефон"), () => { Vault.toPhone(keys); Vault.picked = [] }]]
            .concat(mine ? [["right", qsTr("Перенести в папку…"), () => { Vault.moving = keys; Ui.pick("vaultMove") }]] : [], [["hide", qsTr("Убрать из раздела"), () => Vault.hide(keys)], ["trash", qsTr("Удалить: ") + Ui.plural(keys.length, qsTr("файл"), qsTr("файла"), qsTr("файлов")), () => Vault.trash(keys)]])
    }

    // The heading grows as its shelf arrives: whoever has not moved yet stays at the top.
    property bool top_: true
    onMovementEnded: top_ = contentY - originY < 4
    onOriginYChanged: if (top_) Qt.callLater(() => { if (root.top_) root.contentY = root.originY })
    WheelHandler { acceptedModifiers: Qt.NoModifier; blocking: false; onWheel: root.top_ = false }

    header: Item {
        id: head
        width: root.wide; height: (any ? tools.y + tools.height : empty.y + empty.height) + 20
        readonly property bool any: Vault.items.length > 0 || Vault.away.length > 0
        // ---- The upper row
        Row {
            visible: head.any; y: Ui.browY; height: Ui.brow; spacing: 8
            Entry { id: search; Spot { name: "files-line"; round: Ui.brow / 2 } height: Ui.brow; size: 18; width: Math.max(180, Math.min(420, head.width - Ui.corner - order.width - 140)); hint: qsTr("Название, канал или метка"); limit: 120; Component.onCompleted: { text = Vault.text; typed.connect(value => Vault.text = value) } }
            Pill { id: order; height: Ui.brow; name: "tone"; label: Sums.SORTS.find(one => one[0] === Vault.sort)?.[1] ?? ""; onClicked: Ui.menu(null, { choices: () => Sums.SORTS.map(one => [one[0] === Vault.sort ? "check" : "", one[1], () => Vault.sort = one[0]]) }, order.mapToItem(null, 0, Ui.brow + 8)) }
            Row { height: Ui.brow; spacing: 2
                Press { anchors.verticalCenter: parent.verticalCenter; name: Vault.look === "large" ? "tiles" : Vault.look === "small" ? "list" : "photo"; side: 26; tip: Vault.look === "large" ? qsTr("Показать мельче") : Vault.look === "small" ? qsTr("Показать списком") : qsTr("Показать крупно"); onClicked: Vault.look = Vault.look === "large" ? "small" : Vault.look === "small" ? "list" : "large" }
                Press { id: other; Spot { name: "files-more" } anchors.verticalCenter: parent.verticalCenter; name: "dots"; side: 26; tip: qsTr("Ещё"); onClicked: Ui.menu(null, { choices: () => [["plus", qsTr("Добавить файлы"), () => Ui.pick("vaultFiles")], ["folder", qsTr("Добавить папку"), () => Ui.pick("vaultFolder")], ["twins", qsTr("Найти одинаковые файлы"), () => Vault.compare()]].concat(Vault.away.length ? [["loop", qsTr("Вернуть убранные: ") + Vault.away.length, () => Vault.unhide()]] : []) }, other.mapToItem(null, 0, 40)) }
            }
        }
        // ---- What is shown, how much of it, and what takes the place
        Column {
            id: tools
            y: Ui.head; width: parent.width; spacing: 20; visible: head.any
            Item {
                width: parent.width; height: 62
                Title { width: parent.width - scale_.width - 40
                    text: Vault.only === "fav" ? qsTr("Избранное") : Vault.only.startsWith("=") ? Vault.only.slice(1) : Vault.kind === "all" ? qsTr("Все файлы") : Sums.KINDS.find(one => one[0] === Vault.kind)?.[1] ?? ""
                    note: Vault.only ? Ui.plural(Vault.shown.length, qsTr("файл"), qsTr("файла"), qsTr("файлов")) : Ui.plural(Vault.sums[Vault.kind].count, qsTr("файл"), qsTr("файла"), qsTr("файлов")) + " · " + (Sums.bytes(Vault.sums[Vault.kind].bytes) || qsTr("0 Б")) }
                Column { id: scale_; visible: Vault.sums.all.bytes > 0; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.bottomMargin: 2; spacing: 10; width: Math.min(340, parent.width * 0.4)
                    Row { width: parent.width; height: 6; spacing: 2
                        Repeater { model: [["video", 0.9], ["audio", 0.5], ["photo", 0.24]]
                            Rectangle { required property var modelData; readonly property real part: Vault.sums[modelData[0]].bytes / Math.max(1, Vault.sums.all.bytes)
                                visible: part > 0; width: Math.max(4, (scale_.width - 4) * part); height: 6; radius: 3; color: Ui.wash(modelData[1]) } } }
                    Row { anchors.right: parent.right; spacing: 16
                        Repeater { model: [["video", 0.9, qsTr("Видео")], ["audio", 0.5, qsTr("Музыка")], ["photo", 0.24, qsTr("Фото")]]
                            Row { required property var modelData; visible: Vault.sums[modelData[0]].bytes > 0; spacing: 6
                                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 2; color: Ui.wash(parent.modelData[1]) }
                                Text { text: parent.modelData[2] + " " + Sums.bytes(Vault.sums[parent.modelData[0]].bytes); color: Ui.soft; font.pixelSize: 12; font.features: Ui.digits; textFormat: Text.PlainText } } } } }
            }
            // What was begun and not finished, the last first.
            Strip { width: parent.width; title: qsTr("Продолжить"); items: Vault.only || Vault.text || Vault.twins || !["all", "video"].includes(Vault.kind) ? [] : Vault.begun
                delegate: Later { id: half_; sourceComponent: Still { readonly property var modelData: half_.modelData; side: half_.width; picture: Vault.face(modelData); title: modelData.title; note: modelData.channel || Sums.bytes(modelData.bytes); badge: qsTr("ещё ") + Sums.clock(modelData.duration - Vault.leftOf(modelData)); part: Vault.leftOf(modelData) / Math.max(1, modelData.duration); deed: "play"; onChosen: Vault.start(modelData.key); onAsked: at => root.ask(modelData.key, at) } } }
            Flow {
                visible: !Vault.twins && Vault.only !== "fav" && (Vault.groups.length > 0 || Vault.lost > 0); width: parent.width; spacing: 8
                Repeater { model: [["", qsTr("Все файлы"), ""]].concat(Vault.groups.map(one => ["=" + one[0], one[0] + " " + one[1], "tag"]), Vault.lost ? [["gone", qsTr("Нет на месте ") + Vault.lost, "hide"]] : [])
                    Pill { required property var modelData; implicitHeight: 36; name: modelData[2]; label: modelData[1]; main: Vault.only === modelData[0]; onClicked: Vault.only = modelData[0] } }
            }
            // The chosen collection's playlist: what is new there comes here by one press.
            Row {
                id: source
                readonly property string group: Vault.only.startsWith("=") ? Vault.only.slice(1) : ""
                readonly property string url: Vault.tied[group]?.url ?? ""
                visible: !!group && !Vault.twins; spacing: 10; height: 40
                Pill { visible: !!source.url; main: true; name: "loop"; label: qsTr("Синхронизировать"); enabled: !Vault.renewing; onClicked: Vault.renew(source.group) }
                Pill { id: about_; visible: !!source.url; name: "link"; label: source.url.replace(/^https?:\/\/(www\.)?/, "").replace(/^(.{34}).+$/, "$1…"); onClicked: Ui.menu(null, { choices: () => [["link", qsTr("Скопировать ссылку"), () => { System.copyText(source.url); Music.said(qsTr("Ссылка скопирована")) }], ["globe", qsTr("Открыть страницу"), () => Qt.openUrlExternally(source.url)], ["close", qsTr("Отвязать"), () => Vault.untie(source.group)]] }, about_.mapToItem(null, 0, 46)) }
                Entry { id: playlist; visible: !source.url; width: 340; hint: qsTr("Ссылка на плейлист этой коллекции"); limit: 500; onAccepted: if (Vault.attach(source.group, text)) clear() }
                Pill { visible: !source.url; name: "link"; label: qsTr("Привязать"); onClicked: playlist.accepted() }
            }
            // Equal files stand side by side until the search is closed.
            Item { visible: !!Vault.twins; width: parent.width; height: 40
                Text { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Одинаковые файлы стоят рядом. Лишние занимают ") + (Sums.bytes(Vault.twins?.spare ?? 0) || qsTr("0 Б")); color: Ui.ink; font.pixelSize: 14 }
                Pill { anchors.right: parent.right; implicitHeight: 36; name: "close"; label: qsTr("Закрыть поиск"); onClicked: Vault.twins = null } }
            Item { visible: !Vault.rows.count; width: parent.width; height: Math.max(300, root.height - 330)
                Blank { anchors.centerIn: parent; name: Vault.text ? "search" : Vault.only === "fav" ? "s-heart-0" : ({ video: "s-film-0", audio: "s-note-0", photo: "s-photo-0" })[Vault.kind] ?? "s-files-0"; note: Vault.text ? qsTr("Ничего не нашлось") : Vault.only === "fav" ? qsTr("Добавьте файл в избранное через «⋯», и он будет здесь") : ({ video: qsTr("Видео здесь ещё нет"), audio: qsTr("Музыки здесь ещё нет"), photo: qsTr("Фото здесь ещё нет") })[Vault.kind] ?? qsTr("Здесь пусто")
                    Pill { visible: !Vault.text && Vault.only !== "fav"; main: true; name: "plus"; label: qsTr("Добавить файлы"); onClicked: Ui.pick("vaultFiles") } Pill { visible: !Vault.text && Vault.only !== "fav"; name: "link"; label: qsTr("Скачать по ссылке"); onClicked: Ui.go_("loads") } } }
        }
        // ---- Nothing yet: how things get here, and what is worth having here
        Loader { id: empty; y: Ui.head; width: parent.width; active: !head.any && !Vault.loading; visible: active
            sourceComponent: Column { spacing: 28
                Title { width: parent.width; text: qsTr("Ваши файлы"); note: qsTr("Здесь будет всё, что вы скачаете. Свои видео, музыку и фото можно бросить прямо в окно") }
                Recipes { width: parent.width; items: [{ sign: "plus", name: qsTr("Добавить файлы"), note: qsTr("Видео, музыка и фото с диска") }, { sign: "folder", name: qsTr("Добавить папку"), note: qsTr("Файлы остаются на своих местах") }, { sign: "link", name: qsTr("Скачать по ссылке"), note: qsTr("YouTube, TikTok, Instagram, VK и другие") }]
                    onPicked: index => { if (index === 2) Ui.go_("loads"); else Ui.pick(index ? "vaultFolder" : "vaultFiles") } }
                LoadsShelves { width: parent.width; onWanted: url => { Ui.go_("loads"); Loads.text = url } } } }
    }
}

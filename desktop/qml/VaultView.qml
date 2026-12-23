import QtQuick
import QtQuick.Controls.Basic
import QtMultimedia
import "vault.mjs" as Sums
// The file library: a wall of the latest files that turns after the pointer, and all of them below.
GridView {
    id: root
    required property var stage
    readonly property real wide: Math.min(1240, width - 72)
    readonly property int across: Vault.look === "list" ? 1 : Math.max(2, Math.round(wide / (Vault.look === "large" ? 296 : 206)))
    readonly property real side: (width - wide) / 2
    leftMargin: side; rightMargin: side; bottomMargin: 150
    cellWidth: Math.floor(wide / across); cellHeight: Vault.look === "list" ? 80 : Math.round((cellWidth - 18) * 9 / 16) + 66
    boundsBehavior: Flickable.StopAtBounds; cacheBuffer: 900; interactive: true
    model: Vault.rows
    ScrollBar.vertical: Scroll {}
    Component.onCompleted: if (Ui.section === "files") Vault.open()
    add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 240 } NumberAnimation { property: "scale"; from: 0.92; to: 1; duration: 320; easing.type: Easing.OutCubic } }
    remove: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 160 } NumberAnimation { property: "scale"; to: 0.92; duration: 160 } }
    displaced: Transition { NumberAnimation { properties: "x,y"; duration: 340; easing.type: Easing.OutCubic } NumberAnimation { properties: "opacity,scale"; to: 1; duration: 120 } }
    move: Transition { NumberAnimation { properties: "x,y"; duration: 340; easing.type: Easing.OutCubic } }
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
    onMovementStarted: { wished = ""; dwell.stop(); peeked = "" }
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
        parent: root; z: 5; anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - (on ? 176 : 150); width: deeds.width + 28; height: 56; radius: 28; color: Ui.sheet; border.color: Ui.line
        opacity: on ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 180 } } Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        onOnChanged: if (on) count = Vault.picked.length
        Connections { target: Vault; function onPickedChanged() { if (Vault.picked.length) chosen.count = Vault.picked.length } }
        MouseArea { anchors.fill: parent; hoverEnabled: true }
        Row { id: deeds; x: 20; anchors.verticalCenter: parent.verticalCenter; spacing: 6
            Text { anchors.verticalCenter: parent.verticalCenter; rightPadding: 10; text: qsTr("Выбрано: ") + chosen.count; color: Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold }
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

    header: Item {
        id: head
        x: 0; width: root.wide; height: tools.y + tools.height + 22
        readonly property var latest: Sums.chosen(Vault.items, Vault.marks, { text: "", kind: "all", only: "", sort: "new" }).filter(item => !item.gone && item.kind !== "audio").slice(0, 7)
        Column {
            y: 104; width: Math.min(440, parent.width * 0.42); spacing: 10
            transform: Translate { x: root.stage.lean.x * -14; y: root.stage.lean.y * -8 }
            Text { text: "DevilFiles"; color: Ui.ink; font.pixelSize: 46; font.weight: Font.Light }
            Text { width: parent.width; wrapMode: Text.Wrap; lineHeight: 1.3; color: Ui.ink; opacity: 0.8; font.pixelSize: 15; text: Vault.items.length ? Ui.plural(Vault.items.length, qsTr("файл"), qsTr("файла"), qsTr("файлов")) + " · " + (Sums.bytes(Vault.sums.all.bytes) || qsTr("0 Б")) : Vault.loading ? qsTr("Смотрю, что есть…") : qsTr("Здесь будет всё, что вы скачаете. Свои видео, музыку и фото можно бросить прямо в окно") }
            // What takes the place.
            Row {
                id: scale_
                visible: Vault.sums.all.bytes > 0; topPadding: 10; width: parent.width; height: 20; spacing: 3
                Repeater { model: [["video", Ui.red], ["audio", Qt.tint(Ui.high, Qt.alpha(Ui.ink, 0.45))], ["photo", Ui.deep]]
                    Rectangle { required property var modelData; readonly property real part: Vault.sums[modelData[0]].bytes / Math.max(1, Vault.sums.all.bytes)
                        visible: part > 0; width: Math.max(6, (scale_.width - 6) * part); height: 8; radius: 4; color: modelData[1]; Behavior on width { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } } } }
            }
            Row { visible: Vault.sums.all.bytes > 0; spacing: 18
                Repeater { model: [["video", qsTr("Видео"), Ui.red], ["audio", qsTr("Музыка"), Qt.tint(Ui.high, Qt.alpha(Ui.ink, 0.45))], ["photo", qsTr("Фото"), Ui.deep]]
                    Row { required property var modelData; visible: Vault.sums[modelData[0]].count > 0; spacing: 7
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 9; height: 9; radius: 5; color: modelData[2]; border.color: Ui.wash(0.3) }
                        Text { text: modelData[1] + " " + (Sums.bytes(Vault.sums[modelData[0]].bytes) || qsTr("0 Б")); color: Ui.soft; font.pixelSize: 13 } } } }
        }
        // ---- The wall: it stands around the viewer and turns after the pointer
        Item {
            id: wall
            readonly property real big: Math.min(300, head.width * 0.25)
            x: head.width * 0.44; y: 78; width: head.width - x; height: 268
            Repeater {
                model: head.latest
                Item {
                    id: frame
                    required property var modelData
                    required property int index
                    // From the middle outwards: 0, 1, -1, 2, -2…
                    readonly property int step: index % 2 ? (index + 1) / 2 : -index / 2
                    readonly property real turn: step + root.stage.lean.x * -0.55
                    readonly property real away: Math.abs(turn)
                    property real come: 0
                    NumberAnimation on come { from: 0; to: 1; duration: 620 + frame.index * 90; easing.type: Easing.OutCubic }
                    z: 10 - away + (reach.hovered ? 0.4 : 0)
                    width: wall.big; height: width * 9 / 16
                    x: wall.width / 2 - width / 2 + Math.sin(turn * 0.44) * wall.width * 0.52 * come; y: 34 + away * 3 + root.stage.lean.y * -10
                    scale: (1 - Math.min(0.55, away * 0.15)) * (0.8 + 0.2 * come) * (reach.hovered ? 1.04 : 1); Behavior on scale { enabled: frame.come === 1; SmoothedAnimation { velocity: -1; duration: 200 } }
                    opacity: come * Math.max(0, 1 - Math.max(0, away - 2.4) * 0.8)
                    transform: Rotation { origin.x: frame.width / 2; origin.y: frame.height / 2; axis { x: 0; y: 1; z: 0 } angle: -frame.turn * 24 }
                    Cover { id: still; anchors.fill: parent; radius: 20; picture: Vault.face(frame.modelData); rim: 0.7 }
                    Cover { width: parent.width; height: parent.height; y: parent.height + 5; radius: 20; mirror: true; texture: still.texture; rim: 0 }
                    Rectangle { anchors.fill: parent; radius: 20; color: "black"; opacity: Math.min(0.5, frame.away * 0.17) }
                    HoverHandler { id: reach; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: Vault.start(frame.modelData.key) }
                }
            }
        }
        // ---- What to show
        Column {
            id: tools
            y: head.latest.length ? 372 : 290; width: parent.width; spacing: 12; visible: Vault.items.length > 0 || Vault.away.length > 0
            Item {
                width: parent.width; height: 43
                Entry { id: search; width: Math.min(300, parent.width * 0.26); hint: qsTr("Название, канал или метка"); limit: 120; Component.onCompleted: { text = Vault.text; typed.connect(value => Vault.text = value) } }
                Chips { x: search.width + 12; side: 43; readonly property var all: Sums.KINDS.filter(one => one[0] === "all" || Vault.sums[one[0]].count > 0); labels: all.map(one => one[1] + " " + Vault.sums[one[0]].count); at: Math.max(0, all.findIndex(one => one[0] === Vault.kind)); onPicked: index => Vault.kind = all[index][0] }
                Row { anchors.right: parent.right; spacing: 8
                    Pill { id: order; name: "tone"; label: Sums.SORTS.find(one => one[0] === Vault.sort)?.[1] ?? ""; onClicked: Ui.menu(null, { choices: () => Sums.SORTS.map(one => [one[0] === Vault.sort ? "check" : "", one[1], () => Vault.sort = one[0]]) }, order.mapToItem(null, 0, 48)) }
                    Press { anchors.verticalCenter: parent.verticalCenter; name: Vault.look === "large" ? "tiles" : Vault.look === "small" ? "list" : "photo"; side: 22; tip: Vault.look === "large" ? qsTr("Показать мельче") : Vault.look === "small" ? qsTr("Показать списком") : qsTr("Показать крупно"); onClicked: Vault.look = Vault.look === "large" ? "small" : Vault.look === "small" ? "list" : "large" }
                    Press { id: other; anchors.verticalCenter: parent.verticalCenter; name: "dots"; side: 22; tip: qsTr("Ещё"); onClicked: Ui.menu(null, { choices: () => [["plus", qsTr("Добавить файлы"), () => Ui.pick("vaultFiles")], ["folder", qsTr("Добавить папку"), () => Ui.pick("vaultFolder")], ["twins", qsTr("Найти одинаковые файлы"), () => Vault.compare()]].concat(Vault.away.length ? [["loop", qsTr("Вернуть убранные: ") + Vault.away.length, () => Vault.unhide()]] : []) }, other.mapToItem(null, 0, 40)) } }
            }
            Flow {
                visible: !Vault.twins && (Vault.loved || Vault.groups.length || Vault.lost); width: parent.width; spacing: 8
                Repeater { model: [["", qsTr("Все файлы"), ""]].concat(Vault.loved ? [["fav", qsTr("Избранное ") + Vault.loved, "loved"]] : [], Vault.groups.map(one => ["=" + one[0], one[0] + " " + one[1], "tag"]), Vault.lost ? [["gone", qsTr("Нет на месте ") + Vault.lost, "hide"]] : [])
                    Pill { required property var modelData; implicitHeight: 36; name: modelData[2]; label: modelData[1]; main: Vault.only === modelData[0]; onClicked: Vault.only = modelData[0] } }
            }
            // Equal files stand side by side until the search is closed.
            Item { visible: !!Vault.twins; width: parent.width; height: 40
                Text { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Одинаковые файлы стоят рядом. Лишние занимают ") + (Sums.bytes(Vault.twins?.spare ?? 0) || qsTr("0 Б")); color: Ui.ink; font.pixelSize: 15 }
                Pill { anchors.right: parent.right; implicitHeight: 36; name: "close"; label: qsTr("Закрыть поиск"); onClicked: Vault.twins = null } }
            Text { visible: !Vault.rows.count; width: parent.width; topPadding: 50; horizontalAlignment: Text.AlignHCenter; text: Vault.text ? qsTr("Ничего не нашлось") : qsTr("Здесь пусто"); color: Ui.ink; opacity: 0.7; font.pixelSize: 15 }
        }
        Row { visible: !tools.visible && !Vault.loading; y: 260; spacing: 10; Pill { main: true; name: "plus"; label: qsTr("Добавить файлы"); onClicked: Ui.pick("vaultFiles") } Pill { name: "folder"; label: qsTr("Добавить папку"); onClicked: Ui.pick("vaultFolder") } }
    }
}

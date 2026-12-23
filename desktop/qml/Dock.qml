import QtQuick
// The player: a long drop of glass over the lower edge of the window; the page flows under it. What plays, the five keys
// with the line of the song under them, and the rest. The cover begins and the volume ends where the page does: the glass
// is `Ui.frame` from both edges of the window and keeps `pad` inside, and the two make `Ui.margin`.
Item {
    id: root
    required property Item behind
    required property var stage
    readonly property var song: Music.song
    readonly property int pad: Ui.margin - Ui.frame
    readonly property real off: stage.middle - x - width / 2       // the keys stand on the window's line, not on the bar's own
    Glass { anchors.fill: parent; behind: root.behind; mover: root; radius: 26; dark: 0.40 }
    Spot { name: "player"; round: 26 }
    TapHandler { gesturePolicy: TapHandler.WithinBounds }
    // The song's own menu, from anywhere on its half of the bar.
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => { if (root.song && point.position.x < center.x) Ui.menu(root.song, {}, root.mapToItem(null, point.position.x, -440)) } }
    Cover {
        x: root.pad; y: root.pad; width: root.height - 2 * root.pad; height: width; radius: 26 - root.pad; picture: Music.picture(root.song?.image, 120)
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: { Ui.view = ""; Ui.open("home") } }
    }
    Column {
        id: names
        x: root.height; width: Math.max(60, Math.min(260, center.x - x - 52)); anchors.verticalCenter: parent.verticalCenter; spacing: 3
        // A new song's name slides in where the old one was.
        transform: Translate { id: shift }
        Connections { target: Music; function onSongChanged() { slidein.restart() } }
        ParallelAnimation { id: slidein; NumberAnimation { target: names; property: "opacity"; from: 0; to: 1; duration: 200 } NumberAnimation { target: shift; property: "x"; from: 10; to: 0; duration: 260; easing.type: Easing.OutCubic } }
        Text { id: title; width: parent.width; elide: Text.ElideRight; text: root.song?.title ?? qsTr("Ничего не играет"); color: root.song ? Ui.ink : Ui.soft; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText }
        Text { id: by; visible: !!text; width: parent.width; elide: Text.ElideRight; text: Music.trouble || Music.byline(root.song); color: Music.trouble ? Ui.high : byline.hovered && byline.enabled ? Ui.ink : Ui.soft; font.pixelSize: 13; textFormat: Text.PlainText
            HoverHandler { id: byline; enabled: !Music.trouble && !!root.song?.artists?.length; cursorShape: Qt.PointingHandCursor }
            TapHandler { enabled: byline.enabled; onTapped: { Ui.view = ""; Ui.open("search", { text: root.song.artists[0], filter: "artists" }) } } }
    }
    Press { visible: !!root.song; x: names.x + Math.min(names.width, Math.max(title.implicitWidth, by.implicitWidth)) + 8; anchors.verticalCenter: parent.verticalCenter; enabled: !!root.song; name: Music.isLiked(root.song) ? "loved" : "heart"; on: Music.isLiked(root.song); tip: on ? qsTr("Убрать из избранного") : qsTr("В избранное"); onClicked: Music.like(root.song) }
    // The keys stand in the middle of the bar whatever is around them, and their middle is the one that is pressed most.
    component Clock: Text { visible: !!root.song; width: 48; anchors.verticalCenter: parent.verticalCenter; color: Ui.soft; font.pixelSize: 12; font.features: Ui.digits }
    Item { id: center; anchors.horizontalCenter: parent.horizontalCenter; anchors.horizontalCenterOffset: root.off; width: Math.max(250, Math.min(460, root.width * 0.35)); height: parent.height }
    Lamp { id: lampA }
    Row {
        property Item lamp: lampA
        anchors.horizontalCenter: parent.horizontalCenter; anchors.horizontalCenterOffset: root.off; y: root.song ? 8 : 17; height: 42; spacing: 4; Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Press { side: 20; pad: 20; name: Music.smart ? "smart" : "shuffle"; on: Music.shuffled; tip: Music.smart ? qsTr("Умное перемешивание: новое среди любимого") : Music.shuffled ? qsTr("Вперемешку. Ещё раз: умное перемешивание") : qsTr("Вперемешку"); anchors.verticalCenter: parent.verticalCenter; onClicked: Music.shuffle() }
        Press { name: "back"; ink: "ink"; side: 24; pad: 16; tip: qsTr("Назад"); anchors.verticalCenter: parent.verticalCenter; onClicked: Music.back() }
        Item { width: 56; height: 42
            PlayKey { anchors.centerIn: parent; side: 40; going: Music.wanted; loading: Music.loading && Music.wanted; onClicked: Music.toggle() } }
        Press { name: "next"; ink: "ink"; side: 24; pad: 16; tip: qsTr("Дальше"); anchors.verticalCenter: parent.verticalCenter; onClicked: Music.next() }
        Press { side: 20; pad: 20; name: Music.repeat === "one" ? "loop1" : "loop"; on: Music.repeat !== "off"; tip: Music.repeat === "off" ? qsTr("Повтор выключен") : Music.repeat === "all" ? qsTr("Повтор очереди") : qsTr("Повтор песни"); anchors.verticalCenter: parent.verticalCenter; onClicked: Music.turnRepeat() }
    }
    // What gives way first when the window is narrow: the television, the small player, then the pair that is also on top.
    readonly property real space: width - center.x - center.width - 28
    readonly property bool pair: !stage.leads && space > 366
    readonly property real left_: space - 256 - (pair ? 72 : 0)
    component Key: Press { side: 20; pad: 16; anchors.verticalCenter: parent.verticalCenter }
    component Gap: Item { width: 8; height: 1 }
    Lamp { id: lampB }
    Row {
        property Item lamp: lampB
        anchors.right: parent.right; anchors.rightMargin: root.pad; anchors.verticalCenter: parent.verticalCenter
        Key { visible: root.pair; name: "s-ear-0"; tip: qsTr("Что играет? Узнать песню на слух"); onClicked: Ui.ear() }
        Key { visible: root.pair; name: Room.mode ? "s-room-1" : "s-room-0"; on: !!Room.mode; tip: !Room.mode ? qsTr("Слушать вместе") : Room.mode === "guest" ? qsTr("Вы в комнате у друга") : qsTr("Комната открыта. Слушателей: ") + Room.listeners; onClicked: Ui.aside("room") }
        Key { visible: Phone.on; name: "phone"; on: Phone.near; tip: Phone.near ? qsTr("Телефон на связи") : qsTr("Пульт ждёт телефон"); onClicked: Ui.aside("phone") }
        Key { visible: !!Perks.sleeping; id: moon; name: "moon"; tip: Perks.sleeping ? qsTr("Таймер сна: ") + Perks.sleeping : qsTr("Таймер сна"); on: !!Perks.sleeping
            onClicked: Ui.menu(null, { choices: () => Perks.naps() }, moon.mapToItem(null, -120, -310)) }
        Key { visible: root.left_ > 108 || !!Cast.device; id: tv; name: "tv"; tip: Cast.device ? qsTr("Играет на «") + Cast.device.name + "»" : qsTr("На телевизор или колонку"); on: !!Cast.device; onClicked: { Cast.search(); Ui.menu(null, { choices: () => Cast.choices }, tv.mapToItem(null, -120, -200)) } }
        Key { visible: root.left_ > 72; name: "mini"; tip: qsTr("Маленький плеер"); onClicked: Ui.small() }
        Key { visible: root.left_ > 36; name: "tone"; tip: Tone.active ? qsTr("Звук: ") + Tone.name : qsTr("Эквалайзер, настроения и диджей"); on: Ui.side === "sound" || Tone.active && !Tone.bypass; onClicked: Ui.aside("sound") }
        Gap {}
        Key { name: "words"; tip: qsTr("Текст песни"); on: Ui.view === "words"; onClicked: Ui.view = Ui.view === "words" ? "" : "words" }
        Key { name: "film"; tip: qsTr("Клип"); on: Ui.view === "clip"; onClicked: Ui.view = Ui.view === "clip" ? "" : "clip" }
        Key { name: "list"; tip: qsTr("Очередь"); on: Ui.side === "queue"; onClicked: Ui.aside("queue") }
        Gap {}
        Key { name: Music.muted || !Music.volume ? "silent" : "sound"; tip: Music.muted ? qsTr("Включить звук") : qsTr("Без звука"); onClicked: Music.muted = !Music.muted }
        Item { width: 4; height: 1 }
        Slide { anchors.verticalCenter: parent.verticalCenter; plain: true; hint: part => Math.round(part * 100) + " %"; width: Math.max(56, Math.min(96, 88 + root.left_)); value: Music.muted ? 0 : Music.volume; onMoved: part => { Music.muted = false; Music.volume = part } onDragChanged: if (held) { Music.muted = false; Music.volume = drag } onWheel: by => { Music.muted = false; Music.volume = Math.max(0, Math.min(1, Music.volume + by * 0.05)) } }
    }
    Clock { x: center.x; y: 51; height: 20; verticalAlignment: Text.AlignVCenter; anchors.verticalCenter: undefined; width: 40; text: Music.clock(line.hot ? line.place * Music.duration : Music.position); color: line.hot ? Ui.ink : Ui.soft; Behavior on color { ColorAnimation { duration: 160 } } }
    Clock { x: center.x + center.width - 40; y: 51; height: 20; verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: undefined; width: 40; text: Music.clock(Music.duration) }
    Slide { id: line; objectName: "song line"; told: true; x: center.x + 48; y: 51; width: center.width - 96; visible: !!root.song; flowing: Music.playing && root.stage.scenic; rate: Music.playing && Music.duration > 1 ? Music.deck.playbackRate / Music.duration : 0; hint: part => Music.clock(part * Music.duration); marks: Music.skips; value: Music.duration ? Music.position / Music.duration : 0; onMoved: part => Music.seek(part * Music.duration); onWheel: by => Music.seek(Math.max(0, Math.min(Music.duration, Music.position + by * 5))) }
}

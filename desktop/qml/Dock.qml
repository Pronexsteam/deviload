import QtQuick
import QtQuick.Effects
Item {
    id: root
    required property Item behind
    required property var stage
    readonly property var song: Music.song
    Glass { anchors.fill: parent; behind: root.behind; radius: 30; dark: 0.8 }
    TapHandler { gesturePolicy: TapHandler.WithinBounds }
    Cover {
        x: 14; y: 14; width: 58; height: 58; radius: 29; picture: Music.picture(root.song?.image, 120)
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: { Ui.view = ""; Ui.open("home") } }
    }
    Column {
        id: names
        x: 87; width: Math.min(240, center.x - 150); anchors.verticalCenter: parent.verticalCenter; spacing: 2
        // A new song's name slides in where the old one was.
        transform: Translate { id: shift }
        Connections { target: Music; function onSongChanged() { slidein.restart() } }
        ParallelAnimation { id: slidein; NumberAnimation { target: names; property: "opacity"; from: 0; to: 1; duration: 320 } NumberAnimation { target: shift; property: "x"; from: 22; to: 0; duration: 460; easing.type: Easing.OutCubic } }
        Text { width: parent.width; elide: Text.ElideRight; text: root.song?.title ?? qsTr("Ничего не играет"); color: Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold; textFormat: Text.PlainText }
        Text { width: parent.width; elide: Text.ElideRight; text: Music.trouble || Music.byline(root.song); color: Music.trouble ? Ui.red : Ui.soft; font.pixelSize: 12; textFormat: Text.PlainText }
    }
    Press { x: 92 + Math.min(240, center.x - 150); anchors.verticalCenter: parent.verticalCenter; enabled: !!root.song; name: Music.isLiked(root.song) ? "loved" : "heart"; on: Music.isLiked(root.song); tip: on ? qsTr("Убрать из избранного") : qsTr("В избранное"); onClicked: Music.like(root.song) }
    Item {
        id: center
        anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(500, root.width * 0.36); height: parent.height
        Row {
            anchors.horizontalCenter: parent.horizontalCenter; y: 7; spacing: 14
            Press { name: Music.smart ? "smart" : "shuffle"; on: Music.shuffled; tip: Music.smart ? qsTr("Умное перемешивание: новое среди любимого") : Music.shuffled ? qsTr("Вперемешку. Ещё раз: умное перемешивание") : qsTr("Вперемешку"); anchors.verticalCenter: parent.verticalCenter; onClicked: Music.shuffle() }
            Press { name: "back"; ink: "ink"; side: 24; tip: qsTr("Назад"); anchors.verticalCenter: parent.verticalCenter; onClicked: Music.back() }
            Item {
                width: 46; height: 46
                scale: play.pressed ? 0.88 : over.hovered ? 1.07 : 1
                Behavior on scale { SpringAnimation { spring: 5; damping: 0.32 } }
                Accessible.role: Accessible.Button; Accessible.name: Music.wanted ? qsTr("Пауза") : qsTr("Слушать")
                RectangularShadow { anchors.fill: parent; radius: 23; color: "black"; opacity: Ui.light ? 0.18 : 0.36; blur: 18; offset.y: 4 }
                Gem { anchors.fill: parent; main: true; hand: over; press: play }
                Icon { id: sign; anchors.centerIn: parent; name: Music.wanted ? "pause" : "play"; ink: "on"; side: 24; onNameChanged: turn.restart()
                    NumberAnimation { id: turn; target: sign; property: "scale"; from: 0.4; to: 1; duration: 380; easing.type: Easing.OutBack; easing.overshoot: 2.2 }
                    SequentialAnimation on opacity { running: Music.loading && Music.wanted; loops: Animation.Infinite; alwaysRunToEnd: true; NumberAnimation { to: 0.25; duration: 450 } NumberAnimation { to: 1; duration: 450 } } }
                HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: play; onTapped: Music.toggle() }
            }
            Press { name: "next"; ink: "ink"; side: 24; tip: qsTr("Дальше"); anchors.verticalCenter: parent.verticalCenter; onClicked: Music.next() }
            Press { name: Music.repeat === "one" ? "loop1" : "loop"; on: Music.repeat !== "off"; tip: Music.repeat === "off" ? qsTr("Повтор выключен") : Music.repeat === "all" ? qsTr("Повтор очереди") : qsTr("Повтор песни"); anchors.verticalCenter: parent.verticalCenter
                onClicked: Music.turnRepeat() }
        }
        Text { x: 0; y: 60; width: 40; horizontalAlignment: Text.AlignRight; text: Music.clock(line.held ? line.drag * Music.duration : Music.position); color: Ui.soft; font.pixelSize: 12 }
        Slide { id: line; objectName: "song line"; x: 50; y: 57; rate: Music.playing && Music.duration > 1 ? Music.deck.playbackRate / Music.duration : 0; flowing: Music.playing; knob: Music.song ? 4.5 : 0; hint: part => Music.clock(part * Music.duration); marks: Music.skips; width: parent.width - 100; value: Music.duration ? Music.position / Music.duration : 0; onMoved: part => Music.seek(part * Music.duration); onWheel: by => Music.seek(Music.position + by * 5) }
        Text { anchors.right: parent.right; y: 60; width: 40; text: Music.clock(Music.duration); color: Ui.soft; font.pixelSize: 12 }
    }
    Row {
        anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 2
        Press { name: "note"; tip: qsTr("Текст песни"); on: Ui.view === "words"; onClicked: Ui.view = Ui.view === "words" ? "" : "words" }
        Press { name: "film"; tip: qsTr("Клип"); on: Ui.view === "clip"; onClicked: Ui.view = Ui.view === "clip" ? "" : "clip" }
        Press { visible: !!Room.mode; name: "room"; on: true; tip: Room.mode === "guest" ? qsTr("Вы в комнате у друга") : qsTr("Комната открыта. Слушателей: ") + Room.listeners; onClicked: Ui.aside("room") }
        Press { visible: Phone.on; name: "phone"; on: Phone.near; tip: Phone.near ? qsTr("Телефон на связи") : qsTr("Пульт ждёт телефон"); onClicked: Ui.aside("phone") }
        Press { visible: root.width > 1180; name: "dive"; tip: qsTr("Погружение (V)"); onClicked: Ui.view = "dive" }
        Press { visible: root.width > 1240 || !!Perks.sleeping; id: moon; name: "moon"; tip: Perks.sleeping ? qsTr("Таймер сна: ") + Perks.sleeping : qsTr("Таймер сна"); on: !!Perks.sleeping
            onClicked: Ui.menu(null, { choices: () => Perks.naps() }, moon.mapToItem(null, -120, -310)) }
        Press { id: tv; name: "tv"; tip: Cast.device ? qsTr("Играет на «") + Cast.device.name + "»" : qsTr("На телевизор или колонку"); on: !!Cast.device; onClicked: { Cast.search(); Ui.menu(null, { choices: () => Cast.choices }, tv.mapToItem(null, -120, -200)) } }
        Press { visible: root.width > 1180; name: "mini"; tip: qsTr("Маленький плеер"); onClicked: Ui.small() }
        Press { name: "tone"; tip: Tone.active ? qsTr("Звук: ") + Tone.name : qsTr("Эквалайзер и настроения"); on: Ui.side === "sound" || Tone.active && !Tone.bypass; onClicked: Ui.aside("sound") }
        Press { name: "list"; tip: qsTr("Очередь"); on: Ui.side === "queue"; onClicked: Ui.aside("queue") }
        Press { name: Music.muted || !Music.volume ? "silent" : "sound"; tip: Music.muted ? qsTr("Включить звук") : qsTr("Без звука"); onClicked: Music.muted = !Music.muted }
        Slide { anchors.verticalCenter: parent.verticalCenter; width: 86; value: Music.muted ? 0 : Music.volume; onMoved: part => { Music.muted = false; Music.volume = part } onDragChanged: if (held) { Music.muted = false; Music.volume = drag } onWheel: by => { Music.muted = false; Music.volume = Math.max(0, Math.min(1, Music.volume + by * 0.05)) } }
    }
}

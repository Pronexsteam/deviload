import QtQuick
import QtQuick.Controls.Basic
// What lies over the clip: nothing while it plays, and everything the moment the mouse moves.
Item {
    id: root
    required property var film
    required property var stage
    property string menu: ""           // "", "main", "quality", "speed"
    property bool words: Store.get("clipWords") ?? false
    property bool awake: true
    readonly property bool up: awake || !Music.wanted || menu || line.held || loud.held || !film.shown
    signal full()
    signal leave()

    function stir() { awake = true; rest.restart() }
    onVisibleChanged: { menu = ""; stir() }
    Timer { id: rest; interval: 2500; onTriggered: root.awake = over.hovered }
    MouseArea {
        id: pad
        anchors.fill: parent; hoverEnabled: true
        cursorShape: root.up ? Qt.ArrowCursor : Qt.BlankCursor
        property point last
        // The system repeats the same place when windows change; only a real move counts.
        onPositionChanged: mouse => { if (Math.abs(mouse.x - last.x) + Math.abs(mouse.y - last.y) > 2) { last = Qt.point(mouse.x, mouse.y); root.stir() } }
        onExited: { if (!over.hovered) root.awake = false }
        onClicked: { if (root.menu) { root.menu = ""; return } once.restart() }
        onDoubleClicked: { once.stop(); root.full() }
        onWheel: event => { Music.louder(event.angleDelta.y > 0 ? 0.05 : -0.05); root.stir() }
    }
    // A single click waits to see whether it is the first half of a double one.
    Timer { id: once; interval: 220; onTriggered: { Music.toggle(); flash.show(Music.wanted ? "play" : "pause") } }
    Rectangle {
        id: flash
        anchors.centerIn: parent; width: 84; height: 84; radius: 42; color: "#90000000"; opacity: 0
        function show(name) { sign.name = name; pop.restart() }
        Icon { id: sign; anchors.centerIn: parent; name: "play"; ink: "white"; side: 40 }
        ParallelAnimation { id: pop
            NumberAnimation { target: flash; property: "opacity"; from: 1; to: 0; duration: 520; easing.type: Easing.InQuad }
            NumberAnimation { target: flash; property: "scale"; from: 0.8; to: 1.35; duration: 520; easing.type: Easing.OutCubic } }
    }
    Bars { anchors.centerIn: parent; heard: false; side: 54; color: "white"; visible: root.film.status === "ready" && !root.film.shown || Music.loading && Music.wanted }

    // The line being sung, like subtitles; it steps up when the bar is there.
    WordLine {
        visible: root.words && root.visible; stage: root.stage
        anchors.horizontalCenter: parent.horizontalCenter; width: root.width * 0.8
        y: root.height - height - (root.up ? 122 : 46); Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
    }

    Item {
        anchors.fill: parent; opacity: root.up ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        Rectangle { width: parent.width; height: 130; gradient: Gradient { GradientStop { position: 0; color: "#b0000000" } GradientStop { position: 1; color: "transparent" } } }
        Rectangle { width: parent.width; height: 190; anchors.bottom: parent.bottom; gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: "#d0000000" } } }
        Press { x: 22; y: 40; name: "left"; ink: "white"; side: 24; tip: qsTr("Назад к музыке"); onClicked: root.leave() }
        Column {
            x: 72; y: 42; width: parent.width - 260
            Text { width: parent.width; elide: Text.ElideRight; text: Music.song?.title ?? ""; color: "white"; font.pixelSize: 16; font.weight: Font.DemiBold; textFormat: Text.PlainText }
            Text { width: parent.width; elide: Text.ElideRight; text: Music.byline(Music.song); color: "#d0ffffff"; font.pixelSize: 13; textFormat: Text.PlainText }
        }
        Item {
            id: bar
            x: 22; width: parent.width - 44; anchors.bottom: parent.bottom; anchors.bottomMargin: root.up ? 12 : -14; height: 74; Behavior on anchors.bottomMargin { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
            HoverHandler { id: over; onPointChanged: root.stir() }
            Slide {
                id: line; objectName: "song line"
                width: parent.width; clear: true; rate: Music.playing && Music.duration > 1 ? Music.deck.playbackRate / Music.duration : 0; knob: 4.5; value: Music.duration ? Music.position / Music.duration : 0; hint: part => Music.clock(part * Music.duration); marks: Music.skips
                onMoved: part => Music.seek(part * Music.duration); onWheel: by => Music.seek(Music.position + by * 5)
            }
            KeysRow { ink: "white";
                y: 26; spacing: 4
                Press { name: Music.wanted ? "pause" : "play"; ink: "white"; side: 30; tip: Music.wanted ? qsTr("Пауза (пробел)") : qsTr("Слушать (пробел)"); onClicked: Music.toggle() }
                Press { name: "back"; ink: "white"; side: 24; anchors.verticalCenter: parent.verticalCenter; tip: qsTr("Назад"); onClicked: Music.back() }
                Press { name: "next"; ink: "white"; side: 24; anchors.verticalCenter: parent.verticalCenter; tip: qsTr("Дальше"); onClicked: Music.next() }
                Press { name: Music.muted || !Music.volume ? "silent" : "sound"; ink: "white"; side: 24; anchors.verticalCenter: parent.verticalCenter; tip: qsTr("Звук (M)"); onClicked: Music.muted = !Music.muted }
                Slide { id: loud; width: 90; clear: true; anchors.verticalCenter: parent.verticalCenter; value: Music.muted ? 0 : Music.volume
                    onDragChanged: if (held) { Music.muted = false; Music.volume = drag } onMoved: part => { Music.muted = false; Music.volume = part } onWheel: by => Music.louder(by * 0.05) }
                Text { leftPadding: 14; anchors.verticalCenter: parent.verticalCenter; text: Music.clock(line.held ? line.drag * Music.duration : Music.position) + " / " + Music.clock(Music.duration); color: "white"; font.pixelSize: 13 }
            }
            KeysRow { ink: "white";
                y: 28; anchors.right: parent.right; spacing: 4
                Press { name: Music.isLiked(Music.song) ? "loved" : "heart"; ink: "white"; on: Music.isLiked(Music.song); side: 24; tip: qsTr("В избранное"); onClicked: Music.like(Music.song) }
                Press { name: "words"; ink: "white"; on: root.words; side: 24; tip: qsTr("Субтитры (C)"); onClicked: { root.words = !root.words; Store.set("clipWords", root.words) } }
                Press { name: "gear"; ink: "white"; on: !!root.menu; side: 24; tip: qsTr("Настройки"); onClicked: root.menu = root.menu ? "" : "main"
                    Rectangle { visible: root.film.height_ >= 720; x: 23; y: 3; width: 21; height: 13; radius: 3; color: Ui.red; Text { anchors.centerIn: parent; text: root.film.height_ >= 2160 ? "4K" : root.film.height_ >= 1440 ? "2K" : "HD"; color: "white"; font.pixelSize: 11; font.weight: Font.DemiBold } } }
                Press { name: "fill"; ink: "white"; on: root.film.filled; side: 24; tip: qsTr("Без чёрных полос"); onClicked: root.film.filled = !root.film.filled }
                Press { name: root.Window.visibility === Window.FullScreen ? "shrink" : "grow"; ink: "white"; side: 24; tip: qsTr("Весь экран (F)"); onClicked: root.full() }
            }
        }
        Rectangle {
            id: box
            property bool shown: !!root.menu; visible: opacity > 0; opacity: shown ? 1 : 0; scale: shown ? 1 : 0.9; transformOrigin: Item.BottomRight; clip: true
            Behavior on opacity { NumberAnimation { duration: 140 } } Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutBack } } Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            width: 260; height: shown ? choices.height + 16 : height; radius: 14; color: "#f0151013"; border.color: "#30ffffff"
            anchors.right: parent.right; anchors.rightMargin: 62; anchors.bottom: bar.top; anchors.bottomMargin: 8
            readonly property var names: ({ 2160: "2160p 4K", 1440: "1440p 2K", 1080: "1080p HD", 720: "720p HD" })
            readonly property var list: root.menu === "main" ? [
                    { icon: "gear", name: qsTr("Качество"), value: (root.film.wanted ? "" : qsTr("Авто · ")) + (root.film.height_ ? root.film.height_ + "p" : "…"), run: () => root.menu = "quality" },
                    { icon: "speed", name: qsTr("Скорость"), value: Music.speed === 1 ? qsTr("Обычная") : Music.speed + "×", run: () => root.menu = "speed" },
                    { icon: "words", name: qsTr("Субтитры"), value: root.words ? qsTr("Вкл") : qsTr("Выкл"), run: () => { root.words = !root.words; Store.set("clipWords", root.words) } }]
                : root.menu === "quality" ? [{ icon: "left", name: qsTr("Качество"), value: "", run: () => root.menu = "main" }].concat(root.film.heights.concat([0]).map(one =>
                    ({ icon: one === root.film.wanted ? "check" : "", name: one ? names[one] ?? one + "p" : qsTr("Авто"), value: "", run: () => { root.film.choose(one); root.menu = "" } })))
                : root.menu === "speed" ? [{ icon: "left", name: qsTr("Скорость"), value: "", run: () => root.menu = "main" }].concat([0.5, 0.75, 1, 1.25, 1.5, 2].map(one =>
                    ({ icon: one === Music.speed ? "check" : "", name: one === 1 ? qsTr("Обычная") : one + "×", value: "", run: () => { Music.hurry(one); root.menu = "" } }))) : []
            MouseArea { anchors.fill: parent; hoverEnabled: true; onPositionChanged: root.stir() }
            Column {
                id: choices
                x: 8; y: 8; width: parent.width - 16
                Repeater {
                    model: box.list
                    Rectangle {
                        id: row
                        required property var modelData
                        width: parent.width; height: 38; radius: 10; color: "transparent"
                        Gem { anchors.fill: parent; radius: 12; body: 0; hand: hand; press: tap; ink: "#ffffff"; light: 0 }
                        Icon { visible: !!row.modelData.icon; x: 10; anchors.verticalCenter: parent.verticalCenter; name: row.modelData.icon || "check"; ink: "white"; side: 18 }
                        Text { x: 38; anchors.verticalCenter: parent.verticalCenter; text: row.modelData.name; color: "white"; font.pixelSize: 14 }
                        Text { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; text: row.modelData.value; color: "#a8ffffff"; font.pixelSize: 13 }
                        HoverHandler { id: hand; cursorShape: Qt.PointingHandCursor }
                        TapHandler { id: tap; onTapped: row.modelData.run() }
                    }
                }
            }
        }
    }
}

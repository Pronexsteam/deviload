import QtQuick
import QtQuick.Window
import QtQuick.Effects
// Nothing but the song: its cover, and the light of that cover all round. The controls come when the mouse moves.
Item {
    id: root
    required property var stage
    property bool words: Store.get("diveWords") ?? true
    property bool awake: true
    readonly property bool up: awake || !Music.wanted || line.held || over.hovered
    signal full()
    Component.onCompleted: Ui.hears++
    Component.onDestruction: Ui.hears--
    function stir() { awake = true; rest.restart() }
    Timer { id: rest; interval: 2600; running: true; onTriggered: root.awake = false }
    // The cover's own light, poured over the whole window; it moves slowly and swells with the bass.
    Rectangle { anchors.fill: parent; color: "black" }
    Sky { anchors.fill: parent; theme: Ui.themes.find(one => one.id === "live"); stage: root.stage }
    Rectangle { anchors.fill: parent; color: "black"; opacity: 0.18 }
    // The cover itself: large, sharp, and still. A pause lets it sink a little.
    Item {
        id: sleeve
        readonly property real side: Math.round(Math.min(root.height * 0.50, root.width * 0.42))
        width: side; height: side; x: (root.width - side) / 2 - root.stage.lean.x * 14; y: root.height * 0.40 - side / 2 - root.stage.lean.y * 9
        scale: (Music.wanted ? 1 : 0.92) + root.stage.beat * 0.010; Behavior on scale { SpringAnimation { spring: 3; damping: 0.42 } }
        RectangularShadow { anchors.fill: parent; radius: 20; blur: 90; offset.y: 34; spread: -10; color: "#a0000000" }
        Cover { anchors.fill: parent; radius: 20; picture: Music.picture(Music.song?.image, 720); film: Music.song ? root.stage.live.sheet : null; alive: root.stage.live.alive }
    }
    Column {
        id: named
        anchors.horizontalCenter: parent.horizontalCenter; width: root.width * 0.7; y: root.height * 0.40 + sleeve.side / 2 + 30; spacing: 5
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: Music.song?.title ?? qsTr("Включите песню"); color: "white"; font.pixelSize: 24; font.weight: Font.DemiBold; font.letterSpacing: -0.7; textFormat: Text.PlainText }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: Music.byline(Music.song); color: "#b8ffffff"; font.pixelSize: 16; textFormat: Text.PlainText }
    }
    MouseArea {
        anchors.fill: parent; hoverEnabled: true; cursorShape: root.up ? Qt.ArrowCursor : Qt.BlankCursor
        property point last
        onPositionChanged: mouse => { if (Math.abs(mouse.x - last.x) + Math.abs(mouse.y - last.y) > 2) { last = Qt.point(mouse.x, mouse.y); root.stir() } }
        onClicked: once.restart()
        onDoubleClicked: { once.stop(); root.full() }
        onWheel: event => { Music.louder(event.angleDelta.y > 0 ? 0.05 : -0.05); root.stir() }
    }
    Timer { id: once; interval: 220; onTriggered: Music.toggle() }
    Loader {
        active: root.words; anchors.horizontalCenter: parent.horizontalCenter; width: root.width * 0.8
        y: root.height - 56 - (item?.height ?? 0) - (root.up ? 62 : 0); Behavior on y { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        sourceComponent: WordLine { stage: root.stage; size: Math.max(24, root.height / 32); boxed: false }
    }
    Item {
        anchors.fill: parent; opacity: root.up ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 260 } }
        Rectangle { width: parent.width; height: 150; gradient: Gradient { GradientStop { position: 0; color: "#a0000000" } GradientStop { position: 1; color: "transparent" } } }
        Rectangle { width: parent.width; height: 210; anchors.bottom: parent.bottom; gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: "#c0000000" } } }
        Press { x: 24; y: 42; name: "left"; ink: "white"; side: 24; tip: qsTr("Назад к музыке"); onClicked: Ui.view = "" }
        Item {
            x: 30; width: parent.width - 60; height: 80; anchors.bottom: parent.bottom; anchors.bottomMargin: root.up ? 14 : -20; Behavior on anchors.bottomMargin { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            HoverHandler { id: over; onPointChanged: root.stir() }
            Slide { id: line; width: parent.width; clear: true; rate: Music.playing && Music.duration > 1 ? Music.deck.playbackRate / Music.duration : 0; flowing: Music.playing; knob: 4.5; marks: Music.skips; value: Music.duration ? Music.position / Music.duration : 0; hint: part => Music.clock(part * Music.duration); onMoved: part => Music.seek(part * Music.duration); onWheel: by => Music.seek(Music.position + by * 5) }
            KeysRow { ink: "white";  y: 28; anchors.horizontalCenter: parent.horizontalCenter; spacing: 12
                Press { name: "back"; ink: "white"; side: 26; anchors.verticalCenter: parent.verticalCenter; tip: qsTr("Назад"); onClicked: Music.back() }
                Press { name: Music.wanted ? "pause" : "play"; ink: "white"; side: 34; tip: Music.wanted ? qsTr("Пауза") : qsTr("Слушать"); onClicked: Music.toggle() }
                Press { name: "next"; ink: "white"; side: 26; anchors.verticalCenter: parent.verticalCenter; tip: qsTr("Дальше"); onClicked: Music.next() } }
            KeysRow { ink: "white";  y: 32; anchors.right: parent.right; spacing: 4
                Press { name: Music.muted || !Music.volume ? "silent" : "sound"; ink: "white"; side: 24; tip: qsTr("Звук (M)"); onClicked: Music.muted = !Music.muted }
                Slide { width: 96; clear: true; anchors.verticalCenter: parent.verticalCenter; value: Music.muted ? 0 : Music.volume; onDragChanged: if (held) { Music.muted = false; Music.volume = drag } onMoved: part => { Music.muted = false; Music.volume = part } onWheel: by => Music.louder(by * 0.05) }
                Item { width: 10; height: 1 }
                Press { name: Music.isLiked(Music.song) ? "loved" : "heart"; ink: "white"; on: Music.isLiked(Music.song); side: 24; tip: qsTr("В избранное"); onClicked: Music.like(Music.song) }
                Press { name: "words"; ink: "white"; on: root.words; side: 24; tip: qsTr("Слова песни"); onClicked: { root.words = !root.words; Store.set("diveWords", root.words) } }
                Press { name: root.Window.visibility === Window.FullScreen ? "shrink" : "grow"; ink: "white"; side: 24; tip: qsTr("Весь экран (F)"); onClicked: root.full() } }
        }
    }
}

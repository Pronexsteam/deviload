import QtQuick
import QtQuick.Window
// Nothing but the song: a whole world drawn from its sound. The controls come when the mouse moves.
Item {
    id: root
    required property var stage
    readonly property var worlds: ["ring", "tunnel", "drop"]
    property string pick: worlds.includes(Store.get("world")) ? Store.get("world") : "auto"
    property int at: Math.max(0, worlds.indexOf(pick))
    // Rendered in Blender (scenes/star.py, tunnel.py, hall.py) with every light apart; the shader gives each its colour and strength.
    readonly property var parts: ({ ring: ["star-blades.png", "star-petals.png", "star-ring.png"], tunnel: ["tunnel.jpg", "", "star-ring.png"], drop: ["hall.jpg"] })
    property int shown: -1          // the world on the screen: the next one comes when its pictures are there
    property bool words: Store.get("diveWords") ?? true
    property bool awake: true
    readonly property bool up: awake || !Music.wanted || line.held || over.hovered
    property real far: 0
    property real changed: 0
    signal full()
    onPickChanged: { Store.set("world", pick); if (pick !== "auto") at = worlds.indexOf(pick); else next() }   // "by itself" shows at once that it moves on
    Component.onCompleted: { Ui.hears++; changed = stage.time }
    Component.onDestruction: Ui.hears--
    property real before: 0
    Connections {
        target: root.stage
        function onTimeChanged() {
            const dt = Math.max(0, Math.min(0.1, root.stage.time - root.before)); root.before = root.stage.time
            Beat.spread(root.stage.now, dt)
            root.far += dt * (0.25 + (Music.playing ? 0.55 : 0) + root.stage.beat * 1.7)
            // By itself the world changes on a strong beat, not in the middle of a quiet place.
            if (root.pick === "auto" && root.stage.time - root.changed > 26 && root.stage.beat > 0.7) root.next()
        }
    }
    Connections { target: Music; function onSongChanged() { if (root.pick === "auto") root.next() } }
    function next() { at = (at + 1) % worlds.length; changed = stage.time }
    function stir() { awake = true; rest.restart() }
    Timer { id: rest; interval: 2600; running: true; onTriggered: root.awake = false }
    Rectangle { anchors.fill: parent; color: "black" }
    Image { id: art; visible: false; source: Music.picture(Music.song?.image, 720); asynchronous: true; mipmap: true; retainWhileLoading: true }
    ShaderEffectSource { id: cover; sourceItem: Rectangle { width: 512; height: 512; visible: false
            gradient: Gradient { GradientStop { position: 0; color: Ui.high } GradientStop { position: 1; color: Ui.deep } }
            Image { anchors.fill: parent; source: art.source; fillMode: Image.PreserveAspectCrop; asynchronous: true; mipmap: true; retainWhileLoading: true }
            ShaderEffect { anchors.fill: parent; visible: root.stage.live.alive > 0; property var source: root.stage.live.sheet; opacity: root.stage.live.alive } }
        width: 512; height: 512; textureSize: Qt.size(512, 512); mipmap: true; visible: false; smooth: true }
    Repeater {
        model: root.worlds
        Loader {
            id: world
            required property string modelData
            required property int index
            anchors.fill: parent; active: opacity > 0; opacity: root.shown === index ? 1 : 0;
            component Part: Image { required property int place; source: world.wanted && root.parts[world.modelData][place] ? root.parts[world.modelData][place] : ""; asynchronous: true; mipmap: true; visible: false }
            readonly property bool wanted: root.at === index || opacity > 0
            readonly property bool ready: one.status !== Image.Loading && two.status !== Image.Loading && three.status !== Image.Loading && one.status !== Image.Null
            readonly property bool turn: root.at === index && ready
            onTurnChanged: if (turn) root.shown = index
            Component.onCompleted: if (turn) root.shown = index
            Part { id: one; place: 0 } Part { id: two; place: 1 } Part { id: three; place: 2 }
            Behavior on opacity { NumberAnimation { duration: 1300; easing.type: Easing.InOutQuad } }
            sourceComponent: ShaderEffect {
                property var cover: cover_
                readonly property var cover_: root.art_
                property var one_: one
                property var two_: two
                property var three_: three
                property real time: root.stage.time
                property real beat: root.stage.beat
                property real far: root.far
                property size box: Qt.size(width, height)
                property point lean: root.stage.lean
                property color a: root.main
                property color b: root.second
                property color c: root.depth
                property var low: Beat.low
                property var high: Beat.high
                // The drop is counted point by point: at three quarters of the size nobody sees it, and it costs half.
                layer.enabled: world.modelData === "drop"; layer.smooth: true; layer.textureSize: Qt.size(width * 0.75, height * 0.75)
                fragmentShader: "/shaders/dive-" + world.modelData + ".frag.qsb"
            }
        }
    }
    readonly property var art_: cover
    // Two lights that can be told apart and a dark that belongs to them, whatever the theme is.
    readonly property bool dull: Ui.bright(Ui.b) < 0.24 || Ui.b.hslSaturation < 0.12
    readonly property color main: Ui.light || Ui.bright(Ui.a) < 0.12 ? Ui.high : Ui.a
    readonly property color second: dull || Ui.light ? Qt.hsla((Math.max(0, main.hslHue) + 0.86) % 1, Math.max(0.55, main.hslSaturation), 0.6, 1) : Ui.b
    readonly property color depth: Qt.hsla(Math.max(0, second.hslHue), Math.min(0.7, second.hslSaturation), 0.13, 1)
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
        y: root.height - 92 - (item?.height ?? 0) - (root.up ? 74 : 0); Behavior on y { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        sourceComponent: WordLine { stage: root.stage; size: Math.max(28, root.height / 26); boxed: false }
    }
    Item {
        anchors.fill: parent; opacity: root.up ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 260 } }
        Rectangle { width: parent.width; height: 150; gradient: Gradient { GradientStop { position: 0; color: "#a0000000" } GradientStop { position: 1; color: "transparent" } } }
        Rectangle { width: parent.width; height: 210; anchors.bottom: parent.bottom; gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: "#c0000000" } } }
        Press { x: 24; y: 42; name: "left"; ink: "white"; side: 24; tip: qsTr("Назад к музыке"); onClicked: Ui.view = "" }
        Chips { readonly property var all: ["auto"].concat(root.worlds); y: 42; anchors.horizontalCenter: parent.horizontalCenter; side: 38; dark: true; labels: [qsTr("Само"), qsTr("Звезда"), qsTr("Тоннель"), qsTr("Капля")]; at: all.indexOf(root.pick); onPicked: index => root.pick = all[index] }
        Item {
            x: 30; width: parent.width - 60; height: 80; anchors.bottom: parent.bottom; anchors.bottomMargin: root.up ? 14 : -20; Behavior on anchors.bottomMargin { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            HoverHandler { id: over; onPointChanged: root.stir() }
            Slide { id: line; width: parent.width; clear: true; rate: Music.playing && Music.duration > 1 ? Music.deck.playbackRate / Music.duration : 0; flowing: Music.playing; knob: 4.5; marks: Music.skips; value: Music.duration ? Music.position / Music.duration : 0; hint: part => Music.clock(part * Music.duration); onMoved: part => Music.seek(part * Music.duration); onWheel: by => Music.seek(Music.position + by * 5) }
            Column { y: 30; width: parent.width * 0.36
                Text { width: parent.width; elide: Text.ElideRight; text: Music.song?.title ?? qsTr("Включите песню"); color: "white"; font.pixelSize: 18; font.weight: Font.DemiBold; textFormat: Text.PlainText }
                Text { width: parent.width; elide: Text.ElideRight; text: Music.byline(Music.song); color: "#d0ffffff"; font.pixelSize: 13; textFormat: Text.PlainText } }
            Row { y: 28; anchors.horizontalCenter: parent.horizontalCenter; spacing: 12
                Press { name: "back"; ink: "white"; side: 26; anchors.verticalCenter: parent.verticalCenter; tip: qsTr("Назад"); onClicked: Music.back() }
                Press { name: Music.wanted ? "pause" : "play"; ink: "white"; side: 34; tip: Music.wanted ? qsTr("Пауза") : qsTr("Слушать"); onClicked: Music.toggle() }
                Press { name: "next"; ink: "white"; side: 26; anchors.verticalCenter: parent.verticalCenter; tip: qsTr("Дальше"); onClicked: Music.next() } }
            Row { y: 32; anchors.right: parent.right; spacing: 4
                Press { name: Music.muted || !Music.volume ? "silent" : "sound"; ink: "white"; side: 24; tip: qsTr("Звук (M)"); onClicked: Music.muted = !Music.muted }
                Slide { width: 96; clear: true; anchors.verticalCenter: parent.verticalCenter; value: Music.muted ? 0 : Music.volume; onDragChanged: if (held) { Music.muted = false; Music.volume = drag } onMoved: part => { Music.muted = false; Music.volume = part } onWheel: by => Music.louder(by * 0.05) }
                Item { width: 10; height: 1 }
                Press { name: Music.isLiked(Music.song) ? "loved" : "heart"; ink: "white"; on: Music.isLiked(Music.song); side: 24; tip: qsTr("В избранное"); onClicked: Music.like(Music.song) }
                Press { name: "words"; ink: "white"; on: root.words; side: 24; tip: qsTr("Слова песни"); onClicked: { root.words = !root.words; Store.set("diveWords", root.words) } }
                Press { name: root.Window.visibility === Window.FullScreen ? "shrink" : "grow"; ink: "white"; side: 24; tip: qsTr("Весь экран (F)"); onClicked: root.full() } }
        }
    }
}

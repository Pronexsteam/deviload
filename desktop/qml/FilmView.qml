import QtQuick
import QtMultimedia
import "vault.mjs" as Sums
// The viewer of the file library: a film with everything at hand the moment the mouse moves, a photo that comes nearer.
Item {
    id: root
    readonly property var item: Vault.film
    readonly property string address: item ? String(System.address(item.file)) : ""
    readonly property bool photo: item?.kind === "photo"
    readonly property bool playing: player.playbackState === MediaPlayer.PlayingState
    property string menu: ""           // "", "main", "speed", "voice", "words"
    property bool awake: true
    readonly property bool up: awake || !photo && !playing || !!menu || line.held || loud.held
    property bool filled: false
    property bool failed: false
    property bool rested: false        // our own music waits while a film plays
    signal full()

    // ---- What is open
    property string key: ""
    function save() { if (key && player.duration > 0 && player.source != "") Vault.leftAt(key, player.position / 1000, player.duration / 1000) }
    function read() {
        save()
        key = item?.key ?? ""; failed = !address; menu = ""; lens.near = 1; lens.at = Qt.point(0, 0); words = []; spoken = ""; beside = []
        player.stop(); player.source = ""
        if (photo || !address) { stir(); return }
        from = Vault.leftOf(item)
        beside = Sums.beside(item.file).map(one => [String(System.address(one[0])), one[1]]).filter(one => one[0]); if (beside.length && Store.get("filmWords") === true) speak(0)
        if (Music.playing) { Music.toggle(); rested = true }
        player.source = address; player.play(); stir()
    }
    property real from: 0
    Component.onCompleted: read()
    Connections { target: Vault; function onNowChanged() { root.read() } }
    // It is being left: nothing sounds while the picture fades.
    readonly property bool here: Ui.view === "film"
    onHereChanged: if (here) { if (player.source == "" && !photo) read() } else { save(); player.pause(); if (rested && !Music.playing) Music.toggle(); rested = false }
    Component.onDestruction: player.source = ""

    function toggle() { if (photo || failed) return; if (playing) player.pause(); else { if (player.duration - player.position < 300) player.position = 0; player.play() } flash.show(playing ? "play" : "pause"); stir() }
    function step(by) { if (photo) return go(by > 0 ? 1 : -1); player.position = Math.max(0, Math.min(player.duration - 100, player.position + by * 1000)); stir() }
    function go(by) { const next = Vault.near(by); if (next) Vault.now = next.key }
    function stir() { awake = true; rest.restart() }

    // ---- Subtitles that lie beside the film
    property var beside: []
    property int chosen: -1
    property var words: []
    property string spoken: ""
    function speak(index) { chosen = index; words = index < 0 ? [] : Sums.cues(System.read(beside[index][0])); spoken = ""; player.activeSubtitleTrack = -1 }

    Rectangle { anchors.fill: parent; color: "black" }
    VideoOutput { id: screen; anchors.fill: parent; visible: !root.photo; fillMode: root.filled ? VideoOutput.PreserveAspectCrop : VideoOutput.PreserveAspectFit }
    MediaPlayer {
        id: player
        videoOutput: screen; audioOutput: AudioOutput { device: Music.outlet; muted: Music.muted; volume: Music.volume * Music.volume }
        onMediaStatusChanged: { if (player.mediaStatus === MediaPlayer.LoadedMedia && root.from > 0) { player.position = root.from * 1000; Music.said(qsTr("Продолжаю с ") + Sums.clock(root.from)); root.from = 0 } if (player.mediaStatus === MediaPlayer.EndOfMedia) { Vault.leftAt(root.key, 0, 0); root.stir() } }
        onPositionChanged: if (root.words.length) root.spoken = Sums.said(root.words, player.position / 1000)
        onErrorOccurred: root.failed = true
    }
    // The place is kept while it plays, so a sudden end loses little.
    Timer { running: root.playing; interval: 15000; repeat: true; onTriggered: root.save() }
    Item {
        id: lens
        property real near: 1
        property point at: Qt.point(0, 0)
        anchors.fill: parent; visible: root.photo; clip: true
        function hold(point) { const w = Math.max(0, picture.paintedWidth * near - width) / 2, h = Math.max(0, picture.paintedHeight * near - height) / 2; at = Qt.point(Math.max(-w, Math.min(w, point.x)), Math.max(-h, Math.min(h, point.y))) }
        function closer(by, where) { const next = Math.max(1, Math.min(8, near * by)), dx = where.x - width / 2, dy = where.y - height / 2, k = next / near; near = next; hold(Qt.point(dx - (dx - at.x) * k, dy - (dy - at.y) * k)) }
        AnimatedImage {
            id: picture
            anchors.fill: parent; fillMode: Image.PreserveAspectFit; autoTransform: true; asynchronous: true; mipmap: true; source: root.item?.kind === "photo" ? System.address(root.item.file) : ""
            transform: [Scale { origin.x: picture.width / 2; origin.y: picture.height / 2; xScale: lens.near; yScale: lens.near; Behavior on xScale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } } Behavior on yScale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } } }, Translate { x: lens.at.x; y: lens.at.y }]
            onStatusChanged: if (status === Image.Error && root.photo) root.failed = true
        }
    }
    Text { visible: root.failed; anchors.centerIn: parent; text: root.address ? qsTr("Этот файл здесь не открывается") : qsTr("Файла нет на месте"); color: "white"; font.pixelSize: 20 }
    Pill { visible: root.failed && !!root.address; anchors.horizontalCenter: parent.horizontalCenter; y: parent.height / 2 + 34; name: "tv"; label: qsTr("Открыть в другой программе"); z: 2; onClicked: Qt.openUrlExternally(root.address) }

    Timer { id: rest; interval: 2500; onTriggered: root.awake = over.hovered }
    MouseArea {
        id: pad
        anchors.fill: parent; hoverEnabled: true
        cursorShape: root.up ? root.photo && lens.near > 1 ? Qt.OpenHandCursor : Qt.ArrowCursor : Qt.BlankCursor
        property point last
        property point grip
        property bool dragged: false
        onPressed: mouse => { grip = Qt.point(mouse.x - lens.at.x, mouse.y - lens.at.y); dragged = false }
        onPositionChanged: mouse => { if (Math.abs(mouse.x - last.x) + Math.abs(mouse.y - last.y) > 2) { last = Qt.point(mouse.x, mouse.y); root.stir() } if (pressed && root.photo && lens.near > 1) { dragged = true; lens.hold(Qt.point(mouse.x - grip.x, mouse.y - grip.y)) } }
        onExited: { if (!over.hovered) root.awake = false }
        onClicked: { if (root.menu) { root.menu = ""; return } if (!root.photo) once.restart() }
        onDoubleClicked: mouse => { once.stop(); if (root.photo) lens.near > 1 ? lens.closer(0.01, Qt.point(mouse.x, mouse.y)) : lens.closer(2.5, Qt.point(mouse.x, mouse.y)); else root.full() }
        onWheel: event => { if (root.photo) lens.closer(event.angleDelta.y > 0 ? 1.25 : 0.8, Qt.point(event.x, event.y)); else Music.louder(event.angleDelta.y > 0 ? 0.05 : -0.05); root.stir() }
    }
    // A single click waits to see whether it is the first half of a double one.
    Timer { id: once; interval: 220; onTriggered: root.toggle() }
    Rectangle {
        id: flash
        anchors.centerIn: parent; width: 84; height: 84; radius: 42; color: "#90000000"; opacity: 0
        function show(name) { sign.name = name; pop.restart() }
        Icon { id: sign; anchors.centerIn: parent; name: "play"; ink: "white"; side: 40 }
        ParallelAnimation { id: pop
            NumberAnimation { target: flash; property: "opacity"; from: 1; to: 0; duration: 520; easing.type: Easing.InQuad }
            NumberAnimation { target: flash; property: "scale"; from: 0.8; to: 1.35; duration: 520; easing.type: Easing.OutCubic } }
    }
    Rectangle {
        visible: !!root.spoken; anchors.horizontalCenter: parent.horizontalCenter; y: root.height - height - (root.up ? 116 : 44); width: told.width + 28; height: told.height + 14; radius: 12; color: "#a0000000"; Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        Text { id: told; anchors.centerIn: parent; width: Math.min(implicitWidth, root.width * 0.8); wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter; text: root.spoken; textFormat: Text.PlainText; color: "white"; font.pixelSize: Math.max(18, root.height * 0.034); font.weight: Font.DemiBold }
    }

    Item {
        anchors.fill: parent; opacity: root.up ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        Rectangle { width: parent.width; height: 130; gradient: Gradient { GradientStop { position: 0; color: "#b0000000" } GradientStop { position: 1; color: "transparent" } } }
        Rectangle { width: parent.width; height: root.photo ? 120 : 190; anchors.bottom: parent.bottom; gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: "#d0000000" } } }
        Press { x: 22; y: 40; name: "left"; ink: "white"; side: 24; tip: qsTr("К файлам (Esc)"); onClicked: Ui.view = "" }
        Column {
            x: 72; y: 42; width: parent.width - 260
            Text { width: parent.width; elide: Text.ElideRight; text: root.item?.title ?? ""; color: "white"; font.pixelSize: 16; font.weight: Font.DemiBold; textFormat: Text.PlainText }
            Text { width: parent.width; elide: Text.ElideRight; text: root.item ? [root.item.channel, Sums.bytes(root.item.bytes), root.photo && picture.sourceSize.width ? picture.sourceSize.width + "×" + picture.sourceSize.height : ""].filter(one => one).join(" · ") : ""; color: "#d0ffffff"; font.pixelSize: 13; textFormat: Text.PlainText }
        }
        Item {
            id: bar
            x: 22; width: parent.width - 44; anchors.bottom: parent.bottom; anchors.bottomMargin: root.up ? 12 : -14; height: 74; Behavior on anchors.bottomMargin { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
            HoverHandler { id: over; onPointChanged: root.stir() }
            Slide {
                id: line
                visible: !root.photo; width: parent.width; clear: true; knob: 4.5; value: player.duration ? player.position / player.duration : 0; hint: part => Sums.clock(part * player.duration / 1000)
                onMoved: part => player.position = part * player.duration; onWheel: by => root.step(by * 5)
            }
            KeysRow { ink: "white";
                y: 26; spacing: 4
                Press { visible: !root.photo; name: root.playing ? "pause" : "play"; ink: "white"; side: 30; tip: root.playing ? qsTr("Пауза (пробел)") : qsTr("Смотреть (пробел)"); onClicked: root.toggle() }
                Press { enabled: !!Vault.near(-1); opacity: Vault.near(-1) ? 1 : 0.35; name: "back"; ink: "white"; side: 24; anchors.verticalCenter: parent.verticalCenter; tip: qsTr("Прошлый файл"); onClicked: root.go(-1) }
                Press { enabled: !!Vault.near(1); opacity: Vault.near(1) ? 1 : 0.35; name: "next"; ink: "white"; side: 24; anchors.verticalCenter: parent.verticalCenter; tip: qsTr("Следующий файл"); onClicked: root.go(1) }
                Press { visible: !root.photo; name: Music.muted || !Music.volume ? "silent" : "sound"; ink: "white"; side: 24; anchors.verticalCenter: parent.verticalCenter; tip: qsTr("Звук (M)"); onClicked: Music.muted = !Music.muted }
                Slide { id: loud; visible: !root.photo; width: 90; clear: true; anchors.verticalCenter: parent.verticalCenter; value: Music.muted ? 0 : Music.volume
                    onDragChanged: if (held) { Music.muted = false; Music.volume = drag } onMoved: part => { Music.muted = false; Music.volume = part } onWheel: by => Music.louder(by * 0.05) }
                Text { visible: !root.photo; leftPadding: 14; anchors.verticalCenter: parent.verticalCenter; text: Sums.clock((line.held ? line.drag * player.duration : player.position) / 1000) + " / " + Sums.clock(player.duration / 1000); color: "white"; font.pixelSize: 13 }
            }
            KeysRow { ink: "white";
                y: 28; anchors.right: parent.right; spacing: 4
                Press { readonly property bool fav: Vault.marks.get(root.key)?.fav ?? false; name: fav ? "loved" : "heart"; ink: "white"; on: fav; side: 24; tip: qsTr("В избранное"); onClicked: Vault.love(root.key) }
                Press { name: "folder"; ink: "white"; side: 24; tip: qsTr("Показать в папке"); onClicked: System.reveal(root.item.file) }
                Press { visible: !root.photo; name: "gear"; ink: "white"; on: !!root.menu; side: 24; tip: qsTr("Настройки"); onClicked: root.menu = root.menu ? "" : "main" }
                Press { visible: !root.photo; name: "fill"; ink: "white"; on: root.filled; side: 24; tip: qsTr("Без чёрных полос"); onClicked: root.filled = !root.filled }
                Press { name: root.Window.visibility === Window.FullScreen ? "shrink" : "grow"; ink: "white"; side: 24; tip: qsTr("Весь экран (F)"); onClicked: root.full() }
            }
        }
        Rectangle {
            id: box
            property bool shown: !!root.menu; visible: opacity > 0; opacity: shown ? 1 : 0; scale: shown ? 1 : 0.9; transformOrigin: Item.BottomRight; clip: true
            Behavior on opacity { NumberAnimation { duration: 140 } } Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutBack } } Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            width: 270; height: shown ? choices.height + 16 : height; radius: 14; color: "#f0151013"; border.color: "#30ffffff"
            anchors.right: parent.right; anchors.rightMargin: 62; anchors.bottom: bar.top; anchors.bottomMargin: 8
            function named(track, n) { const name = track.stringValue(MediaMetaData.Title) || track.stringValue(MediaMetaData.Language); return name || qsTr("Дорожка ") + (n + 1) }
            readonly property var texts: root.beside.map((one, n) => ({ name: one[1], on: root.chosen === n && root.words.length > 0, run: () => { root.speak(n); Store.set("filmWords", true) } }))
                .concat(Array.from(player.subtitleTracks).map((track, n) => ({ name: box.named(track, n), on: player.activeSubtitleTrack === n, run: () => { root.speak(-1); player.activeSubtitleTrack = n } })))
            readonly property var list: root.menu === "main" ? [{ icon: "speed", name: qsTr("Скорость"), value: player.playbackRate === 1 ? qsTr("Обычная") : player.playbackRate + "×", run: () => root.menu = "speed" }]
                    .concat(player.audioTracks.length > 1 ? [{ icon: "voice", name: qsTr("Озвучка"), value: String(player.activeAudioTrack + 1), run: () => root.menu = "voice" }] : [], texts.length ? [{ icon: "words", name: qsTr("Субтитры"), value: texts.find(one => one.on)?.name ?? qsTr("Выкл"), run: () => root.menu = "words" }] : [])
                : root.menu === "speed" ? [{ icon: "left", name: qsTr("Скорость"), value: "", run: () => root.menu = "main" }].concat([0.5, 0.75, 1, 1.25, 1.5, 2].map(one => ({ icon: one === player.playbackRate ? "check" : "", name: one === 1 ? qsTr("Обычная") : one + "×", value: "", run: () => { player.playbackRate = one; root.menu = "" } })))
                : root.menu === "voice" ? [{ icon: "left", name: qsTr("Озвучка"), value: "", run: () => root.menu = "main" }].concat(Array.from(player.audioTracks).map((track, n) => ({ icon: player.activeAudioTrack === n ? "check" : "", name: named(track, n), value: "", run: () => { player.activeAudioTrack = n; root.menu = "" } })))
                : root.menu === "words" ? [{ icon: "left", name: qsTr("Субтитры"), value: "", run: () => root.menu = "main" }, { icon: texts.some(one => one.on) ? "" : "check", name: qsTr("Выключить"), value: "", run: () => { root.speak(-1); Store.set("filmWords", false); root.menu = "" } }]
                    .concat(texts.map(one => ({ icon: one.on ? "check" : "", name: one.name, value: "", run: () => { one.run(); root.menu = "" } }))) : []
            MouseArea { anchors.fill: parent; hoverEnabled: true; onPositionChanged: root.stir() }
            Column {
                id: choices
                x: 8; y: 8; width: parent.width - 16
                Repeater {
                    model: box.list
                    Item {
                        id: row
                        required property var modelData
                        width: parent.width; height: 38
                        Gem { anchors.fill: parent; radius: 12; body: 0; hand: hand; press: tap; ink: "#ffffff"; light: 0 }
                        Icon { visible: !!row.modelData.icon; x: 10; anchors.verticalCenter: parent.verticalCenter; name: row.modelData.icon || "check"; ink: "white"; side: 18 }
                        Text { x: 38; width: 130; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; text: row.modelData.name; color: "white"; font.pixelSize: 14; textFormat: Text.PlainText }
                        Text { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; text: row.modelData.value; color: "#a8ffffff"; font.pixelSize: 13; textFormat: Text.PlainText }
                        HoverHandler { id: hand; cursorShape: Qt.PointingHandCursor }
                        TapHandler { id: tap; onTapped: row.modelData.run() }
                    }
                }
            }
        }
    }
}

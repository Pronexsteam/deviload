import QtQuick
import QtQuick.Controls.Basic
// "What is playing?": listens to this computer, to the microphone or to a file, names the song and remembers it.
Popup {
    id: root
    property string state_: "idle"    // idle, listening, thinking, found, none, error
    property var found: null
    property int turn: 0
    property bool paused: false        // our own music waits while we listen
    property int from: Math.max(0, Math.min(1, Store.get("earFrom") ?? 0))     // computer, microphone, file
    property string output: ""        // which speakers are listened to; empty: the ones that sound
    onOutputChanged: { past = false; if (opened) listen() }
    property bool past: false          // the list of found songs is shown
    property real loud: 0
    property var heard: Array.from(Store.get("heard") ?? [])
    readonly property bool busy: state_ === "listening" || state_ === "thinking"
    anchors.centerIn: parent; width: 480; height: 560; modal: true; padding: 0
    Overlay.modal: Rectangle { color: "#80000000" }
    background: Sheet { radius: 20 }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 } NumberAnimation { property: "scale"; from: 0.92; to: 1; duration: 220; easing.type: Easing.OutCubic } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 120 } }
    property bool given: false         // a file came with the opening
    onOpened: { if (given) return given = false; past = false; if (from === 2) from = 0; listen() }
    onClosed: { stop(); if (paused && !Music.playing) Music.toggle(); paused = false }
    function stop() { turn++; if (state_ === "listening") Core.call("hush", {}); state_ = "idle"; loud = 0 }
    function choose(index) { stop(); past = false; found = null; from = index; if (index === 2) return Ui.pick("hearing"); Store.set("earFrom", index); listen() }
    function listen() {
        stop()
        const mine = ++turn, me = root      // an answer that comes when the window is gone finds no turn
        found = null; state_ = "listening"
        if (Music.playing) { Music.toggle(); paused = true }
        Core.call("listen", { from: from === 1 ? "microphone" : "computer", device: from === 1 ? Music.mic : output }, (sound, error) => {
            if (me?.turn !== mine) return
            loud = 0
            if (!sound) { state_ = /Nothing is playing/.test(error) ? "none" : "error"; return }
            hear(sound)
        })
    }
    function file(path) {
        if (!opened) { given = true; open() }
        past = false; stop(); from = 2; found = null; state_ = "thinking"
        const mine = turn, me = root
        Core.call("listenFile", { path: path }, sound => { if (me?.turn !== mine) return; if (sound) hear(sound); else state_ = "error" })
    }
    function hear(sound) { state_ = "thinking"; mind.mine = turn; mind.sendMessage({ sound: sound }) }
    function remember(song) {
        heard = [Object.assign({ when: Date.now() }, song)].concat(heard.filter(one => one.title !== song.title || one.artist !== song.artist)).slice(0, 100)
        Store.set("heard", heard)
    }
    function forget(song) { heard = heard.filter(one => one !== song); Store.set("heard", heard) }
    function play(song) {
        Core.call("catalog", { kind: "search", value: song.artist + " " + song.title, filter: "songs", language: Ui.language }, data => { const one = Music.songsOf(data?.sections?.[0]?.items)[0]; if (one) { paused = false; Music.playAlone(one); root.close() } else Music.said(qsTr("Этой песни нет в каталоге")) })
    }
    function ago(when) { const days = Math.floor((new Date().setHours(0, 0, 0, 0) - new Date(when).setHours(0, 0, 0, 0)) / 86400000); return days <= 0 ? Qt.formatTime(new Date(when), "HH:mm") : days === 1 ? qsTr("Вчера") : Qt.formatDate(new Date(when), "d MMMM") }
    // Another microphone is tried at once.
    Connections { target: Music; enabled: root.opened && root.from === 1; function onMicChanged() { root.past = false; root.listen() } }
    Connections { target: Core; enabled: root.state_ === "listening"; function onEvent(name, data) { if (name === "ear") root.loud = Math.max(Math.min(1, Math.sqrt(data)), root.loud * 0.72) } }
    WorkerScript {
        id: mind
        property int mine: 0
        source: "ear.mjs"
        onMessage: mark => {
            if (mine !== root.turn) return
            if (!mark.peaks || mark.loud < 200) { root.state_ = "none"; return }
            const me = root, asked = mind.mine
            Core.call("recognize", { uri: mark.uri, samplems: mark.samplems }, (song, error) => {
                if (me?.turn !== asked) return
                root.found = song; root.state_ = song ? "found" : error ? "error" : "none"
                if (song) root.remember(song)
            })
        }
    }
    contentItem: Item {
        Press { anchors.right: parent.right; anchors.rightMargin: 16; y: 18; name: "close"; tip: qsTr("Закрыть"); onClicked: root.close(); z: 2 }
        Chips { x: 22; y: 20; labels: [qsTr("Компьютер"), qsTr("Микрофон"), qsTr("Файл")]; at: root.past ? -1 : root.from; onPicked: index => root.choose(index) }
        // Which microphone listens, the same choice as in the settings, or which speakers are listened to.
        Item {
            id: which
            readonly property var usual: Music.mics.find(one => one.usual)
            readonly property bool micro: root.from === 1
            readonly property string named: !micro ? Music.speakers.find(one => one.id === root.output)?.name ?? qsTr("Где звучит") : Music.micName || usual?.name || qsTr("нет микрофона")
            z: 2; y: 70; anchors.horizontalCenter: parent.horizontalCenter; height: 34; width: Math.min(400, said.implicitWidth + 74)
            visible: opacity > 0; opacity: (micro || root.from === 0 && Qt.platform.os === "windows" && Music.speakers.length > 1) && !root.past ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 180 } }
            Accessible.role: Accessible.Button; Accessible.name: (micro ? qsTr("Микрофон") : qsTr("Колонки")) + ": " + named; Accessible.onPressAction: pick()
            function pick() {
                if (!micro) return Ui.menu(null, { choices: () => [[root.output ? "" : "check", qsTr("Где звучит"), () => root.output = ""]].concat(Music.speakers.map(one => [one.id === root.output ? "check" : "", one.name, () => root.output = one.id])) }, mapToItem(null, width / 2 - 134, height + 6))
                const row = one => [one.id === Music.mic ? "check" : "", one.name, () => Music.mic = one.id]
                Ui.menu(null, { choices: () => [[Music.micName ? "" : "check", qsTr("Как в системе"), () => Music.mic = ""]].concat(Music.mics.map(row)) }, mapToItem(null, width / 2 - 134, height + 6))
            }
            Gem { anchors.fill: parent; radius: 17; hand: near_; press: hit }
            Icon { x: 14; anchors.verticalCenter: parent.verticalCenter; name: which.micro ? "mic" : "sound"; side: 16 }
            Text { id: said; x: 38; width: parent.width - 74; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: which.named; color: Ui.ink; font.pixelSize: 13; font.weight: Font.Medium; textFormat: Text.PlainText }
            Icon { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 1; name: "s-down-0"; side: 9; ink: "soft" }
            HoverHandler { id: near_; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: hit; onTapped: which.pick() }
        }
        Item {
            anchors.fill: parent; opacity: root.past ? 0 : 1; visible: opacity > 0; scale: root.past ? 0.95 : 1
            Behavior on opacity { NumberAnimation { duration: 200 } } Behavior on scale { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
            Item {
                y: which.visible ? 100 : 84; width: 220; height: 220; anchors.horizontalCenter: parent.horizontalCenter
                Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Repeater {
                    model: 4
                    Rectangle {
                        id: ring
                        required property int index
                        anchors.centerIn: parent; radius: width / 2; color: "transparent"; border.width: 2; border.color: Ui.red
                        visible: root.busy
                        property real part: 0
                        width: 90 + part * 150; height: width; opacity: 0.8 * (1 - part)
                        SequentialAnimation on part { running: ring.visible; loops: Animation.Infinite; PauseAnimation { duration: ring.index * 550 } NumberAnimation { from: 0; to: 1; duration: 2200; easing.type: Easing.OutQuad } PauseAnimation { duration: (3 - ring.index) * 550 } }
                    }
                }
                // How loud it is right now, so that a silent microphone is seen at once.
                Rectangle { anchors.centerIn: parent; width: 96 + root.loud * 74; height: width; radius: width / 2; color: Ui.glow(0.24); visible: root.state_ === "listening"; Behavior on width { NumberAnimation { duration: 110; easing.type: Easing.OutQuad } } }
                Rectangle {
                    anchors.centerIn: parent; width: 96; height: 96; radius: 48; visible: root.state_ !== "found"
                    color: Ui.key
                    Icon { anchors.centerIn: parent; name: ["ear", "mic", "folder"][root.from]; ink: "on"; side: 44 }
                }
                Cover { anchors.fill: parent; visible: root.state_ === "found"; radius: 20; picture: root.found?.image ?? "" }
            }
            Column {
                y: 326; width: parent.width - 48; x: 24; spacing: 6
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; color: Ui.ink; font.pixelSize: 24; font.weight: Font.DemiBold; textFormat: Text.PlainText
                    text: root.state_ === "listening" ? root.from ? qsTr("Слушаю микрофон…") : qsTr("Слушаю компьютер…") : root.state_ === "thinking" ? qsTr("Узнаю…") : root.state_ === "found" ? root.found.title : root.state_ === "none" ? qsTr("Не узнал") : root.state_ === "error" ? qsTr("Не получилось") : qsTr("Выберите файл") }
                Text { width: parent.width; height: 40; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; color: Ui.soft; font.pixelSize: 14; textFormat: Text.PlainText
                    text: root.state_ === "listening" ? root.from ? qsTr("Поднесите ближе к музыке. Запись не сохраняется и никуда не уходит") : qsTr("Включите видео, игру или фильм с музыкой. Нужно секунд десять")
                        : root.state_ === "found" ? root.found.artist + (root.found.album ? " · " + root.found.album : "")
                        : root.state_ === "none" ? root.from === 2 ? qsTr("Такой записи нет в базе") : qsTr("Музыки не слышно, или такой записи нет в базе")
                        : root.state_ === "error" ? root.from === 1 ? qsTr("Проверьте, что микрофон подключён и разрешён в настройках системы") : root.from === 2 ? qsTr("В этом файле не нашлось звука") : qsTr("Проверьте интернет и попробуйте ещё раз") : "" }
                Item { width: 1; height: 6 }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 10
                    Pill { visible: root.state_ === "found"; name: "play"; label: qsTr("Слушать"); main: true; onClicked: root.play(root.found) }
                    Pill { visible: !root.busy; label: root.from === 2 ? qsTr("Другой файл") : root.state_ === "found" ? qsTr("Ещё одну") : qsTr("Попробовать снова"); onClicked: root.from === 2 ? Ui.pick("hearing") : root.listen() }
                    Pill { visible: root.busy; label: qsTr("Остановить"); onClicked: root.stop() }
                }
            }
        }
        Item {
            anchors.fill: parent; anchors.topMargin: 74; anchors.bottomMargin: 72; opacity: root.past ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 200 } }
            Text { anchors.centerIn: parent; visible: !root.heard.length; text: qsTr("Здесь будут песни, которые вы узнали"); color: Ui.soft; font.pixelSize: 14 }
            ListView {
                x: 14; width: parent.width - 28; height: parent.height; clip: true; spacing: 4; model: root.heard; boundsBehavior: Flickable.StopAtBounds; ScrollBar.vertical: Scroll {}
                delegate: Item {
                    id: row
                    required property var modelData
                    width: ListView.view.width; height: 60
                    Gem { anchors.fill: parent; radius: 14; body: 0; hand: over; press: tap }
                    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: tap; onTapped: root.play(row.modelData) }
                    Cover { x: 8; anchors.verticalCenter: parent.verticalCenter; width: 44; height: 44; radius: 12; picture: row.modelData.image ?? "" }
                    Column { x: 64; width: parent.width - 170; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                        Text { width: parent.width; elide: Text.ElideRight; text: row.modelData.title; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText }
                        Text { width: parent.width; elide: Text.ElideRight; text: row.modelData.artist; color: Ui.soft; font.pixelSize: 13; textFormat: Text.PlainText } }
                    Text { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; visible: !over.hovered; text: root.ago(row.modelData.when); color: Ui.soft; font.pixelSize: 12 }
                    Press { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; visible: over.hovered; name: "trash"; side: 18; tip: qsTr("Убрать"); onClicked: root.forget(row.modelData) }
                }
            }
        }
        Pill { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - 60; implicitHeight: 38; name: root.past ? "left" : "clock"; label: root.past ? qsTr("Назад") : qsTr("Найденные") + (root.heard.length ? " · " + root.heard.length : ""); onClicked: { if (!root.past) root.stop(); root.past = !root.past } }
    }
}

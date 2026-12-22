import QtQuick
import QtQuick.Effects
import QtMultimedia
// Name the song: a piece of one of the listener's own songs, four names, ten seconds. The cover clears as time goes.
Item {
    id: root
    required property var stage
    readonly property int rounds: 10
    property var pool: []
    property var asked: []            // { song, names, guess }
    property var now: null
    property int round: 0
    property int score: 0
    property int row: 0               // right answers one after another
    property int gain: 0
    property real rest: 1             // of the time
    property string state_: "load"    // load, ask, told, over, few
    property int best: Store.get("gameBest") ?? 0
    property bool record: false
    property real pulse: 0
    property bool wasPlaying: false
    function mix(list) { for (let n = list.length - 1; n > 0; n--) { const k = Math.floor(Math.random() * (n + 1)); [list[n], list[k]] = [list[k], list[n]] } return list }
    /// A name as it is said, without what stands in brackets.
    function name(song) { return song.title.replace(/\s*[([](?:feat|ft|official|from|prod|lyric|music video|audio)[^)\]]*[)\]]/gi, "").trim() || song.title }
    function gather() {
        const seen = new Set(), out = []
        for (const song of [].concat(Music.liked, ...Music.lists.map(one => one.songs), Music.history)) {
            const mark = Files.key(name(song), song.artists?.[0])
            if (mark && !seen.has(mark)) { seen.add(mark); out.push(song) }
        }
        return out
    }
    function begin() {
        asked = []; round = score = row = gain = 0; record = false; pool = mix(gather()); spare = null; state_ = "load"
        if (new Set(pool.map(song => Files.tidy(name(song)))).size < 8) { state_ = "few"; return }
        prepare(); deal()
    }
    // The next song is made ready while this one plays.
    property var spare: null
    function prepare() {
        const song = pool.shift()
        if (!song) { spare = { song: null }; return }
        const mine = spare = { song: song, url: "" }, home = Files.address(song), put = url => {
            if (spare !== mine) return
            if (!url) return prepare()
            mine.url = url; if (state_ === "load") deal()
        }
        if (home) put(home); else Core.call("stream", { id: song.id, preload: true }, data => put(data?.url ?? ""))
    }
    function deal() {
        if (round >= rounds || spare && !spare.song) return finish()
        if (!spare?.url) { state_ = "load"; return }
        const song = spare.song, own = name(song), names = [own], artist = song.artists[0]
        for (const other of mix(gather())) { if (names.length > 3) break; const title = name(other); if (!names.some(one => Files.tidy(one) === Files.tidy(title))) names.push(title) }
        now = { song: song, names: mix(names), right: 0, guess: -1 }; now.right = now.names.indexOf(own); nowChanged()
        round++; rest = 1; gain = 0; aimed = again = false
        player.source = spare.url; player.play(); state_ = "wait"
        // The helper keeps the song that is heard; only a promised one may be pushed out by the next.
        spare = null; if (/^file:/.test(String(player.source))) prepare(); else Core.call("stream", { id: song.id }, () => { if (now?.song === song && !spare) prepare() })
    }
    property bool aimed: false
    function answer(n) {
        if (state_ !== "ask") return
        const good = n === now.right
        now = Object.assign({}, now, { guess: n }); asked = asked.concat([now])
        row = good ? row + 1 : 0; gain = good ? Math.round((300 + 700 * rest) * (1 + Math.min(4, row - 1) * 0.25) / 10) * 10 : 0; score += gain
        state_ = "told"; after.restart()
    }
    function finish() { state_ = "over"; fade.restart(); if (score > best) { record = best > 0; best = score; Store.set("gameBest", best) } }
    Timer { id: after; interval: 2600; onTriggered: root.deal() }
    MediaPlayer {
        id: player
        audioOutput: AudioOutput { device: Music.outlet; volume: Music.muted ? 0 : Music.volume * Music.volume * root.loud }
        // From the middle, where songs are themselves.
        onPlaybackStateChanged: root.start()
        onDurationChanged: root.start()
        onPositionChanged: if (root.state_ === "wait" && root.aimed && playing && position > duration * 0.2) root.state_ = "ask"
        onErrorOccurred: root.stumble()
    }
    function start() { if (!aimed && player.playing && player.duration > 0) { aimed = true; player.position = player.duration * (0.28 + Math.random() * 0.25) } }
    // An address that does not answer is asked for anew once; a song that stays silent gives its place to another.
    property bool again: false
    function stumble() {
        if (state_ !== "wait") return
        if (again || Files.own(now.song)) return pass()
        again = true
        const mine = now
        Core.call("stream", { id: mine.song.id, refresh: true }, data => { if (now !== mine || state_ !== "wait") return; if (data?.url) { aimed = false; player.source = data.url; player.play() } else pass() })
    }
    function pass() { player.stop(); round--; state_ = "load"; deal() }
    Timer { interval: 9000; running: root.state_ === "wait" || root.state_ === "load"; repeat: true; onTriggered: root.state_ === "wait" ? root.pass() : root.prepare() }
    property real loud: 1
    NumberAnimation { id: fade; target: root; property: "loud"; to: 0; duration: 900; onFinished: { player.stop(); root.loud = 1 } }
    FrameAnimation { running: root.visible; onTriggered: { root.pulse += frameTime; if (root.state_ === "ask" && (root.rest -= frameTime / 12) <= 0) { root.rest = 0; root.answer(-1) } } }
    Component.onCompleted: { wasPlaying = Music.wanted; if (wasPlaying) Music.toggle(); begin() }
    Component.onDestruction: { player.stop(); if (wasPlaying && !Music.wanted) Music.toggle() }
    Connections { target: Music; function onWantedChanged() { if (Music.wanted) Ui.view = "" } }

    Rectangle { anchors.fill: parent; color: Ui.panel; opacity: 0.5 }
    Item {
        id: planet
        readonly property bool shown: root.state_ === "told"
        width: Math.min(300, root.height * 0.34); height: width; anchors.horizontalCenter: parent.horizontalCenter; y: root.height * 0.17; visible: root.state_ !== "over" && root.state_ !== "few"
        Halo { stage: root.stage; anchors.centerIn: parent; width: parent.width * 2.3; height: width; opacity: 0.9; beat: player.playing ? 0.25 + 0.25 * Math.abs(Math.sin(root.pulse * 4)) : 0 }
        Item {
            id: veiled
            anchors.fill: parent; visible: false; layer.enabled: true
            Image { anchors.fill: parent; source: root.now ? Music.picture(root.now.song.image, 400) : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; retainWhileLoading: false }
        }
        Item { id: round_; anchors.fill: parent; visible: false; layer.enabled: true; Rectangle { anchors.fill: parent; radius: width / 2 } }
        MultiEffect {
            anchors.fill: parent; source: veiled; maskEnabled: true; maskSource: round_; maskThresholdMin: 0.5; maskSpreadAtMin: 0.4
            blurEnabled: true; blurMax: 64; blurMultiplier: 1.6; blur: 0.55 + 0.45 * root.rest; saturation: -0.2
            opacity: planet.shown ? 0 : 1; Behavior on opacity { enabled: planet.shown; NumberAnimation { duration: 420 } }
        }
        // Known at last: the cover as a planet.
        Cover { anchors.fill: parent; radius: width / 2; ball: 1; picture: root.now ? Music.picture(root.now.song.image, 600) : ""; opacity: planet.shown ? 1 : 0; visible: opacity > 0; Behavior on opacity { enabled: planet.shown; NumberAnimation { duration: 420 } } }
        Bars { anchors.centerIn: parent; visible: root.state_ === "load" || root.state_ === "wait"; heard: false; side: 54 }
        scale: shown ? 1.05 : 1; Behavior on scale { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
    }
    Row {
        id: head
        x: (root.width - width) / 2; y: 50; spacing: 7; visible: root.state_ !== "few"
        Repeater { model: root.rounds; Rectangle { required property int index; readonly property var one: root.asked[index]; width: 44; height: 5; radius: 3; color: one ? (one.guess === one.right ? Ui.red : Ui.wash(0.5)) : Ui.wash(index === root.round - 1 ? 0.3 : 0.13); Behavior on color { ColorAnimation { duration: 250 } } } }
    }
    Text { anchors.right: head.left; anchors.rightMargin: 26; anchors.verticalCenter: head.verticalCenter; visible: head.visible && root.state_ !== "over"; text: root.score; color: Ui.ink; font.pixelSize: 24; font.weight: Font.Bold }
    Text { anchors.left: head.right; anchors.leftMargin: 26; anchors.verticalCenter: head.verticalCenter; visible: root.row > 1 && root.state_ !== "over"; text: qsTr("Подряд: ") + root.row; color: Ui.red; font.pixelSize: 16; font.weight: Font.DemiBold }
    Column {
        anchors.horizontalCenter: parent.horizontalCenter; y: root.height * 0.60; spacing: 18; visible: planet.visible; width: Math.min(760, root.width - 120)
        Rectangle { width: parent.width; height: 5; radius: 3; color: Ui.wash(0.12); opacity: root.state_ === "ask" ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 200 } }
            Rectangle { height: 5; radius: 3; width: parent.width * root.rest; color: Ui.red } }
        Item { width: parent.width; height: 34
            Text { anchors.centerIn: parent; width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; textFormat: Text.PlainText; color: root.gain ? Ui.red : Ui.ink; font.pixelSize: 22; font.weight: Font.DemiBold
                text: root.state_ === "load" || root.state_ === "wait" ? qsTr("Ищу песню…") : root.state_ !== "told" ? qsTr("Что это за песня?") : (root.gain ? "+" + root.gain + "  " : root.now.guess < 0 ? qsTr("Время вышло. ") : "") + Music.byline(root.now.song) } }
        Grid {
            opacity: root.state_ === "ask" || root.state_ === "told" ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 200 } }
            columns: 2; spacing: 14; width: parent.width
            Repeater {
                model: root.now?.names ?? []
                Item {
                    id: choice
                    required property string modelData
                    required property int index
                    readonly property bool good: root.state_ === "told" && index === root.now.right
                    readonly property bool wrong: root.state_ === "told" && index === root.now.guess && !good
                    width: (parent.width - 14) / 2; height: 62; opacity: root.state_ === "told" && !good && !wrong ? 0.35 : 1; Behavior on opacity { NumberAnimation { duration: 220 } }
                    Accessible.role: Accessible.Button; Accessible.name: modelData; Accessible.onPressAction: root.answer(index)
                    Gem { anchors.fill: parent; radius: 20; body: 0.9; main: choice.good; hand: over; press: tap }
                    Text { x: 20; anchors.verticalCenter: parent.verticalCenter; text: choice.index + 1; color: choice.good ? Ui.overRed : Ui.soft; font.pixelSize: 14; font.weight: Font.Bold }
                    Text { x: 46; width: parent.width - 86; anchors.verticalCenter: parent.verticalCenter; text: choice.modelData; color: choice.good ? Ui.overRed : Ui.ink; font.pixelSize: 16; font.weight: Font.DemiBold; elide: Text.ElideRight; textFormat: Text.PlainText }
                    Icon { visible: choice.good || choice.wrong; anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; name: choice.good ? "check" : "close"; ink: choice.good ? "on" : "ink"; side: 20 }
                    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: tap; onTapped: root.answer(choice.index) }
                }
            }
        }
    }
    // The end: the score, and the songs that were not known, to listen to.
    Column {
        anchors.horizontalCenter: parent.horizontalCenter; y: 96; spacing: 10; visible: root.state_ === "over"; width: Math.min(720, root.width - 120)
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: root.score; color: Ui.red; font.pixelSize: 96; font.weight: Font.Bold }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; color: Ui.ink; font.pixelSize: 20; text: (root.record ? qsTr("Новый рекорд! ") : "") + qsTr("Угадано ") + root.asked.filter(one => one.guess === one.right).length + qsTr(" из ") + root.asked.length + (root.record || !root.best ? "" : qsTr(" · рекорд ") + root.best) }
        Row { anchors.horizontalCenter: parent.horizontalCenter; spacing: 12; topPadding: 8; bottomPadding: 12
            Pill { name: "loop"; label: qsTr("Ещё раз"); main: true; onClicked: root.begin() }
            Pill { name: "play"; label: qsTr("Слушать эти песни"); onClicked: { const songs = root.asked.map(one => one.song); root.wasPlaying = false; Ui.view = ""; Music.play(songs, 0) } } }
        ListView {
            width: parent.width; height: Math.max(120, root.height - 400); clip: true; spacing: 2; boundsBehavior: Flickable.StopAtBounds; model: root.state_ === "over" ? root.asked : []
            delegate: Item { id: line; required property var modelData; width: ListView.view.width; height: 54
                Cover { x: 8; y: 6; width: 42; height: 42; radius: 10; picture: Music.picture(line.modelData.song.image, 96) }
                Text { x: 64; y: 8; width: parent.width - 120; text: root.name(line.modelData.song); color: Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold; elide: Text.ElideRight; textFormat: Text.PlainText }
                Text { x: 64; y: 29; width: parent.width - 120; text: Music.byline(line.modelData.song); color: Ui.soft; font.pixelSize: 12; elide: Text.ElideRight; textFormat: Text.PlainText }
                Icon { anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; name: line.modelData.guess === line.modelData.right ? "check" : "close"; ink: line.modelData.guess === line.modelData.right ? "red" : "soft"; side: 20 } }
        }
    }
    Column { anchors.centerIn: parent; spacing: 16; visible: root.state_ === "few"
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: qsTr("Пока мало ваших песен"); color: Ui.ink; font.pixelSize: 34; font.weight: Font.Light }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: qsTr("Послушайте или отметьте хотя бы восемь, и сыграем"); color: Ui.soft; font.pixelSize: 16 } }
    Press { x: root.width - 60; y: 38; name: "close"; side: 24; tip: qsTr("Закрыть"); onClicked: Ui.view = "" }
}

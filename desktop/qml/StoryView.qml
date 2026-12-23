import QtQuick
import QtMultimedia
import "story.mjs" as Story
// The listening as stories: one card in the middle, its neighbours look out at the sides, and the song that is told of plays.
Item {
    id: root
    required property var stage
    property var slides: []
    property int at: 0
    property real place: 0            // follows "at" like a thing with weight
    property real speed: 0
    property real t: 0
    property bool held: false         // by the button
    property bool pressed: false      // by the finger
    property real clock: 0
    property real beat: 0
    readonly property bool leaving: Ui.view !== "story"
    readonly property var slide: slides[at] ?? null
    readonly property real tall: Math.min(root.height - 56, 1060)
    readonly property real wide: tall * 0.5625
    readonly property real small: 0.46
    Component.onCompleted: {
        slides = Story.slides(Music.history, Music.liked, Ui.days)
        wasPlaying = Music.wanted; if (wasPlaying) Music.toggle()
        Ui.sawStory(Ui.days); tune()
    }
    Component.onDestruction: { one.source = two.source = ""; Beat.listen(Music.deck); if (wasPlaying && !Music.wanted) Music.toggle() }
    Connections { target: Music; function onWantedChanged() { if (Music.wanted && !root.leaving) { root.wasPlaying = false; Ui.view = "" } } }
    function go(to) {
        if (to >= slides.length) { Ui.view = ""; return }
        to = Math.max(0, to); t = 0; held = false
        if (to !== at) { at = to; tune() }
    }
    FrameAnimation {
        running: root.visible
        onTriggered: {
            const dt = Math.min(0.05, frameTime)
            root.clock += dt
            if (!root.held && !root.pressed && !root.leaving && root.slide && Math.abs(root.place - root.at) < 0.5) { root.t += dt; if (root.t >= root.slide.seconds) root.go(root.at + 1) }
            // A spring that never swings past, in small steps so it does not depend on the display.
            for (let n = 0; n < 4; n++) { const h = dt / 4; root.speed += ((root.at - root.place) * 95 - root.speed * 19.5) * h; root.place += root.speed * h }
            if (Math.abs(root.at - root.place) < 0.0004 && Math.abs(root.speed) < 0.002) { root.place = root.at; root.speed = 0 }
            const player = root.lead
            if (player.playing) { const real = player.position / 1000; root.heard = Math.abs(real - root.heard) > 0.2 ? real : root.heard + dt + (real - root.heard) * 0.08; root.beat = Math.max(Beat.level(root.heard), root.beat * Math.exp(-dt * 6)) } else root.beat *= Math.exp(-dt * 6)
            const step = dt / 0.7
            for (const deck of [one, two]) { const goal = deck === root.lead && deck.set && !root.leaving && !root.held ? 1 : 0; deck.loud = goal > deck.loud ? Math.min(goal, deck.loud + step) : Math.max(goal, deck.loud - step * 1.6); if (!deck.loud && deck.playing && (deck !== root.lead || root.held)) deck.pause(); else if (goal && deck.set && !deck.playing && deck.sought) deck.play() }
        }
    }
    // ---- The music of the stories: the next song is asked for ahead and comes in over the last one.
    property bool wasPlaying: false
    property real heard: 0
    property var lead: one
    property var found: ({})
    component Deck: MediaPlayer {
        id: deck
        property string song
        property real loud: 0
        property bool set: false
        property bool sought: false
        property bool again: false
        audioOutput: AudioOutput { device: Music.outlet; volume: Music.muted ? 0 : Music.volume * Music.volume * deck.loud * 0.9 }
        function start() { if (set && !sought && playing && duration > 0) { sought = true; position = duration * 0.36 } }
        onPlaybackStateChanged: start()
        onDurationChanged: start()
        onErrorOccurred: if (!again && song && !Files.address({ id: song })) { again = true; const mine = song; Core.call("stream", { id: mine, refresh: true }, data => { if (deck.song === mine && data?.url) { deck.source = data.url; deck.play() } }) }
    }
    Deck { id: one }
    Deck { id: two }
    function seek(song, then) {
        const file = Files.address(song)
        if (file) return then(file)
        if (Files.own(song) || !System.online) return
        Core.call("stream", { id: song.id, preload: true }, data => { if (data?.url) then(data.url) })
    }
    function tune() {
        const song = slide?.song
        if (!song || lead.song === song.id) return ahead()
        const mine = at
        const put = url => {
            if (at !== mine || leaving) return
            const next = lead.song ? (lead === one ? two : one) : lead
            next.stop(); next.song = song.id; next.sought = next.again = false; next.loud = 0; next.set = true; next.source = url; lead = next; heard = 0; Beat.listen(next); next.play()
            // Told to the helper as the song that is heard, or the next one would push it out.
            if (!/^file:/.test(String(url))) Core.call("stream", { id: song.id }, () => ahead()); else ahead()
        }
        if (found[song.id]) { const url = found[song.id]; delete found[song.id]; put(url) } else seek(song, put)
    }
    function ahead() { const next = slides.slice(at + 1).find(one => one.song && one.song.id !== lead.song)?.song; if (next && !found[next.id]) seek(next, url => { found = { [next.id]: url } }) }

    // ---- The picture
    Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.62 }
    MouseArea { anchors.fill: parent; onClicked: Ui.view = "" }
    Repeater {
        model: root.slides
        Item {
            id: seat
            required property var modelData
            required property int index
            readonly property real d: index - root.place
            readonly property real off: Math.min(1, Math.abs(d))
            readonly property real size: 1 + (root.small - 1) * off
            readonly property bool chief: index === root.at
            width: root.wide; height: root.tall; z: 20 - Math.abs(d); visible: Math.abs(d) < 3.2
            x: root.width / 2 - width / 2 + Math.sign(d) * (off * (root.wide * (0.5 + root.small / 2) + 54) + Math.max(0, Math.abs(d) - 1) * (root.wide * root.small + 40))
            y: (root.height - height) / 2; scale: size
            // The card turns to its side as it leaves, and in the middle leans after the pointer.
            transform: [
                Rotation { origin.x: seat.width / 2; origin.y: seat.height / 2; axis { x: 0; y: 1; z: 0 } angle: -Math.max(-1, Math.min(1, seat.d)) * 34 + root.stage.lean.x * 9 * (1 - seat.off) },
                Rotation { origin.x: seat.width / 2; origin.y: seat.height / 2; axis { x: 1; y: 0; z: 0 } angle: -root.stage.lean.y * 6 * (1 - seat.off) }
            ]
            Loader {
                active: Math.abs(seat.index - root.at) <= 2; asynchronous: !seat.chief
                width: 540; height: 960; scale: root.tall / 960; transformOrigin: Item.TopLeft
                sourceComponent: StoryFace {
                    slide: seat.modelData; number: seat.index; count: root.slides.length; days: Ui.days
                    t: seat.chief ? root.saving ? slide.seconds : root.t : seat.index < root.at ? slide.seconds : 0
                    clock: root.clock; beat: seat.chief ? root.beat : 0; clean: seat.chief && root.saving; near: 1 - seat.off; lean: seat.chief ? root.stage.lean : Qt.point(0, 0)
                }
                onLoaded: if (seat.chief) root.face = item
                id: own
            }
            onChiefChanged: if (chief && own.item) root.face = own.item
            Rectangle { anchors.fill: parent; radius: 34 * root.tall / 960; color: "#000000"; opacity: 0.55 * seat.off; visible: opacity > 0 }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                property real since: 0
                onPressed: { since = Date.now(); if (seat.chief) root.pressed = true }
                onReleased: root.pressed = false
                onCanceled: root.pressed = false
                // A long press only stops the story; a short one turns the page.
                onClicked: mouse => { if (!seat.chief) root.go(seat.index); else if (Date.now() - since < 260) root.go(mouse.x < width * 0.32 ? root.at - 1 : root.at + 1) }
            }
        }
    }
    property var face: null
    // Over the middle card, in its own measure.
    Item {
        z: 30; width: 540; height: 960; scale: root.tall / 960; x: (root.width - width) / 2; y: (root.height - height) / 2
        opacity: Math.max(0, 1 - Math.abs(root.place - root.at) * 3); visible: opacity > 0
        Row {
            anchors.right: parent.right; anchors.rightMargin: 14; y: 34; spacing: 2
            Press { name: root.held ? "play" : "pause"; ink: "white"; side: 24; tip: root.held ? qsTr("Дальше") : qsTr("Остановить"); onClicked: root.held = !root.held }
            Press { name: Music.muted ? "silent" : "sound"; ink: "white"; side: 24; tip: Music.muted ? qsTr("Включить звук") : qsTr("Без звука"); onClicked: Music.muted = !Music.muted }
            Press { name: "load"; ink: "white"; side: 24; tip: qsTr("Сохранить картинку"); onClicked: root.keep(false) }
            Press { name: "close"; ink: "white"; side: 24; tip: qsTr("Закрыть"); onClicked: Ui.view = "" }
        }
        Row {
            id: deeds
            anchors.horizontalCenter: parent.horizontalCenter; y: 866; spacing: 12
            readonly property string kind: root.slide?.kind ?? ""
            readonly property real part: Story.ease(root.t, kind === "summary" ? 1.6 : 2.0, 0.6)
            opacity: part; enabled: part > 0.5; transform: Translate { y: (1 - deeds.part) * 40 }
            Deed { visible: ["artist", "song", "songs", "fresh", "missed"].includes(deeds.kind); name: "play"; label: ({ artist: qsTr("К артисту"), song: qsTr("Слушать"), songs: qsTr("Слушать все"), fresh: qsTr("Послушать"), missed: qsTr("Включить их") })[deeds.kind] ?? ""; onClicked: root.act() }
            Deed { visible: deeds.kind === "summary"; name: "load"; label: qsTr("Сохранить"); onClicked: root.keep(false) }
            Deed { visible: deeds.kind === "summary"; name: "card"; label: qsTr("Скопировать"); onClicked: root.keep(true) }
            Deed { visible: deeds.kind === "summary"; name: "loop"; said: qsTr("Сначала"); onClicked: root.go(0) }
        }
    }
    component Deed: Item {
        id: deed
        property string name
        property string label
        property string said: label
        signal clicked()
        width: label ? words.width + 40 : 54; height: 54; scale: hand.pressed ? 0.95 : over.hovered ? 1.04 : 1; Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Accessible.role: Accessible.Button; Accessible.name: said; Accessible.onPressAction: clicked()
        Rectangle { anchors.fill: parent; radius: 20; color: "#ffffff" }
        Row { id: words; anchors.centerIn: parent; spacing: 9
            Image { width: 20; height: 20; sourceSize: Qt.size(40, 40); anchors.verticalCenter: parent.verticalCenter; source: "image://icon/" + deed.name + "/16121a" }
            Text { visible: !!deed.label; text: deed.label; color: "#16121a"; font.pixelSize: 20; font.weight: Font.DemiBold } }
        HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
        MouseArea { id: hand; anchors.fill: parent; onClicked: deed.clicked() }
    }
    function act() {
        const now = slide; wasPlaying = false
        if (now.kind === "artist") { Ui.view = ""; Ui.open("search", { text: now.name }) }
        else { Ui.view = ""; Music.play(now.list ?? [now.song], 0) }
    }
    function keep(copy) {
        const card = face
        if (!card || saving) return
        saving = true
        card.grabToImage(result => {
            root.saving = false
            if (copy) Music.said(System.copyPicture(result.image) ? qsTr("Картинка скопирована") : qsTr("Не удалось скопировать"))
            else { const file = System.keepPicture(result.image, "DevilMusic, " + (Ui.days === 7 ? qsTr("неделя") : Ui.days === 30 ? qsTr("месяц") : qsTr("год"))); Music.said(file ? qsTr("Сохранено в «Изображения»") : qsTr("Не удалось сохранить")); root.kept = file }
        }, Qt.size(1080, 1920))
    }
    property string kept
    property bool saving: false       // the finished card, without its bars, is being photographed
}

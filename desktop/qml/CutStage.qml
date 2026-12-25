import QtQuick
import QtQuick.Effects
import QtMultimedia
import "cut.mjs" as Sums
// The picture of the project. Two players take turns: while one shows a clip, the other already stands at the first frame
// of the next, so a cut has no gap and a transition mixes two living pictures.
Item {
    id: root
    required property var stage
    readonly property bool here: Ui.section === "cut" && Cut.editing && !Ui.view
    readonly property rect area: Cut.full ? Qt.rect(0, 0, width, height) : Qt.rect(282, Ui.head - 12, Math.max(200, width - 282 - 342), Math.max(120, height - Cut.desk - 20 - 14 - Ui.head + 12))
    readonly property var first: Cut.infos[Cut.project.clips[0]?.key] ?? null
    readonly property real shape: Sums.CANVASES.find(one => one[0] === Cut.project.canvas)?.[1] || (first ? first.width / first.height : 16 / 9)
    readonly property real wide: Math.floor(Math.min(area.width, area.height * shape))
    readonly property real tall: Math.floor(wide / shape)
    onHereChanged: if (!here) Cut.rest(); else place(true)

    // ---- One of the two
    component Deck: Item {
        id: deck
        property string clipId: ""
        readonly property var spot: Cut.spots.get(clipId) ?? null
        readonly property var clip: spot?.clip ?? null
        readonly property var look: clip?.look ?? Sums.LOOK
        readonly property string key: clip?.key ?? ""
        readonly property var info: Cut.infos[key] ?? null
        readonly property size film: info ? Qt.size(info.width, info.height) : Qt.size(16, 9)
        property bool front: false
        property bool going: false          // it should be moving now
        property bool ready: false
        property bool broken: false
        property string opened: ""          // the address of the film in the player
        property real goal: -1              // where it was last sent, in milliseconds
        property real part: 1               // how much of it is heard in a transition
        readonly property alias player: player
        readonly property alias paper: shot.paper
        readonly property bool photo: !!clip && clip.photo === true
        readonly property bool stands: photo || !!clip && clip.hold !== undefined      // nothing moves in it
        readonly property real inside: spot ? Cut.head - spot.at : 0
        readonly property real light: spot ? shot.light : 1        // the fades of the clip, for the picture and for the sound alike
        width: root.wide; height: root.tall
        function show(id) {
            clipId = id
            const address = key ? Cut.address(key) : ""
            if (opened === address) return
            opened = address
            ready = false; broken = !address; goal = -1; player.stop(); player.source = photo ? "" : address
            if (photo && picture.status === Image.Ready && String(picture.source) === address) ready = true
        }
        function send(second, now) {
            if (photo) return
            const to = Math.max(0, Math.round((clip?.hold ?? second) * 1000))
            if (to === goal && !now) return
            goal = to
            if (!ready) return
            // A drag asks for hundreds of places; the player gets them no faster than it can show.
            if (now || !calm.running) { player.position = goal; calm.restart(); calm.owed = false } else calm.owed = true
        }
        Timer { id: calm; property bool owed: false; interval: 45; onTriggered: if (owed) { owed = false; player.position = deck.goal; restart() } }
        function run(on) {
            on = on && !stands
            going = on
            if (!ready || photo) return
            if (on) { if (player.playbackState !== MediaPlayer.PlayingState) player.play() } else if (player.playbackState !== MediaPlayer.PausedState) player.pause()
        }
        MediaPlayer {
            id: player
            playbackRate: deck.look.speed * Math.max(1, Cut.pace_)
            videoOutput: screen
            audioOutput: AudioOutput { device: Music.outlet; muted: Music.muted; volume: deck.going ? Math.min(1, deck.look.volume * deck.light * deck.part) * Music.volume * Music.volume : 0 }
            onMediaStatusChanged: if (player.mediaStatus === MediaPlayer.LoadedMedia || player.mediaStatus === MediaPlayer.BufferedMedia) {
                if (deck.ready) return
                deck.ready = true
                if (deck.goal >= 0) player.position = deck.goal
                deck.going ? player.play() : player.pause()
            }
            onErrorOccurred: deck.broken = true
        }
        // The film in its own shape; the shader puts it into the frame.
        // A layer with an effect is seen only from outside, so the film stands in an item of its own.
        Item { id: lit; width: screen.width; height: screen.height; VideoOutput { id: screen; readonly property real side: Math.max(root.wide, root.tall, 320) / Math.max(deck.film.width, deck.film.height); width: deck.film.width * side; height: deck.film.height * side; fillMode: VideoOutput.Stretch; layer.enabled: Cut.infos[deck.clip?.key]?.bright === "hlg"; layer.effect: Component { ShaderEffect { fragmentShader: "/shaders/lift.frag.qsb" } } } }
        Image { id: picture; visible: false; source: deck.photo ? deck.opened : ""; asynchronous: true; autoTransform: true; mipmap: true; fillMode: Image.PreserveAspectFit; sourceSize: Qt.size(3000, 3000); retainWhileLoading: true; onStatusChanged: { if (deck.photo && status === Image.Ready) { deck.ready = true; deck.broken = false } else if (deck.photo && status === Image.Error) deck.broken = true } }
        ShaderEffectSource { id: sheet; sourceItem: lit; hideSource: true; visible: false; smooth: true }
        ShaderEffect { id: small; width: 64; height: 64; visible: deck.photo; property var source: picture }
        ShaderEffectSource { id: little; sourceItem: deck.photo ? small : lit; hideSource: deck.photo; textureSize: Qt.size(64, 64); visible: false; smooth: true; live: Cut.project.fit === "blur" }
        CutShot { id: shot; width: root.wide; height: root.tall; look: deck.look; film: deck.photo ? picture : sheet; tiny: little; shape: deck.photo && picture.implicitWidth > 0 ? Qt.size(picture.implicitWidth, picture.implicitHeight) : deck.film; fit: Cut.project.fit
            time: Cut.head; inside: deck.inside; lasts: deck.spot?.lasts ?? 1; beats: Cut.beats }
    }
    Deck { id: a }
    Deck { id: b }
    property Deck lead: a              // the clip under the head
    readonly property Deck mate: lead === a ? b : a
    property bool mixing: false
    readonly property var spot: lead.spot
    readonly property real blend: mixing && spot && spot.over > 0 ? Math.max(0, Math.min(1, (Cut.head - spot.at) / spot.over)) : 0

    /// Puts both players where the head is.
    function place(jump) {
        if (!here) return
        const laid = Cut.laid, n = Sums.under(laid, Cut.head)
        if (n < 0) { mixing = false; a.run(false); b.run(false); return }
        const one = laid[n], both = n > 0 && one.over > 0 && Cut.head < one.at + one.over, other = both ? laid[n - 1] : laid[n + 1], forward = Cut.playing && Cut.pace_ > 0
        if (lead.clipId !== one.id) lead = mate.clipId === one.id || lead.clipId === other?.id ? mate : lead
        lead.show(one.id); mixing = both
        const at = lead.clip.start + (Cut.head - one.at) * lead.look.speed
        guide(lead, at, forward, jump)
        lead.part = both ? blend : 1
        if (other) {
            mate.show(other.id)
            if (both) { mate.part = 1 - blend; guide(mate, mate.clip.start + (Cut.head - other.at) * mate.look.speed, forward, jump) }
            else { mate.run(false); mate.send(mate.clip.start) }
        } else mate.run(false)
    }
    function guide(deck, second, forward, jump) {
        if (!forward || deck.stands) { deck.run(false); deck.send(second); return }
        // A running player keeps its own time; it is only put right when it is far off.
        const off = Math.abs(deck.player.position / 1000 - second)
        if (jump || !deck.going && off > 0.06) deck.send(second, true)
        deck.run(true)
    }
    Connections { target: Cut
        function onSought(jump) { root.place(jump) }
        function onPlayingChanged() { root.place(true); root.follow(true) }
        function onInfosChanged() { root.place(false) }
    }
    FrameAnimation { running: Cut.playing && root.here; onTriggered: root.step(Math.min(0.1, frameTime)) }
    property real stuck: 0
    function step(dt) {
        const pace = Cut.pace_, deck = lead
        if (pace < 0) { Cut.head = Math.max(0, Cut.head + dt * pace); place(false); if (Cut.head <= 0) Cut.rest(); return }
        // The next film may still be opening: the clock waits for it, but not for ever.
        if (!deck.ready && !deck.broken && stuck < 4) { stuck += dt; return }
        stuck = 0
        let next = Cut.head + dt * pace
        if (deck.spot && !deck.stands && deck.player.playbackState === MediaPlayer.PlayingState && deck.player.mediaStatus !== MediaPlayer.EndOfMedia && Cut.head - deck.spot.at > 0.15) {
            const off = deck.spot.at + (deck.player.position / 1000 - deck.clip.start) / deck.look.speed - next
            if (Math.abs(off) < 0.6) next = Math.max(Cut.head, next + off * 0.08)
        }
        if (next >= Cut.lasts) { Cut.head = Cut.lasts; Cut.rest(); return }
        Cut.head = next; place(false)
    }

    // ---- The sounds of their own rows, and the music. A player is made only for what is near the head.
    component Voice: Item {
        id: voice
        property string key
        property real from: 0
        property real at: 0
        property real lasts: 0
        property real rate: 1
        property real loud: 1
        property bool rise: false
        property bool fall: false
        property real tail: Math.min(0.5, lasts / 4)
        property bool endless: false
        property real yields: 1                // quieter while somebody speaks
        readonly property real inside: Cut.head - at
        property real settled: 0
        function follow(jump) {
            const on = Cut.playing && Cut.pace_ > 0 && root.here && inside >= 0 && inside < lasts
            if (!on) { if (song.playbackState === MediaPlayer.PlayingState) song.pause(); return }
            let goal = (from + inside * rate) * 1000
            if (endless && song.duration > 0) goal %= song.duration
            const running = song.playbackState === MediaPlayer.PlayingState, off = Math.abs(song.position - goal)
            if (jump || !running || off > 300 && Date.now() - settled > 2000) { settled = Date.now(); song.position = goal }
            if (!running) song.play()
        }
        MediaPlayer { id: song; source: Cut.address(voice.key); playbackRate: voice.rate * Math.max(1, Cut.pace_); loops: voice.endless ? MediaPlayer.Infinite : 1
            audioOutput: AudioOutput { device: Music.outlet; muted: Music.muted; volume: Music.volume * Music.volume * Math.min(1, voice.loud * voice.yields * Math.max(0, Math.min(1, voice.rise ? voice.inside / voice.tail : 1, voice.fall ? (voice.lasts - voice.inside) / voice.tail : 1))) } }
        Component.onCompleted: follow(true)
    }
    function follow(jump) { for (let n = 0; n < voices.count; n++) voices.itemAt(n)?.follow(jump); for (let n = 0; n < guests.count; n++) guests.itemAt(n)?.follow(jump); tune.item?.follow(jump) }
    Connections { target: Cut; function onSought(jump) { if (Cut.playing) root.follow(jump); else later.restart() } function onPace_Changed() { root.place(true); root.follow(true) } }
    Timer { running: Cut.playing && root.here; interval: 80; repeat: true; onTriggered: root.follow(false) }
    Timer { id: later; interval: 40; onTriggered: root.follow(false) }
    Repeater {
        id: voices
        model: Cut.tones
        Item {
            id: seat
            required property string one
            readonly property var sound: Cut.pieces.get(one) ?? null
            property bool near: false
            function follow(jump) { if (sound) near = Cut.head > sound.at - 3 && Cut.head < sound.at + Sums.soundLength(sound) + 0.5; loader.item?.follow(jump) }
            Loader { id: loader; active: seat.near && !!seat.sound && root.here; sourceComponent: Voice { key: seat.sound?.key ?? ""; from: seat.sound?.start ?? 0; at: seat.sound?.at ?? 0; lasts: seat.sound ? Sums.soundLength(seat.sound) : 0; rate: seat.sound?.speed ?? 1; loud: seat.sound?.volume ?? 0; rise: seat.sound?.fadeIn ?? false; fall: seat.sound?.fadeOut ?? false } }
        }
    }
    Loader { id: tune; active: !!Cut.project.music && root.here; sourceComponent: Voice { key: Cut.project.music?.key ?? ""; from: Cut.project.music?.start ?? 0; lasts: Cut.lasts; loud: Cut.project.music?.volume ?? 0; fall: true; tail: 1.5; endless: true; yields: Cut.project.music?.under ? 1 - 0.74 * root.speaks : 1 } }
    /// How much is said in the film at this moment, 0 to 1: the pauses of the speech are known since the file was listened to.
    readonly property real speaks: {
        const one = lead.clip
        if (!Cut.project.music?.under || !one || !lead.spot || Cut.mute(one) || !one.look.volume) return 0
        const second = one.start + (Cut.head - lead.spot.at) * one.look.speed
        for (const gap of Cut.waves[one.key]?.quiet ?? []) if (second > gap[0] && second < gap[1]) return Math.max(0, 1 - Math.min(second - gap[0], gap[1] - second) / 0.3)
        return Cut.waves[one.key]?.bins ? 1 : 0
    }
    // ---- What lies over the clips: photos, videos with their sound, words
    component Guest: Item {
        id: guest
        required property string one
        readonly property var leaf: Cut.boards.get(one) ?? null
        readonly property Item made: piece
        readonly property bool near: !!leaf && root.here && Cut.head > leaf.at - 1.5 && Cut.head < leaf.at + leaf.lasts + 0.3
        width: over.width; height: over.height
        function follow(jump) { film.item?.follow(jump) }
        Loader { id: film; active: guest.near && guest.leaf?.kind === "video" && !!Cut.address(guest.leaf.key); sourceComponent: Item {
            id: own
            readonly property Item sheet: own_
            readonly property size size: { const info = Cut.infos[guest.leaf?.key]; return info ? Qt.size(info.width, info.height) : Qt.size(16, 9) }
            property real settled: 0
            property bool warm: false
            function follow(jump) {
                const leaf = guest.leaf
                if (!leaf || !warm) return
                const inside = Cut.head - leaf.at, on = Cut.playing && Cut.pace_ > 0 && inside >= 0 && inside < leaf.lasts, goal = Math.max(0, Math.min(leaf.lasts - 0.05, inside) + leaf.start) * 1000
                if (!on) { if (reel.playbackState !== MediaPlayer.PausedState) reel.pause(); if (Math.abs(reel.position - goal) > 25) reel.position = goal; return }
                const running = reel.playbackState === MediaPlayer.PlayingState, off = Math.abs(reel.position - goal)
                if (jump || !running || off > 250 && Date.now() - settled > 2000) { settled = Date.now(); if (off > 30) reel.position = goal }
                if (!running) reel.play()
            }
            MediaPlayer { id: reel; source: Cut.address(guest.leaf?.key ?? ""); videoOutput: look; playbackRate: Math.max(1, Cut.pace_)
                audioOutput: AudioOutput { device: Music.outlet; muted: Music.muted; volume: Cut.playing ? Math.min(1, guest.leaf?.volume ?? 0) * Music.volume * Music.volume : 0 }
                onMediaStatusChanged: if (!own.warm && (mediaStatus === MediaPlayer.LoadedMedia || mediaStatus === MediaPlayer.BufferedMedia)) { own.warm = true; pause(); own.follow(true) } }
            Item { id: lit_; width: look.width; height: look.height; VideoOutput { layer.enabled: Cut.infos[guest.leaf?.key]?.bright === "hlg"; layer.effect: Component { ShaderEffect { fragmentShader: "/shaders/lift.frag.qsb" } }
                id: look; readonly property real side: Math.min(1, 960 / Math.max(own.size.width, own.size.height)); width: own.size.width * side; height: own.size.height * side; fillMode: VideoOutput.Stretch } }
            ShaderEffectSource { id: own_; sourceItem: lit_; hideSource: true; visible: false; smooth: true }
        } }
        CutPiece { id: piece; leaf: guest.leaf ?? Sums.LAYER; time: Cut.head; beats: Cut.beats; sharp: over.k * Screen.devicePixelRatio; still: Cut.pickedLayer === guest.one && hands.held; lost: !guest.leaf
            photo: guest.near && guest.leaf?.kind === "photo" ? Cut.address(guest.leaf.key) : ""; film: film.item?.sheet ?? null; shape: film.item?.size ?? Qt.size(16, 9) }
    }

    // ---- What is seen
    Rectangle { anchors.fill: parent; color: "black"; opacity: Cut.full ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 240 } } }
    Item {
        id: frame
        visible: Cut.project.clips.length > 0
        x: root.area.x + (root.area.width - width) / 2; y: root.area.y + (root.area.height - height) / 2; width: root.wide; height: root.tall
        transform: Translate { x: Cut.full ? 0 : root.stage.lean.x * -10; y: Cut.full ? 0 : root.stage.lean.y * -6 }
        // The light of the film falls on what is around it.
        ShaderEffectSource { id: glow; sourceItem: mix; textureSize: Qt.size(160, 90); visible: false; smooth: true; live: !Cut.full }
        MultiEffect { visible: !Cut.full; anchors.centerIn: parent; width: parent.width * 1.1; height: parent.height * 1.14; source: glow; blurEnabled: true; blur: 1; blurMax: 40; saturation: 0.3; opacity: Ui.light ? 0.45 : 0.6 }
        ShaderEffect {
            id: mix
            anchors.fill: parent
            property var from: root.mixing ? root.mate.paper : root.lead.paper
            property var to: root.lead.paper
            property real kind: root.mixing ? Math.max(1, Sums.TRANSITIONS.findIndex(one => one[0] === root.lead.look.transition)) : 1
            property size box: Qt.size(width, height)
            property real part: root.blend
            property real radius: Cut.full ? 0 : 12
            fragmentShader: "/shaders/cutmix.frag.qsb"
        }
        Item {
            id: over
            readonly property real k: Math.max(0.01, Math.min(root.wide, root.tall) / 1080)
            width: root.wide / k; height: root.tall / k; scale: k; transformOrigin: Item.TopLeft; clip: true
            Repeater { id: guests; model: Cut.leaves; Guest {} }
        }
        Text { visible: root.lead.broken; anchors.centerIn: parent; text: root.lead.key && Cut.address(root.lead.key) ? qsTr("Это видео здесь не открывается") : qsTr("Файла нет на месте"); color: "white"; font.pixelSize: 18; font.weight: Font.DemiBold }
        HoverHandler { id: above }
        TapHandler { onTapped: point => { const id = Cut.full ? "" : hands.under(point.position); if (id) { Cut.rest(); Cut.pickLayer(id) } else if (Cut.leaf && !Cut.full) Cut.none(); else Cut.toggle() } onDoubleTapped: if (!hands.under(point.position)) Cut.full = !Cut.full }
        Rectangle { anchors.centerIn: parent; width: 74; height: 74; radius: 37; color: "#8c000000"; opacity: !Cut.playing && above.hovered && !Cut.leaf && !Cut.full && !root.lead.broken && !hands.busy ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 160 } } Icon { anchors.centerIn: parent; name: "play"; ink: "white"; side: 34 } }
        CutHands { id: hands; anchors.fill: parent; visible: !Cut.full; k: over.k; pointed: above.hovered ? above.point.position : Qt.point(-1, -1); piece: { for (let n = 0; n < guests.count; n++) if (guests.itemAt(n)?.one === Cut.pickedLayer) return guests.itemAt(n).made; return null }
            function under(at) { for (let n = guests.count - 1; n >= 0; n--) { const one = guests.itemAt(n)?.made; if (!one || !one.visible) continue; const spot = one.mapFromItem(frame, at.x, at.y); if (spot.x >= 0 && spot.y >= 0 && spot.x <= one.width && spot.y <= one.height) return guests.itemAt(n).one } return "" } }
    }
    readonly property alias frame: frame
    Component.onCompleted: Cut.scene = frame
    Component.onDestruction: if (Cut.scene === frame) Cut.scene = null
    // Over the whole screen the tools come only when the mouse moves.
    Item {
        id: sheet_
        property bool awake: true
        readonly property bool up: Cut.full && (awake || !Cut.playing || line.held)
        width: parent.width; height: 90; y: parent.height - height; opacity: up ? 1 : 0; visible: opacity > 0; enabled: up; Behavior on opacity { NumberAnimation { duration: 200 } }
        Rectangle { anchors.fill: parent; gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: "#c0000000" } } }
        Timer { id: rest; interval: 2200; onTriggered: sheet_.awake = false }
        Press { x: 26; y: 40; name: Cut.playing ? "pause" : "play"; ink: "white"; side: 24; tip: Cut.playing ? qsTr("Пауза") : qsTr("Смотреть"); onClicked: Cut.toggle() }
        Text { x: 78; y: 50; text: Sums.clock(Cut.head, true) + " / " + Sums.clock(Cut.lasts, true); color: "white"; font.pixelSize: 14; font.features: { "tnum": 1 } }
        Slide { id: line; x: 210; y: 49; width: parent.width - 290; clear: true; knob: 5; value: Cut.lasts ? Cut.head / Cut.lasts : 0; hint: part => Sums.clock(part * Cut.lasts, true); onDragChanged: if (held) { Cut.rest(); Cut.seek(drag * Cut.lasts) } onMoved: part => Cut.seek(part * Cut.lasts) }
        Press { anchors.right: parent.right; anchors.rightMargin: 26; y: 40; name: "shrink"; ink: "white"; side: 24; tip: qsTr("Вернуться (Esc)"); onClicked: Cut.full = false }
    }
    HoverHandler { enabled: Cut.full; cursorShape: sheet_.up ? Qt.ArrowCursor : Qt.BlankCursor; property string seen; onPointChanged: { const now = Math.round(point.position.x) + " " + Math.round(point.position.y); if (now === seen) return; seen = now; sheet_.awake = true; rest.restart() } }
    Column {
        visible: !Cut.project.clips.length; x: root.area.x; y: root.area.y + root.area.height / 2 - height / 2; width: root.area.width; spacing: 12
        transform: Translate { x: root.stage.lean.x * -14; y: root.stage.lean.y * -8 }
        Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "cut"; side: 40; ink: "soft" }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: qsTr("С чего начнём?"); color: Ui.ink; font.pixelSize: 28; font.weight: Font.Bold; font.letterSpacing: -0.4 }
        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: qsTr("Нажмите на видео слева или бросьте файл в окно"); color: Ui.ink; opacity: 0.75; font.pixelSize: 15 }
        Item { width: 1; height: 4 }
        Pill { anchors.horizontalCenter: parent.horizontalCenter; main: true; name: "plus"; label: qsTr("Выбрать файлы"); onClicked: Ui.pick("cutFiles") }
    }
    function report() { return { head: Cut.head, playing: Cut.playing, lead: lead === a ? "a" : "b", clip: Cut.project.clips.findIndex(one => one.id === lead.clipId), at: lead.player.position / 1000, ready: [a.ready, b.ready], broken: [a.broken, b.broken], states: [a.player.playbackState, b.player.playbackState], mixing: mixing, blend: blend, tune: !!tune.item } }
}

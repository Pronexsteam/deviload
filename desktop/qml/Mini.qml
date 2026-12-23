import QtQuick
import QtQuick.Window
// The small player above every window. Pulled by an edge it is a strip, a card or a tall cover with the words;
// by a button it is a bare record: its rim winds the song. It lies where the hand has put it.
// It opens the words, the clip or the queue, and remembers the size it was given for each.
Window {
    id: mini
    required property var stage
    signal back()
    readonly property var kept: Store.get("mini") ?? ({})
    property bool disc: kept.disc ?? false
    property string face: kept.face ?? ""    // what the plate shows besides the song: words, clip, queue or nothing
    property bool lined: kept.lined ?? false // the line being sung over the clip
    property var sizes: kept.sizes ?? ({})   // the size it had with every face
    readonly property var firsts: ({ card: [440, 148], words: [360, 480], clip: [480, 270], queue: [360, 480] })
    property real wide_: kept.w ?? 440       // the plate's own size, kept while it is a record
    property real tall_: kept.h ?? 148
    property real side_: kept.side ?? 250
    width: 400; height: 148; color: "transparent"; title: "DevilMusic"
    flags: Qt.Window | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    onVisibleChanged: if (visible) {
        const w = disc ? side_ : wide_, h = disc ? side_ : tall_, room = System.room(kept.x ?? Screen.virtualX + Screen.width / 2, kept.y ?? Screen.virtualY + Screen.height / 2)
        const at = inside(kept.x ?? room.x + room.width - w - 24, kept.y ?? room.y + room.height - h - 24, w, h, room); System.place(mini, at.x, at.y, w, h)
    }
    onXChanged: keep.restart()
    onYChanged: keep.restart()
    onWidthChanged: keep.restart()
    onHeightChanged: keep.restart()
    Timer { id: keep; interval: 500; onTriggered: if (mini.visible && !mini.flying) Store.set("mini", { x: mini.x, y: mini.y, w: mini.wide_, h: mini.tall_, side: mini.side_, disc: mini.disc, face: mini.face, lined: mini.lined, sizes: mini.sizes }) }
    readonly property real reach: disc ? record.across / 2 : body.way === "wide" ? body.plate / 2 : 0      // the window's clock asks how far from its middle the record is seen turning

    // ---- Where it is and how large
    function inside(x, y, w, h, room) { return Qt.point(Math.max(room.x, Math.min(room.x + room.width - w, x)), Math.max(room.y, Math.min(room.y + room.height - h, y))) }
    function size(w, h, right, bottom) {     // grows from the corner that is not held
        if (disc) { side_ = w = h = Math.max(130, Math.min(640, Math.max(w, h))) } else { wide_ = w = Math.max(face ? 300 : 250, Math.min(face === "clip" ? 1920 : 1100, w)); tall_ = h = Math.max(face === "clip" ? 169 : face ? 300 : 60, Math.min(1080, h)) }
        System.place(mini, Math.round(right ? x + width - w : x), Math.round(bottom ? y + height - h : y), Math.round(w), Math.round(h))
    }
    function shape(on) { turn(on, face) }
    function page(what) {
        if (what === "words" && face === "clip" && !disc) { lined = !lined; return keep.restart() }
        turn(false, !disc && face === what ? "" : what)
    }
    function turn(on, next) {
        if (disc === on && face === next) return
        const cx = x + width / 2, cy = y + height / 2
        if (!disc) sizes = Object.assign({}, sizes, { [face || "card"]: [wide_, tall_] })
        if (next !== face) { const s = sizes[next || "card"] ?? firsts[next || "card"]; wide_ = s[0]; tall_ = s[1] }
        disc = on; face = next; turned.restart()
        const w = on ? side_ : wide_, h = on ? side_ : tall_, at = inside(cx - w / 2, cy - h / 2, w, h, System.room(cx, cy)); if (visible) glide.go(at.x, at.y, w, h); else System.place(mini, Math.round(at.x), Math.round(at.y), Math.round(w), Math.round(h)); keep.restart()
    }
    // From one size to another it grows, it does not jump.
    FrameAnimation {
        id: glide
        property rect a; property rect b; property real part: 1
        property real length: 0.26
        function go(x, y, w, h, quick) { length = quick ? 0.16 : 0.26; a = Qt.rect(mini.x, mini.y, mini.width, mini.height); b = Qt.rect(x, y, w, h); part = 0; start() }
        onTriggered: {
            part = Math.min(1, part + Math.min(0.034, frameTime) / length); const e = 1 - Math.pow(1 - part, 3), mix = (p, q) => Math.round(p + (q - p) * e)
            System.place(mini, mix(a.x, b.x), mix(a.y, b.y), mix(a.width, b.width), mix(a.height, b.height)); if (part >= 1) { stop(); keep.restart() }
        }
    }
    // Let go, it lies where it is. Only a corner that hangs over the screen's edge, or a gap too thin to be meant, is put right,
    // in one short even move: nothing flies on and nothing swings.
    readonly property bool flying: carried || glide.running
    property bool carried: false
    function settle() {
        const room = System.room(x + width / 2, y + height / 2), rim = disc ? 0 : 12, near = 28, at = inside(x, y, width, height, room)
        let tx = at.x, ty = at.y
        if (tx - room.x < near) tx = room.x + rim; else if (room.x + room.width - width - tx < near) tx = room.x + room.width - width - rim
        if (ty - room.y < near) ty = room.y + rim; else if (room.y + room.height - height - ty < near) ty = room.y + room.height - height - rim
        if (Math.abs(tx - x) + Math.abs(ty - y) > 1) glide.go(tx, ty, width, height, true); else keep.restart()
    }
    // While it is held it is put under the hand once for every picture of the display, neither oftener nor later.
    property point hand
    function follow() { const at = System.cursor(), tx = Math.round(at.x - hand.x), ty = Math.round(at.y - hand.y); if (tx !== x || ty !== y) System.place(mini, tx, ty, width, height) }
    FrameAnimation { running: mini.carried && mini.visible; onTriggered: mini.follow() }
    component Mover: MouseArea {
        property point from
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        onPressed: { glide.stop(); from = System.cursor(); mini.hand = Qt.point(from.x - mini.x, from.y - mini.y) }
        onPositionChanged: {
            if (!pressed || mini.carried) return
            const at = System.cursor(); if (Math.abs(at.x - from.x) + Math.abs(at.y - from.y) < 3) return
            // Linux may forbid a window to place itself; there the system carries it.
            if (Qt.platform.os === "linux") mini.startSystemMove(); else mini.carried = true
        }
        onReleased: if (mini.carried) { mini.follow(); mini.carried = false; mini.settle() }
        onCanceled: if (mini.carried) { mini.carried = false; mini.settle() }
        onDoubleClicked: mini.back()
        onWheel: event => { const by = event.angleDelta.y > 0 ? 1 : -1; if (event.modifiers & Qt.ControlModifier) mini.size(mini.width * (1 + by * 0.07), mini.height * (1 + by * 0.07), false, false); else { Music.louder(by * 0.05); loud.restart() } }
    }
    component Edge: MouseArea {
        property bool l: false; property bool r: false; property bool t: false; property bool b: false
        property point from; property size first; property point corner
        cursorShape: l && t || r && b ? Qt.SizeFDiagCursor : l && b || r && t ? Qt.SizeBDiagCursor : l || r ? Qt.SizeHorCursor : Qt.SizeVerCursor
        onPressed: { glide.stop(); from = System.cursor(); first = Qt.size(mini.width, mini.height) }
        onPositionChanged: if (pressed) { const at = System.cursor(), dx = at.x - from.x, dy = at.y - from.y; mini.size(first.width + (r ? dx : l ? -dx : 0), first.height + (b ? dy : t ? -dy : 0), l, t) }
    }
    component Loudness: Row {
        property bool film: false
        property bool brief: false      // no room for the line: the sign alone, and the wheel
        spacing: 0
        Press { anchors.verticalCenter: parent.verticalCenter; name: Music.muted || !Music.volume ? "silent" : "sound"; ink: parent.film ? "white" : "soft"; side: 16; tip: Music.muted ? qsTr("Включить звук") : qsTr("Без звука"); onClicked: Music.muted = !Music.muted }
        Slide { visible: !parent.brief; width: 58; clear: parent.film; anchors.verticalCenter: parent.verticalCenter; value: Music.muted ? 0 : Music.volume; onDragChanged: if (held) { Music.muted = false; Music.volume = drag; loud.restart() } onMoved: part => { Music.muted = false; Music.volume = part } onWheel: by => { Music.louder(by * 0.05); loud.restart() } }
    }
    component Tools: Row {
        property bool white: false
        property bool whole: true
        readonly property string tint: white ? "white" : "soft"
        Press { visible: parent.whole; name: "words"; ink: parent.tint; side: 16; on: mini.face === "words" || mini.face === "clip" && mini.lined; tip: qsTr("Слова песни"); onClicked: mini.page("words") }
        Press { visible: parent.whole; name: "film"; ink: parent.tint; side: 16; on: mini.face === "clip"; tip: qsTr("Клип"); onClicked: mini.page("clip") }
        Press { visible: parent.whole; name: "list"; ink: parent.tint; side: 16; on: mini.face === "queue"; tip: qsTr("Очередь"); onClicked: mini.page("queue") }
        Press { name: "disc"; ink: parent.tint; side: 16; tip: qsTr("Пластинка"); onClicked: mini.shape(true) }
        Press { name: "grow"; ink: parent.tint; side: 15; tip: qsTr("Развернуть"); onClicked: mini.back() }
    }
    // A small round button on the glow of the bare record, where half past one, half past seven and half past ten are.
    component Orb: Rectangle {
        id: orb
        property string name
        property string tip
        property int sx: 1
        property int sy: 1
        signal used()
        readonly property real off: mini.width * 0.3186 - 13
        visible: mini.shown > 0; opacity: mini.shown * (push.containsMouse ? 1 : 0.85); width: 26; height: 26; radius: 12; color: push.containsMouse ? "#e0301822" : "#c0100a0d"; border.color: "#50ffffff"
        x: mini.width / 2 - 13 + sx * (off + 8); y: mini.height / 2 - 13 + sy * (off + 8)
        Icon { anchors.centerIn: parent; name: orb.name; ink: "white"; side: 14 }
        Accessible.role: Accessible.Button; Accessible.name: tip; Accessible.onPressAction: used()
        MouseArea { id: push; anchors.fill: parent; anchors.margins: -3; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: orb.used() }
    }
    Timer { id: loud; interval: 1100 }
    Timer { id: turned; interval: 420 }
    readonly property bool hot: over.hovered || trying
    property bool trying: false              // for the photographs
    property real shown: hot ? 1 : 0; Behavior on shown { NumberAnimation { duration: 180 } }
    readonly property string say: loud.running ? qsTr("Громкость ") + Math.round(Music.volume * 100) + "%" : ""
    readonly property string art: Music.song?.image ?? ""

    Item {
        anchors.fill: parent
        HoverHandler { id: over }
        // ---- The plate
        Item {
            id: body
            readonly property string way: mini.face === "clip" ? "clip" : mini.face ? "page" : mini.tall_ < 104 ? "bar" : mini.tall_ >= 230 && mini.wide_ < mini.tall_ * 1.45 ? "tall" : "wide"
            readonly property bool film: way === "clip"
            readonly property bool low: way === "tall" || way === "page" || film         // the keys stand at the bottom
            readonly property string inks: film ? "white" : "ink"
            onWayChanged: turned.restart()
            readonly property real k: way === "wide" ? Math.max(0.85, Math.min(1.9, height / 148)) : way === "tall" ? Math.max(0.9, Math.min(1.5, width / 300)) : 1
            readonly property real plate: height - 20                                 // the record on a card, whole
            readonly property real under: 126 * k + (sung.wanted ? 58 * k : 0)       // what a tall one keeps below its cover
            readonly property real veil: film ? Math.max(mini.shown, Music.wanted ? 0 : 1, mini.say ? 1 : 0) : 1      // over a clip the controls come with the hand
            anchors.fill: parent; visible: opacity > 0; opacity: mini.disc ? 0 : 1; Behavior on opacity { NumberAnimation { duration: 160 } }
            enabled: !mini.disc
            Component.onCompleted: System.calm(body)
            layer.enabled: true; layer.effect: ShaderEffect { property real radius: body.film ? 14 : Math.min(20, mini.height * 0.3); property size box: Qt.size(width, height); fragmentShader: "/shaders/round.frag.qsb" }
            Rectangle { anchors.fill: parent; color: body.film ? "black" : Ui.panel }
            Sky { visible: !body.film; anchors.fill: parent; small: true; pours: true; stage: mini.stage }
            Rectangle { visible: !body.film; anchors.fill: parent; color: Ui.panel; opacity: body.way === "page" ? 0.6 : Ui.theme.live || Ui.theme.pour ? 0.12 : 0.35 }
            Loader {
                id: reel
                readonly property bool on: body.film && mini.visible && !mini.disc
                // Once made it stays: an answer about a clip may come after it was closed.
                anchors.fill: parent; active: false; onOnChanged: if (on) active = true; Component.onCompleted: if (on) active = true
                visible: body.film; sourceComponent: ClipView { slot: "mini"; showing: reel.on }
            }
            Mover { anchors.fill: parent }
            Item {
                anchors.fill: parent; visible: body.film && body.veil > 0; opacity: body.veil
                Rectangle { width: parent.width; height: 56; gradient: Gradient { GradientStop { position: 0; color: "#90000000" } GradientStop { position: 1; color: "transparent" } } }
                Rectangle { width: parent.width; height: Math.min(parent.height * 0.7, 130); anchors.bottom: parent.bottom; gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: "#d8000000" } } }
            }
            Loader {
                active: body.film && mini.lined; visible: active; anchors.horizontalCenter: parent.horizontalCenter; width: body.width * 0.9
                y: body.height - (item?.height ?? 0) - 16 - 84 * body.veil
                sourceComponent: WordLine { stage: mini.stage; size: Math.max(15, Math.min(40, Math.round(body.height / 15))) }
            }
            Item {
                id: cover
                readonly property bool round: body.way === "wide"
                visible: !body.film
                property real side: body.way === "bar" ? body.height - 16 : body.way === "page" ? 40 : round ? body.plate * 0.46 : Math.min(body.width - 32, body.height - body.under - 16)
                property real bend: round ? 1 : 0
                x: body.way === "bar" ? 8 : body.way === "page" ? 14 : round ? 10 + (body.plate - side) / 2 : (body.width - side) / 2; y: body.way === "bar" ? 8 : body.way === "page" ? 12 : round ? (body.height - side) / 2 : 16
                width: side; height: side
                Behavior on x { enabled: turned.running; NumberAnimation { duration: 320; easing.type: Easing.OutCubic } } Behavior on y { enabled: turned.running; NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                Behavior on side { enabled: turned.running; NumberAnimation { duration: 320; easing.type: Easing.OutCubic } } Behavior on bend { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                Halo { anchors.centerIn: parent; width: body.plate / 0.998; height: width; visible: opacity > 0; opacity: cover.bend; stage: mini.stage; theme: Ui.themes.find(one => one.id === "vinyl") }
                Cover { anchors.fill: parent; radius: (body.way === "page" ? 9 : 12) + (width / 2 - 12) * cover.bend; disc: cover.round; spin: cover.round ? mini.stage.spin : 0; picture: mini.art ? Music.picture(mini.art, cover.side > 250 ? 720 : 480) : "" }
            }
            // A card is read in three rows beside its record: the song, the keys with the loudness at their end, and the line
            // of the song from the names to the edge. Together they stand in the middle of the card's height, like the record.
            Column {
                id: names
                readonly property bool mid: body.way === "tall"
                readonly property real first: (body.height - (height + 10 * body.k + keys.height + 6 * body.k + 20)) / 2
                readonly property real low_: cover.y + cover.side      // a tall one without words keeps the names in the middle of what is left
                opacity: body.veil; visible: opacity > 0
                x: body.way === "bar" ? body.height + 4 : body.way === "page" ? 64 : body.film ? 18 : mid ? 18 : body.plate + 26
                y: body.way === "bar" ? (body.height - height) / 2 - 1 : body.way === "page" ? 13 : body.film ? 10 : mid ? low_ + (sung.wanted ? 12 * body.k : Math.max(12 * body.k, (body.height - keys.height - 36 - low_ - height) / 2)) : first
                width: (body.way === "bar" ? keys.x - 6 : body.width - (mid || body.way === "wide" ? 18 : 14 + (tools.width + 8) * mini.shown)) - x; spacing: 1
                Text { width: parent.width - (body.way === "wide" ? (tools.width + 2) * mini.shown : 0); elide: Text.ElideRight; horizontalAlignment: names.mid ? Text.AlignHCenter : Text.AlignLeft; text: mini.say || (Music.song?.title ?? qsTr("Ничего не играет")); color: body.film ? "white" : Ui.ink; font.pixelSize: Math.round((body.way === "bar" ? 14 : 15 * body.k)); font.weight: Font.DemiBold; textFormat: Text.PlainText }
                Text { width: parent.width; elide: Text.ElideRight; horizontalAlignment: names.mid ? Text.AlignHCenter : Text.AlignLeft; text: Music.byline(Music.song); color: body.film ? "#d0ffffff" : Ui.soft; font.pixelSize: Math.round(body.way === "bar" ? 12 : 12 * body.k); textFormat: Text.PlainText }
            }
            Item {
                id: sung
                // It asks for the words itself: waiting for somebody else to have asked left the first song without its line.
                readonly property bool roomy: body.way === "tall" && mini.height > 400 && mini.visible && !mini.disc
                property bool reading: false
                function count() { if (roomy !== reading) { reading = roomy; Verse.readers += roomy ? 1 : -1 } }
                onRoomyChanged: count(); Component.onCompleted: count(); Component.onDestruction: if (reading) Verse.readers--
                readonly property bool wanted: roomy && Verse.lines.length > 0
                visible: wanted && !mini.disc; clip: true; x: 14; width: body.width - 28; y: names.y + names.height + 6; height: 56 * body.k
                WordLine { visible: sung.visible; anchors.centerIn: parent; width: parent.width; stage: mini.stage; boxed: false; size: Math.round(17 * body.k) }
            }
            // The words of the whole song, or what plays next.
            Loader {
                x: 4; y: 62; width: body.width - 8; height: Math.max(0, body.height - y - 78); clip: true
                active: body.way === "page" && mini.visible && !mini.disc; sourceComponent: mini.face === "queue" ? rows : mini.face === "words" ? verses : null
                Component { id: verses; WordsView { slim: true; stage: mini.stage } }
                Component { id: rows; QueuePanel { slim: true } }
            }
            KeysRow {
                id: keys; ink: body.inks === "white" ? "white" : Ui.ink
                readonly property real b: body.way === "bar" ? 19 : 22 * body.k
                spacing: body.way === "bar" ? 0 : 3; opacity: body.veil; visible: opacity > 0
                x: body.way === "bar" ? body.width - width - 10 : body.low ? (body.width - width) / 2 : names.x - 7
                y: body.way === "bar" ? (body.height - height) / 2 : body.low ? body.height - height - (body.way === "tall" ? 12 : 6) : names.y + names.height + 10 * body.k
                Press { visible: body.way !== "bar" || body.width > 380; anchors.verticalCenter: parent.verticalCenter; name: "back"; ink: body.inks; side: keys.b; onClicked: Music.back() }
                PlayKey { anchors.verticalCenter: parent.verticalCenter; going: Music.wanted; side: Math.round(keys.b * 1.55); onClicked: Music.toggle() }
                Press { anchors.verticalCenter: parent.verticalCenter; name: "next"; ink: body.inks; side: keys.b; onClicked: Music.next() }
                Press { visible: !body.low && (body.way !== "bar" || body.width > 340); anchors.verticalCenter: parent.verticalCenter; name: Music.isLiked(Music.song) ? "loved" : "heart"; ink: "soft"; on: Music.isLiked(Music.song); side: keys.b * 0.9; onClicked: Music.like(Music.song) }
                Loudness { visible: body.way === "bar" && body.width > 470; anchors.verticalCenter: parent.verticalCenter }
                Tools { visible: body.way === "bar" && mini.shown > 0; whole: body.width > 640; opacity: mini.shown; anchors.verticalCenter: parent.verticalCenter }
            }
            // Where the keys stand in the middle, the heart is at their left and the loudness at their right.
            Press { visible: body.low && keys.visible; opacity: body.veil; x: 10; y: keys.y + (keys.height - height) / 2; name: Music.isLiked(Music.song) ? "loved" : "heart"; ink: body.film ? "white" : "soft"; on: Music.isLiked(Music.song); side: keys.b * 0.9; onClicked: Music.like(Music.song) }
            Loudness {
                id: volume
                readonly property real room: body.low ? (body.width - keys.width) / 2 - 12 : body.width - 12 - keys.x - keys.width
                visible: body.way !== "bar" && keys.visible && room >= 34; brief: room < 96; opacity: body.veil; film: body.film
                x: body.width - width - (brief ? 10 : 18); y: keys.y + (keys.height - height) / 2
            }
            Slide { id: line; visible: body.way !== "bar" && opacity > 0; opacity: body.veil; clear: body.film; x: body.low ? 18 : names.x; width: body.width - x - 18; y: body.low ? keys.y - (body.way === "tall" ? 24 : 20) : keys.y + keys.height + 6 * body.k; value: Music.duration ? Music.position / Music.duration : 0; rate: Music.playing && Music.duration > 1 ? Music.deck.playbackRate / Music.duration : 0; flowing: Music.playing; hint: part => Music.clock(part * Music.duration); onMoved: part => Music.seek(part * Music.duration) }
            Rectangle { visible: body.way === "bar"; y: body.height - 3; height: 3; width: body.width * (Music.duration ? Music.position / Music.duration : 0); color: Ui.red }
            // The doors to the words, the clip and the queue come with the hand, at the end of the song's own row or in the corner.
            Rectangle {
                id: tools
                visible: body.way !== "bar" && mini.shown > 0; opacity: mini.shown; width: doors.width + (body.way === "wide" ? 0 : 6); height: 32; radius: 12
                x: body.width - width - 8; y: body.way === "wide" ? names.y + 10 * body.k - 16 : body.way === "page" ? 16 : 8
                color: body.way === "tall" ? "#a0100a0d" : "transparent"
                Tools { id: doors; anchors.centerIn: parent; white: body.way === "tall" || body.film; whole: body.way !== "wide" || names.width >= 250 }
            }
            Edge { width: 6; height: parent.height; l: true } Edge { anchors.right: parent.right; width: 6; height: parent.height; r: true }
            Edge { width: parent.width; height: 6; t: true } Edge { anchors.bottom: parent.bottom; width: parent.width; height: 6; b: true }
            Edge { width: 16; height: 16; l: true; t: true } Edge { anchors.right: parent.right; width: 16; height: 16; r: true; t: true }
            Edge { anchors.bottom: parent.bottom; width: 16; height: 16; l: true; b: true } Edge { anchors.right: parent.right; anchors.bottom: parent.bottom; width: 16; height: 16; r: true; b: true }
        }
        // ---- The bare record
        Item {
            id: record
            anchors.fill: parent; visible: opacity > 0; opacity: mini.disc ? 1 : 0; scale: 0.86 + 0.14 * opacity; Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            enabled: mini.disc
            // A thing (a record, the liquid) has to fit whole; light may run on, it goes out before the window's edge.
            readonly property bool solid: ["vinyl", "magnet"].includes(rays.name)
            readonly property real across: width * (solid ? 0.434 : 0.5)
            property real wound: 0                       // turned by hand, in radians
            property real gone: 0                        // how far the hand has put the picture from its own turning
            readonly property bool winding: rim.held
            readonly property real aimed: Math.max(0, Math.min(Music.duration, rim.start + wound * 3.2))      // a turn is twenty seconds
            Halo {
                id: rays
                anchors.centerIn: parent; width: record.across * 2.3; height: width; stage: mini.stage
                layer.enabled: !record.solid && record.visible
                layer.effect: ShaderEffect { property real to: record.width / rays.width * 0.985; property real from: to * 0.62; fragmentShader: "/shaders/halo-out.frag.qsb" }
            }
            Mover { anchors.centerIn: parent; width: record.width * 0.86; height: width }
            Cover { anchors.centerIn: parent; width: record.across; height: width; radius: width / 2; disc: true; spin: mini.stage.spin + record.gone + record.wound; picture: mini.art ? Music.picture(mini.art, 480) : "" }
            ShaderEffect {
                anchors.centerIn: parent; width: record.across + 14; height: width; opacity: Math.max(mini.shown, record.winding ? 1 : 0.55)
                property real part: Music.duration ? (record.winding ? record.aimed : Music.position) / Music.duration : 0
                property real side: width
                property real hot: rim.containsMouse && rim.edge || record.winding ? 1 : 0; Behavior on hot { NumberAnimation { duration: 160 } }
                property color a: Ui.high
                property color b: Ui.red
                fragmentShader: "/shaders/dial.frag.qsb"
            }
            Rectangle { anchors.centerIn: parent; width: record.across; height: width; radius: width / 2; color: "#000000"; opacity: 0.5 * Math.max(mini.shown, record.winding || mini.say ? 1 : 0) }
            MouseArea {
                id: rim
                property bool held: false
                property real start: 0
                property real angle: 0
                property bool edge: false
                function away(mouse) { return Math.hypot(mouse.x - width / 2, mouse.y - height / 2) / (width / 2) }
                function around(mouse) { return Math.atan2(mouse.y - height / 2, mouse.x - width / 2) }
                anchors.centerIn: parent; width: record.across + 10; height: width; hoverEnabled: true; cursorShape: edge ? Qt.PointingHandCursor : Qt.OpenHandCursor
                // The rim is for winding; inside it the record is held to be carried.
                onPressed: mouse => { if (away(mouse) < 0.74 || away(mouse) > 1.05 || !Music.duration) return void (mouse.accepted = false); held = true; start = Music.position; angle = around(mouse); record.wound = 0 }
                onPositionChanged: mouse => {
                    edge = held || away(mouse) >= 0.74 && away(mouse) <= 1.05; if (!held) return
                    let by = around(mouse) - angle; if (by > Math.PI) by -= 2 * Math.PI; else if (by < -Math.PI) by += 2 * Math.PI
                    angle = around(mouse); record.wound = Math.max(-start / 3.2, Math.min((Music.duration - start) / 3.2, record.wound + by))
                }
                onReleased: if (held) { Music.seek(record.aimed); record.gone = (record.gone + record.wound) % (2 * Math.PI); record.wound = 0; held = false }
                onCanceled: { held = false; record.wound = 0 }
            }
            Column {
                anchors.centerIn: parent; width: record.across * 0.7; spacing: 1; opacity: mini.say || record.winding ? 1 : mini.shown; visible: opacity > 0
                readonly property real k: Math.max(0.62, Math.min(1.6, record.across / 128))
                id: middle
                Text { anchors.horizontalCenter: parent.horizontalCenter; width: parent.width * 0.86; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: mini.say || (record.winding ? "" : Music.song?.title ?? ""); visible: !!text; color: "white"; font.pixelSize: Math.round(12 * middle.k); font.weight: Font.DemiBold; textFormat: Text.PlainText }
                Text { visible: record.winding; anchors.horizontalCenter: parent.horizontalCenter; text: Music.clock(record.aimed); color: "white"; font.pixelSize: Math.round(26 * middle.k); font.weight: Font.Bold }
                Row {
                    visible: !record.winding; anchors.horizontalCenter: parent.horizontalCenter
                    Press { anchors.verticalCenter: parent.verticalCenter; name: "back"; ink: "white"; side: 18 * middle.k; onClicked: Music.back() }
                    Press { anchors.verticalCenter: parent.verticalCenter; name: Music.wanted ? "pause" : "play"; ink: "white"; side: 24 * middle.k; onClicked: Music.toggle() }
                    Press { anchors.verticalCenter: parent.verticalCenter; name: "next"; ink: "white"; side: 18 * middle.k; onClicked: Music.next() }
                }
                Row {
                    visible: !record.winding && record.width > 170; anchors.horizontalCenter: parent.horizontalCenter
                    Press { name: Music.isLiked(Music.song) ? "loved" : "heart"; ink: "white"; on: Music.isLiked(Music.song); side: 14 * middle.k; onClicked: Music.like(Music.song) }
                    Press { name: "mini"; ink: "white"; side: 14 * middle.k; tip: qsTr("Карточка"); onClicked: mini.shape(false) }
                    Press { name: "grow"; ink: "white"; side: 14 * middle.k; tip: qsTr("Развернуть"); onClicked: mini.back() }
                }
                Slide { visible: !record.winding && record.width >= 200; anchors.horizontalCenter: parent.horizontalCenter; width: 62 * middle.k; height: 16; clear: true; value: Music.muted ? 0 : Music.volume; onDragChanged: if (held) { Music.muted = false; Music.volume = drag; loud.restart() } onMoved: part => { Music.muted = false; Music.volume = part } onWheel: by => { Music.louder(by * 0.05); loud.restart() } }
            }
            Orb { visible: mini.shown > 0 && record.width >= 170; name: "words"; tip: qsTr("Слова песни"); sx: 1; sy: -1; onUsed: mini.page("words") }
            Orb { visible: mini.shown > 0 && record.width >= 170; name: "film"; tip: qsTr("Клип"); sx: -1; sy: -1; onUsed: mini.page("clip") }
            Orb { visible: mini.shown > 0 && record.width >= 170; name: "list"; tip: qsTr("Очередь"); sx: -1; sy: 1; onUsed: mini.page("queue") }
            // The handle for its size sits on the glow, where a clock has half past four.
            Rectangle {
                visible: mini.shown > 0; opacity: mini.shown * 0.9; width: 22; height: 22; radius: 10; color: "#c0100a0d"; border.color: "#50ffffff"; x: record.width / 2 + record.width * 0.27 * 1.18 - 5; y: x
                Icon { anchors.centerIn: parent; name: "grow"; ink: "white"; side: 12 }
                Edge { anchors.fill: parent; anchors.margins: -4; r: true; b: true }
            }
        }
    }
    // For checks: where it was on every picture, and where the hand was.
    FrameAnimation { id: track; running: false; property var list: []; onTriggered: { const at = System.cursor(); list.push([Date.now() % 100000, mini.x, mini.y, Math.round(at.x), Math.round(at.y)]) } }
    // Checks ask the whole program through here: the chain of steps in the main window can take no more.
    Loader { id: probe; active: false; sourceComponent: Probe { home: mini.stage; small: mini } }
    function check(what) {
        if (what[0] === "?") { probe.active = true; probe.item.run(what.slice(1)) }
        else if (what === "track") { track.list = []; track.start() }
        else if (what === "tracked") { track.stop(); console.warn("WAY", JSON.stringify(track.list)) }
        else { const at = what.split(","); System.place(mini, Number(at[0]), Number(at[1]), width, height); settle() }
    }
    function report() { return { x: x, y: y, w: width, h: height, disc: disc, way: body.way, face: face, lined: lined, flying: flying, volume: Music.volume, at: +Music.position.toFixed(1) } }
}

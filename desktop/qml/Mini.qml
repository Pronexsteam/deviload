import QtQuick
import QtQuick.Window
// The small player above every window. Pulled by an edge it is a strip, a card or a tall cover with the words;
// by a button it is a bare record: its rim winds the song, and thrown it flies to the screen's edge.
Window {
    id: mini
    required property var stage
    signal back()
    readonly property var kept: Store.get("mini") ?? ({})
    property bool disc: kept.disc ?? false
    property real wide_: kept.w ?? 400       // the plate's own size, kept while it is a record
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
    Timer { id: keep; interval: 500; onTriggered: if (mini.visible && !mini.flying) Store.set("mini", { x: mini.x, y: mini.y, w: mini.wide_, h: mini.tall_, side: mini.side_, disc: mini.disc }) }
    FrameAnimation { running: mini.visible && (Music.playing || mini.stage.beat > 0); onTriggered: mini.stage.step(frameTime) }

    // ---- Where it is and how large
    function inside(x, y, w, h, room) { return Qt.point(Math.max(room.x, Math.min(room.x + room.width - w, x)), Math.max(room.y, Math.min(room.y + room.height - h, y))) }
    function size(w, h, right, bottom) {     // grows from the corner that is not held
        if (disc) { side_ = w = h = Math.max(130, Math.min(640, Math.max(w, h))) } else { wide_ = w = Math.max(250, Math.min(1100, w)); tall_ = h = Math.max(60, Math.min(900, h)) }
        System.place(mini, Math.round(right ? x + width - w : x), Math.round(bottom ? y + height - h : y), Math.round(w), Math.round(h))
    }
    function shape(on) {
        if (disc === on) return
        const cx = x + width / 2, cy = y + height / 2; disc = on; turned.restart()
        const w = on ? side_ : wide_, h = on ? side_ : tall_, at = inside(cx - w / 2, cy - h / 2, w, h, System.room(cx, cy)); System.place(mini, Math.round(at.x), Math.round(at.y), Math.round(w), Math.round(h)); keep.restart()
    }
    // Let go in motion it flies on, and the nearest edge catches it.
    property bool flying: false
    property point aim
    property point speed
    function fling(vx, vy) {
        let tx = x + vx * 0.24, ty = y + vy * 0.24
        const room = System.room(tx + width / 2, ty + height / 2), rim = disc ? -width * 0.12 : 14, near = 80, at = inside(tx, ty, width, height, room)
        tx = at.x - room.x < near ? room.x + rim : room.x + room.width - width - at.x < near ? room.x + room.width - width - rim : at.x
        ty = at.y - room.y < near ? room.y + rim : room.y + room.height - height - at.y < near ? room.y + room.height - height - rim : at.y
        aim = Qt.point(tx, ty); speed = Qt.point(vx, vy); flying = Math.abs(tx - x) + Math.abs(ty - y) > 1
    }
    FrameAnimation {
        running: mini.flying && mini.visible
        property real fx; property real fy
        onRunningChanged: { fx = mini.x; fy = mini.y }
        onTriggered: {
            const h = Math.min(0.05, frameTime) / 4; let vx = mini.speed.x, vy = mini.speed.y
            for (let n = 0; n < 4; n++) { vx += ((mini.aim.x - fx) * 130 - vx * 17) * h; vy += ((mini.aim.y - fy) * 130 - vy * 17) * h; fx += vx * h; fy += vy * h }
            mini.speed = Qt.point(vx, vy)
            const over = Math.abs(mini.aim.x - fx) + Math.abs(mini.aim.y - fy) < 0.6 && Math.abs(vx) + Math.abs(vy) < 12
            System.place(mini, Math.round(over ? mini.aim.x : fx), Math.round(over ? mini.aim.y : fy), mini.width, mini.height)
            if (over) { mini.flying = false; keep.restart() }
        }
    }
    component Mover: MouseArea {
        property point from; property point first; property var trail: []
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        onPressed: { mini.flying = false; from = System.cursor(); first = Qt.point(mini.x, mini.y); trail = [] }
        onPositionChanged: {
            const at = System.cursor(), t = Date.now(); if (!pressed || Math.abs(at.x - from.x) + Math.abs(at.y - from.y) < 3 && !trail.length) return
            trail = trail.filter(one => t - one[0] < 90).concat([[t, at.x, at.y]]); System.place(mini, Math.round(first.x + at.x - from.x), Math.round(first.y + at.y - from.y), mini.width, mini.height)
        }
        onReleased: {
            if (!trail.length) return
            const a = trail[0], b = trail[trail.length - 1], dt = (b[0] - a[0]) / 1000, still = Date.now() - b[0] > 80 || dt < 0.012
            mini.fling(still ? 0 : (b[1] - a[1]) / dt, still ? 0 : (b[2] - a[2]) / dt)
        }
        onDoubleClicked: mini.back()
        onWheel: event => { const by = event.angleDelta.y > 0 ? 1 : -1; if (event.modifiers & Qt.ControlModifier) mini.size(mini.width * (1 + by * 0.07), mini.height * (1 + by * 0.07), false, false); else { Music.louder(by * 0.05); loud.restart() } }
    }
    component Edge: MouseArea {
        property bool l: false; property bool r: false; property bool t: false; property bool b: false
        property point from; property size first; property point corner
        cursorShape: l && t || r && b ? Qt.SizeFDiagCursor : l && b || r && t ? Qt.SizeBDiagCursor : l || r ? Qt.SizeHorCursor : Qt.SizeVerCursor
        onPressed: { mini.flying = false; from = System.cursor(); first = Qt.size(mini.width, mini.height) }
        onPositionChanged: if (pressed) { const at = System.cursor(), dx = at.x - from.x, dy = at.y - from.y; mini.size(first.width + (r ? dx : l ? -dx : 0), first.height + (b ? dy : t ? -dy : 0), l, t) }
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
            readonly property string way: height < 104 ? "bar" : height >= 230 && width < height * 1.45 ? "tall" : "wide"
            onWayChanged: turned.restart()
            readonly property real k: way === "wide" ? Math.max(0.85, Math.min(1.9, height / 148)) : way === "tall" ? Math.max(0.9, Math.min(1.5, width / 300)) : 1
            readonly property real under: 126 * k + (sung.wanted ? 58 * k : 0)       // what a tall one keeps below its cover
            anchors.fill: parent; visible: opacity > 0; opacity: mini.disc ? 0 : 1; Behavior on opacity { NumberAnimation { duration: 160 } }
            enabled: !mini.disc
            layer.enabled: true; layer.effect: ShaderEffect { property real radius: Math.min(26, mini.height * 0.3); property size box: Qt.size(width, height); fragmentShader: "/shaders/round.frag.qsb" }
            Rectangle { anchors.fill: parent; color: Ui.panel }
            Sky { anchors.fill: parent; small: true; pours: true; stage: mini.stage }
            Rectangle { anchors.fill: parent; color: Ui.panel; opacity: Ui.theme.live || Ui.theme.pour ? 0.12 : 0.35 }
            Mover { anchors.fill: parent }
            Item {
                id: cover
                readonly property bool round: body.way === "wide"
                property real side: body.way === "bar" ? body.height - 16 : round ? body.height * 0.576 : Math.min(body.width - 32, body.height - body.under - 16)
                property real bend: round ? 1 : 0
                x: body.way === "bar" ? 8 : round ? body.height * 0.145 : (body.width - side) / 2; y: body.way === "bar" ? 8 : round ? (body.height - side) / 2 : 16
                width: side; height: side
                Behavior on x { enabled: turned.running; NumberAnimation { duration: 320; easing.type: Easing.OutCubic } } Behavior on y { enabled: turned.running; NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                Behavior on side { enabled: turned.running; NumberAnimation { duration: 320; easing.type: Easing.OutCubic } } Behavior on bend { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                Halo { anchors.centerIn: parent; width: cover.side * 2.3; height: width; visible: opacity > 0; opacity: cover.bend; stage: mini.stage; theme: Ui.themes.find(one => one.id === "vinyl") }
                Cover { anchors.fill: parent; radius: 12 + (width / 2 - 12) * cover.bend; disc: cover.round; spin: cover.round ? mini.stage.spin : 0; picture: mini.art ? Music.picture(mini.art, cover.side > 250 ? 720 : 480) : "" }
            }
            Column {
                id: names
                readonly property bool mid: body.way === "tall"
                x: body.way === "bar" ? body.height + 4 : mid ? 18 : body.height * 0.72 + body.height * 0.42 + 6; y: body.way === "bar" ? (body.height - height) / 2 - 1 : mid ? cover.y + cover.side + 12 * body.k : body.height * 0.13
                width: (body.way === "bar" ? keys.x - 6 : body.width - (mid ? 18 : 16 + 56 * mini.shown)) - x; spacing: 1
                Text { width: parent.width; elide: Text.ElideRight; horizontalAlignment: names.mid ? Text.AlignHCenter : Text.AlignLeft; text: mini.say || (Music.song?.title ?? qsTr("Ничего не играет")); color: Ui.ink; font.pixelSize: Math.round((body.way === "bar" ? 14 : 15 * body.k)); font.weight: Font.DemiBold; textFormat: Text.PlainText }
                Text { width: parent.width; elide: Text.ElideRight; horizontalAlignment: names.mid ? Text.AlignHCenter : Text.AlignLeft; text: Music.byline(Music.song); color: Ui.soft; font.pixelSize: Math.round(body.way === "bar" ? 12 : 12 * body.k); textFormat: Text.PlainText }
            }
            Item {
                id: sung
                readonly property bool wanted: body.way === "tall" && mini.height > 400 && Verse.lines.length > 0
                visible: wanted && !mini.disc; clip: true; x: 14; width: body.width - 28; y: names.y + names.height + 6; height: 56 * body.k
                WordLine { visible: sung.visible; anchors.centerIn: parent; width: parent.width; stage: mini.stage; boxed: false; size: Math.round(17 * body.k) }
            }
            Row {
                id: keys
                readonly property real b: body.way === "bar" ? 19 : 22 * body.k
                spacing: body.way === "bar" ? 0 : 3
                x: body.way === "bar" ? body.width - width - 10 : body.way === "tall" ? (body.width - width) / 2 : names.x - 6
                y: body.way === "bar" ? (body.height - height) / 2 : body.way === "tall" ? body.height - height - 12 : body.height * 0.445
                Press { visible: body.way !== "bar" || body.width > 380; anchors.verticalCenter: parent.verticalCenter; name: "back"; ink: "ink"; side: keys.b; onClicked: Music.back() }
                Press { anchors.verticalCenter: parent.verticalCenter; name: Music.wanted ? "pause" : "play"; ink: "ink"; side: keys.b * 1.27; onClicked: Music.toggle() }
                Press { anchors.verticalCenter: parent.verticalCenter; name: "next"; ink: "ink"; side: keys.b; onClicked: Music.next() }
                Press { visible: body.way !== "bar" || body.width > 340; anchors.verticalCenter: parent.verticalCenter; name: Music.isLiked(Music.song) ? "loved" : "heart"; on: Music.isLiked(Music.song); side: keys.b * 0.9; onClicked: Music.like(Music.song) }
                Press { visible: body.way === "bar" && mini.shown > 0; opacity: mini.shown; anchors.verticalCenter: parent.verticalCenter; name: "disc"; side: 17; tip: qsTr("Пластинка"); onClicked: mini.shape(true) }
                Press { visible: body.way === "bar" && mini.shown > 0; opacity: mini.shown; anchors.verticalCenter: parent.verticalCenter; name: "grow"; side: 16; tip: qsTr("Развернуть"); onClicked: mini.back() }
            }
            Slide { visible: body.way !== "bar"; x: body.way === "tall" ? 22 : names.x; width: body.width - x - 22; y: body.way === "tall" ? keys.y - 24 : body.height * 0.78; value: Music.duration ? Music.position / Music.duration : 0; rate: Music.playing && Music.duration > 1 ? Music.deck.playbackRate / Music.duration : 0; flowing: Music.playing; hint: part => Music.clock(part * Music.duration); onMoved: part => Music.seek(part * Music.duration) }
            Rectangle { visible: body.way === "bar"; y: body.height - 3; height: 3; width: body.width * (Music.duration ? Music.position / Music.duration : 0); color: Ui.red }
            Rectangle {
                visible: body.way !== "bar" && mini.shown > 0; opacity: mini.shown; anchors.right: parent.right; anchors.rightMargin: 8; y: 8; width: 62; height: 32; radius: 16; color: body.way === "tall" ? "#90100a0d" : "transparent"
                Row { anchors.centerIn: parent; Press { name: "disc"; ink: body.way === "tall" ? "white" : "soft"; side: 17; tip: qsTr("Пластинка"); onClicked: mini.shape(true) } Press { name: "grow"; ink: body.way === "tall" ? "white" : "soft"; side: 16; tip: qsTr("Развернуть"); onClicked: mini.back() } }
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
            readonly property real across: width * 0.54
            property real wound: 0                       // turned by hand, in radians
            property real gone: 0                        // how far the hand has put the picture from its own turning
            readonly property bool winding: rim.held
            readonly property real aimed: Math.max(0, Math.min(Music.duration, rim.start + wound * 3.2))      // a turn is twenty seconds
            Halo { anchors.centerIn: parent; width: record.across * 2.3; height: width; stage: mini.stage }
            Mover { anchors.centerIn: parent; width: record.width * 0.86; height: width }
            Cover { id: face; anchors.centerIn: parent; width: record.across; height: width; radius: width / 2; disc: true; spin: mini.stage.spin + record.gone + record.wound; picture: mini.art ? Music.picture(mini.art, 480) : "" }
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
                readonly property real k: Math.max(0.62, Math.min(1.6, record.width / 250))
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
            }
            // The handle for its size sits on the glow, where a clock has half past four.
            Rectangle {
                visible: mini.shown > 0; opacity: mini.shown * 0.9; width: 22; height: 22; radius: 11; color: "#c0100a0d"; border.color: "#50ffffff"; x: record.width / 2 + record.width * 0.27 * 1.18 - 5; y: x
                Icon { anchors.centerIn: parent; name: "grow"; ink: "white"; side: 12 }
                Edge { anchors.fill: parent; anchors.margins: -4; r: true; b: true }
            }
        }
    }
    function report() { return { x: x, y: y, w: width, h: height, disc: disc, way: body.way, flying: flying, volume: Music.volume, at: +Music.position.toFixed(1) } }
}

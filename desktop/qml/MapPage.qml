import QtQuick
import DevilMusic.Drawn
import "taste.mjs" as Taste
import "stats.mjs" as Stats
import "fast.mjs" as Fast
// The taste map: the artists heard on this computer sit round one table, neighbours beside each other, and silk threads join
// those who sing together or follow each other. A press on one leaves only their threads and tells about them in the middle.
Item {
    id: root
    required property var stage
    property var people: []            // in the order round the table: { name, image, weight, group, size, at }
    property var pairs: []             // flat: who, with whom, how strongly
    property var bonds: []             // the same with words: { a, b, weight, sung }
    property var ring: null
    property int chosen: -1
    property int near: -1              // under the pointer
    readonly property int shown: chosen >= 0 ? chosen : near
    property bool worked: false        // there was somebody to draw
    property var graph: null
    // The field the ring may take: names stand outside it.
    readonly property real top_: Ui.head + 76
    readonly property real low: height - Ui.bar - 2 * Ui.frame - 6
    readonly property real broad: width - 24
    // A few people sit larger: the table is as wide for them as for many.
    readonly property int guests: graph?.nodes.length ?? 0
    readonly property real big: Math.min(80, (low - top_) * 0.135) * (guests < 9 ? 1.4 : guests < 15 ? 1.18 : 1)
    readonly property real wide: Math.max(160, broad / 2 - big / 2 - 88)
    readonly property real high: Math.max(90, (low - top_) / 2 - big / 2 - 42)
    readonly property point middle: Qt.point(broad / 2, (top_ + low) / 2)
    property real turn: 0
    property real drawn: 0
    Component.onCompleted: {
        const profile = Stats.profile(Music.history), entries = Object.keys(profile).map(key => profile[key])
        for (const item of Music.liked) if (!profile[item.id]) entries.push({ item: item, plays: 1, score: 1, lastPlayed: 0 })
        graph = Taste.tasteGraph({ entries: entries, recent: Music.history.slice(0, 300), maxNodes: 36, maxLinks: 100 })
        worked = graph.nodes.length > 0
        if (worked) { settle(); birth.start(); find() }
    }
    ParallelAnimation { id: birth
        NumberAnimation { target: root; property: "drawn"; from: 0; to: 1; duration: 1100; easing.type: Easing.InOutCubic }
        NumberAnimation { target: root; property: "turn"; from: -0.05; to: 0; duration: 1300; easing.type: Easing.OutCubic } }
    /// Everybody gets as much of the way round as their picture needs; when there is not room for all, the ones heard least stay out.
    function settle() {
        if (!worked || width < 200) return
        const line = Taste.ringOf(wide, high), most = graph.nodes[0].weight, size = node => big * (0.5 + 0.5 * Math.sqrt(node.weight / most)), room = node => Math.max(size(node) + 14, 58)
        const nodes = [], crews = new Fast.Set(); let way = 0
        for (const node of graph.nodes) { const more = room(node) + (crews.has(node.group) ? 0 : 12); if (way + more > line.length) break; way += more; crews.add(node.group); nodes.push(node) }
        const order = Taste.seatArtists(nodes, graph.links), spare = (line.length - way) / order.length, place = {}, was = chosen >= 0 ? people[chosen]?.name : ""
        let at = -line.length / 2
        people = order.map((node, n) => {
            const own = room(node) + spare, apart = n > 0 && order[n - 1].group !== node.group ? 12 : 0, mid = at + apart + own / 2
            at += apart + own; place[node.key] = n
            return { name: node.name, image: node.image, weight: node.weight, group: node.group, size: size(node), room: own, at: mid / line.length - 0.25 }
        })
        const found = graph.links.filter(link => place[link.a] !== undefined && place[link.b] !== undefined), strong = Math.max(1, ...found.map(link => link.weight))
        bonds = found.map(link => ({ a: place[link.a], b: place[link.b], weight: link.weight, sung: link.sung === true }))
        pairs = bonds.reduce((all, bond) => { all.push(bond.a, bond.b, Math.sqrt(bond.weight / strong)); return all }, [])
        ring = line
        near = -1; chosen = was ? people.findIndex(one => one.name === was) : -1
        paint()
    }
    onWidthChanged: again.restart()
    onHeightChanged: again.restart()
    Timer { id: again; interval: 120; onTriggered: root.settle() }
    readonly property var spots: { const line = ring, shift = turn; return line ? people.map(one => line.spot(one.at + shift)) : [] }

    // ---- The colour of a thread is that of the covers at its ends, all of one strength
    property var tints: []
    readonly property color plain: Ui.lamp(Ui.light ? 0.6 : 0.74, 0.02, 20, true)
    property var seen: ({})
    onPlainChanged: paint()
    function paint() { tints = people.map(one => { const own = seen[one.image]; return own ? Ui.lamp(Ui.light ? 0.56 : 0.74, Math.min(0.125, own.full), own.hue, true) : plain }) }
    property int asked: 0
    // One cover in a frame or two: their colours are read on the window's thread.
    Timer { interval: 24; repeat: true; running: root.worked && root.asked < root.people.length; onTriggered: {
        const image = root.people[root.asked++]?.image
        if (image && !root.seen[image]) Tint.of(Music.picture(image, 48), found => { if (!root || !found?.length) return; root.seen[image] = Ui.measure(Qt.color(String(found[0]))); dip.start() })
    } }
    Timer { id: dip; interval: 60; onTriggered: root.paint() }

    // ---- Their own faces instead of covers. Each name is asked for once and remembered; only the very same name is taken.
    property var faces: Store.get("artistFaces") ?? {}
    property var waiting: []
    function find() {
        const known = Object.assign({}, faces)
        for (const one of Follow.artists) if (one.image) known[one.title.toLowerCase()] = one.image
        faces = known
        // First those who would else stand there with the same cover as somebody else.
        const same = one => people.some(other => other !== one && other.image === one.image)
        waiting = people.filter(one => known[one.name.toLowerCase()] === undefined).sort((a, b) => same(b) - same(a)).map(one => one.name)
        ask(); ask()
    }
    function ask() {
        const name = waiting.shift()
        if (!name) return
        Core.call("catalog", { kind: "search", value: name, params: "", filter: "artists", language: Ui.language, continuation: "" }, data => {
            if (!root) return
            if (!data) { waiting = []; return }          // refused or offline: another time
            const same = Array.from(data.sections ?? []).reduce((all, section) => all.concat(Array.from(section.items)), []).find(item => item.kind === "artist" && item.title.toLowerCase() === name.toLowerCase())
            const all = Object.assign({}, faces); all[name.toLowerCase()] = same?.image ?? ""; faces = all; Store.set("artistFaces", all)
            breath.restart()
        })
    }
    Timer { id: breath; interval: 260; onTriggered: root.ask() }
    function face(one) { return faces[one.name.toLowerCase()] || one.image }

    /// How far from a face its name has to be so that no corner of it comes nearer than `gap`.
    function clear(nx, ny, w, h, gap) {
        let low = 0, high_ = gap + w + h
        for (let n = 0; n < 12; n++) { const d = (low + high_) / 2; if (Math.hypot(Math.max(0, Math.abs(nx) * d - w), Math.max(0, Math.abs(ny) * d - h)) < gap) low = d; else high_ = d }
        return high_
    }

    // ---- What is known of one of them
    readonly property var friends: { const out = {}; if (shown >= 0) for (const bond of bonds) if (bond.a === shown || bond.b === shown) out[bond.a === shown ? bond.b : bond.a] = bond; return out }
    function others(sung) { return Object.keys(friends).map(Number).filter(n => friends[n].sung === sung).sort((a, b) => friends[b].weight - friends[a].weight).map(n => people[n].name) }
    function gather(names) { const want = new Fast.Set(names), seen = new Fast.Set(); return Music.history.concat(Music.liked).filter(item => Array.from(item.artists ?? []).some(name => want.has(name)) && !seen.has(item.id) && seen.add(item.id)) }

    Title { z: 3; y: Ui.head; width: parent.width - 180; text: qsTr("Карта вкуса"); note: root.people.length ? qsTr("Нити соединяют тех, кто поёт вместе или звучит у вас подряд") : "" }
    Pill { z: 3; visible: root.people.length > 0; anchors.right: parent.right; anchors.rightMargin: 24; y: Ui.head; name: "stats"; label: qsTr("Статистика"); onClicked: Ui.open("stats") }
    Blank { visible: !root.worked; anchors.centerIn: parent; anchors.verticalCenterOffset: -20; name: "map"; note: qsTr("Послушайте несколько песен, и ваши артисты сядут за этот стол"); Pill { name: "search"; label: qsTr("Найти музыку"); onClicked: Ui.search() } }

    Item {
        id: field
        anchors.fill: parent; visible: root.worked
        TapHandler { onTapped: root.chosen = -1 }
        // The ring is turned like a dial: by its edge, or by the wheel.
        property real last: 0
        function dial(point) { return Math.atan2((point.y - root.middle.y) / root.high, (point.x - root.middle.x) / root.wide) / (2 * Math.PI) }
        DragHandler { id: drag; target: null
            onActiveChanged: { glide.stop(); if (active) field.last = field.dial(centroid.pressPosition); else { const p = centroid.position, v = centroid.velocity; glide.to = root.turn + Math.max(-0.2, Math.min(0.2, (field.dial(Qt.point(p.x + v.x * 0.05, p.y + v.y * 0.05)) - field.dial(p) + 1.5) % 1 - 0.5) * 4); glide.start() } }
            onCentroidChanged: if (active) { const now = field.dial(centroid.position); root.turn += (now - field.last + 1.5) % 1 - 0.5; field.last = now } }
        WheelHandler { onWheel: event => { const from = glide.running ? glide.to : root.turn; glide.to = from + (event.angleDelta.y > 0 ? -0.03 : 0.03); glide.restart() } }
        NumberAnimation { id: glide; target: root; property: "turn"; duration: 420; easing.type: Easing.OutCubic }
        Item {
            id: table
            x: root.middle.x - root.stage.lean.x * 12; y: root.middle.y - root.stage.lean.y * 8
            Threads {
                width: 1; height: 1
                places: root.spots.reduce((all, spot) => { all.push(spot.x, spot.y); return all }, [])
                pairs: root.pairs; tints: root.tints; crews: root.people.map(one => one.group); orbit: Qt.size(root.wide, root.high)
                line: Qt.alpha(Ui.ink, Ui.light ? 0.22 : 0.16); drawn: root.drawn; strength: Ui.light ? 1.25 : 1; chosen: root.shown
                hole: Qt.size(Math.min(root.wide - 40, about.width / 2 + 70), Math.min(root.high - 10, about.height / 2 + 46)); hush: root.chosen >= 0 ? 1 : 0; Behavior on hush { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            }
            // Thirty-six faces with their names are made a few at a time between the frames.
            Loader { active: root.people.length > 0; asynchronous: true; sourceComponent: Item {
                Repeater {
                    model: root.people.length
                    Item {
                        id: seat
                        required property int index
                        readonly property var one: root.people[index] ?? { name: "", image: "", size: 40, room: 60 }
                        readonly property var spot: root.spots[index] ?? { x: 0, y: 0, nx: 0, ny: 0 }
                        readonly property bool on: root.shown === index
                        readonly property bool friend: root.shown < 0 || on || root.friends[index] !== undefined
                        readonly property bool sings: Music.playing && Array.from(Music.song?.artists ?? []).includes(one.name)
                        x: spot.x; y: spot.y; z: on ? 2 : 0
                        opacity: friend ? 1 : 0.26; Behavior on opacity { NumberAnimation { duration: 170 } }
                        // They come in one after another, round the table.
                        property real come: Math.max(0, Math.min(1, root.drawn * 2.2 - index / Math.max(1, root.people.length) * 1.2))
                        property real grown: on ? 1.12 : 1; Behavior on grown { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
                        Accessible.role: Accessible.Button; Accessible.name: one.name; Accessible.onPressAction: root.chosen = index
                        Rectangle { anchors.centerIn: disc; width: disc.width + 7; height: width; radius: width / 2; scale: disc.scale; color: "transparent"; border.width: 2; border.color: seat.sings ? Ui.red : root.tints[seat.index] ?? root.plain; opacity: seat.sings || seat.on ? disc.opacity : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 170 } } }
                        Cover { id: disc; width: seat.one.size; height: width; x: -width / 2; y: -height / 2; radius: width / 2; rim: 0; name: seat.one.name; picture: Music.picture(root.face(seat.one), 180); others: [seat.one.image]; scale: (0.7 + 0.3 * seat.come) * seat.grown; opacity: seat.come
                            HoverHandler { cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) root.near = seat.index; else if (root.near === seat.index) root.near = -1 }
                            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.chosen = root.chosen === seat.index ? -1 : seat.index } }
                        Text {
                            // The name stands outside the ring, as far from the face on every side.
                            readonly property real far: root.clear(seat.spot.nx, seat.spot.ny, width / 2, height / 2, seat.one.size / 2 * 1.08 + 8)
                            width: Math.min(implicitWidth, Math.max(76, seat.one.room + 6)); x: seat.spot.nx * far - width / 2; y: seat.spot.ny * far - height / 2
                            text: seat.one.name; color: Ui.ink; opacity: seat.come; font.pixelSize: seat.one.size > root.big * 0.86 ? 13 : 12; font.weight: seat.one.size > root.big * 0.86 ? Font.DemiBold : Font.Medium; lineHeight: 0.95
                            horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight; textFormat: Text.PlainText
                        }
                    }
                }
            } }
            // ---- In the middle of the table: whoever was chosen
            Loader {
                id: about
                property var last: null          // stays while it fades
                readonly property var one: root.chosen >= 0 ? root.people[root.chosen] ?? null : null
                onOneChanged: if (one) { last = { one: one, songs: root.gather([one.name]), sung: root.others(true), beside: root.others(false) }; rise.restart() }
                active: !!last; opacity: one ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 170 } }
                NumberAnimation { id: rise; target: about; property: "lift"; from: 10; to: 0; duration: 260; easing.type: Easing.OutCubic }
                property real lift: 0
                x: -width / 2; y: -height / 2 + lift
                sourceComponent: Column {
                    spacing: 0; width: Math.min(560, root.wide * 1.3)
                    readonly property real room: root.high * 2 - root.big - 168
                    Cover { id: portrait; visible: parent.room >= 100; anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(148, parent.room); height: width; radius: width / 2; rim: 0; dots: 300; name: about.last.one.name; picture: Music.picture(root.face(about.last.one), 300); others: [about.last.one.image] }
                    Item { visible: portrait.visible; width: 1; height: 14 }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: about.last.one.name; color: Ui.ink; font.pixelSize: 32; font.weight: Font.DemiBold; font.letterSpacing: -0.7; textFormat: Text.PlainText }
                    Item { width: 1; height: 4 }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; color: Ui.soft; font.pixelSize: 14; textFormat: Text.PlainText
                        text: [Ui.plural(about.last.songs.length, qsTr("песня у вас"), qsTr("песни у вас"), qsTr("песен у вас")), about.last.sung.length ? qsTr("поёт с ") + about.last.sung.slice(0, 2).join(", ") : "", about.last.beside.length ? qsTr("рядом ") + about.last.beside.slice(0, 3).join(", ") : ""].filter(one => one).join(" · ") }
                    Item { width: 1; height: 18 }
                    Row { anchors.horizontalCenter: parent.horizontalCenter; spacing: 8
                        Pill { name: "play"; label: qsTr("Слушать"); main: true; onClicked: Music.play(about.last.songs, 0) }
                        Pill { visible: about.last.sung.length + about.last.beside.length > 0; name: "shuffle"; label: qsTr("С соседями"); onClicked: { const all = root.gather([about.last.one.name].concat(about.last.sung, about.last.beside)); Music.shuffled = true; Music.play(all, Math.floor(Math.random() * all.length)); Music.said(qsTr("С соседями: ") + Ui.plural(all.length, qsTr("песня"), qsTr("песни"), qsTr("песен"))) } }
                        Pill { name: "wave"; label: qsTr("Похожее"); onClicked: Music.playAlone(about.last.songs[0]) }
                        Pill { name: "person"; label: qsTr("Об артисте"); onClicked: Ui.open("search", { text: about.last.one.name, filter: "artists" }) } }
                }
            }
        }
    }
}

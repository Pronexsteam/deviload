import QtQuick
import QtQuick.Controls.Basic
import "cut.mjs" as Sums
// The line of the project: tools, the ruler, clips, sounds and the music with its beats.
Item {
    id: root
    property real zoom: 40                                     // pixels in a second
    property bool glides: false                                // the clips move by themselves now
    readonly property real near: view.contentX - pad - 40
    readonly property real far: view.contentX - pad + view.width + 40
    readonly property real pad: 18
    readonly property real most: 500
    readonly property real least: Math.min(4, (view.width - 60) / Math.max(1, Cut.lasts))
    readonly property int lanes: Cut.layers.count
    readonly property real song: Cut.project.music ? 46 : 0
    readonly property real films: Math.max(58, Math.min(132, view.height - 26 - lanes * 38 - (song ? song + 8 : 0) - tops - 16))
    readonly property real rung: Cut.pile.count > 3 ? 25 : 32
    readonly property real tops: Cut.pile.count ? Cut.pile.count * rung + 4 : 0       // rows of what lies over the clips
    function fit() { glides = false; zoom = Math.max(0.05, Math.min(160, (view.width - pad * 2 - 30) / Math.max(0.5, Cut.lasts))); view.contentX = 0 }
    function closer(by, at) {
        const second = (view.contentX + at - pad) / zoom, next = Math.max(least, Math.min(most, zoom * by))
        glides = false; zoom = next; view.contentX = hold(second * next + pad - at)
    }
    function hold(x) { return Math.max(0, Math.min(view.contentWidth - view.width, x)) }
    Connections { target: Cut
        function onFitted() { Qt.callLater(root.fit) }
        function onProjectChanged() { root.glides = !Cut.moving; settled.restart() }
        function onHeadChanged() { if (!root.scrubbing) root.keep() }
    }
    Timer { id: settled; interval: 300; onTriggered: root.glides = false }
    onWidthChanged: if (zoom < least) zoom = least
    Component.onCompleted: Qt.callLater(fit)
    /// The head stays in sight.
    property bool scrubbing: false
    function keep() { const at = Cut.head * zoom + pad - view.contentX; if (at > view.width - 40 || at < 0) { view.contentX = hold(Cut.head * zoom + pad - (Cut.playing && Cut.pace_ > 0 ? 80 : view.width / 2)) } }

    // ---- Carrying clips to another place
    property int slot: -1
    readonly property var others: Cut.laid.filter(one => !Cut.picked.includes(one.id))
    function aim(x) { const second = x / zoom; slot = others.filter(one => one.at + one.lasts / 2 < second).length }
    function lift() { slot = -1 }
    function drop() {
        const some = Cut.project.clips.filter(one => Cut.picked.includes(one.id)), rest = Cut.project.clips.filter(one => !Cut.picked.includes(one.id)), at = slot
        slot = -1
        if (at < 0) return
        rest.splice(at, 0, ...some)
        if (rest.some((one, n) => one.id !== Cut.project.clips[n].id)) { Cut.change({ clips: rest }); Cut.seek(Cut.spots.get(some[0].id).at) }
    }
    // ---- Pulling an edge. The other edge stays where it is, and the neighbours close up behind the hand.
    property real shove: 0
    Behavior on shove { id: back; enabled: false; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
    function marks() { return Cut.beats.filter(at => at <= Cut.lasts + 30) }
    function pull(id, edge, from, by) {
        const spot = Cut.spots.get(id), one = spot.clip, speed = one.look.speed, lasts = Cut.reach(one), was = Cut.before?.clips.find(it => it.id === id) ?? one
        let second = from + by
        if (edge === "end") { const got = Sums.snap(spot.at + (second - one.start) / speed, marks(), 7 / zoom); if (got.hit) second = one.start + (got.at - spot.at) * speed }
        // What stands still has no beginning to come back to: its length alone changes.
        const part = edge === "start" && (one.photo || one.hold !== undefined) ? { start: 0, end: Math.max(0.1, Math.min(lasts, was.end - was.start - by)) } : Sums.trimmed(one, edge, second, lasts)
        Cut.set_({ clips: Cut.project.clips.map(it => it.id === id ? Object.assign({}, it, part) : it) })
        const now = Cut.spots.get(id)
        if (edge === "start") { back.enabled = false; shove = (part.start === 0 && part.end !== undefined ? was.end - was.start - part.end : part.start - from) / speed * zoom }
        Cut.head = edge === "start" ? now.at + now.over : Math.max(now.at, now.at + now.lasts - 0.04); Cut.sought(false)
    }
    function let_() { back.enabled = true; shove = 0 }
    function ask(where) {
        const several = Cut.picked.length > 1
        Ui.menu(null, { choices: () => [["cut", qsTr("Разрезать здесь"), () => Cut.split()], ["twins", qsTr("Повторить"), () => Cut.copy()], ["wave", qsTr("Отделить звук"), () => Cut.detach()], ["ear", qsTr("Вырезать паузы"), () => Cut.hush()], ["photo", qsTr("Сохранить кадр"), () => Cut.picture()], ["freeze", qsTr("Стоп-кадр"), () => Cut.freeze()], ["trash", several ? qsTr("Убрать: ") + Cut.picked.length : qsTr("Убрать клип"), () => Cut.remove()]].filter(one => !several || ["twins", "trash"].includes(one[0])) }, where)
    }
    /// Where a file carried from the shelf would land.
    readonly property var carry: Cut.carry
    onCarryChanged: { if (!carry) { slot = -1; return } const at = view.mapFromItem(null, carry.x, carry.y); if (at.x < 0 || at.y < 0 || at.y > view.height) { slot = -1; return } const second = (view.contentX + at.x - pad) / zoom; slot = Cut.laid.filter(one => one.at + one.lasts / 2 < second).length }
    readonly property int place: slot

    function about(where) {
        Ui.menu(null, { choices: () => [["cut", qsTr("Разрезать здесь"), () => Cut.split()], ["twins", qsTr("Повторить"), () => Cut.copy()], ["front", qsTr("Выше"), () => Cut.raise(1)], ["under", qsTr("Ниже"), () => Cut.raise(-1)], ["trash", qsTr("Убрать слой"), () => Cut.remove()]] }, where)
    }
    // ---- Tools
    Item {
        id: tools
        x: 14; width: parent.width - 28; height: 50
        readonly property bool tight: width < 1180          // the words would run into the clock in the middle
        function beat(from) { Cut.project.music ? Ui.menu(null, { choices: () => [[1, qsTr("Каждый удар")], [2, qsTr("Каждые два удара")], [4, qsTr("Каждый такт")], [8, qsTr("Каждые два такта")]].map(one => ["bolt", one[1], () => Cut.dance(one[0])]) }, from.mapToItem(null, 0, -180)) : Music.said(qsTr("Добавьте музыку, и склейки встанут под её удары")) }
        Row {
            anchors.verticalCenter: parent.verticalCenter; spacing: 2
            Press { name: "cut"; tip: qsTr("Разрезать (S)"); onClicked: Cut.split() }
            Press { name: "twins"; tip: qsTr("Повторить (Ctrl+D)"); enabled: Cut.picked.length > 0 || !!Cut.sound || !!Cut.leaf; opacity: enabled || Ui.covered ? 1 : 0.4; onClicked: Cut.copy() }
            Press { name: "freeze"; tip: qsTr("Стоп-кадр"); enabled: Cut.project.clips.length > 0; opacity: enabled || Ui.covered ? 1 : 0.4; onClicked: Cut.freeze() }
            Press { name: "trash"; tip: qsTr("Убрать (Delete)"); enabled: Cut.picked.length > 0 || !!Cut.sound || !!Cut.leaf || Cut.pickedMusic; opacity: enabled || Ui.covered ? 1 : 0.4; onClicked: Cut.remove() }
            Item { width: 10; height: 1 }
            Pill { id: dance; visible: !tools.tight; implicitHeight: 34; name: "bolt"; label: Cut.project.music && Cut.pace ? qsTr("В ритм · ") + Cut.pace : qsTr("В ритм"); onClicked: tools.beat(dance) }
            Press { id: dance_; visible: tools.tight; name: "bolt"; tip: qsTr("В ритм"); onClicked: tools.beat(dance_) }
            Item { visible: !tools.tight; width: 6; height: 1 }
            Pill { visible: !tools.tight; implicitHeight: 34; name: "ear"; label: qsTr("Убрать паузы"); enabled: !!Cut.clip; onClicked: Cut.hush() }
            Press { visible: tools.tight; name: "ear"; tip: qsTr("Убрать паузы"); enabled: !!Cut.clip; opacity: enabled || Ui.covered ? 1 : 0.4; onClicked: Cut.hush() }
        }
        Row {
            anchors.centerIn: parent; spacing: 6
            Text { anchors.verticalCenter: parent.verticalCenter; width: 62; horizontalAlignment: Text.AlignRight; text: Sums.clock(Cut.head, true); color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; font.features: { "tnum": 1 } }
            Press { anchors.verticalCenter: parent.verticalCenter; name: "back"; ink: "ink"; tip: qsTr("К прошлой склейке (↑)"); onClicked: Cut.leap(-1) }
            Item { width: 42; height: 42; scale: tap.pressed ? 0.88 : hand.hovered ? 1.06 : 1; Behavior on scale { SpringAnimation { spring: 5; damping: 0.32 } }
                Accessible.role: Accessible.Button; Accessible.name: Cut.playing ? qsTr("Пауза") : qsTr("Смотреть")
                Gem { anchors.fill: parent; main: true; radius: height / 2; hand: hand; press: tap }
                Icon { anchors.centerIn: parent; name: Cut.playing ? "pause" : "play"; ink: "on"; side: 22 }
                HoverHandler { id: hand; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: tap; onTapped: Cut.toggle() } }
            Press { anchors.verticalCenter: parent.verticalCenter; name: "next"; ink: "ink"; tip: qsTr("К следующей склейке (↓)"); onClicked: Cut.leap(1) }
            Text { anchors.verticalCenter: parent.verticalCenter; width: 62; text: Cut.playing && Cut.pace_ !== 1 ? Cut.pace_ + "×" : Sums.clock(Cut.lasts, true); color: Cut.pace_ !== 1 ? Ui.red : Ui.soft; font.pixelSize: 14; font.features: { "tnum": 1 } }
        }
        Row {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 4
            Press { anchors.verticalCenter: parent.verticalCenter; name: "photo"; tip: qsTr("Сохранить кадр"); onClicked: Cut.picture() }
            Press { anchors.verticalCenter: parent.verticalCenter; name: "grow"; tip: qsTr("На весь экран"); onClicked: Cut.full = true }
            Item { width: 8; height: 1 }
            Slide { anchors.verticalCenter: parent.verticalCenter; width: 110; knob: 4.5; readonly property real low: Math.log(Math.max(0.01, root.least)); readonly property real high: Math.log(root.most)
                value: (Math.log(Math.max(0.01, root.zoom)) - low) / (high - low); onDragChanged: if (held) root.closer(Math.exp(low + drag * (high - low)) / root.zoom, view.width / 2); onWheel: by => root.closer(by > 0 ? 1.2 : 1 / 1.2, view.width / 2) }
            Press { anchors.verticalCenter: parent.verticalCenter; name: "shrink"; tip: qsTr("Весь проект (0)"); onClicked: root.fit() }
        }
    }

    // ---- The line itself
    Flickable {
        id: view
        x: 0; y: 50; width: parent.width; height: parent.height - 58; clip: true; interactive: false; boundsBehavior: Flickable.StopAtBounds
        contentWidth: Math.max(width, root.pad * 2 + Math.max(Cut.lasts, ...Cut.project.sounds.map(one => one.at + Sums.soundLength(one))) * root.zoom + width * 0.4); contentHeight: Math.max(height, sheet.y + sheet.height)
        ScrollBar.horizontal: ScrollBar { policy: size < 1 ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff; minimumSize: 0.05; contentItem: Rectangle { implicitHeight: 6; radius: 3; color: parent.pressed ? Ui.red : Ui.wash(0.3) } }
        ScrollBar.vertical: ScrollBar { policy: size < 1 ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff; minimumSize: 0.1; contentItem: Rectangle { implicitWidth: 6; radius: 3; color: parent.pressed ? Ui.red : Ui.wash(0.3) } }
        WheelHandler { acceptedModifiers: Qt.ControlModifier; onWheel: event => root.closer(Math.pow(1.0016, event.angleDelta.y), event.x) }
        WheelHandler { acceptedModifiers: Qt.NoModifier; onWheel: event => { const by = event.angleDelta.x || event.angleDelta.y; view.contentX = root.hold(view.contentX - by) } }
        WheelHandler { acceptedModifiers: Qt.ShiftModifier; onWheel: event => view.contentY = Math.max(0, Math.min(view.contentHeight - view.height, view.contentY - (event.angleDelta.y || event.angleDelta.x))) }
        MouseArea { width: view.contentWidth; height: view.contentHeight; onPressed: Cut.none(); onClicked: mouse => { Cut.rest(); Cut.seek((mouse.x - root.pad) / root.zoom) } }
        // The ruler
        Item {
            id: ruler
            width: view.contentWidth; height: 24; z: 30; y: view.contentY
            readonly property real step: Sums.tick(root.zoom)
            readonly property int count: Math.ceil(view.width / (step * root.zoom)) + 3
            readonly property int first: Math.max(0, Math.floor((view.contentX - root.pad) / root.zoom / step))
            Repeater {
                model: ruler.count
                Item {
                    required property int index
                    readonly property real second: Sums.slot(index, ruler.first, ruler.count) * ruler.step
                    x: root.pad + second * root.zoom; height: 24
                    Rectangle { width: 1; height: 8; y: 14; color: Ui.wash(0.35) }
                    Text { x: 5; y: 5; text: Sums.clock(parent.second, ruler.step < 1); color: Ui.soft; font.pixelSize: 12 }
                }
            }
            MouseArea { anchors.fill: parent; hoverEnabled: true; preventStealing: true
                function go(x) { Cut.seek(Sums.snap((x - root.pad) / root.zoom, Cut.laid.map(one => one.at), 5 / root.zoom).at) }
                onPressed: mouse => { Cut.rest(); root.scrubbing = true; go(mouse.x) }
                onPositionChanged: mouse => { if (pressed) go(mouse.x) }
                onReleased: root.scrubbing = false
                onCanceled: root.scrubbing = false }
        }
        Item {
            id: sheet
            x: root.pad; y: 28 + root.tops; width: view.contentWidth - root.pad; height: root.films + 8 + root.lanes * 38 + (root.song ? root.song + 6 : 0)
            transform: Translate { x: root.shove }
            Repeater { model: Cut.rows; CutClip { line: root; height: root.films } }
            // Where the carried clip will stand.
            Rectangle {
                readonly property var list: root.carry ? Cut.laid : root.others
                visible: root.place >= 0; z: 25; width: 4; radius: 2; height: root.films + 12; y: -6; color: Ui.high
                x: { const next = list[root.place], last = list[root.place - 1]; return (next ? next.at : last ? last.at + last.lasts : 0) * root.zoom - 3 }
                Behavior on x { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
            }
            // ---- Words, photos and videos over the clips. The upper row lies over the lower one.
            Repeater {
                model: Cut.leaves
                Item {
                    id: bar
                    required property string one
                    readonly property var leaf: Cut.boards.get(one) ?? null
                    readonly property bool on: Cut.pickedLayer === one
                    readonly property bool still: !leaf || leaf.kind !== "video"
                    visible: !!leaf; x: leaf ? leaf.at * root.zoom : 0; width: leaf ? Math.max(6, leaf.lasts * root.zoom) : 0; height: root.rung - 4; y: -4 - root.rung * ((Cut.pile.of.get(one) ?? 0) + 1); z: on ? 3 : 1
                    Behavior on y { enabled: !Cut.moving; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Rectangle { anchors.fill: parent; radius: 9; color: bar.leaf?.kind === "text" ? Ui.glow(bar.on ? 0.4 : 0.26) : Qt.alpha(Ui.deep, 0.62); border.width: bar.on ? 2 : 1; border.color: bar.on ? Ui.red : bar.leaf?.kind === "text" ? Ui.glow(0.55) : Ui.wash(0.24) }
                    Row { x: 8 + Math.max(0, Math.min(root.near + 40 - bar.x, bar.width - 40)); height: parent.height; spacing: 6; visible: bar.width > 26
                        Icon { anchors.verticalCenter: parent.verticalCenter; side: 15; name: bar.leaf?.kind === "text" ? "text" : bar.leaf?.kind === "photo" ? "photo" : "film"; ink: "ink" }
                        Text { anchors.verticalCenter: parent.verticalCenter; width: Math.max(0, Math.min(implicitWidth, bar.width - 42)); elide: Text.ElideRight; text: bar.leaf ? Cut.called(bar.leaf) : ""; color: Ui.ink; font.pixelSize: 12; textFormat: Text.PlainText; maximumLineCount: 1 } }
                    // The points everything sticks to: the joints, the head, the beats and the other layers.
                    function points() { const out = [0, Cut.lasts, Cut.head]; for (const spot of Cut.laid) out.push(spot.at); for (const other of Cut.project.layers) if (other.id !== one) out.push(other.at, other.at + other.lasts); return out.concat(root.marks()) }
                    MouseArea { anchors.fill: parent; preventStealing: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; property real from; property real at; property var near: []; property bool moved: false
                        onPressed: mouse => { Cut.pickLayer(bar.one); from = mapToItem(null, mouse.x, 0).x; at = bar.leaf.at; near = bar.points(); moved = false; if (mouse.button === Qt.RightButton) root.about(mapToItem(null, mouse.x, mouse.y - 200)) }
                        onPositionChanged: mouse => { if (!(pressedButtons & Qt.LeftButton)) return; const by = mapToItem(null, mouse.x, 0).x - from; if (!moved && Math.abs(by) < 4) return; moved = true; Cut.begin()
                            const span = bar.leaf.lasts, goal = at + by / root.zoom, a = Sums.snap(goal, near, 7 / root.zoom), b = Sums.snap(goal + span, near, 7 / root.zoom)
                            Cut.tuneLayer({ at: Math.max(0, a.hit ? a.at : b.hit ? b.at - span : goal) }, true) }
                        onReleased: { if (moved) Cut.end(); else if (bar.leaf && (Cut.head < bar.leaf.at || Cut.head > bar.leaf.at + bar.leaf.lasts)) { Cut.rest(); Cut.seek(bar.leaf.at + bar.leaf.lasts * 0.5) } }
                        onCanceled: if (moved) Cut.end() }
                    component End: MouseArea { property bool head: true; property real from; property var was; property var near: []; x: head ? 0 : bar.width - width; width: Math.min(10, bar.width / 3); height: parent.height; cursorShape: Qt.SizeHorCursor; preventStealing: true
                        onPressed: mouse => { Cut.pickLayer(bar.one); from = mapToItem(null, mouse.x, 0).x; was = bar.leaf; near = bar.points(); Cut.begin() }
                        onPositionChanged: mouse => {
                            if (!pressed || !was) return
                            const by = (mapToItem(null, mouse.x, 0).x - from) / root.zoom, end = was.at + was.lasts, whole = bar.still ? 1e6 : Cut.infos[was.key]?.duration ?? was.start + was.lasts
                            if (head) { let at = Sums.snap(was.at + by, near, 7 / root.zoom).at; at = Math.max(0, bar.still ? 0 : was.at - was.start, Math.min(end - 0.2, at)); Cut.tuneLayer({ at: at, lasts: end - at, start: bar.still ? 0 : was.start + at - was.at }, true) }
                            else Cut.tuneLayer({ lasts: Math.max(0.2, Math.min(whole - was.start, Sums.snap(end + by, near, 7 / root.zoom).at - was.at)) }, true)
                        }
                        onReleased: Cut.end()
                        onCanceled: Cut.end() }
                    End { head: true }
                    End { head: false }
                }
            }
            // ---- Sounds of their own
            Repeater {
                model: Cut.tones
                Item {
                    id: tone
                    required property string one
                    readonly property var sound: Cut.pieces.get(one) ?? null
                    readonly property var wave: Cut.waves[sound?.key] ?? null
                    readonly property bool on: Cut.pickedSound === one
                    visible: !!sound; x: sound ? sound.at * root.zoom : 0; width: sound ? Math.max(4, Sums.soundLength(sound) * root.zoom) : 0; height: 34; y: root.films + 8 + (Cut.layers.of.get(one) ?? 0) * 38
                    Component.onCompleted: if (sound) Cut.hear(sound.key)
                    Rectangle { anchors.fill: parent; radius: 10; color: Qt.alpha(Ui.deep, 0.55); border.width: tone.on ? 2 : 1; border.color: tone.on ? Ui.red : Ui.wash(0.2) }
                    CutWave { anchors.fill: parent; near: root.near; far: root.far; zoom: root.zoom; sound: tone.wave; from: tone.sound?.start ?? 0; rate: tone.sound?.speed ?? 1; gain: tone.sound?.volume ?? 1; rise: tone.sound?.fadeIn ?? false; fall: tone.sound?.fadeOut ?? false; low: tone.x; ink: Qt.alpha(Ui.ink, 0.5) }
                    Text { x: 9 + Math.max(0, root.near + 40 - tone.x); width: Math.max(0, Math.min(implicitWidth, tone.width - 18)); elide: Text.ElideRight; y: 3; text: tone.sound ? Cut.name(tone.sound.key) : ""; color: Ui.ink; font.pixelSize: 12; textFormat: Text.PlainText }
                    MouseArea { anchors.fill: parent; preventStealing: true; property real from; property real at
                        onPressed: mouse => { Cut.pickSound(tone.one); from = mapToItem(null, mouse.x, 0).x; at = tone.sound.at }
                        onPositionChanged: mouse => { const by = mapToItem(null, mouse.x, 0).x - from; if (!Cut.moving && Math.abs(by) < 4) return; Cut.begin()
                            const lasts = Sums.soundLength(tone.sound), points = Cut.laid.map(one => one.at).concat([0, Cut.lasts, Cut.head], root.marks()), goal = at + by / root.zoom, a = Sums.snap(goal, points, 7 / root.zoom), b = Sums.snap(goal + lasts, points, 7 / root.zoom)
                            Cut.tune({ at: Math.max(0, a.hit ? a.at : b.hit ? b.at - lasts : goal) }, true) }
                        onReleased: Cut.end()
                        onCanceled: Cut.end() }
                    component Tip: MouseArea { property bool head: true; property real from; property real second; property real at; x: head ? 0 : tone.width - width; width: Math.min(10, tone.width / 3); height: parent.height; cursorShape: Qt.SizeHorCursor; preventStealing: true
                        onPressed: mouse => { Cut.pickSound(tone.one); from = mapToItem(null, mouse.x, 0).x; second = head ? tone.sound.start : tone.sound.end; at = tone.sound.at; Cut.begin() }
                        onPositionChanged: mouse => { if (!pressed) return; const s = tone.sound, by = (mapToItem(null, mouse.x, 0).x - from) / root.zoom * s.speed, lasts = Cut.infos[s.key]?.duration ?? Cut.item(s.key)?.duration ?? s.end, part = Sums.trimmed(s, head ? "start" : "end", head ? Math.max(second + by, second - at * s.speed) : second + by, lasts); if (head) part.at = Math.max(0, at + (part.start - second) / s.speed); Cut.tune(part, true) }
                        onReleased: Cut.end()
                        onCanceled: Cut.end() }
                    Tip { head: true }
                    Tip { head: false }
                }
            }
            // ---- The music: under everything, with its beats
            Item {
                id: tune
                visible: !!Cut.project.music; y: root.films + 8 + root.lanes * 38; width: Cut.lasts * root.zoom; height: root.song
                readonly property var wave: Cut.waves[Cut.project.music?.key] ?? null
                Rectangle { anchors.fill: parent; radius: 10; color: Ui.glow(0.16); border.width: Cut.pickedMusic ? 2 : 1; border.color: Cut.pickedMusic ? Ui.red : Ui.glow(0.4) }
                CutWave { anchors.fill: parent; near: root.near; far: root.far; zoom: root.zoom; sound: tune.wave; from: Cut.project.music?.start ?? 0; gain: Cut.project.music?.volume ?? 1; low: 0; ink: Ui.red }
                Repeater {
                    id: ticks
                    // From afar only every bar is marked.
                    readonly property int every: Cut.pace > 0 ? [1, 2, 4, 8, 16, 32].find(n => n * 60 / Cut.pace * root.zoom >= 9) ?? 64 : 1
                    readonly property int first: { const from = root.near / root.zoom, all = Cut.beats; let a = 0, b = all.length; while (a < b) { const m = (a + b) >> 1; if (all[m] < from) a = m + 1; else b = m } return Math.floor(a / every) }
                    model: Cut.beats.length ? 170 : 0
                    Rectangle { required property int index; readonly property int n: Sums.slot(index, ticks.first, 170) * ticks.every; readonly property real at: Cut.beats[n] ?? -1; visible: at >= 0 && at < Cut.lasts; x: at * root.zoom - 0.5; width: n % 4 ? 1 : 2; height: n % 4 ? 8 : 14; color: n % 4 ? Ui.wash(0.5) : Ui.high }
                }
                Text { x: 10 + Math.max(0, root.near + 40); anchors.bottom: parent.bottom; anchors.bottomMargin: 4; width: Math.max(0, Math.min(implicitWidth, tune.width - 20)); elide: Text.ElideRight; text: Cut.project.music ? Cut.name(Cut.project.music.key) + (tune.wave ? "" : qsTr(" · слушаю…")) : ""; color: Ui.ink; font.pixelSize: 12; textFormat: Text.PlainText }
                // The song slides under the film: another place of it plays from the beginning.
                MouseArea { anchors.fill: parent; preventStealing: true; cursorShape: Cut.pickedMusic ? Qt.OpenHandCursor : Qt.ArrowCursor; property real from; property real start
                    onPressed: mouse => { Cut.pickMusic(); from = mapToItem(null, mouse.x, 0).x; start = Cut.project.music.start }
                    onPositionChanged: mouse => { const by = mapToItem(null, mouse.x, 0).x - from; if (!Cut.moving && Math.abs(by) < 4) return; Cut.setMusicPart({ start: Math.max(0, Math.min((Cut.item(Cut.project.music.key)?.duration || 1e6) - 1, start - by / root.zoom)) }, true) }
                    onReleased: Cut.end()
                    onCanceled: Cut.end() }
            }
        }
        // The head
        Item { x: root.pad + Cut.head * root.zoom; z: 40; height: view.contentHeight; visible: Cut.lasts > 0
            Rectangle { x: -1; width: 2; height: parent.height; color: Ui.light ? Ui.red : "#ffffff" }
            Rectangle { x: -6; y: view.contentY; width: 12; height: 14; radius: 6; color: Ui.light ? Ui.red : "#ffffff" } }
    }
    Text { visible: !Cut.project.clips.length; anchors.centerIn: view; text: qsTr("Сюда встанут клипы"); color: Ui.soft; font.pixelSize: 14 }
}

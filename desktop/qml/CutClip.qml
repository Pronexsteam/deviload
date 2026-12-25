import QtQuick
import "cut.mjs" as Sums
// One clip on the line: its film as small pictures, its sound under them, edges to pull.
Item {
    id: root
    required property string one
    required property var line
    readonly property var spot: Cut.spots.get(one) ?? null
    readonly property var clip: spot?.clip ?? null
    readonly property var info: Cut.infos[clip?.key] ?? null
    readonly property var wave: Cut.waves[clip?.key] ?? null
    readonly property bool on: Cut.picked.includes(one)
    readonly property real speed: clip?.look.speed ?? 1
    /// Its file is not where it was.
    readonly property bool still: !!clip && (clip.photo === true || clip.hold !== undefined)       // no sound in it, and one picture from end to end
    readonly property bool lost: !!clip && Cut.ready && !Cut.address(clip.key)
    property bool carried: false
    property real shift: 0
    visible: !!spot
    x: spot ? spot.at * line.zoom : 0; width: spot ? Math.max(3, spot.lasts * line.zoom - 2) : 0
    z: carried ? 20 : on ? 5 : 1
    // After a cut or a new place the clips glide; under a pull or a zoom they follow at once.
    Behavior on x { enabled: root.line.glides; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
    transform: Translate { x: root.shift; y: root.carried ? -8 : 0; Behavior on y { NumberAnimation { duration: 160 } } }
    opacity: carried ? 0.85 : 1
    Component.onCompleted: if (clip && !still) Cut.hear(clip.key)

    readonly property real heard: still ? 0 : Math.min(26, height * 0.3)
    readonly property real tall: height - heard
    readonly property real shape: info ? (info.width / info.height) : 16 / 9
    readonly property real step: Sums.stride(Math.max(24, tall * shape), speed / line.zoom)
    readonly property real cell: step / speed * line.zoom
    // Only what is in sight is drawn; the places go round as the line scrolls.
    readonly property real from: Math.max(0, line.near - x)
    readonly property real till: Math.min(width, line.far - x)
    readonly property int first: clip ? Math.floor((clip.start + from / line.zoom * speed) / step) : 0
    readonly property int places: till > from ? Math.min(40, Math.ceil((line.far - line.near) / cell) + 2) : 0
    Item {
        id: body
        anchors.fill: parent; clip: true
        Rectangle { anchors.fill: parent; radius: 10; color: Ui.light ? "#d8d0cc" : "#1d161a" }
        Repeater {
            model: root.places
            Image {
                required property int index
                readonly property int n: Sums.slot(index, root.first, root.places)
                readonly property real second: n * root.step
                visible: !!root.clip && second < root.clip.end
                x: root.clip ? (second - root.clip.start) / root.speed * root.line.zoom : 0; width: Math.ceil(root.cell); height: root.tall
                source: !visible || !root.clip ? "" : root.clip.photo ? Cut.address(root.clip.key) : root.clip.hold !== undefined ? Cut.shot(root.clip.key, Math.round(root.clip.hold * 100) / 100, false) : Cut.shot(root.clip.key, Math.max(0, Math.min(second, (root.info?.duration ?? 1e9) - 0.1)), root.step >= 6)
                sourceSize.height: root.clip?.photo ? 160 : 0; autoTransform: true
                fillMode: Image.PreserveAspectCrop; asynchronous: true; retainWhileLoading: true
            }
        }
        Rectangle { y: root.tall; width: parent.width; height: root.heard; color: Ui.light ? "#f0ece9" : "#101011" }
        CutWave { y: root.tall; width: parent.width; height: root.heard; ink: Ui.light ? "#a89c96" : "#8f898c"; low: root.x; near: root.line.near; far: root.line.far; zoom: root.line.zoom; sound: root.wave; from: root.clip?.start ?? 0; rate: root.speed; gain: root.clip?.look.volume ?? 0; rise: root.clip?.look.fadeIn ?? false; fall: root.clip?.look.fadeOut ?? false }
        Icon { visible: root.clip?.look.volume === 0 && root.width > 40; x: 6 + root.from; y: root.tall + (root.heard - side) / 2; name: "silent"; side: 13; ink: "soft" }
        // Both clips are seen here at once.
        Rectangle { visible: (root.spot?.over ?? 0) > 0; width: (root.spot?.over ?? 0) * root.line.zoom; height: parent.height; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Ui.glow(0.75) } GradientStop { position: 1; color: Ui.glow(0) } } }
        Rectangle { visible: root.width > 74 && !root.lost; x: 8 + root.from; y: 7; width: name.width + 14; height: 19; radius: 6; color: "#99000000"
            Text { id: name; x: 7; anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, Math.max(0, root.till - root.from - 40)); elide: Text.ElideRight; color: "white"; font.pixelSize: 12; textFormat: Text.PlainText
                text: root.clip ? (root.speed !== 1 ? root.speed + "×  " : "") + (root.clip.hold !== undefined ? qsTr("Стоп-кадр") : Cut.name(root.clip.key)) : "" } }
        Rectangle { visible: root.lost; anchors.fill: parent; color: "#b0301010"; Text { anchors.centerIn: parent; visible: root.width > 150; text: qsTr("Файла нет на месте"); color: "white"; font.pixelSize: 12 } Icon { anchors.centerIn: parent; visible: root.width <= 150 && root.width > 40; name: "hide"; side: 16; ink: "white" } }
    }
    Rectangle { anchors.fill: parent; radius: 10; color: "transparent"; border.width: root.on ? 2.5 : 1; border.color: root.on ? Ui.red : over.hovered ? Ui.edge : Ui.wash(0.14); Behavior on border.color { ColorAnimation { duration: 120 } } }
    HoverHandler { id: over }

    MouseArea {
        id: grab
        anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton; preventStealing: true; hoverEnabled: false
        property real from
        onPressed: mouse => { from = mouse.x; if (mouse.button === Qt.RightButton) { if (!root.on) Cut.pick(root.one); root.line.ask(root.mapToItem(null, mouse.x, mouse.y)) } }
        onPositionChanged: mouse => {
            if (!(pressedButtons & Qt.LeftButton)) return
            const by = mouse.x + root.shift - from
            if (!root.carried && Math.abs(by) > 7) { if (!root.on) Cut.pick(root.one); root.carried = true }
            if (root.carried) { root.shift = by; root.line.aim(root.x + from + by) }
        }
        onReleased: mouse => {
            if (root.carried) { root.line.drop(); root.carried = false; root.shift = 0; return }
            if (mouse.button !== Qt.LeftButton) return
            Cut.pick(root.one, mouse.modifiers & Qt.ControlModifier, mouse.modifiers & Qt.ShiftModifier)
            if (!(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) { Cut.rest(); Cut.seek((root.x + mouse.x) / root.line.zoom) }
        }
        onCanceled: { root.carried = false; root.shift = 0; root.line.lift() }
        onDoubleClicked: { Cut.tab = 0; Cut.seek(root.spot.at) }
    }
    component Edge: MouseArea {
        id: edge
        property bool head: true
        property real from: 0
        property real second: 0
        x: head ? 0 : root.width - width; width: Math.min(11, root.width / 3); height: root.height; cursorShape: Qt.SizeHorCursor; hoverEnabled: true; preventStealing: true
        onPressed: mouse => { Cut.rest(); Cut.pick(root.one); from = mapToItem(null, mouse.x, 0).x; second = head ? root.clip.start : root.clip.end; Cut.begin() }
        onPositionChanged: mouse => { if (pressed) root.line.pull(root.one, head ? "start" : "end", second, (mapToItem(null, mouse.x, 0).x - from) / root.line.zoom * root.speed) }
        onReleased: { root.line.let_(); Cut.end() }
        onCanceled: { root.line.let_(); Cut.end() }
        Rectangle { anchors.centerIn: parent; width: 4; height: Math.min(30, parent.height * 0.5); radius: 2; color: edge.containsMouse || edge.pressed ? "white" : "#c0ffffff"; opacity: root.width > 26 && (over.hovered || root.on || edge.pressed) ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 130 } } }
    }
    Edge { head: true }
    Edge { head: false }
    // How this clip comes in.
    Rectangle {
        readonly property bool set: root.clip?.look.transition !== "none"
        visible: (root.spot?.n ?? 0) > 0 && root.width > 44 && (set || over.hovered || joint.containsMouse); x: 13; y: root.tall - height - 6; width: 24; height: 24; radius: 12; color: set ? Ui.key : "#a0000000"; border.color: "#80ffffff"
        Icon { anchors.centerIn: parent; name: "blend"; side: 14; ink: parent.set ? "on" : "white" }
        MouseArea { id: joint; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { Cut.pick(root.one); Cut.tab = 3 } }
    }
}

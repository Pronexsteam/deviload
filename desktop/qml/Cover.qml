import QtQuick
// A cover drawn by cover.frag: rounded, or a planet. It reaches two pixels past its place for the soft edge.
Item {
    id: root
    property url picture
    property var others: []         // pictures to try when that one is gone
    property int tried: 0
    onPictureChanged: tried = 0
    property Image texture: own
    property real radius: 12
    property real ball: 0
    property real lit: 0
    property real rim: 1
    property bool mirror: false
    property bool shallow: false   // the reflection is short
    property point lean: Qt.point(0, 0)
    property color accent: Ui.theme.ring ?? Ui.red
    property var film: null         // a moving picture over the still one, and how much of it is seen
    property real alive: 0
    property bool disc: false       // a record's label: flat, with a hole, turned by "spin"
    property real spin: 0
    readonly property bool ready: texture.status === Image.Ready
    // The picture is read as large as it is shown and no larger: every dot of it is seen, and none is kept in vain. Who changes a
    // cover's size himself says in "dots" how large it will be; otherwise it is read again only when it has outgrown what it has.
    property int dots: 0
    property bool deep: ball > 0        // it is seen at a slant or swells, so it keeps smaller copies of itself
    property size read: Qt.size(0, 0)
    function measure() {
        // The middle of a planet is nearer to the eye: there the picture is a quarter larger.
        const k = Music.density * (ball > 0 ? 1.25 : 1), w = Math.ceil(width * k), h = Math.ceil(height * k), more = read.width ? 1.3 : 1
        if (mirror || w < 1 || h < 1 || w <= read.width * 1.04 && h <= read.height * 1.04 && w > read.width * 0.4) return
        read = Qt.size(w * more, h * more)
    }
    onWidthChanged: if (!dots) Qt.callLater(measure)
    onHeightChanged: if (!dots) Qt.callLater(measure)
    // Stills of a video: the large one first where it is worth it. The old kinds are 4:3 with black bars above and below, which are cut away.
    readonly property bool still: /ytimg\.com\/vi/.test(picture)
    readonly property bool large: still && Math.max(dots, read.height) > 200 && /\/(mq|hq|sd)?default\.jpg$/.test(picture)
    readonly property var line: large ? [String(picture).replace(/[a-z]*default\.jpg$/, "hq720.jpg"), picture].concat(others) : [picture].concat(others)
    readonly property real bars: still && texture.implicitWidth < texture.implicitHeight * 1.4 && texture.implicitWidth > texture.implicitHeight * 1.27 ? 0.75 : 1
    // The new picture comes in over the old one, so a change of song never blinks.
    Image {
        id: own
        source: root.dots || root.read.width ? root.line[Math.min(root.tried, root.line.length - 1)] ?? "" : ""
        sourceSize: root.dots ? Qt.size(root.dots, root.dots) : root.read; fillMode: Image.PreserveAspectCrop
        onStatusChanged: if (status === Image.Error && root.tried < root.line.length - 1) Qt.callLater(() => { if (own.status === Image.Error && root.tried < root.line.length - 1) root.tried++ })
        visible: false; mipmap: root.deep; asynchronous: true; retainWhileLoading: true
    }
    // Until it is there its place has a tone of its own, always the same for the same picture, and the letter of who it belongs to.
    // The picture then comes in over it; one that was at hand is simply there.
    property string name: ""
    readonly property bool bare: !ready && !mirror
    readonly property color tone: !bare ? "black" : String(picture) ? Ui.tones[Array.from(String(picture).slice(-60)).reduce((sum, sign) => (sum * 31 + sign.charCodeAt(0)) % 9973, 7) % Ui.tones.length] : Ui.tones[0]
    property real seen: ready ? 1 : 0
    property bool late: false
    Component.onCompleted: { if (!dots) measure(); late = bare }
    Behavior on seen { enabled: root.late && root.ready; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Loader { anchors.centerIn: parent; active: root.bare && (root.name !== "" || own.status !== Image.Loading); sourceComponent: root.name ? letter : sign }
    Component { id: letter; Text { text: root.name.trim().charAt(0).toUpperCase(); color: Ui.ink; opacity: 0.55; font.pixelSize: Math.min(64, root.height * 0.40); font.weight: Font.DemiBold; textFormat: Text.PlainText } }
    Component { id: sign; Icon { name: "note"; ink: "soft"; side: Math.min(40, root.width * 0.4); opacity: 0.5 } }
    ShaderEffect {
        x: -2; y: -2; width: parent.width + 4; height: parent.height + 4
        z: -1; visible: !root.mirror || root.ready
        property real seen: root.mirror ? 1 : root.seen
        property color tone: root.tone
        property var src: root.texture
        property var film: root.film ?? root.texture
        property real alive: root.film ? root.alive : 0
        property real radius: root.radius
        property real ball: root.disc ? 1 : root.ball
        property real lit: root.lit
        property real mirror: root.mirror ? root.shallow ? 2 : 1 : 0
        property real rim: root.rim
        property size box: Qt.size(width, height)
        property size art: Qt.size(root.texture.implicitWidth, root.texture.implicitHeight * root.bars)
        property real bars: root.bars
        property point lean: root.lean
        property color accent: root.accent
        property color glow: root.ball > 0 ? Ui.a : "black"       // what the night side of a planet is lit by, and how strongly
        property real shade: Ui.light ? 0.42 : 0.10
        property real disc: root.disc ? 1 : 0
        property real spin: root.spin
        fragmentShader: "/shaders/cover.frag.qsb"
    }
}

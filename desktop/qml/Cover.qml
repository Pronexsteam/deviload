import QtQuick
// A cover drawn by cover.frag: rounded, or a planet. It reaches two pixels past its place for the soft edge.
Item {
    id: root
    property url picture
    property var others: []         // pictures to try when that one is gone
    property int tried: 0
    onPictureChanged: tried = 0
    property Image texture: own
    property real radius: 14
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
    // The new picture comes in over the old one, so a change of song never blinks.
    Image { id: own; source: root.tried ? root.others[root.tried - 1] : root.picture; onStatusChanged: if (status === Image.Error && root.tried < root.others.length) Qt.callLater(() => { if (own.status === Image.Error && root.tried < root.others.length) root.tried++ }); visible: false; mipmap: true; asynchronous: true; retainWhileLoading: true }
    Rectangle { anchors.fill: parent; radius: root.radius; visible: !root.ready && !root.mirror; gradient: Gradient { GradientStop { position: 0; color: Ui.glow(0.30) } GradientStop { position: 1; color: Ui.glow(0.10) } }
        Icon { anchors.centerIn: parent; name: "note"; ink: "soft"; side: Math.min(40, root.width * 0.4); opacity: 0.5 } }
    ShaderEffect {
        x: -2; y: -2; width: parent.width + 4; height: parent.height + 4
        visible: root.ready
        property var src: root.texture
        property var film: root.film ?? root.texture
        property real alive: root.film ? root.alive : 0
        property real radius: root.radius
        property real ball: root.ball
        property real lit: root.lit
        property real mirror: root.mirror ? root.shallow ? 2 : 1 : 0
        property real rim: root.rim
        property size box: Qt.size(width, height)
        property size art: Qt.size(root.texture.implicitWidth, root.texture.implicitHeight)
        property point lean: root.lean
        property color accent: root.accent
        property real disc: root.disc ? 1 : 0
        property real spin: root.spin
        fragmentShader: "/shaders/cover.frag.qsb"
    }
}

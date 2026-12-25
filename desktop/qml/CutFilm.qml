import QtQuick
import DevilMusic.Drawn
import "cut.mjs" as Sums
// The whole project at one moment, for saving: "time" is set for every frame, and everything follows from it.
Item {
    id: root
    property var plan: ({})
    property real time: 0
    readonly property var project: plan.project
    readonly property var laid: Sums.layout(project.clips)
    readonly property var beats: plan.beats ?? []
    readonly property real pace: plan.fps
    readonly property int n: Sums.under(laid, time)
    readonly property var spot: laid[n] ?? null
    readonly property bool mixing: n > 0 && spot.over > 0 && time < spot.at + spot.over
    // The clips take turns: an even one in the first place, an odd one in the second. The next is opened while this one goes on.
    component Seat: Item {
        id: seat
        property int number: -1
        readonly property var clip: root.project.clips[number] ?? null
        readonly property var spot: root.laid[number] ?? null
        readonly property var about: clip ? root.plan.films[clip.id] ?? null : null
        readonly property alias paper: shot.paper
        readonly property bool photo: !!clip && clip.photo === true
        anchors.fill: parent
        FilmReel { id: reel; visible: false; name: seat.about ? seat.clip.id : ""
            // The next film only gets ready; its frames are asked for when its time comes.
            frame: !seat.about || root.time < seat.spot.at - 1e-6 ? -1 : seat.clip.hold !== undefined ? 0 : Math.max(0, Math.round((root.time - seat.about.from) * root.pace)) }
        Image { id: picture; visible: false; source: seat.photo ? root.plan.photos[seat.clip.id] ?? "" : ""; asynchronous: false; autoTransform: true; mipmap: true; fillMode: Image.PreserveAspectFit; sourceSize: Qt.size(4096, 4096) }
        ShaderEffect { id: small; width: 64; height: 64; property var source: seat.photo ? picture : reel }
        ShaderEffectSource { id: tiny; sourceItem: small; hideSource: true; visible: false; textureSize: Qt.size(64, 64); smooth: true }
        CutShot { id: shot; anchors.fill: parent; look: seat.clip?.look ?? Sums.LOOK; film: seat.photo ? picture : reel; tiny: tiny; fit: root.project.fit; time: root.time; inside: seat.spot ? root.time - seat.spot.at : 0; lasts: seat.spot?.lasts ?? 1; beats: root.beats
            shape: seat.photo ? Qt.size(Math.max(1, picture.implicitWidth), Math.max(1, picture.implicitHeight)) : seat.about ? Qt.size(seat.about.width, seat.about.height) : Qt.size(16, 9) }
    }
    // During a mix this clip and the one before it are needed, after it this one and the next.
    readonly property int other: mixing ? n - 1 : n + 1
    Seat { id: even; number: root.n % 2 === 0 ? root.n : root.other }
    Seat { id: odd; number: root.n % 2 === 1 ? root.n : root.other }
    readonly property Seat lead: n % 2 === 0 ? even : odd
    ShaderEffect {
        anchors.fill: parent
        property var from: root.mixing ? (root.lead === even ? odd : even).paper : root.lead.paper
        property var to: root.lead.paper
        property real kind: root.mixing ? Math.max(1, Sums.TRANSITIONS.findIndex(one => one[0] === root.lead.clip.look.transition)) : 1
        property size box: Qt.size(width, height)
        property real part: root.mixing ? Math.max(0, Math.min(1, (root.time - root.spot.at) / root.spot.over)) : 0
        property real radius: 0
        fragmentShader: "/shaders/cutmix.frag.qsb"
    }
    Item {
        id: over
        readonly property real k: Math.min(root.width, root.height) / 1080
        width: root.width / k; height: root.height / k; scale: k; transformOrigin: Item.TopLeft
        Repeater {
            model: root.project.layers
            CutPiece {
                id: one
                required property var modelData
                leaf: modelData; time: root.time; beats: root.beats; sharp: over.k; wait: true
                readonly property var about: root.plan.films[modelData.id] ?? null
                readonly property bool near: root.time > modelData.at - 1 && root.time < modelData.at + modelData.lasts
                photo: modelData.kind === "photo" ? root.plan.photos[modelData.id] ?? "" : ""
                shape: about ? Qt.size(about.width, about.height) : Qt.size(16, 9)
                film: about ? reel : null
                FilmReel { id: reel; visible: false; name: one.about && one.near ? one.modelData.id : ""; frame: one.about && one.here ? Math.max(0, Math.round((root.time - one.about.from) * root.pace)) : -1 }
            }
        }
    }
}

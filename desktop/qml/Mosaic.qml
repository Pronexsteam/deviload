import QtQuick
// The face of a list: one cover, or four of them when the songs come from different places.
Item {
    id: root
    property var pictures: []          // addresses as the catalogue gives them
    property bool round: false
    property real radius: 10
    property string sign               // a small sign in the corner, for the pages that are not albums
    property color ink: Ui.red
    readonly property bool four: pictures.length > 3 && !round
    readonly property bool whole: four && one.status === Image.Ready && two.status === Image.Ready && three.status === Image.Ready && last.status === Image.Ready
    component Part: Image { visible: false; asynchronous: true; sourceSize: Qt.size(root.width / 2 * Music.density, root.width / 2 * Music.density); fillMode: Image.PreserveAspectCrop }
    Part { id: one; source: root.four ? Music.picture(root.pictures[0], root.width) : "" }
    Part { id: two; source: root.four ? Music.picture(root.pictures[1], root.width) : "" }
    Part { id: three; source: root.four ? Music.picture(root.pictures[2], root.width) : "" }
    Part { id: last; source: root.four ? Music.picture(root.pictures[3], root.width) : "" }
    // One cover stands there until all four have come, and stays when one of them never does.
    Cover { visible: !root.whole; anchors.fill: parent; radius: root.round ? width / 2 : root.radius; picture: Music.picture(root.pictures[0] ?? "", root.width * 2); others: root.pictures.slice(1).map(url => Music.picture(url, root.width * 2)) }
    ShaderEffect { visible: root.whole; anchors.fill: parent; property var one: one; property var two: two; property var three: three; property var four: last; property real radius: root.radius; property size box: Qt.size(width, height); fragmentShader: "/shaders/mosaic.frag.qsb" }
    Rectangle { visible: !!root.sign; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 10; width: 40; height: 40; radius: 20; color: "#d9161618"
        Icon { anchors.centerIn: parent; name: root.sign || "note"; side: 20; ink: root.sign === "loved" ? "red" : "white" } }
}

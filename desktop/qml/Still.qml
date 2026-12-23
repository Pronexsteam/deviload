import QtQuick
// A film, a song or a picture as a card of a shelf: its face, how long it is, its name and one line about it.
Item {
    id: root
    property real side: ListView.view?.side ?? 236
    property url picture
    property string title
    property string note
    property string badge             // how long it is, or what kind of file
    property string sign: "film"      // when it has no face
    property bool sound: false        // a song without a cover: it gets a drawn record,
    property string song              // cut from its own sound when its key in DevilFiles is known
    property string deed              // the sign of what a press does, seen under the pointer
    property string aside             // a second thing to do with it, and its name
    property string tip
    property real part: 0             // how far it was watched
    property bool strong: false       // the note is what matters: it is written like the name
    readonly property bool near: over.hovered
    signal chosen()
    signal other()
    signal asked(point at)
    width: side; height: ListView.view?.height ?? art.height + 48
    Accessible.role: Accessible.Button; Accessible.name: title; Accessible.onPressAction: chosen()
    Item {
        id: art
        width: root.side; height: Math.round(width * 9 / 16)
        // A face that is not there yet, or never will be, is a quiet tone with the sign of its kind.
        Loader { active: root.sound && !face.ready; anchors.fill: parent; asynchronous: true; sourceComponent: SongArt { key: root.song; title: root.title; radius: 10 } }
        Rectangle { visible: !face.ready && !root.sound; anchors.fill: parent; radius: 10; color: Ui.wash(0.07); Icon { anchors.centerIn: parent; name: root.sign; ink: "soft"; side: 28; opacity: 0.7 } }
        Cover { id: face; visible: String(root.picture) !== ""; anchors.fill: parent; radius: 10; rim: 0; picture: root.picture }
        Rectangle { anchors.fill: parent; radius: 10; color: "black"; opacity: tap.pressed ? 0.34 : root.near ? 0.2 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 110 } } }
        Loader { anchors.centerIn: parent; active: !!root.deed && (root.near || opacity > 0); opacity: root.near ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 110 } }
            sourceComponent: Rectangle { width: 44; height: 44; radius: 22; color: "#d9161618"; Icon { anchors.centerIn: parent; name: root.deed; ink: "white"; side: 20 } } }
        Rectangle { visible: !!root.badge; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 8; width: word.implicitWidth + 12; height: 21; radius: 6; color: "#b8000000"; Text { id: word; anchors.centerIn: parent; text: root.badge; color: "white"; font.pixelSize: 12; font.weight: Font.Medium; font.features: Ui.digits } }
        Rectangle { visible: root.part > 0; x: 8; anchors.bottom: parent.bottom; anchors.bottomMargin: 5; width: parent.width - 16; height: 3; radius: 1.5; color: "#70ffffff"; Rectangle { width: parent.width * root.part; height: 3; radius: 1.5; color: Ui.red } }
    }
    Column { y: art.height + 9; width: parent.width - (second.active ? 30 : 0); spacing: 3
        Text { width: parent.width; elide: Text.ElideRight; text: root.title; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText }
        Text { width: parent.width; elide: Text.ElideRight; text: root.note; color: root.strong ? Ui.ink : Ui.soft; font.pixelSize: 12; font.features: Ui.digits; textFormat: Text.PlainText } }
    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: point => { if (second.active && second.contains(second.mapFromItem(root, point.position))) return; root.chosen() } }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => root.asked(root.mapToItem(null, point.position)) }
    Loader { id: second; active: !!root.aside; x: parent.width - 30; y: art.height + 6; opacity: root.near ? 1 : 0.55; Behavior on opacity { NumberAnimation { duration: 110 } }
        sourceComponent: Press { name: root.aside; side: 17; pad: 13; tip: root.tip; onClicked: root.other() } }
}

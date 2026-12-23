import QtQuick
import QtQuick.Window
import QtMultimedia
// The film in a small window over all the others. It is moved by any place and grows by its corner or the wheel.
Window {
    id: root
    required property var deck
    title: qsTr("DevilMusic: кино"); color: "black"; visible: true
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    minimumWidth: 256; minimumHeight: 144; width: 480; height: 270
    Component.onCompleted: { const at = Store.get("kinoFloat"); width = at?.width ?? 480; height = width * 9 / 16; x = at?.x ?? Screen.virtualX + Screen.desktopAvailableWidth - width - 32; y = at?.y ?? Screen.virtualY + Screen.desktopAvailableHeight - height - 32
        // A display that is no longer there must not hide it.
        if (x > Screen.virtualX + Screen.desktopAvailableWidth - 80 || x < Screen.virtualX - width + 80 || y < Screen.virtualY - 20 || y > Screen.virtualY + Screen.desktopAvailableHeight - 60) { x = Screen.virtualX + 80; y = Screen.virtualY + 80 }
        deck.elsewhere = screen_ }
    Component.onDestruction: deck.elsewhere = null
    onClosing: Kino.loose = false
    Timer { id: keep; interval: 500; onTriggered: Store.set("kinoFloat", { x: root.x, y: root.y, width: root.width }) }
    onXChanged: keep.restart()
    onYChanged: keep.restart()
    onWidthChanged: keep.restart()
    function grow(by) { const next = Math.max(256, Math.min(1280, width + by)); x -= (next - width) / 2; y -= (next - width) * 9 / 32; width = next; height = Math.round(next * 9 / 16) }
    VideoOutput { id: screen_; anchors.fill: parent; fillMode: VideoOutput.PreserveAspectFit }
    HoverHandler { id: over }
    // It goes with the hand frame by frame. Only Linux may forbid a window to place itself, there the system carries it.
    DragHandler {
        id: carry
        property point from
        target: null; dragThreshold: 4
        onActiveChanged: { if (!active) return; if (Qt.platform.os === "linux") return void root.startSystemMove(); const at = System.cursor(); from = Qt.point(at.x - root.x, at.y - root.y) }
    }
    FrameAnimation { running: carry.active && Qt.platform.os !== "linux"; onTriggered: { const at = System.cursor(); System.place(root, Math.round(at.x - carry.from.x), Math.round(at.y - carry.from.y), root.width, root.height) } }
    TapHandler { onTapped: root.deck.toggle(); onDoubleTapped: { Kino.loose = false; Ui.go_("cinema"); Kino.big = true } }
    WheelHandler { onWheel: event => root.grow(event.angleDelta.y > 0 ? 48 : -48) }
    Shortcut { sequences: ["Space"]; onActivated: root.deck.toggle() }
    Shortcut { sequences: ["Escape"]; onActivated: Kino.loose = false }
    Rectangle {
        anchors.fill: parent; color: "#80000000"; opacity: over.hovered ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 180 } }
        Press { anchors.right: parent.right; anchors.margins: 6; y: 6; name: "close"; ink: "white"; side: 20; onClicked: { Kino.loose = false; root.deck.pause() } }
        Press { x: 6; y: 6; name: "grow"; ink: "white"; side: 20; onClicked: { Kino.loose = false; Ui.go_("cinema"); Kino.big = true } }
        KeysRow { ink: "white";  anchors.centerIn: parent; spacing: 16
            Press { name: root.deck.wanted ? "pause" : "play"; ink: "white"; side: 38; onClicked: root.deck.toggle() }
            Press { visible: !!Kino.upnext; anchors.verticalCenter: parent.verticalCenter; name: "next"; ink: "white"; side: 26; onClicked: Kino.next() } }
        KinoLine { deck: root.deck; slim: true; x: 14; width: parent.width - 28; anchors.bottom: parent.bottom; anchors.bottomMargin: 6 }
        MouseArea { anchors.right: parent.right; anchors.bottom: parent.bottom; width: 18; height: 18; cursorShape: Qt.SizeFDiagCursor; onPressed: root.startSystemResize(Qt.RightEdge | Qt.BottomEdge) }
    }
    Rectangle { visible: !!root.deck.said; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: over.hovered ? 40 : 12; width: words.width + 18; height: words.height + 8; radius: 10; color: "#a0000000"; Text { id: words; anchors.centerIn: parent; width: Math.min(implicitWidth, root.width - 40); wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter; text: root.deck.said; color: "white"; font.pixelSize: Math.max(13, root.height * 0.055); font.weight: Font.DemiBold; textFormat: Text.PlainText } }
}

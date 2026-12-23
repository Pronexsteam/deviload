import QtQuick
import QtQuick.Window
import QtQuick.Effects
// The line being sung, over everything on the desktop. The mouse shows its handles.
Window {
    id: root
    required property var stage
    property int size: Store.get("floatSize") ?? 38
    width: 1000; height: 190; color: "transparent"; title: qsTr("DevilMusic: слова")
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus
    onVisibleChanged: if (visible) { const at = Store.get("float"); x = at?.x ?? Screen.virtualX + (Screen.width - width) / 2; y = at?.y ?? Screen.virtualY + Screen.desktopAvailableHeight - height - 30 }
    onXChanged: keep.restart()
    onYChanged: keep.restart()
    Timer { id: keep; interval: 500; onTriggered: if (root.visible) Store.set("float", { x: root.x, y: root.y }) }
    function grow(by) { size = Math.max(22, Math.min(64, size + by)); Store.set("floatSize", size) }
    // With the player hidden nobody else moves the clock.
    Timer { running: root.visible && !root.stage.awake && !root.stage.tiny; interval: 33; repeat: true; onTriggered: root.stage.step(0.033) }
    Item {
        anchors.fill: parent
        // A trace of a surface, or the mouse would fall through between the letters.
        Rectangle { anchors.fill: parent; radius: 26; color: over.hovered ? "#b0100a0d" : "#01000000"; border.color: over.hovered ? Ui.line : "transparent"; Behavior on color { ColorAnimation { duration: 200 } } }
        HoverHandler { id: over; cursorShape: Qt.SizeAllCursor }
        DragHandler { target: null; onActiveChanged: if (active) root.startSystemMove() }
        WheelHandler { onWheel: event => root.grow(event.angleDelta.y > 0 ? 2 : -2) }
        Item {
            anchors.fill: parent
            layer.enabled: true
            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "#000000"; shadowBlur: 0.55; shadowOpacity: 1; shadowScale: 1.0; shadowVerticalOffset: 2; blurMax: 18 }
            WordLine { id: line; stage: root.stage; size: root.size; boxed: false; anchors.centerIn: parent; anchors.verticalCenterOffset: over.hovered ? 14 : 0; width: root.width - 60 }
            Text { visible: !line.line && over.hovered; anchors.centerIn: parent; anchors.verticalCenterOffset: 14; text: Music.song ? "♪" : qsTr("Включите песню"); color: "white"; font.pixelSize: 26 }
            Text { visible: Verse.wish && Verse.russian.id === Verse.songId && !!text; anchors.top: line.bottom; anchors.topMargin: 4; width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: Verse.russian[line.line?.text?.trim() ?? ""] ?? ""; color: Ui.high; font.pixelSize: root.size * 0.55; font.weight: Font.DemiBold; textFormat: Text.PlainText }
        }
        KeysRow { ink: "white";
            anchors.horizontalCenter: parent.horizontalCenter; y: 10; spacing: 4; opacity: over.hovered ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 180 } }
            Press { name: "back"; ink: "white"; onClicked: Music.back() }
            Press { name: Music.wanted ? "pause" : "play"; ink: "white"; onClicked: Music.toggle() }
            Press { name: "next"; ink: "white"; onClicked: Music.next() }
            Press { name: "globe"; ink: "white"; on: Verse.wish; onClicked: Verse.wish = !Verse.wish }
            Press { name: "close"; ink: "white"; onClicked: Ui.choose("floating", false) }
        }
    }
}

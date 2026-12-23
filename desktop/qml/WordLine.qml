import QtQuick
// The line being sung, for where there is room for one: over a clip and in the small window.
Item {
    id: root
    required property var stage
    property int size: 26
    property bool boxed: true
    property bool plain: false       // among other words of a page: from the left, in one line, in the colour of the theme
    readonly property int fit: plain ? Math.max(13, Math.min(size, Math.floor(size * root.width / Math.max(1, ruler.advanceWidth + 8)))) : size
    TextMetrics { id: ruler; font.family: whole.font.family; font.pixelSize: root.size; font.weight: Font.DemiBold; text: root.plain ? root.line?.text ?? "" : "" }
    property int active: -1
    readonly property var line: active >= 0 && active < Verse.lines.length && stage.now - Verse.shift < Verse.lines[active].end + 1.5 ? Verse.lines[active] : null
    height: whole.visible ? whole.height : sung.height
    onVisibleChanged: count()
    Component.onCompleted: count()
    Component.onDestruction: if (reading) Verse.readers--
    property bool reading: false
    function count() { if (visible !== reading) { reading = visible; Verse.readers += visible ? 1 : -1 } }
    Connections { target: root.stage; enabled: root.visible; function onNowChanged() { const n = Verse.lineAt(root.stage.now + 0.1, root.active); if (n !== root.active) root.active = n } }
    Connections { target: Verse; function onLinesChanged() { root.active = -1 } }
    Rectangle { visible: root.boxed && !!root.line?.text; anchors.centerIn: parent; width: Math.min(root.width, whole.implicitWidth) + 30; height: root.height + 12; radius: 10; color: "#a8000000" }
    Text { id: whole; visible: !root.line?.words.length; width: root.width; horizontalAlignment: root.plain ? Text.AlignLeft : Text.AlignHCenter; wrapMode: root.plain ? Text.NoWrap : Text.Wrap; elide: root.plain ? Text.ElideRight : Text.ElideNone; text: root.line?.text ?? ""; color: root.plain ? Ui.ink : "white"; font.pixelSize: root.fit; font.weight: Font.DemiBold; textFormat: Text.PlainText }
    SungLine { id: sung; visible: !whole.visible; middle: !root.plain; x: root.plain ? 0 : (root.width - width) / 2; width: root.plain ? root.width : Math.min(root.width, whole.implicitWidth + 6); words: root.line?.words ?? []; now: root.stage.now; font: whole.font; ink: root.plain ? Ui.ink : "white" }
}

import QtQuick
import QtQuick.Effects
// What people look for with the letters typed so far. It hangs under its line and never touches the line itself: the
// typing goes on, a press or the arrows and Enter take one of the words.
Item {
    id: root
    required property var line             // the line to type in
    property string call: "cinemaSuggest"
    property var list: []
    property int chosen: -1
    signal took(string text)
    readonly property bool on: list.length > 0 && !!line?.writing
    function typed(text) { chosen = -1; if (text.trim().length > 1 && !/https?:|www\./i.test(text)) pause.restart(); else none() }
    function none() { pause.stop(); list = []; chosen = -1 }
    function move(by) { if (on) chosen = Math.max(-1, Math.min(list.length - 1, chosen + by)) }
    function answer(text) { const one = on && chosen >= 0 ? list[chosen] : text; none(); return one }
    Timer { id: pause; interval: 160; onTriggered: { const asked = root.line.text.trim(); Core.call(root.call, { value: asked, language: Ui.language }, data => { if (root && root.line?.writing && asked === root.line.text.trim()) { root.list = Array.from(data ?? []).slice(0, 8); root.chosen = -1 } }) } }
    height: list.length * 40 + 16; visible: opacity > 0; enabled: on
    opacity: on ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 140 } }
    transform: Translate { y: root.on ? 0 : -8; Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } } }
    RectangularShadow { anchors.fill: parent; radius: 20; blur: 40; offset.y: 14; color: "#80000000" }
    // Not the glass of the menus: this list is a part of the page that the glass would show, and would see itself.
    Rectangle { anchors.fill: parent; radius: 20; color: Ui.sheet; border.color: Ui.line }
    MouseArea { anchors.fill: parent; hoverEnabled: true; onWheel: event => event.accepted = true }
    Column {
        x: 8; y: 8; width: parent.width - 16
        Repeater {
            model: root.list
            Item {
                id: one
                required property string modelData
                required property int index
                width: parent.width; height: 40
                Gem { anchors.fill: parent; radius: 12; body: 0; hand: over; lit: root.chosen === one.index || over.hovered }
                Icon { x: 10; anchors.verticalCenter: parent.verticalCenter; name: "search"; ink: "soft"; side: 16 }
                Text { x: 38; width: parent.width - 50; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; text: one.modelData; color: Ui.ink; font.pixelSize: 14; textFormat: Text.PlainText }
                HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { const said = one.modelData; root.none(); root.took(said) } }
            }
        }
    }
}

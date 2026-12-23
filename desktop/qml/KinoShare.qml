import QtQuick
import QtQuick.Controls.Basic
import "qr.mjs" as Code
import "kino.mjs" as Sums
// A film for a friend: its link, from the beginning or from this very moment, and where to send it. The code opens the
// same place on a phone.
Popup {
    id: root
    property var item: null
    property real moment: 0
    property bool late: false              // from the moment, not from the beginning
    readonly property bool timed: item?.kind === "video" && !item?.live && moment > 0
    readonly property real at: timed && late ? moment : 0
    readonly property string url: item ? Kino.address(item, at) : ""
    function show(film, place) {
        item = film; moment = Math.floor(place || 0); late = moment > 5 && Store.get("shareLate") === true
        clock.text = Sums.clock(moment); open()
    }
    function send(address) { Qt.openUrlExternally(address); close() }
    readonly property string words: encodeURIComponent(item?.title ?? "")
    readonly property string link: encodeURIComponent(url)
    readonly property var ways: [
        ["Telegram", () => "https://t.me/share/url?url=" + link + "&text=" + words], ["WhatsApp", () => "https://wa.me/?text=" + words + "%20" + link], ["X", () => "https://x.com/intent/post?url=" + link + "&text=" + words],
        ["Facebook", () => "https://www.facebook.com/sharer/sharer.php?u=" + link], ["Reddit", () => "https://www.reddit.com/submit?url=" + link + "&title=" + words], [qsTr("Почта"), () => "mailto:?subject=" + words + "&body=" + link]]
    anchors.centerIn: parent; width: 680; height: 372; modal: true; padding: 0; focus: true
    Overlay.modal: Rectangle { color: "#80000000" }
    background: Sheet { radius: 20 }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 } NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: 220; easing.type: Easing.OutCubic } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 120 } }
    contentItem: Item {
        Text { x: 28; y: 24; text: qsTr("Поделиться"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold; font.letterSpacing: -0.4 }
        Press { anchors.right: parent.right; anchors.rightMargin: 16; y: 16; name: "close"; tip: qsTr("Закрыть"); onClicked: root.close() }
        Column {
            x: 28; y: 72; width: 400; spacing: 16
            Row { spacing: 14; width: parent.width
                Cover { width: 107; height: 60; radius: 8; rim: 0; picture: root.item?.image || (root.item?.kind === "video" ? "https://i.ytimg.com/vi/" + root.item.id + "/mqdefault.jpg" : "") }
                Column { width: parent.width - 121; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                    Text { width: parent.width; maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight; text: root.item?.title ?? ""; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText }
                    Text { width: parent.width; elide: Text.ElideRight; text: root.item?.channel ?? ""; visible: !!text; color: Ui.soft; font.pixelSize: 12; textFormat: Text.PlainText } } }
            Item { width: parent.width; height: 48
                Gem { anchors.fill: parent; radius: 14; body: 0.8 }
                TextInput { id: line; x: 16; width: copy.x - 26; anchors.verticalCenter: parent.verticalCenter; clip: true; readOnly: true; selectByMouse: true; text: root.url; color: Ui.ink; selectionColor: Ui.glow(0.6); font.pixelSize: 14; onTextChanged: cursorPosition = 0 }
                Pill { id: copy; property bool done: false; anchors.right: parent.right; anchors.rightMargin: 5; anchors.verticalCenter: parent.verticalCenter; implicitHeight: 38; main: true; name: done ? "check" : "link"; label: done ? qsTr("Скопировано") : qsTr("Скопировать")
                    onClicked: { System.copyText(root.url); done = true; rest.restart() }
                    Timer { id: rest; interval: 1800; onTriggered: copy.done = false }
                    Connections { target: root; function onUrlChanged() { copy.done = false } } } }
            Row { visible: root.item?.kind === "video" && !root.item?.live; spacing: 12; height: 38
                Chips { side: 38; labels: [qsTr("С начала"), qsTr("С момента")]; at: root.late ? 1 : 0; onPicked: index => { root.late = index === 1; Store.set("shareLate", root.late); if (root.late && !root.moment) clock.focus_() } }
                Entry { id: clock; width: 96; height: 38; limit: 8; hint: "0:00"; opacity: root.late ? 1 : 0.55
                    onTyped: value => { const parts = value.trim().split(":").map(Number); if (parts.length > 3 || parts.some(one => !(one >= 0))) return; root.moment = Math.floor(parts.reduce((sum, one) => sum * 60 + one, 0)); root.late = true }
                    onWritingChanged: if (!writing) text = Sums.clock(root.moment)
                    onAccepted: copy.clicked() } }
            Flow { width: parent.width; spacing: 8
                Repeater { model: root.ways; Pill { required property var modelData; implicitHeight: 34; label: modelData[0]; onClicked: root.send(modelData[1]()) } } }
        }
        QrPlate { x: 456; y: 72; width: 196; height: 196; code: root.opened && root.url ? Code.qr(root.url) : [] }
        Text { x: 456; y: 280; width: 196; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; lineHeight: 1.25; text: qsTr("Наведите камеру телефона, и видео откроется там"); color: Ui.soft; font.pixelSize: 12 }
    }
}

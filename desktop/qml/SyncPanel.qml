import QtQuick
import "qr.mjs" as Code
// The library and the iPhone: a code on the screen, both sides end up with the likes and playlists of both.
Panel {
    id: root
    title: qsTr("Синхронизация с iPhone")
    property string link: ""
    property string trouble: ""
    property var got: null            // what the iPhone sent back
    readonly property var code: link ? Code.qr(link) : []
    function start() {
        trouble = ""; got = null; link = ""
        Core.call("syncStart", { profile: Files.profile() }, (data, error) => {
            if (!data) { trouble = /No local network/.test(error) ? qsTr("Компьютер не в сети. Подключите его к тому же Wi-Fi, что и телефон.") : qsTr("Не получилось показать код. Попробуйте ещё раз."); return }
            link = data.link; ends.restart()
        })
    }
    Component.onCompleted: start()
    Component.onDestruction: Core.call("syncStop", {})
    Timer { id: ends; interval: 600000; onTriggered: root.link = "" }
    Connections { target: Core; function onEvent(name, data) { if (name === "synced") { root.got = Files.adopt({ saved: data }); root.link = ""; ends.stop() } } }
    Item {
        width: parent.width; height: width
        QrPlate { anchors.fill: parent; code: root.code; on: !!root.link }
        Text { visible: !root.link; anchors.centerIn: parent; width: parent.width - 40; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; color: Ui.ink; font.pixelSize: 14; lineHeight: 1.3
            text: root.trouble || (root.got ? root.got.songs ? qsTr("Готово. С телефона пришло: ") + Ui.plural(root.got.songs, qsTr("песня"), qsTr("песни"), qsTr("песен")) : qsTr("Готово. На телефоне и здесь теперь одно и то же") : ends.running ? "" : qsTr("Код устарел")) }
    }
    Repeater { model: [qsTr("Подключите iPhone к тому же Wi-Fi, что и компьютер."), qsTr("Откройте Devil Music, «Настройки», «Синхронизация с компьютером»."), qsTr("Наведите камеру на код. Он работает один раз и десять минут.")]
        Row { required property string modelData; required property int index; spacing: 10
            Text { text: index + 1; color: Ui.red; font.pixelSize: 14; font.weight: Font.DemiBold }
            Text { width: 280; wrapMode: Text.Wrap; text: modelData; color: Ui.soft; font.pixelSize: 13 } } }
    Text { width: parent.width; wrapMode: Text.Wrap; color: Ui.soft; font.pixelSize: 13; text: qsTr("Лайки и плейлисты складываются с обеих сторон. Ничего не удаляется.") }
    Pill { visible: !root.link; name: "loop"; label: qsTr("Новый код"); onClicked: root.start() }
}

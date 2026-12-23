import QtQuick
import QtQuick.Controls.Basic
import "vault.mjs" as Sums
// A file's own page: its collection and tags, and what is inside it. For several files at once only the first two.
Popup {
    id: root
    property var keys: []
    readonly property var item: keys.length === 1 ? Vault.map.get(keys[0]) ?? null : null
    property var inside: null
    property bool failed: false
    anchors.centerIn: parent; width: 620; height: Math.min(parent.height - 80, body.height + 56); modal: true; padding: 0; focus: true
    Overlay.modal: Rectangle { color: "#80000000" }
    background: Sheet { radius: 20 }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 } NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: 220; easing.type: Easing.OutCubic } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 120 } }
    function show(list) {
        keys = Array.from(list); inside = null; failed = false
        const one = Vault.marks.get(keys[0]), alike = keys.every(key => Vault.marks.get(key)?.group === one?.group)
        group.text = alike ? one?.group ?? "" : ""; tags.text = item ? (one?.tags ?? []).join(", ") : ""
        open()
        if (item) { const mine = item.key; Core.call("shelfCard", { key: mine }, data => { if (root.item?.key !== mine) return; inside = data; failed = !data }) }
    }
    function done() {
        const change = {}, name = group.text.trim().replace(/\s+/g, " ").slice(0, 60)
        if (item || name) change.group = name
        const list = Sums.tags(tags.text)
        if (item) { change.tags = list; Vault.put(keys, change) } else { if (name) Vault.put(keys, change); if (list.length) for (const key of keys) Vault.put([key], { tags: Sums.tags((Vault.marks.get(key)?.tags ?? []).concat(list).join(",")) }); Vault.picked = [] }
        close()
    }
    readonly property var facts: {
        if (!inside) return []
        const names = { video: qsTr("Видео"), audio: qsTr("Звук"), subtitle: qsTr("Субтитры") }
        return [[qsTr("Размер"), Sums.bytes(inside.bytes)], [qsTr("Длина"), inside.duration > 0 && item?.kind !== "photo" ? Sums.clock(inside.duration) : ""], [qsTr("Исполнитель"), inside.artist], [qsTr("Альбом"), inside.album]]
            .concat(Array.from(inside.streams).map(one => [names[one.kind] ?? one.kind, [one.codec.toUpperCase(), one.detail, one.bitrate > 0 && item?.kind !== "photo" ? Math.round(one.bitrate / 1000) + qsTr(" кбит/с") : "", one.language === "und" ? "" : one.language].filter(part => part).join(" · ")]), [[qsTr("Главы"), inside.chapters ? String(inside.chapters) : ""]]).filter(one => one[1])
    }
    component Head: Text { color: Ui.soft; font.pixelSize: 13; font.weight: Font.Medium }
    contentItem: Flickable {
        contentHeight: body.height + 56; clip: true; boundsBehavior: Flickable.StopAtBounds
        Column {
            id: body
            x: 28; y: 28; width: parent.width - 56; spacing: 12
            Row { width: parent.width; spacing: 18; visible: !!root.item
                Cover { id: face; width: 176; height: 99; radius: 14; picture: Vault.face(root.item) }
                Column { width: parent.width - 194; spacing: 6; anchors.verticalCenter: parent.verticalCenter
                    Text { width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; text: root.item?.title ?? ""; color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold; textFormat: Text.PlainText }
                    Text { width: parent.width; wrapMode: Text.WrapAnywhere; maximumLineCount: 2; elide: Text.ElideRight; text: root.item?.file ?? ""; color: Ui.soft; font.pixelSize: 12; textFormat: Text.PlainText } } }
            Text { visible: !root.item; text: Ui.plural(root.keys.length, qsTr("файл"), qsTr("файла"), qsTr("файлов")); color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold; font.letterSpacing: -0.7 }
            Head { topPadding: 6; text: qsTr("Коллекция") }
            Entry { id: group; width: parent.width; hint: root.item ? qsTr("Без коллекции") : qsTr("Оставить как есть"); limit: 60; onAccepted: root.done() }
            Flow { visible: Vault.groups.length > 0; width: parent.width; spacing: 8; Repeater { model: Vault.groups.slice(0, 12); Pill { required property var modelData; implicitHeight: 32; label: modelData[0]; main: group.text.trim() === modelData[0]; onClicked: group.text = group.text.trim() === modelData[0] ? "" : modelData[0] } } }
            Head { topPadding: 6; text: root.item ? qsTr("Метки через запятую") : qsTr("Добавить метки") }
            Entry { id: tags; width: parent.width; hint: qsTr("лето, дорога"); limit: 400; onAccepted: root.done() }
            Flow { visible: Vault.names.length > 0; width: parent.width; spacing: 8; Repeater { model: Vault.names.slice(0, 16); Pill { required property string modelData; readonly property var list: Sums.tags(tags.text); implicitHeight: 32; label: modelData; main: list.includes(modelData); onClicked: tags.text = (main ? list.filter(one => one !== modelData) : list.concat([modelData])).join(", ") } } }
            Column { visible: !!root.item; width: parent.width; spacing: 7; topPadding: 8
                Text { visible: !root.inside; text: root.failed ? qsTr("Что внутри файла, прочитать не получилось") : qsTr("Смотрю, что внутри…"); color: Ui.soft; font.pixelSize: 13 }
                Repeater { model: root.facts; Row { required property var modelData; spacing: 0; Head { width: 120; text: modelData[0] } Text { width: 430; elide: Text.ElideRight; text: modelData[1]; color: Ui.ink; font.pixelSize: 13; textFormat: Text.PlainText } } } }
            Row { topPadding: 8; spacing: 10; Pill { main: true; name: "check"; label: qsTr("Готово"); onClicked: root.done() } Pill { visible: !!root.item; name: "folder"; label: qsTr("Показать в папке"); onClicked: System.reveal(root.item.file) } }
        }
    }
}

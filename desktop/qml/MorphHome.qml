import QtQuick
import QtQuick.Controls.Basic
import "morph.mjs" as Sums
// The converter before there is a file in it: ready recipes, the listener's own files, and what was made here last.
Flickable {
    id: root
    readonly property real wide: width - 2 * Ui.margin
    readonly property string kind: Morph.only
    readonly property var kinds: Sums.KINDS.map(one => one[0])
    readonly property var own: Vault.items.filter(one => !one.gone && kinds.includes(one.kind) && (!kind || one.kind === kind)).slice(0, 16)
    readonly property var made: Morph.made.filter(one => !kind || one.kind === kind)
    contentHeight: page.height + 120; boundsBehavior: Flickable.StopAtBounds
    onKindChanged: contentY = 0
    Connections { target: root; function onVisibleChanged() { if (root.visible) Vault.open() } }
    Component.onCompleted: if (visible) Vault.open()
    ScrollBar.vertical: Scroll {}
    Column {
        id: page
        x: Ui.margin; y: Ui.head; width: root.wide; spacing: 26
        Title { width: parent.width; text: kind === "video" ? qsTr("Преобразовать видео") : kind === "audio" ? qsTr("Преобразовать музыку") : kind === "photo" ? qsTr("Преобразовать фото") : qsTr("Во что превратить?"); note: Morph.reading ? qsTr("Смотрю файлы…") : qsTr("Исходные файлы не меняются. Готовое ложится рядом с ними"); readonly property string kind: root.kind }
        // The place where files are thrown.
        Item {
            width: parent.width; height: 120
            Spot { name: "convert-drop"; round: 20 }
            Rectangle { anchors.fill: parent; radius: 20; color: Ui.wash(over.hovered ? 0.05 : 0.028); border.color: Ui.line; Behavior on color { ColorAnimation { duration: 120 } } }
            HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: Ui.pick("morphFiles") }
            Rectangle { x: 28; anchors.verticalCenter: parent.verticalCenter; width: 64; height: 64; radius: 18; color: Ui.wash(0.07); Icon { anchors.centerIn: parent; name: "morph"; side: 28; stir: over.hovered } }
            Column { x: 116; width: parent.width - x - 28; anchors.verticalCenter: parent.verticalCenter; spacing: 5
                Text { width: parent.width; elide: Text.ElideRight; text: qsTr("Бросьте сюда файлы или папку"); color: Ui.ink; font.pixelSize: 16; font.weight: Font.DemiBold }
                Text { width: parent.width; elide: Text.ElideRight; color: Ui.soft; font.pixelSize: 13; text: root.kind === "video" ? "MP4, MOV, MKV, WebM, GIF" : root.kind === "audio" ? "MP3, M4A, Opus, FLAC, WAV" : root.kind === "photo" ? "JPG, PNG, WebP, AVIF" : "MP4, MOV, MKV, WebM, GIF  ·  MP3, M4A, FLAC, WAV  ·  JPG, PNG, WebP, AVIF" } }
        }
        Column { width: parent.width; spacing: 14
            Text { text: qsTr("Готовые рецепты"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold }
            Recipes { width: parent.width; spot: "convert-ways"; items: Morph.recipes(root.kind); onPicked: index => { Morph.prepare(items[index].kind, items[index].n); Ui.pick("morphFiles") } } }
        Strip { width: parent.width; title: qsTr("Готово недавно"); items: root.made
            delegate: Later { id: done_; sourceComponent: Still { readonly property var modelData: done_.modelData; side: done_.width; readonly property var kept: Vault.items.find(one => one.spot === modelData.spot) ?? null; picture: Vault.face(kept); sound: modelData.kind === "audio"; song: sound ? kept?.key ?? "" : ""; title: modelData.name; strong: true; note: Sums.bytes(modelData.before) + "  →  " + Sums.bytes(modelData.after); badge: modelData.kind === "photo" ? "" : modelData.kind === "audio" ? qsTr("Звук") : ""; sign: modelData.kind === "photo" ? "photo" : "film"
                deed: "play"; aside: "folder"; tip: qsTr("Показать в папке"); onChosen: Vault.show(modelData.file); onOther: System.reveal(modelData.file) } } }
        Strip { width: parent.width; title: root.kind === "audio" ? qsTr("Ваша музыка") : root.kind === "photo" ? qsTr("Ваши фото") : root.kind === "video" ? qsTr("Ваши видео") : qsTr("Ваши файлы"); items: root.own
            delegate: Later { id: mine_; sourceComponent: Still { readonly property var modelData: mine_.modelData; side: mine_.width; picture: Vault.face(modelData); title: modelData.title; note: Sums.bytes(modelData.bytes); badge: modelData.duration > 0 && modelData.kind !== "photo" ? Sums.clock(modelData.duration) : (/\.([^.]+)$/.exec(modelData.file)?.[1] ?? "").toUpperCase(); sign: modelData.kind === "photo" ? "photo" : "film"; sound: modelData.kind === "audio"; song: sound ? modelData.key : ""
                deed: "morph"; onChosen: Morph.invite([modelData.file]) } } }
    }
}

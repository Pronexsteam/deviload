import QtQuick
import "vault.mjs" as Sums
import "cut.mjs" as Cuts
// The shelf beside the picture: the videos and the music a project can be made of.
Item {
    id: root
    readonly property string kind: Cut.shelf
    property string text: ""
    readonly property var list: { const want = text.trim().toLowerCase(); return Vault.items.filter(one => (one.kind === kind || kind === "video" && one.kind === "photo") && !one.gone && (!want || (one.title + " " + (one.channel ?? "")).toLowerCase().includes(want))) }
    Text { x: 16; y: 12; height: 34; verticalAlignment: Text.AlignVCenter; text: root.kind === "video" ? qsTr("Видео и фото") : root.kind === "text" ? qsTr("Текст") : qsTr("Музыка"); color: Ui.ink; font.pixelSize: 16; font.weight: Font.DemiBold }
    // Words and signs: a press puts them over the film where the head stands.
    Flickable { visible: root.kind === "text"; x: 12; y: 54; width: parent.width - 24; height: parent.height - y - 10; clip: true; contentHeight: written.height; boundsBehavior: Flickable.StopAtBounds
        Column { id: written; width: parent.width; spacing: 14
            CutStyles { width: parent.width; columns: 2; tall: 62; onPicked: id => Cut.putText(id) }
            Text { text: qsTr("Наклейки"); color: Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold }
            Grid { id: signs; width: parent.width; columns: 4; spacing: 6
                Repeater { model: root.kind === "text" ? Cuts.STICKERS : []; Item { id: sign; required property string modelData; width: (signs.width - 18) / 4; height: width; scale: poke.pressed ? 0.88 : 1; Behavior on scale { SpringAnimation { spring: 5; damping: 0.32 } }
                    Accessible.role: Accessible.Button; Accessible.name: modelData; Accessible.onPressAction: Cut.putSticker(modelData)
                    Gem { anchors.fill: parent; radius: 12; body: 0.5; hand: near; press: poke }
                    Text { anchors.centerIn: parent; text: sign.modelData; font.pixelSize: 26 }
                    HoverHandler { id: near; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: poke; onTapped: Cut.putSticker(sign.modelData) } } } } }
    }
    Press { visible: root.kind !== "text"; anchors.right: parent.right; anchors.rightMargin: 10; y: 12; name: "plus"; tip: qsTr("Добавить файлы"); onClicked: Ui.pick("cutFiles") }
    Entry { id: search; visible: root.kind !== "text"; x: 12; y: 54; width: parent.width - 24; height: 36; hint: qsTr("Найти"); limit: 80; onTyped: value => root.text = value }
    Pill { id: playing; visible: root.kind === "audio" && !!Music.song; x: 12; y: 98; width: parent.width - 24; implicitHeight: 38; name: "note"; label: Cut.fetching ? qsTr("Скачиваю…") : qsTr("Песня из плеера"); onClicked: Cut.takeSong(Music.song) }
    ListView {
        id: rows
        visible: root.kind !== "text"
        x: 8; y: playing.visible ? 144 : 100; width: parent.width - 16; height: parent.height - y - 8; clip: true; boundsBehavior: Flickable.StopAtBounds; spacing: 2; reuseItems: true
        model: root.list
        delegate: Item {
            id: row
            required property var modelData
            readonly property bool used: modelData.key === Cut.project.music?.key || Cut.project.clips.concat(Cut.project.layers).some(one => one.key === modelData.key)
            width: rows.width; height: 56
            Accessible.role: Accessible.ListItem; Accessible.name: modelData.title; Accessible.onPressAction: row.take()
            function take() { if (modelData.kind === "audio") Cut.project.clips.length && Cut.project.music ? Cut.putSound(modelData.key) : Cut.setMusic(modelData.key); else Cut.put([modelData.key]) }
            Gem { anchors.fill: parent; radius: 12; body: 0; hand: over; press: tap }
            Cover { x: 6; y: 7; width: row.modelData.kind === "audio" ? 42 : 74; height: 42; radius: 10; picture: Vault.face(row.modelData); rim: 0.3 }
            Column { x: row.modelData.kind === "audio" ? 58 : 90; width: parent.width - x - 8; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                Text { width: parent.width; elide: Text.ElideRight; text: row.modelData.title; color: Ui.ink; font.pixelSize: 12; font.weight: Font.Medium; textFormat: Text.PlainText; maximumLineCount: 2; wrapMode: Text.Wrap; lineHeight: 0.95 }
                Text { text: (row.modelData.duration >= 1 ? Cuts.clock(row.modelData.duration) : row.modelData.kind === "photo" ? qsTr("Фотография") : "") + (row.used ? qsTr(" · в проекте") : ""); color: Ui.soft; font.pixelSize: 12 } }
            HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: tap; onTapped: row.take() }
            Press { visible: over.hovered && row.modelData.kind !== "audio" && Cut.project.clips.length > 0; x: 44; y: 11; width: 34; height: 34; name: "layers"; tip: qsTr("Поверх видео"); onClicked: Cut.putLayer(row.modelData.key) }
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => Ui.menu(null, { choices: () => row.modelData.kind === "audio" ? [["note", qsTr("Музыка всего видео"), () => Cut.setMusic(row.modelData.key)], ["wave", qsTr("Отдельным звуком сюда"), () => Cut.putSound(row.modelData.key)]] : [["plus", qsTr("В конец"), () => Cut.put([row.modelData.key])], ["left", qsTr("В начало"), () => Cut.put([row.modelData.key], 0)], ["layers", qsTr("Поверх видео"), () => Cut.putLayer(row.modelData.key)]].concat(row.modelData.kind === "video" ? [["wave", qsTr("Только звук сюда"), () => Cut.putSound(row.modelData.key)]] : []) }, row.mapToItem(null, point.position.x, point.position.y)) }
            // Carried to its place on the line.
            DragHandler { id: carry; target: null; dragThreshold: 10
                onCentroidChanged: if (active) Cut.carry = { key: row.modelData.key, x: centroid.scenePosition.x, y: centroid.scenePosition.y }
                onActiveChanged: if (!active) root.dropped() }
        }
    }
    signal dropped()
    Text { visible: rows.visible && !rows.count; x: 20; y: rows.y + 26; width: parent.width - 40; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; lineHeight: 1.25; text: Vault.loading ? qsTr("Читаю файлы…") : root.text ? qsTr("Ничего не нашлось") : root.kind === "video" ? qsTr("Скачанные видео появятся здесь сами") : qsTr("Здесь будет музыка из раздела DevilFiles"); color: Ui.soft; font.pixelSize: 13 }
}

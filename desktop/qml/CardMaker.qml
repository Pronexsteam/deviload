import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
// A picture of the song to send to somebody: its cover, its colours and the lines chosen from it.
Popup {
    id: root
    required property var stage
    property int look: Store.get("cardLook") ?? 0
    property var picked: []            // the numbers of the lines, one after another
    property string made: ""
    property var dyes: null
    readonly property var song: Music.song
    readonly property color first: dyes ? Ui.readable(dyes[0], 0.5) : Ui.a
    readonly property color second: dyes ? Ui.readable(dyes[1], 0.36) : Ui.b
    readonly property bool pale: look === 2
    anchors.centerIn: Overlay.overlay; width: 900; height: 640; modal: true; padding: 0
    onOpened: { Verse.readers++; made = ""; dyes = null; const n = Verse.lineAt(stage.now, -1); picked = n >= 0 && Verse.lines[n]?.text ? [n] : []; if (song?.image) Tint.of(Music.picture(song.image, 120), found => { root.dyes = found }) }
    onClosed: Verse.readers--
    function take(n) {
        made = ""
        if (picked.includes(n)) { picked = picked.filter(one => n === picked[0] ? one !== n : one < n); return }
        // Lines stand together in the song, so they stand together here; four are all that is easy to read.
        const first = picked[0], last = picked[picked.length - 1]
        picked = picked.length && picked.length < 4 && (n === last + 1 || n === first - 1) ? picked.concat([n]).sort((a, b) => a - b) : [n]
    }
    function draw(then) { sheet.grabToImage(result => then(result.image), Qt.size(1080, 1350)) }
    function save() { draw(image => { made = System.keepPicture(image, (song.artists?.[0] ? song.artists[0] + " - " : "") + song.title); Music.said(made ? qsTr("Сохранено в «Изображения»") : qsTr("Не получилось сохранить")) }) }
    Overlay.modal: Rectangle { color: "#a0000000" }
    background: Item {
        RectangularShadow { anchors.fill: parent; radius: 32; blur: 60; offset.y: 20; color: "#b0000000"; cached: true }
        Rectangle { anchors.fill: parent; radius: 32; color: Ui.sheet; border.color: Ui.line }
        Gem { anchors.fill: parent; radius: 32; body: 0.3 }
    }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 180 } NumberAnimation { property: "scale"; from: 0.9; to: 1; duration: 340; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 130 } NumberAnimation { property: "scale"; to: 0.96; duration: 130 } }
    contentItem: Item {
        Item {
            x: 32; y: 32; width: 460; height: 575
            RectangularShadow { anchors.fill: parent; radius: 26; blur: 40; offset.y: 12; color: "#80000000"; cached: true }
            Item {
                id: sheet
                width: 460; height: 575
                layer.enabled: true; layer.samples: 4; layer.textureSize: Qt.size(1080, 1350); layer.smooth: true
                layer.effect: ShaderEffect { property real radius: 26; property size box: Qt.size(width, height); fragmentShader: "/shaders/round.frag.qsb" }
                Rectangle { anchors.fill: parent; gradient: Gradient {
                    GradientStop { position: 0; color: root.pale ? "#fffaf3" : Qt.darker(root.first, 7) }
                    GradientStop { position: 1; color: root.pale ? Qt.tint("#fff3e6", Qt.rgba(root.first.r, root.first.g, root.first.b, 0.18)) : "#050305" } } }
                Image { id: back; visible: false; anchors.fill: parent; source: Music.picture(root.song?.image, 720); fillMode: Image.PreserveAspectCrop; asynchronous: true }
                MultiEffect { visible: root.look === 0; anchors.fill: parent; source: back; blurEnabled: true; blur: 1; blurMax: 64; brightness: -0.32; saturation: 0.35; autoPaddingEnabled: false }
                Rectangle { visible: root.look === 0; anchors.fill: parent; gradient: Gradient { GradientStop { position: 0; color: "#20000000" } GradientStop { position: 1; color: "#b0000000" } } }
                Halo { visible: root.look === 1; theme: Ui.themes[0]; tone: root.first; stage: root.stage; beat: 0.35; time: 12; width: face.width * 2.3; height: width; anchors.centerIn: face }
                Cover {
                    id: face
                    readonly property bool words: root.picked.length > 0
                    width: root.look === 1 ? (words ? 150 : 210) : words ? 210 : 330; height: width; radius: root.look === 1 ? width / 2 : 20; ball: root.look === 1 ? 1 : 0; rim: 0.4
                    anchors.horizontalCenter: parent.horizontalCenter; y: root.look === 1 ? (words ? 66 : 120) : words ? 38 : 56; picture: Music.picture(root.song?.image, 720); accent: root.first
                    visible: true
                }
                Column {
                    x: 36; width: parent.width - 72; spacing: 3
                    y: face.y + face.height + (root.look === 1 ? 62 : 22)
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.Wrap; text: root.song?.title ?? ""; color: root.pale ? "#2a211c" : "white"; font.pixelSize: face.words ? 19 : 28; font.weight: Font.Bold; textFormat: Text.PlainText }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: Music.byline(root.song); color: root.pale ? "#75665c" : "#c8ffffff"; font.pixelSize: face.words ? 13 : 17; textFormat: Text.PlainText }
                    Item { width: 1; height: 12 }
                    Repeater { model: root.picked; Text { required property int modelData; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; text: Verse.lines[modelData]?.text ?? ""; color: root.pale ? Qt.darker(root.first, 1.7) : "white"; font.pixelSize: root.picked.length > 2 ? 19 : 25; font.weight: Font.DemiBold; textFormat: Text.PlainText } }
                }
                Row { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 20; spacing: 7
                    Rectangle { width: 11; height: 11; radius: 6; color: root.first; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: "DevilMusic"; color: root.pale ? "#75665c" : "#b0ffffff"; font.pixelSize: 12; font.weight: Font.DemiBold } }
            }
        }
        Column {
            x: 524; y: 32; width: 344; spacing: 14
            Item { width: parent.width; height: 36
                Text { text: qsTr("Карточка песни"); color: Ui.ink; font.pixelSize: 24; font.weight: Font.Light }
                Press { anchors.right: parent.right; name: "close"; onClicked: root.close() } }
            Chips { labels: [qsTr("Обложка"), qsTr("Затмение"), qsTr("Светлая")]; at: root.look; onPicked: index => { root.made = ""; root.look = index; Store.set("cardLook", index) } }
            Text { text: Verse.lines.length ? qsTr("Строчки на карточке, до четырёх подряд") : Verse.status === "loading" ? qsTr("Ищу слова…") : qsTr("У этой песни слов не нашлось"); color: Ui.soft; font.pixelSize: 13 }
            ListView {
                id: list
                width: parent.width; height: 340; clip: true; spacing: 2; boundsBehavior: Flickable.StopAtBounds; model: Verse.lines
                ScrollBar.vertical: Scroll {}
                Component.onCompleted: positionViewAtIndex(Math.max(0, (root.picked[0] ?? 0) - 3), ListView.Beginning)
                Connections { target: root; function onOpened() { list.positionViewAtIndex(Math.max(0, (root.picked[0] ?? 0) - 3), ListView.Beginning) } }
                delegate: Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool on: root.picked.includes(index)
                    width: list.width - 12; height: modelData.text ? 34 : 0; visible: height > 0
                    Gem { anchors.fill: parent; radius: 12; body: 0; chosen: row.on; hand: over; press: tap }
                    Text { x: 12; width: parent.width - 24; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: row.modelData.text; color: row.on ? Ui.red : Ui.ink; font.pixelSize: 14; textFormat: Text.PlainText }
                    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: tap; onTapped: root.take(row.index) }
                }
            }
            Row { spacing: 10
                Pill { name: "load"; label: qsTr("Сохранить"); main: true; enabled: !!root.song; onClicked: root.save() }
                Pill { name: root.made ? "list" : "card"; label: root.made ? qsTr("Показать") : qsTr("Копировать"); enabled: !!root.song; onClicked: root.made ? System.reveal(root.made) : root.draw(image => Music.said(System.copyPicture(image) ? qsTr("Картинка скопирована. Вставьте её в чат") : qsTr("Не получилось скопировать"))) } }
        }
    }
}

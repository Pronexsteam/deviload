import QtQuick
import QtQuick.Dialogs
// Every theme as a small living window of itself.
Flickable {
    id: root
    required property var stage
    contentHeight: body.height + 250; boundsBehavior: Flickable.StopAtBounds
    readonly property real each: (width - 24 - 40 - 10) / 3
    FileDialog { id: pick; title: qsTr("Картинка или видео для фона"); nameFilters: [qsTr("Картинки и видео (*.jpg *.jpeg *.png *.webp *.bmp *.mp4 *.webm *.mkv *.mov)")]; onAccepted: { Ui.behind(String(selectedFile)); Ui.wear("own") } }
    Column {
        id: body
        y: 104; width: root.width - 24; spacing: 20
        Text { text: qsTr("Темы"); color: Ui.ink; font.pixelSize: 40; font.weight: Font.Light }
        Grid {
            // Room for the frame of the chosen card.
            x: 5; columns: 3; spacing: 20
            Repeater {
                model: Ui.themes
                Item {
                    id: card
                    required property var modelData
                    readonly property bool on: Ui.themeId === modelData.id
                    width: root.each; height: width * 0.66 + 58
                    // Only the card under the pointer moves; the others stand still and cost nothing.
                    property real time: 40
                    FrameAnimation { running: hover.hovered && root.visible; onTriggered: card.time += frameTime }
                    Rectangle { anchors.fill: view; anchors.margins: -4; radius: 24; color: "transparent"; border.width: 2; border.color: card.on ? Ui.red : hover.hovered ? Ui.line : "transparent" }
                    Item {
                        id: view
                        width: parent.width; height: width * 0.66
                        layer.enabled: true; layer.smooth: true
                        layer.effect: ShaderEffect { property real radius: 20; property size box: Qt.size(width, height); fragmentShader: "/shaders/round.frag.qsb" }
                        Sky { anchors.fill: parent; small: true; theme: card.modelData; stage: root.stage; time: card.time; beat: hover.hovered ? 0.35 + 0.35 * Math.sin(card.time * 5) : 0.15 }
                        Item {
                            width: parent.height * 0.42; height: width; anchors.centerIn: parent
                            Cover { anchors.fill: parent; radius: card.modelData.plain ? card.modelData.plain / 2 : width / 2; ball: card.modelData.plain ? 0 : 1; lit: card.modelData.plain ? 1 : 0; disc: !!card.modelData.disc; spin: card.time * 0.63; accent: card.modelData.ring ?? card.modelData.accent; picture: Music.picture((Music.song ?? root.sample)?.image, 240) }
                            Halo { z: card.modelData.plain ? -1 : 0; anchors.centerIn: parent; width: parent.width * 2.3; height: width; small: true; square: true; theme: card.modelData; stage: root.stage; time: card.time; beat: hover.hovered ? 0.35 + 0.35 * Math.sin(card.time * 5) : 0.15 }
                        }
                    }
                    Text { y: view.height + 10; text: card.modelData.name; color: card.on ? Ui.red : Ui.ink; font.pixelSize: 16; font.weight: Font.DemiBold }
                    Text { y: view.height + 32; width: parent.width; elide: Text.ElideRight; text: card.modelData.note; color: Ui.soft; font.pixelSize: 13 }
                    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { Ui.wear(card.modelData.id); if (card.modelData.own) root.show() } }
                }
            }
        }
        OwnTheme { id: own; visible: !!Ui.theme.own; x: 5; width: parent.width - 10; onPicking: pick.open() }
    }
    property var sample: null
    // The settings of one's own theme stand under the cards: come to them.
    function show() { Qt.callLater(() => { glide.to = Math.max(0, Math.min(contentHeight - height, body.y + own.y - 110)); glide.restart() }) }
    NumberAnimation { id: glide; target: root; property: "contentY"; duration: 520; easing.type: Easing.OutCubic }
}

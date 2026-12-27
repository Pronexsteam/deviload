import QtQuick
// How the window looks: chosen over any page, so the choice is seen at once.
Panel {
    id: root
    title: qsTr("Оформление")
    required property var stage
    Item { parent: root; anchors.fill: parent; Spot { name: "looks"; round: 20; air: 4 } }
    // The panel slides in first; then the little windows light up one after another, each in a frame of its own.
    property int lit_: 0
    Timer { interval: root.lit_ ? 34 : 320; repeat: true; running: root.lit_ < Ui.themes.length; onTriggered: root.lit_++ }
    readonly property string cover: Music.picture((Music.song ?? root.stage.shown)?.image, 120)
    Grid {
        width: parent.width; topPadding: 4; columns: 3; columnSpacing: 10; rowSpacing: 8
        Repeater {
            model: Ui.themes
            Item {
                id: card
                required property var modelData
                required property int index
                readonly property bool on: Ui.themeId === modelData.id
                width: (root.width - 32 - 20) / 3; height: 88
                Accessible.role: Accessible.RadioButton; Accessible.name: modelData.name; Accessible.checked: on; Accessible.onPressAction: Ui.wear(modelData.id)
                // Only the one under the pointer moves; the others stand still and cost nothing.
                property real time: 40
                FrameAnimation { running: over.hovered && root.visible; onTriggered: card.time += frameTime }
                Rectangle { anchors.fill: view; anchors.margins: -3; radius: 17; color: "transparent"; border.width: 2; border.color: card.on ? Ui.ink : "transparent"; Behavior on border.color { ColorAnimation { duration: 140 } } }
                Item {
                    id: view
                    width: parent.width; height: 64; scale: tap.pressed ? 0.97 : 1; Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    layer.enabled: true; layer.smooth: true; layer.textureSize: Qt.size(width * 2, height * 2)
                    layer.effect: ShaderEffect { property real radius: 14; property size box: Qt.size(width, height); fragmentShader: "/shaders/round.frag.qsb" }
                    Rectangle { anchors.fill: parent; color: card.modelData.panel }
                    Loader { id: scene; anchors.fill: parent; active: card.index < root.lit_; asynchronous: true; opacity: item ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 240 } } sourceComponent: Item {
                    Sky { anchors.fill: parent; small: true; still: true; theme: card.modelData; stage: root.stage; time: card.time; beat: over.hovered ? 0.35 + 0.35 * Math.sin(card.time * 5) : 0.15 }
                    Item {
                        width: 36; height: 36; anchors.centerIn: parent
                        Cover { anchors.fill: parent; radius: card.modelData.plain ? 7 : 18; ball: card.modelData.plain ? 0 : 1; disc: !!card.modelData.disc; spin: card.time * 0.63; accent: card.modelData.ring ?? card.modelData.accent; picture: root.cover }
                        Halo { z: card.modelData.plain ? -1 : 0; anchors.centerIn: parent; width: parent.width * 2.3; height: width; small: true; square: true; theme: card.modelData; stage: root.stage; time: card.time; beat: over.hovered ? 0.35 + 0.35 * Math.sin(card.time * 5) : 0.15 }
                    } } }
                }
                Text { y: 69; width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: card.modelData.name; color: card.on || over.hovered ? Ui.ink : Ui.soft; font.pixelSize: 12; font.weight: Font.Medium }
                HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: tap; onTapped: Ui.wear(card.modelData.id) }
            }
        }
    }
    Pill { visible: !!Ui.theme.own; width: parent.width; name: "theme"; label: qsTr("Настроить свою"); onClicked: Ui.open("themes") }
    Panel.Head { text: qsTr("Стекло") }
    Chips { readonly property var all: ["liquid", "matte", "off"]; labels: [qsTr("Жидкое"), qsTr("Матовое"), qsTr("Без стекла")]; at: all.indexOf(Ui.glass); onPicked: index => Ui.choose("glass", all[index]) }
    Panel.Turn { name: qsTr("Меньше движения"); note: Pace.ease && !Ui.restful ? qsTr("Включилось само: компьютер не успевал рисовать") : qsTr("Включится само, если компьютер не успевает рисовать"); on: Ui.ease > 1; enabled: Ui.restful || Pace.ease < 2; onFlipped: Ui.choose("restful", !Ui.restful) }
    Panel.Turn { name: qsTr("Прятать меню слева"); note: qsTr("Выезжает, когда курсор у края окна"); on: Ui.tucked; onFlipped: Ui.choose("tucked", !Ui.tucked) }
    Panel.Turn { visible: !!(Ui.theme.aura || Ui.theme.wash || Ui.theme.lit); name: qsTr("Свет от обложки"); note: qsTr("Окно берёт цвета играющей песни"); on: Ui.coverlight; onFlipped: Ui.choose("coverlight", !Ui.coverlight) }
}

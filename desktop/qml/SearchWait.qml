import QtQuick
// The answer of the network before it is there: its cards and rows as quiet panes, each where the real one will stand.
Column {
    id: root
    property bool all: true
    property bool round: false
    readonly property var fit: Ui.fit(width)
    component Pane: Rectangle { color: Ui.wash(0.07) }
    Column { visible: root.all; width: parent.width; topPadding: 22; spacing: 14
        Text { height: 28; text: qsTr("Артисты и альбомы"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold }
        Row { height: root.fit.side + 58; spacing: root.fit.gap
            Repeater { model: root.visible && root.all ? root.fit.many : 0
                Item { id: card; required property int index; width: root.fit.side; height: width
                    Pane { width: parent.width; height: width; radius: card.index ? 10 : width / 2 }
                    Pane { y: parent.height + 12; width: parent.width * (0.8 - card.index % 3 * 0.12); height: 12; radius: 6 }
                    Pane { y: parent.height + 32; width: parent.width * 0.4; height: 10; radius: 5; opacity: 0.7 } } } } }
    Item { visible: root.all; width: 1; height: 60; Text { y: 22; text: qsTr("Песни"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold } }
    Repeater { model: root.visible ? 7 : 0
        Item { id: line; required property int index; width: root.width; height: 58; opacity: 1 - index * 0.11
            Pane { y: 6; width: 44; height: 44; radius: root.round ? 22 : 6 }
            Pane { x: 56; y: 13; width: 150 + (line.index * 37) % 90; height: 12; radius: 6 }
            Pane { x: 56; y: 34; width: 90 + (line.index * 23) % 50; height: 10; radius: 5; opacity: 0.7 }
            Pane { anchors.right: parent.right; y: 22; width: 32; height: 12; radius: 6; opacity: 0.7 } } }
}

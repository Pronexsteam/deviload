import QtQuick
import QtQuick.Effects
import "morph.mjs" as Sums
// Before and after, side by side in one picture: the edge between them follows the hand, the wheel comes nearer.
Item {
    id: root
    required property var stage
    readonly property var file: Morph.file
    readonly property var probe: Morph.probe
    readonly property bool both: !!probe?.before && !!probe?.after
    readonly property bool pictures: !!file && file.kind !== "audio" && !Sums.isSound(Morph.choice.format)
    readonly property real expected: file?.state === "done" ? file.size : file ? Morph.expected(file) : 0
    property real edge: 0.5
    property real near: 1
    property point aim: Qt.point(0.5, 0.5)
    onFileChanged: if (file?.id !== last) { last = file?.id ?? ""; near = 1; if (pictures) sweep.restart() }
    property string last: ""
    Behavior on near { SmoothedAnimation { velocity: -1; duration: 240 } }
    // A new picture is shown by the edge going over it once.
    SequentialAnimation { id: sweep; NumberAnimation { target: root; property: "edge"; to: 0.82; duration: 420; easing.type: Easing.OutCubic } NumberAnimation { target: root; property: "edge"; to: 0.5; duration: 760; easing.type: Easing.InOutCubic } }
    RectangularShadow { anchors.fill: frame; radius: 26; blur: 60; spread: -4; offset.x: root.stage.lean.x * -8; offset.y: 18; color: Ui.light ? "#40402010" : Ui.glow(0.22) }
    Rectangle {
        id: frame
        anchors.fill: parent; radius: 26; color: "#0b090c"; border.color: Ui.line
        property real tx: root.stage.lean.x * 3
        property real ty: root.stage.lean.y * -2
        transform: [Rotation { origin.x: frame.width / 2; origin.y: frame.height / 2; axis { x: 0; y: 1; z: 0 } angle: frame.tx }, Rotation { origin.x: frame.width / 2; origin.y: frame.height / 2; axis { x: 1; y: 0; z: 0 } angle: frame.ty }]
        layer.enabled: true; layer.samples: 4; layer.effect: MultiEffect { maskEnabled: true; maskThresholdMin: 0.5; maskSpreadAtMin: 1; maskSource: hole }
        Item { id: hole; anchors.fill: parent; layer.enabled: true; visible: false; Rectangle { anchors.fill: parent; radius: 26 } }
        // Behind everything lies the file's own face, out of focus.
        Image { id: haze; anchors.fill: parent; visible: false; source: root.file ? Morph.face(root.file.id) : ""; fillMode: Image.PreserveAspectCrop; sourceSize.width: 160 }
        MultiEffect { anchors.fill: parent; source: haze; blurEnabled: true; blur: 1; blurMax: 48; brightness: -0.35; saturation: 0.2; opacity: haze.status === Image.Ready ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 300 } } }

        // ---- The two pictures
        component Look: Item {
            id: look
            property url picture
            anchors.fill: parent
            Image {
                width: parent.width; height: parent.height; source: look.picture; fillMode: Image.PreserveAspectFit; asynchronous: true; retainWhileLoading: true; mipmap: true; cache: false
                transform: Scale { origin.x: root.aim.x * look.width; origin.y: root.aim.y * look.height; xScale: root.near; yScale: root.near }
            }
        }
        Item {
            anchors.fill: parent; visible: root.pictures && String(kept.before) !== ""; opacity: Morph.trying && !root.both ? 0.45 : 1; Behavior on opacity { NumberAnimation { duration: 220 } }
            // While the next try is on its way the last one stays.
            QtObject { id: kept; property url before: ""; property url after: ""; property string of: ""
                readonly property var fresh: root.probe
                onFreshChanged: take()
                readonly property string whose: root.file?.id ?? ""
                onWhoseChanged: take()
                function take() { if (fresh?.before && fresh?.after) { before = fresh.before; after = fresh.after; of = whose } else if (whose !== of) { before = ""; after = ""; of = "" } } }
            Look { picture: kept.after }
            Item { width: parent.width * root.edge; height: parent.height; clip: true; Look { anchors.fill: undefined; width: frame.width; height: frame.height; picture: kept.before } }
            Rectangle { x: parent.width * root.edge - 1; width: 2; height: parent.height; color: "white"; opacity: 0.9 }
            Rectangle { x: parent.width * root.edge - 21; y: parent.height / 2 - 21; width: 42; height: 42; radius: 21; color: "white"; scale: pull.pressed ? 0.88 : pull.containsMouse ? 1.08 : 1; Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Row { anchors.centerIn: parent; spacing: -3; Repeater { model: ["left", "right"]; Image { required property string modelData; width: 18; height: 18; sourceSize: Qt.size(36, 36); source: "image://icon/" + modelData + "/2a1118" } } } }
        }
        // ---- No pictures to compare: the face and the two sizes
        Item {
            anchors.fill: parent; visible: !root.pictures || String(kept.before) === ""
            Cover { id: face; anchors.centerIn: parent; anchors.verticalCenterOffset: root.pictures ? 0 : -14; readonly property real tall: parent.height * (root.pictures ? 0.8 : 0.52); height: tall; width: root.pictures ? tall * 16 / 9 : tall; radius: 20; picture: root.file ? Morph.face(root.file.id) : ""; rim: 0.6; opacity: root.pictures ? 0.6 : 1 }
            Column { visible: !root.pictures && !!root.file && !root.file.error; anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.76; spacing: 8; width: Math.min(420, parent.width - 80)
                Repeater { model: root.file ? [[root.file.bytes, "#66ffffff"], [root.expected, Ui.red]] : []
                    Rectangle { required property var modelData; height: 8; radius: 4; color: modelData[1]; width: Math.max(8, parent.width * Math.min(1, modelData[0] / Math.max(1, root.file?.bytes ?? 1, root.expected))); Behavior on width { NumberAnimation { duration: 460; easing.type: Easing.OutCubic } } } } }
        }
        MouseArea {
            id: pull
            anchors.fill: parent; enabled: root.pictures && root.both; hoverEnabled: true; cursorShape: enabled ? Qt.SplitHCursor : Qt.ArrowCursor
            function to(x) { sweep.stop(); root.edge = Math.max(0, Math.min(1, x / width)) }
            onPressed: mouse => to(mouse.x)
            onPositionChanged: mouse => { if (pressed) to(mouse.x) }
            onWheel: wheel => { if (root.near < 1.05) root.aim = Qt.point(wheel.x / width, wheel.y / height); root.near = Math.max(1, Math.min(8, root.near * (wheel.angleDelta.y > 0 ? 1.35 : 0.74))) }
            onDoubleClicked: mouse => { root.aim = Qt.point(mouse.x / width, mouse.y / height); root.near = root.near > 1.05 ? 1 : 3 }
        }
        component Tag: Rectangle { property string text; width: said.implicitWidth + 24; height: 30; radius: 15; color: "#a6000000"; Text { id: said; anchors.centerIn: parent; text: parent.text; color: "white"; font.pixelSize: 13; font.weight: Font.DemiBold; textFormat: Text.PlainText; font.features: { "tnum": 1 } } }
        Tag { visible: !!root.file && !root.file.error; x: 16; y: 16; text: qsTr("Было ") + Sums.bytes(root.file?.bytes ?? 0) }
        Tag { visible: !!root.file && !root.file.error && root.expected > 0 && !Morph.wrong(root.file); anchors.right: parent.right; anchors.rightMargin: 16; y: 16; color: Qt.alpha(Ui.red, 0.86)
            text: (root.file?.state === "done" ? qsTr("Стало ") : qsTr("Станет ") + (root.probe?.bytes && !Morph.choice.limit ? "" : Morph.choice.limit ? qsTr("до ") : qsTr("около "))) + Sums.bytes(root.expected) + " · " + Sums.change(root.file?.bytes ?? 0, root.expected) }
        Tag { visible: root.near > 1.05; anchors.horizontalCenter: parent.horizontalCenter; y: 16; text: Math.round(root.near * 100) + "%" }
        // ---- What stands in the way
        Tag { visible: !!text; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: moment.visible ? 56 : 18; text: root.file ? Morph.wrong(root.file) || root.probe?.trouble || "" : "" }
        // The moment of the film that is compared.
        Item {
            id: moment
            visible: root.pictures && root.file?.kind === "video" && root.file.duration > 1 && !Morph.choice.copy && !Morph.busy && root.both
            anchors.bottom: parent.bottom; width: parent.width; height: 48
            Rectangle { anchors.fill: parent; gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: "#b0000000" } } }
            Text { x: 20; y: 19; color: "white"; font.pixelSize: 12; font.features: { "tnum": 1 }; text: Sums.clock(line.shown * (root.file?.duration ?? 0)) }
            Slide { id: line; x: 72; y: 17; width: parent.width - 96; clear: true; knob: 5; value: (Morph.second >= 0 ? Morph.second : root.probe?.second ?? 0) / Math.max(0.1, root.file?.duration ?? 1); hint: part => Sums.clock(part * (root.file?.duration ?? 0)); onMoved: part => Morph.glance(part * root.file.duration) }
        }
        // Trying: a light runs along the lower edge.
        Rectangle { visible: Morph.trying; anchors.bottom: parent.bottom; height: 3; width: parent.width * 0.25; color: Ui.red; NumberAnimation on x { running: Morph.trying; loops: Animation.Infinite; from: -frame.width * 0.25; to: frame.width; duration: 1300; easing.type: Easing.InOutQuad } }
    }
}

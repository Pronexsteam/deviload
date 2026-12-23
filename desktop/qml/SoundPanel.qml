import QtQuick
// The equaliser and the moods. The curve itself is what is dragged.
Panel {
    id: root
    title: qsTr("Звук")
    required property var stage
    tools: Press { visible: Tone.active; name: Tone.bypass ? "silent" : "sound"; on: !Tone.bypass; tip: Tone.bypass ? qsTr("Вернуть обработку") : qsTr("Сравнить: как было без неё"); onClicked: Tone.bypass = !Tone.bypass }
    Component.onCompleted: Ui.hears++
    Component.onDestruction: Ui.hears--
    FrameAnimation { running: root.visible && Music.playing; onTriggered: Beat.spread(root.stage.now, frameTime) }
    Item {
        id: field
        width: parent.width; height: 196
        function spot(n) { return Math.log(Tone.places[n] / 30) / Math.log(600) * width }
        function high(value) { return 85 - value / 15 * 71 }
        Rectangle { width: parent.width; height: 170; radius: 14; color: Ui.wash(0.05); border.color: Ui.line }
        ShaderEffect {
            id: hill
            width: parent.width; height: 170
            property var low: Beat.low
            property var high: Beat.high
            property size box: Qt.size(width, height)
            property real a: Tone.bands[0]; property real b: Tone.bands[1]; property real c: Tone.bands[2]; property real d: Tone.bands[3]; property real e: Tone.bands[4]; property real f: Tone.bands[5]
            Behavior on a { enabled: field.held !== 0; NumberAnimation { duration: 320; easing.type: Easing.OutCubic } } Behavior on b { enabled: field.held !== 1; NumberAnimation { duration: 320; easing.type: Easing.OutCubic } } Behavior on c { enabled: field.held !== 2; NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            Behavior on d { enabled: field.held !== 3; NumberAnimation { duration: 320; easing.type: Easing.OutCubic } } Behavior on e { enabled: field.held !== 4; NumberAnimation { duration: 320; easing.type: Easing.OutCubic } } Behavior on f { enabled: field.held !== 5; NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            readonly property var all: [a, b, c, d, e, f]
            property vector4d lows: Qt.vector4d(a, b, c, d)
            property vector2d highs: Qt.vector2d(e, f)
            property real on: Tone.bypass ? 0 : 1; Behavior on on { NumberAnimation { duration: 200 } }
            property color deep: Ui.deep
            property color red: Ui.red
            property color rest: Ui.wash(0.22)
            property color ink: Ui.ink
            fragmentShader: "/shaders/tone.frag.qsb"
        }
        property int held: -1
        property int near: -1
        function at(x) { let best = 0; for (let n = 1; n < 6; n++) if (Math.abs(spot(n) - x) < Math.abs(spot(best) - x)) best = n; return best }
        Repeater {
            model: 6
            Item {
                id: knob
                required property int index
                readonly property real value: hill.all[index]
                readonly property bool hot: field.held === index || field.held < 0 && field.near === index
                x: field.spot(index); y: field.high(value)
                Accessible.role: Accessible.Slider; Accessible.name: Tone.places[index] + qsTr(" Гц")
                Rectangle { anchors.centerIn: parent; width: knob.hot ? 20 : 13; height: width; radius: width / 2; color: Tone.bypass ? Ui.soft : Ui.red; border.width: 2.5; border.color: Ui.light ? "white" : "#fff4f6"; Behavior on width { SpringAnimation { spring: 5; damping: 0.34 } } }
                Text { visible: knob.hot; x: Math.max(4 - knob.x, Math.min(field.width - knob.x - width - 4, -width / 2)); y: knob.y < 40 ? 14 : -32; text: (Tone.bands[knob.index] > 0 ? "+" : "") + String(Tone.bands[knob.index]).replace(".", qsTr(",")) + qsTr(" дБ"); color: Ui.ink; font.pixelSize: 12; font.weight: Font.DemiBold }
            }
        }
        Repeater { model: 6; Text { required property int index; x: field.spot(index) - width / 2; y: 176; text: Tone.places[index] < 1000 ? Tone.places[index] : String(Tone.places[index] / 1000).replace(".", qsTr(",")) + qsTr("к"); color: field.near === index ? Ui.ink : Ui.soft; font.pixelSize: 12 } }
        MouseArea {
            width: parent.width; height: 170; hoverEnabled: true; preventStealing: true; cursorShape: pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor
            property real from: 0
            onPressed: mouse => { field.held = field.at(mouse.x); const dot = field.high(Tone.bands[field.held]); from = Math.abs(mouse.y - dot) < 16 ? mouse.y - dot : 0; move(mouse.y) }
            onPositionChanged: mouse => { field.near = field.at(mouse.x); if (pressed) move(mouse.y) }
            onReleased: field.held = -1
            onExited: field.near = -1
            onDoubleClicked: mouse => { Tone.lift(field.at(mouse.x), 0); field.held = -1 }
            onWheel: event => Tone.lift(field.at(event.x), Tone.bands[field.at(event.x)] + (event.angleDelta.y > 0 ? 1 : -1))
            // Nothing is easy to find: it holds a little.
            function move(y) { const value = (85 - y + from) / 71 * 15; Tone.lift(field.held, Math.abs(value) < 0.6 ? 0 : value) }
        }
    }
    Grid {
        id: shelf
        columns: 3; spacing: 8; width: parent.width
        Repeater { model: Tone.presets; Panel.Tile { required property var modelData; width: (shelf.width - 16) / 3; height: 40; name: modelData[1]; on: Tone.now === modelData[0]; onClicked: Tone.set_(modelData[2].slice()) } }
        Repeater { model: Tone.own; Panel.Tile { id: mine; required property var modelData; width: (shelf.width - 16) / 3; height: 40; name: modelData.name; on: Tone.now === modelData.name; onClicked: Tone.set_(Array.from(modelData.bands))
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => Ui.menu(null, { choices: () => [["trash", qsTr("Удалить «") + mine.modelData.name + "»", () => Tone.drop(mine.modelData.name)]] }, mine.mapToItem(null, point.position)) } } }
    }
    Pill { visible: !Tone.flat && !Tone.now; name: "plus"; label: qsTr("Сохранить этот звук"); onClicked: Tone.save() }
    Panel.Head { text: qsTr("Диджей") }
    Grid {
        id: booth
        columns: 2; spacing: 8; width: parent.width
        Panel.Tile { width: (booth.width - 8) / 2; name: qsTr("Диджей в эфире"); note: qsTr("Голос между песнями"); on: Dj.on; Accessible.role: Accessible.CheckBox; onClicked: Dj.toggle() }
        Panel.Tile { width: (booth.width - 8) / 2; name: qsTr("Диджей-микс"); note: qsTr("Песни сходятся в такт"); on: Music.mixing; Accessible.role: Accessible.CheckBox; onClicked: Music.mixing = !Music.mixing }
    }
    Panel.Head { visible: Dj.on; text: qsTr("Как часто говорить") }
    Chips { visible: Dj.on; readonly property var all: ["rare", "sometimes", "often"]; side: 36; labels: [qsTr("Редко"), qsTr("Иногда"), qsTr("Часто")]; at: all.indexOf(Dj.often); onPicked: index => Dj.often = all[index] }
    Panel.Head { text: qsTr("Настроение") }
    Grid {
        id: feels
        columns: 2; spacing: 8; width: parent.width
        Repeater { model: Tone.moods; Panel.Tile { required property var modelData; width: (feels.width - 8) / 2; name: modelData[1]; note: modelData[2]; on: Tone.worn === modelData[0]; onClicked: Tone.feelAs(modelData[0]) } }
    }
    component Aside: Text { width: parent.width; wrapMode: Text.Wrap; color: Ui.soft; font.pixelSize: 12 }
    Aside { visible: Tone.visiting; text: qsTr("Настроение и скорость сейчас выбирает хозяин комнаты. Ваши вернутся, когда вы выйдете.") }
    Aside { visible: Room.mode === "host" && !Tone.steady; text: qsTr("Все в комнате слышат это настроение и эту скорость вместе с вами.") }
    Aside { visible: Tone.steady; text: qsTr("В комнате есть друг со старой версией Deviload. Пока он не обновится, скорость у всех обычная.") }
    Panel.Head { text: qsTr("Скорость, голос остаётся своим") }
    Chips { readonly property var all: [0.75, 1, 1.25, 1.5]; side: 36; labels: all.map(one => String(one).replace(".", qsTr(",")) + "×"); at: all.indexOf(Music.speed); onPicked: index => Music.hurry(all[index]) }
    Panel.Turn { name: qsTr("Проматывать тишину"); note: qsTr("Долгие паузы в песне проходят быстро"); on: Tone.quick; onFlipped: Tone.quick = !Tone.quick }
}

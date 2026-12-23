import QtQuick
// Only for showing the idea: a drawn desktop with icons and a taskbar over the scene, stepped frame by frame.
Rectangle {
    id: root
    width: 1600; height: 900; z: 9999; color: "#0b0d12"; clip: true
    property real t: 0
    property string to
    property QtObject clock: QtObject { property real time: 40 + root.t; property real beat: root.level(root.t); property point lean: Qt.point(Math.sin(root.t * 0.5) * 0.08, 0); property bool gazing: true; property bool scenic: true; property var live: null }
    readonly property real drop: 5.5
    readonly property var kicks: { const all = []; for (let k = 1.5; k < 9; k += 0.5) if (k < 5 || k >= drop) all.push([k, k >= drop ? 1 : 0.42]); return all }
    function level(t) { let best = 0; for (const one of kicks) if (t >= one[0]) best = Math.max(best, one[1] * Math.exp(-(t - one[0]) * 6.5)); return best }
    function smooth(a, b, x) { const v = Math.max(0, Math.min(1, (x - a) / (b - a))); return v * v * (3 - 2 * v) }
    readonly property var last: kicks.filter(one => one[0] <= t).slice(-4).reverse()
    readonly property var lines: [[1.9, 3.2, qsTr("Город гаснет, и мы вдвоём")], [3.5, 4.9, qsTr("Слышишь, как бьётся ночь?")]]
    readonly property var now: lines.find(one => t >= one[0] - 0.2 && t < one[1] + 0.35) ?? null
    function age(n) { return last[n] ? t - last[n][0] : -1 }
    function power(n) { return last[n] ? last[n][1] : 0 }
    Rectangle { anchors.fill: parent; gradient: Gradient { GradientStop { position: 0; color: "#1b2433" } GradientStop { position: 1; color: "#0a0d14" } } }
    Outside {
        anchors.fill: parent; stage: root.clock
        awake: root.smooth(0.5, 1.7, root.t) * (root.t < root.drop ? 1 - 0.55 * root.smooth(4.95, 5.3, root.t) : 1)
        flash: root.t >= root.drop ? Math.exp(-(root.t - root.drop) * 3.2) : 0
        ages: Qt.vector4d(root.age(0), root.age(1), root.age(2), root.age(3))
        powers: Qt.vector4d(root.power(0), root.power(1), root.power(2), root.power(3))
        line: root.now ? root.now[2] : ""
        said: root.now ? Math.max(0, Math.min(1, (root.t - root.now[0]) / (root.now[1] - root.now[0]))) : 0
        lineShown: root.now ? root.smooth(root.now[0] - 0.2, root.now[0] + 0.1, root.t) * (1 - root.smooth(root.now[1] + 0.1, root.now[1] + 0.35, root.t)) : 0
    }
    Column {
        x: 22; y: 22; spacing: 20
        Repeater {
            model: [[qsTr("Этот компьютер"), "#5aa7ff", "tv"], [qsTr("Корзина"), "#8794a8", "trash"], [qsTr("Музыка"), "#e6a92e", "folder"], [qsTr("Отпуск 2026"), "#e6a92e", "folder"], [qsTr("Заметки"), "#6f7f96", "pen"], ["DevilMusic", "#ff4262", "note"]]
            Column { required property var modelData; width: 104; spacing: 6
                Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 50; height: 50; radius: 12; color: modelData[1]; Icon { anchors.centerIn: parent; name: modelData[2]; side: 28; ink: "white" } }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: modelData[0]; color: "white"; font.pixelSize: 13; style: Text.Raised; styleColor: "#a0000000" } }
        }
    }
    Rectangle {
        anchors.bottom: parent.bottom; width: parent.width; height: 50; color: "#b0151820"
        Rectangle { width: parent.width; height: 1; color: "#22ffffff" }
        Row { anchors.centerIn: parent; spacing: 14; Repeater { model: ["#4aa3ff", "#e8edf5", "#ffcf5a", "#53d3a0", "#ff4262"]; Rectangle { required property string modelData; width: 30; height: 30; radius: 10; color: modelData } } }
        Column { anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter; Text { anchors.right: parent.right; text: "22:47"; color: "white"; font.pixelSize: 13 } Text { text: "22.12.2026"; color: "white"; font.pixelSize: 13 } }
    }
    function take(n, from, count, fps) {
        if (n >= count) return
        t = from + n / fps
        Qt.callLater(() => root.grabToImage(picture => { picture.saveToFile(to + String(n).padStart(4, "0") + ".jpg"); take(n + 1, from, count, fps) }))
    }
}

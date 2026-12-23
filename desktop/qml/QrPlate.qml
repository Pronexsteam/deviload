import QtQuick
// A code for the phone's camera, on white whatever the theme is.
Item {
    id: plate
    property var code: []
    property bool on: true
    Rectangle { anchors.fill: parent; radius: 20; color: "white"; opacity: plate.on ? 1 : 0.14; Behavior on opacity { NumberAnimation { duration: 300 } } }
    Canvas {
        id: sheet
        readonly property var code: plate.code
        anchors.fill: parent; anchors.margins: 26; visible: plate.on; renderStrategy: Canvas.Cooperative
        onCodeChanged: requestPaint()
        onPaint: {
            const c = getContext("2d"), n = code.length; c.reset(); if (!n) return
            const e = width / n, eye = (x, y) => x < 7 && (y < 7 || y >= n - 7) || x >= n - 7 && y < 7
            c.fillStyle = "#140a0e"
            // Neighbours flow together and only free ends are round; the three eyes stay square. Separate dots and
            // round eyes look nicer still, but a camera reads them one time in nine.
            for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) {
                if (!code[y][x]) continue
                if (eye(x, y)) { c.fillRect(x * e, y * e, e + 0.4, e + 0.4); continue }
                c.beginPath(); c.arc((x + 0.5) * e, (y + 0.5) * e, e * 0.5, 0, 6.2832); c.fill()
                if (code[y][x + 1]) c.fillRect((x + 0.5) * e, y * e, e, e)
                if (y + 1 < n && code[y + 1][x]) c.fillRect(x * e, (y + 0.5) * e, e, e)
            }
        }
    }
}

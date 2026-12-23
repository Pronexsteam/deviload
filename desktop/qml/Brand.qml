import QtQuick
import QtQuick.Shapes
// The signs people look for: YouTube's red plate and Spotify's green circle.
Item {
    id: root
    property string service
    property real side: 24
    width: side; height: side
    Rectangle { visible: root.service === "youtube"; anchors.centerIn: parent; width: root.side; height: root.side * 0.7; radius: root.side * 0.19; color: "#ff0033"
        Shape { anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
            ShapePath { strokeWidth: 0; strokeColor: "transparent"; fillColor: "white"; startX: root.side * 0.4; startY: root.side * 0.2; PathLine { x: root.side * 0.66; y: root.side * 0.35 } PathLine { x: root.side * 0.4; y: root.side * 0.5 } PathLine { x: root.side * 0.4; y: root.side * 0.2 } } } }
    Rectangle { visible: root.service === "spotify"; anchors.fill: parent; radius: width / 2; color: "#1ed760"
        component Arc: ShapePath { property real a; property real b; property real y0; property real y1; property real lift; strokeColor: "#0b0b0b"; fillColor: "transparent"; capStyle: ShapePath.RoundCap; startX: root.side * a; startY: root.side * y0
            PathQuad { x: root.side * b; y: root.side * y1; controlX: root.side * (a + b) / 2; controlY: root.side * lift } }
        Shape { anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
            Arc { a: 0.23; b: 0.79; y0: 0.36; y1: 0.41; lift: 0.24; strokeWidth: root.side * 0.095 }
            Arc { a: 0.26; b: 0.73; y0: 0.525; y1: 0.565; lift: 0.42; strokeWidth: root.side * 0.08 }
            Arc { a: 0.29; b: 0.67; y0: 0.675; y1: 0.71; lift: 0.59; strokeWidth: root.side * 0.065 } } }
}

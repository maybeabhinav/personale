import QtQuick
import QtQuick.Shapes

Shape {
    id: ring
    property real value: 0
    property color color: Theme.accent
    property int thickness: 4
    implicitWidth: 64
    implicitHeight: 64
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
        strokeWidth: ring.thickness
        strokeColor: Theme.secondary
        fillColor: "transparent"
        PathAngleArc {
            centerX: ring.width / 2
            centerY: ring.height / 2
            radiusX: (ring.width - ring.thickness) / 2
            radiusY: radiusX
            startAngle: 0
            sweepAngle: 360
        }
    }
    ShapePath {
        strokeWidth: ring.thickness
        strokeColor: ring.value > 0 ? ring.color : "transparent"
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        PathAngleArc {
            centerX: ring.width / 2
            centerY: ring.height / 2
            radiusX: (ring.width - ring.thickness) / 2
            radiusY: radiusX
            startAngle: -90
            sweepAngle: 360 * Math.min(1, ring.value)
        }
    }
}

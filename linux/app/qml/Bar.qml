import QtQuick

Rectangle {
    id: bar
    property real value: 0
    property color fill: Theme.primary
    implicitHeight: Theme.bar
    radius: height / 2
    color: Theme.secondary
    Rectangle {
        width: bar.value > 0 ? Math.max(bar.height, parent.width * Math.min(1, bar.value)) : 0
        height: parent.height
        radius: parent.radius
        color: bar.fill
    }
}

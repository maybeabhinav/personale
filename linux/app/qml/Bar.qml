import QtQuick

Rectangle {
    id: bar
    property real value: 0
    property color fill: Theme.primary
    implicitHeight: 6
    radius: 3
    color: Theme.secondary
    Rectangle {
        width: bar.value > 0 ? Math.max(bar.height, parent.width * Math.min(1, bar.value)) : 0
        height: parent.height
        radius: parent.radius
        color: bar.fill
        Behavior on width {
            NumberAnimation {
                duration: Theme.calm
                easing.type: Theme.easing
            }
        }
    }
}

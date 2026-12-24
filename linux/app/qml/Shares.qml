import QtQuick

/** One bar with the parts of a time in the colors of their owners. Each part has { color, isSplit, seconds }. */
Rectangle {
    id: root
    property var parts: []
    property real whole: parts.reduce((sum, part) => sum + part.seconds, 0)
    implicitHeight: Theme.bar
    radius: height / 2
    color: Theme.secondary
    Row {
        Repeater {
            model: root.parts
            Rectangle {
                required property var modelData
                width: root.width * modelData.seconds / Math.max(1, root.whole)
                height: root.height
                radius: height / 2
                color: modelData.color
                Split {
                    visible: !!parent.modelData.isSplit
                }
            }
        }
    }
}

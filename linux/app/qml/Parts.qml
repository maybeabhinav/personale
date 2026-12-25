import QtQuick

/** Words with a separator between them. When they are too long, no separator stands before the dots. */
Item {
    id: root
    property string line
    property int size: Theme.small
    readonly property alias isCut: whole.truncated
    implicitWidth: whole.implicitWidth
    implicitHeight: whole.implicitHeight
    Label {
        id: whole
        width: parent.width
        opacity: truncated ? 0 : 1
        text: root.line
        color: Theme.muted
        font.pixelSize: root.size
    }
    Loader {
        active: whole.truncated
        sourceComponent: Label {
            text: metrics.font && metrics.elidedText(root.line, Text.ElideRight, root.width).replace(/[\s·,]+…$/, "…")
            color: Theme.muted
            font: whole.font
            FontMetrics {
                id: metrics
                font: whole.font
            }
        }
    }
}

import QtQuick
import QtQuick.Templates as T

T.ToolTip {
    id: tip
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: -height - 6
    delay: 400
    margins: 8
    padding: 8
    topPadding: 6
    bottomPadding: 6
    implicitWidth: contentItem.implicitWidth + leftPadding + rightPadding
    implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
    contentItem: Label {
        text: tip.text
        font.pixelSize: Theme.small
        elide: Text.ElideNone
    }
    background: Rectangle {
        color: Theme.secondary
        border.color: Theme.strongBorder
        radius: Theme.controlRadius
    }
}

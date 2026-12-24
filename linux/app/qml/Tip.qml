import QtQuick
import QtQuick.Templates as T

T.ToolTip {
    id: tip
    property Hint hint
    readonly property Hint wanted: Session.hint
    parent: hint?.parent ?? null
    text: hint?.text ?? ""
    delay: hint?.delay ?? 0
    x: !parent ? 0 : hint?.beside ? parent.width + 8 : Math.round((parent.width - width) / 2)
    y: !parent ? 0 : hint?.beside ? (parent.height - height) / 2 : -height - 6
    margins: 8
    padding: 8
    topPadding: 6
    bottomPadding: 6
    implicitWidth: contentItem.implicitWidth + leftPadding + rightPadding
    implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
    onWantedChanged: {
        close()
        hint = wanted
        if (hint)
            open()
    }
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

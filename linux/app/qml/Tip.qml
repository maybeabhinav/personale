import QtQuick
import QtQuick.Templates as T

T.ToolTip {
    id: tip
    property Hint hint
    readonly property Hint wanted: Session.hint
    parent: hint?.parent ?? null
    text: hint?.text ?? ""
    delay: hint?.delay ?? 0
    x: !parent ? 0 : hint?.beside ? parent.width + Theme.snug : Math.round((parent.width - width) / 2)
    y: !parent ? 0 : hint?.beside ? (parent.height - height) / 2 : -height - Theme.snug
    margins: Theme.snug
    padding: Theme.snug
    topPadding: Theme.tight
    bottomPadding: Theme.tight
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
    background: Surface {
        radius: Theme.controlRadius
    }
}

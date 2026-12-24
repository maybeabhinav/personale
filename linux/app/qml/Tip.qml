import QtQuick
import QtQuick.Templates as T

T.ToolTip {
    id: tip
    property Hint hint
    readonly property Hint wanted: Session.hint
    parent: hint?.parent ?? null
    text: hint?.text ?? ""
    /** From one control to the next there is no wait. */
    property real closedAt: 0
    delay: Date.now() - closedAt < 300 ? 0 : hint?.delay ?? 0
    x: !parent ? 0 : hint?.beside ? parent.width + Theme.snug : Math.round((parent.width - width) / 2)
    y: !parent ? 0 : hint?.beside ? (parent.height - height) / 2 : -height - Theme.snug
    margins: Theme.snug
    padding: Theme.snug
    topPadding: Theme.tight
    bottomPadding: Theme.tight
    implicitWidth: contentItem.implicitWidth + leftPadding + rightPadding
    implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
    onWantedChanged: {
        if (opened)
            closedAt = Date.now()
        close()
        hint = wanted
        if (hint)
            open()
    }
    contentItem: Row {
        spacing: Theme.snug
        Label {
            visible: text !== ""
            text: tip.text
            font.pixelSize: Theme.small
            elide: Text.ElideNone
        }
        KeyCap {
            text: tip.hint?.keys ?? ""
        }
    }
    background: Surface {
        radius: Theme.controlRadius
    }
}

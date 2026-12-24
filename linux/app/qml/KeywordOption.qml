import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

T.AbstractButton {
    id: option
    property string effect
    Layout.fillWidth: true
    implicitHeight: Math.max(32, effectLabel.implicitHeight + 14)
    focusPolicy: Qt.TabFocus
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }
    background: Rectangle {
        radius: Theme.controlRadius
        color: option.checked ? Theme.secondary : option.hovered ? Theme.raised : "transparent"
        FocusRing {
            control: option
        }
    }
    contentItem: RowLayout {
        spacing: 10
        Rectangle {
            Layout.leftMargin: 8
            implicitWidth: 14
            implicitHeight: 14
            radius: 7
            color: "transparent"
            border.width: option.checked ? 4 : 1
            border.color: option.checked ? Theme.primaryText : Theme.strongBorder
        }
        Label {
            Layout.fillWidth: true
            text: option.text
        }
        Label {
            id: effectLabel
            Layout.rightMargin: 8
            horizontalAlignment: Text.AlignRight
            wrapMode: Text.WordWrap
            Layout.maximumWidth: option.width * 0.6
            text: option.effect
            color: Theme.muted
        }
    }
}

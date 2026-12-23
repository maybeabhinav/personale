import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

T.AbstractButton {
    id: item
    property bool compact
    property string label
    property string glyph
    property string keys
    Layout.fillWidth: true
    implicitHeight: 34
    focusPolicy: Qt.TabFocus
    Accessible.name: label
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }
    background: Rectangle {
        radius: Theme.radius
        color: item.checked ? Theme.fade(Theme.primary, 0.2) : item.hovered ? Theme.raised : "transparent"
        FocusRing {
            control: item
        }
    }
    contentItem: Item {
        Icon {
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            name: item.glyph
            color: item.checked ? Theme.primaryText : item.hovered ? Theme.text : Theme.muted
        }
        Label {
            x: 36
            visible: !item.compact
            anchors.verticalCenter: parent.verticalCenter
            text: item.label
            color: item.checked || item.hovered ? Theme.text : Theme.soft
            font.weight: item.checked ? Font.Medium : Font.Normal
        }
        Label {
            anchors.right: parent.right
            anchors.rightMargin: 10
            visible: !item.compact && item.hovered
            anchors.verticalCenter: parent.verticalCenter
            text: item.keys
            color: Theme.muted
            font.pixelSize: Theme.small
        }
    }
    Hint {
        visible: item.compact && item.hovered
        x: item.width + 8
        y: (item.height - height) / 2
        text: item.label + "   " + item.keys
    }
}

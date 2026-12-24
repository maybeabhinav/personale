import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

T.AbstractButton {
    id: item
    property bool compact
    property string label
    property string glyph
    property string keys
    property bool showsKeys: hovered
    Layout.fillWidth: true
    implicitHeight: Theme.rowHeight
    focusPolicy: Qt.TabFocus
    Accessible.name: label
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }
    background: RowFill {
        control: item
        current: false
        marked: item.checked
    }
    contentItem: Item {
        Icon {
            x: Theme.gap - Theme.line
            anchors.verticalCenter: parent.verticalCenter
            name: item.glyph
            color: item.checked ? Theme.primaryText : item.hovered ? Theme.text : Theme.muted
        }
        Label {
            x: Theme.wide + Theme.tight
            visible: !item.compact
            anchors.verticalCenter: parent.verticalCenter
            text: item.label
            color: item.checked || item.hovered ? Theme.text : Theme.soft
        }
        KeyCap {
            anchors.right: parent.right
            anchors.rightMargin: Theme.gap
            visible: !item.compact && item.showsKeys
            anchors.verticalCenter: parent.verticalCenter
            text: item.keys
        }
    }
    Hint {
        visible: item.compact && (item.hovered || item.visualFocus)
        beside: true
        text: item.label
        keys: item.keys
    }
}

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

T.AbstractButton {
    id: root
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
        control: root
        current: false
        marked: root.checked
    }
    contentItem: Item {
        Icon {
            x: Theme.gap - Theme.line
            anchors.verticalCenter: parent.verticalCenter
            name: root.glyph
            color: root.checked ? Theme.primaryText : root.hovered ? Theme.text : Theme.muted
        }
        Label {
            x: Theme.wide + Theme.tight
            visible: !root.compact
            anchors.verticalCenter: parent.verticalCenter
            text: root.label
            color: root.checked || root.hovered ? Theme.text : Theme.soft
        }
        Loader {
            anchors.right: parent.right
            anchors.rightMargin: Theme.gap
            active: !root.compact && root.showsKeys
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: KeyCap {
                text: root.keys
            }
        }
    }
    Hint {
        visible: root.compact && (root.hovered || root.visualFocus)
        beside: true
        text: root.label
        keys: root.keys
    }
}

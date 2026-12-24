import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

T.AbstractButton {
    id: option
    property string effect
    property string keys
    Layout.fillWidth: true
    implicitHeight: Math.max(Theme.rowHeight, implicitContentHeight)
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
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: 9
            Layout.leftMargin: 8
            implicitWidth: 14
            implicitHeight: 14
            radius: 7
            color: "transparent"
            border.width: option.checked ? 4 : 1
            border.color: option.checked ? Theme.primaryText : Theme.strongBorder
        }
        KeyCap {
            text: option.keys
        }
        GridLayout {
            id: texts
            readonly property bool isStacked: words.implicitWidth + effectLabel.implicitWidth + (option.keys ? 86 : 60) > option.width
            Layout.fillWidth: true
            Layout.rightMargin: 8
            Layout.topMargin: 7
            Layout.bottomMargin: 7
            columns: isStacked ? 1 : 2
            columnSpacing: 10
            rowSpacing: 2
            Label {
                id: words
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: option.text
                color: option.enabled ? Theme.text : Theme.muted
            }
            Label {
                id: effectLabel
                visible: text !== ""
                Layout.fillWidth: texts.isStacked
                wrapMode: Text.WordWrap
                text: option.effect
                color: Theme.muted
            }
        }
    }
}

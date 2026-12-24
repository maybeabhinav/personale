import QtQuick
import QtQuick.Layouts

RowButton {
    id: option
    property string effect
    property string keys
    implicitHeight: Math.max(Theme.rowHeight, implicitContentHeight)
    contentItem: RowLayout {
        spacing: Theme.gap
        Rectangle {
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: (Theme.rowHeight - height) / 2
            implicitWidth: Theme.smallIcon
            implicitHeight: Theme.smallIcon
            radius: height / 2
            color: Theme.clear
            border.width: option.checked ? 4 : 1
            border.color: option.checked ? Theme.primaryText : Theme.strongBorder
        }
        KeyCap {
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: (Theme.rowHeight - height) / 2
            text: option.keys
        }
        GridLayout {
            id: texts
            readonly property bool isStacked: words.implicitWidth + effectLabel.implicitWidth + (option.keys ? 80 : 54) > option.width
            Layout.fillWidth: true
            Layout.topMargin: Theme.snug
            Layout.bottomMargin: Theme.snug
            columns: isStacked ? 1 : 2
            columnSpacing: Theme.gap
            rowSpacing: 0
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

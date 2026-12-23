import QtQuick
import QtQuick.Templates as T

Rectangle {
    id: root
    property var options: []
    property string value
    signal picked(string value)

    implicitWidth: row.implicitWidth + 6
    implicitHeight: Theme.controlHeight
    radius: Theme.controlRadius + 1
    color: Theme.raised

    Row {
        id: row
        anchors.centerIn: parent
        Repeater {
            model: root.options
            T.Button {
                id: option
                required property var modelData
                text: modelData.label
                checked: root.value === modelData.value
                implicitWidth: label.implicitWidth + 24
                implicitHeight: Theme.controlHeight - 6
                focusPolicy: Qt.TabFocus
                onClicked: root.picked(modelData.value)
                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                }
                contentItem: Label {
                    id: label
                    text: option.text
                    color: option.checked || option.hovered ? Theme.text : Theme.muted
                    font.weight: Font.Medium
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: Theme.controlRadius - 2
                    color: option.checked ? Theme.hover : "transparent"
                    FocusRing {
                        control: option
                    }
                }
            }
        }
    }
}

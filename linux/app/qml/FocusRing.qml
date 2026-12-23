import QtQuick
import QtQuick.Templates as T

Rectangle {
    required property T.Control control
    anchors.fill: parent
    anchors.margins: -2
    radius: Theme.controlRadius + 2
    color: "transparent"
    border.width: 2
    border.color: Theme.primaryText
    visible: control.visualFocus
}

import QtQuick
import QtQuick.Templates as T

Rectangle {
    required property T.Control control
    anchors.fill: parent
    anchors.margins: -Theme.ring
    readonly property int inner: (parent as Rectangle)?.radius ?? 0
    radius: inner ? inner + Theme.ring : 0
    color: Theme.clear
    border.width: Theme.ring
    border.color: Theme.primaryText
    visible: control.visualFocus
}

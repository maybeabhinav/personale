import QtQuick

/** The key that does the same as the button it is in. */
Rectangle {
    id: cap
    property alias text: label.text
    property color ink: Theme.soft
    visible: text !== ""
    implicitWidth: Math.max(implicitHeight, label.implicitWidth + Theme.snug)
    implicitHeight: Theme.icon
    radius: Theme.innerRadius
    color: Theme.clear
    border.color: Theme.fade(ink, 0.5)
    Label {
        id: label
        anchors.centerIn: parent
        color: cap.ink
        font.pixelSize: Theme.small
    }
}

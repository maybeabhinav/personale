import QtQuick

/** The key that does the same as the button it is in. */
Rectangle {
    id: cap
    property alias text: label.text
    property color ink: Theme.muted
    visible: text !== ""
    implicitWidth: Math.max(implicitHeight, label.implicitWidth + 8)
    implicitHeight: 16
    radius: 3
    color: Theme.fade(ink, 0.16)
    Label {
        id: label
        anchors.centerIn: parent
        color: cap.ink
        font.pixelSize: Theme.label
        font.weight: Font.Medium
    }
}

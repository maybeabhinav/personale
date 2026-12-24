import QtQuick

/** The line through the color of a client that shares it with another one. */
Rectangle {
    property bool isUpright: false
    anchors.centerIn: parent
    width: isUpright ? Theme.ring : parent.width
    height: isUpright ? parent.height : Theme.ring
    color: Theme.card
}

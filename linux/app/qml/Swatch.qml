import QtQuick

/** The dot in the color of a client or a category. A hollow one is a proposal or nobody. */
Rectangle {
    property color tint: Theme.strongBorder
    property bool hollow: false
    property bool isSplit: false
    implicitWidth: Theme.dot
    implicitHeight: Theme.dot
    width: Theme.dot
    height: Theme.dot
    radius: Theme.dot / 2
    color: hollow ? Theme.clear : tint
    border.width: hollow ? Theme.line : 0
    border.color: tint
    Split {
        visible: parent.isSplit
    }
}

import QtQuick

/** The edge of a field in each state. */
Rectangle {
    required property bool isActive
    required property bool isHovered
    property bool isWrong: false
    radius: Theme.controlRadius
    color: Theme.raised
    border.width: isActive || isWrong ? Theme.ring : Theme.line
    border.color: isWrong ? Theme.destructive : isActive ? Theme.primaryText : isHovered ? Theme.muted : Theme.strongBorder
}

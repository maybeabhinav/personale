import QtQuick
import QtQuick.Templates as T

/** The background of a row in each state. */
Rectangle {
    id: fill
    property T.AbstractButton control: null
    property bool hovered: control?.hovered ?? false
    property bool pressed: control?.down ?? false
    property bool current: control?.checked ?? false
    property bool marked: false
    radius: Theme.controlRadius
    color: marked ? Theme.marked : pressed ? Theme.hover : current ? Theme.secondary : hovered ? Theme.raised : Theme.clear
    border.width: marked && current ? Theme.line : 0
    border.color: Theme.primaryText
    FocusRing {
        visible: fill.control?.visualFocus ?? false
        control: fill.control
    }
}

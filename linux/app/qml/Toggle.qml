import QtQuick
import QtQuick.Templates as T

T.Switch {
    id: toggle
    implicitWidth: 36
    implicitHeight: 24
    focusPolicy: Qt.TabFocus
    opacity: enabled ? 1 : 0.5
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }
    indicator: Rectangle {
        y: 2
        width: 36
        height: 20
        radius: 10
        color: toggle.checked ? Theme.primary : Theme.isLight ? Theme.strongBorder : Theme.hover
        border.color: toggle.checked ? Theme.primary : Theme.strongBorder
        Rectangle {
            x: toggle.checked ? 18 : 2
            y: 2
            width: 16
            height: 16
            radius: 8
            color: toggle.checked ? Theme.primaryInk : Theme.isLight ? Theme.card : Theme.text
            Behavior on x {
                NumberAnimation {
                    duration: Theme.quick
                    easing.type: Theme.easing
                }
            }
        }
        FocusRing {
            control: toggle
            radius: 12
        }
    }
}

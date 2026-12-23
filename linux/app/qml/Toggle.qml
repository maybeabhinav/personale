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
        color: toggle.checked ? Theme.primary : Theme.hover
        border.color: toggle.checked ? Theme.primary : Theme.strongBorder
        Rectangle {
            x: toggle.checked ? 18 : 2
            y: 2
            width: 16
            height: 16
            radius: 8
            color: toggle.checked ? Theme.primaryInk : Theme.text
            Behavior on x {
                NumberAnimation {
                    duration: 120
                    easing.type: Easing.OutCubic
                }
            }
        }
        FocusRing {
            control: toggle
            radius: 12
        }
    }
}

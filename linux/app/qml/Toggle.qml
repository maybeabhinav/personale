import QtQuick
import QtQuick.Templates as T

T.Switch {
    id: toggle
    implicitWidth: 36
    implicitHeight: Theme.smallHeight
    focusPolicy: Qt.TabFocus
    opacity: enabled ? 1 : 0.5
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }
    indicator: Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: toggle.width
        height: 20
        radius: height / 2
        color: toggle.checked ? (toggle.down ? Theme.primaryPressed : toggle.hovered ? Theme.primaryHover : Theme.primary) : toggle.down || toggle.hovered ? Theme.hover : Theme.secondary
        border.color: toggle.checked ? Theme.primaryText : Theme.strongBorder
        Rectangle {
            x: toggle.checked ? parent.width - width - y : y
            y: (parent.height - height) / 2
            width: Theme.smallIcon
            height: width
            radius: width / 2
            color: toggle.checked ? Theme.primaryInk : Theme.soft
            Behavior on x {
                NumberAnimation {
                    duration: Theme.motion
                    easing.type: Theme.easing
                }
            }
        }
        FocusRing {
            control: toggle
        }
    }
}

import QtQuick
import QtQuick.Templates as T

/** A choice of a form that counts when the form is saved. A Toggle counts at once. */
T.CheckBox {
    id: box
    implicitWidth: indicator.width + leftPadding + label.implicitWidth
    implicitHeight: Theme.smallHeight
    leftPadding: text ? indicator.width + Theme.gap : 0
    focusPolicy: Qt.TabFocus
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }
    indicator: Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.icon
        height: Theme.icon
        radius: Theme.innerRadius
        color: box.checked ? (box.hovered ? Theme.primaryHover : Theme.primary) : box.hovered ? Theme.hover : Theme.secondary
        border.color: box.checked ? Theme.primaryText : Theme.strongBorder
        Icon {
            anchors.centerIn: parent
            visible: box.checked
            name: "check"
            size: Theme.smallIcon
            color: Theme.primaryInk
        }
        FocusRing {
            control: box
        }
    }
    contentItem: Label {
        id: label
        text: box.text
        verticalAlignment: Text.AlignVCenter
    }
}

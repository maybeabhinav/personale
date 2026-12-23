import QtQuick
import QtQuick.Templates as T

T.Button {
    id: button
    property string glyph
    property bool primary: false
    property bool quiet: false
    property bool danger: false
    property string hint
    readonly property int iconSpace: glyph === "" ? 0 : text === "" ? 15 : 21
    readonly property color ink: primary ? Theme.primaryInk : danger ? Theme.destructive : quiet && !hovered ? Theme.soft : Theme.text

    implicitHeight: Theme.controlHeight
    implicitWidth: Math.max(implicitHeight, iconSpace + Math.ceil(label.implicitWidth) + leftPadding + rightPadding)
    leftPadding: text ? 12 : 0
    rightPadding: text ? 12 : 0
    opacity: enabled ? 1 : 0.5
    focusPolicy: Qt.StrongFocus
    font.pixelSize: Theme.body
    Accessible.name: text || hint
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }

    contentItem: Item {
        Row {
            id: row
            anchors.centerIn: parent
            spacing: 6
            Icon {
                visible: button.glyph !== ""
                name: button.glyph
                color: button.ink
                size: 15
                anchors.verticalCenter: parent.verticalCenter
            }
            Label {
                id: label
                visible: text !== ""
                text: button.text
                width: Math.min(Math.ceil(implicitWidth), button.width - button.leftPadding - button.rightPadding - button.iconSpace)
                color: button.ink
                font.pixelSize: button.font.pixelSize
                font.weight: Font.Medium
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
    background: Rectangle {
        radius: Theme.controlRadius
        color: button.primary ? (button.hovered ? Theme.primaryHover : Theme.primary) : button.down || button.checked ? Theme.hover : button.hovered ? (button.quiet ? Theme.secondary : Theme.hover) : button.quiet ? "transparent" : Theme.secondary
        FocusRing {
            control: button
        }
    }
    Hint {
        text: button.hint
        visible: button.hovered && button.hint !== ""
    }
}

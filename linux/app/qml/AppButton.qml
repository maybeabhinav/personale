import QtQuick
import QtQuick.Templates as T

T.Button {
    id: button
    property string glyph
    property string keys
    property bool primary: false
    property bool quiet: false
    property bool danger: false
    property bool compact: false
    property string hint
    readonly property real iconSpace: (glyph === "" ? 0 : text === "" ? 15 : 21) + (keys === "" ? 0 : cap.implicitWidth + row.spacing)
    readonly property color ink: primary ? Theme.primaryInk : danger ? Theme.destructive : quiet && !hovered ? Theme.soft : Theme.text

    implicitHeight: compact ? Theme.compactHeight : Theme.controlHeight
    implicitWidth: Math.max(implicitHeight, Math.ceil(iconSpace + label.implicitWidth) + leftPadding + rightPadding)
    leftPadding: text === "" ? 0 : keys ? 8 : compact ? 10 : 12
    rightPadding: text === "" ? 0 : compact ? 10 : 12
    opacity: enabled ? 1 : 0.5
    focusPolicy: Qt.StrongFocus
    font.pixelSize: compact ? Theme.small : Theme.body
    Accessible.name: text || hint
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }

    contentItem: Item {
        Row {
            id: row
            anchors.centerIn: parent
            spacing: 6
            KeyCap {
                id: cap
                text: button.keys
                ink: button.primary ? Theme.primaryInk : Theme.muted
                anchors.verticalCenter: parent.verticalCenter
            }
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
        color: button.primary ? (button.hovered ? Theme.primaryHover : Theme.primary) : button.down || button.checked ? Theme.hover : button.hovered ? (button.quiet ? Theme.secondary : Theme.hover) : button.quiet ? Theme.fade(Theme.secondary, 0) : Theme.secondary
        Behavior on color {
            ColorAnimation {
                duration: Theme.quick
            }
        }
        FocusRing {
            control: button
        }
    }
    Hint {
        text: button.hint
        visible: button.hovered && button.hint !== ""
    }
}

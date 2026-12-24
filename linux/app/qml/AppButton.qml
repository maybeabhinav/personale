import QtQuick
import QtQuick.Templates as T

T.Button {
    id: button
    property string glyph
    property string keys
    /** "primary", "quiet", "danger" or nothing. */
    property string variant
    property bool compact: false
    /** Its work is on the way. It keeps its label and takes no second click. */
    property bool busy: false
    property string hint
    /** The key, where the button has no room for it. */
    property string hintKeys
    readonly property bool isPrimary: variant === "primary"
    readonly property bool isQuiet: variant === "quiet" || variant === "danger"
    readonly property int iconSize: compact ? Theme.smallIcon : Theme.icon
    readonly property real iconSpace: (glyph === "" ? 0 : iconSize + (text === "" ? 0 : row.spacing)) + (keys === "" ? 0 : cap.implicitWidth + row.spacing)
    readonly property color ink: isPrimary ? Theme.primaryInk : variant === "danger" ? Theme.destructive : isQuiet && !hovered && !checked ? Theme.soft : Theme.text
    readonly property color fill: isPrimary ? (down || busy ? Theme.primaryPressed : hovered ? Theme.primaryHover : Theme.primary) : down || busy || checked ? Theme.hover : hovered ? (isQuiet ? Theme.secondary : Theme.hover) : isQuiet ? Theme.clear : Theme.secondary

    implicitHeight: compact ? Theme.smallHeight : Theme.controlHeight
    implicitWidth: Math.max(implicitHeight, Math.ceil(iconSpace + label.implicitWidth) + leftPadding + rightPadding)
    leftPadding: text === "" ? 0 : compact || keys ? Theme.snug : Theme.gap
    rightPadding: text === "" ? 0 : compact ? Theme.snug : Theme.gap
    opacity: enabled || busy ? 1 : 0.5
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
            spacing: button.compact ? Theme.tight : Theme.snug
            Loader {
                id: cap
                active: button.keys !== ""
                visible: active
                anchors.verticalCenter: parent.verticalCenter
                sourceComponent: KeyCap {
                    text: button.keys
                    ink: button.isPrimary ? Theme.primaryInk : Theme.soft
                }
            }
            Icon {
                visible: button.glyph !== ""
                name: button.glyph
                color: button.ink
                size: button.iconSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Label {
                id: label
                visible: text !== ""
                text: button.text
                width: Math.min(Math.ceil(implicitWidth), button.width - button.leftPadding - button.rightPadding - button.iconSpace)
                color: button.ink
                font.pixelSize: button.font.pixelSize
                font.weight: Theme.strong
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
    background: Rectangle {
        radius: Theme.controlRadius
        color: button.fill
        FocusRing {
            control: button
        }
    }
    Hint {
        text: button.hint
        keys: button.hintKeys
        visible: (button.hovered || button.visualFocus && button.text === "") && (button.hint !== "" || button.hintKeys !== "")
    }
}

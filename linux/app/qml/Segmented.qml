import QtQuick
import QtQuick.Templates as T

Rectangle {
    id: root
    property var options: []
    property string value
    property bool compact: false
    signal picked(string value)

    implicitWidth: row.implicitWidth + 6
    implicitHeight: compact ? Theme.compactHeight : Theme.controlHeight
    radius: Theme.controlRadius
    color: Theme.secondary

    function move(step) {
        const next = Math.max(0, Math.min(options.length - 1, options.findIndex(option => option.value === value) + step))
        buttons.itemAt(next).forceActiveFocus(Qt.TabFocusReason)
        picked(options[next].value)
    }

    Row {
        id: row
        anchors.centerIn: parent
        Repeater {
            id: buttons
            model: root.options
            T.Button {
                id: option
                required property var modelData
                required property int index
                text: modelData.label
                checked: root.value === modelData.value
                implicitWidth: label.implicitWidth + (root.compact ? 18 : 22)
                implicitHeight: root.height - 6
                focusPolicy: checked || index === 0 && !root.options.some(option => option.value === root.value) ? Qt.TabFocus : Qt.NoFocus
                Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Left || event.key === Qt.Key_Right
                Keys.onLeftPressed: root.move(-1)
                Keys.onRightPressed: root.move(1)
                onClicked: root.picked(modelData.value)
                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                }
                contentItem: Label {
                    id: label
                    text: option.text
                    color: option.checked || option.hovered ? Theme.text : Theme.muted
                    font.weight: Font.Medium
                    font.pixelSize: root.compact ? Theme.small : Theme.body
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: Theme.innerRadius
                    color: option.checked ? Theme.chosen : "transparent"
                    FocusRing {
                        control: option
                    }
                }
            }
        }
    }
}

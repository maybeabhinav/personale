import QtQuick
import QtQuick.Templates as T

T.TextField {
    id: field
    property string glyph
    property bool leavesOnEscape: glyph === "search"
    property bool compact: false
    /** Its text was refused. Typing takes the mark away. */
    property bool isWrong: false
    implicitHeight: compact ? Theme.smallHeight : Theme.controlHeight
    implicitWidth: 200
    leftPadding: glyph ? 2 * Theme.snug + Theme.smallIcon : Theme.snug
    rightPadding: Theme.snug
    verticalAlignment: TextInput.AlignVCenter
    color: Theme.text
    font.family: Theme.family
    font.pixelSize: Theme.body
    placeholderTextColor: Theme.muted
    selectionColor: Theme.primary
    selectedTextColor: Theme.primaryInk
    selectByMouse: true
    opacity: enabled ? 1 : 0.5
    onTextChanged: isWrong = false
    Keys.onEscapePressed: event => {
        event.accepted = leavesOnEscape
        if (!leavesOnEscape)
            return
        focus = false
    }
    background: FieldEdge {
        isActive: field.activeFocus
        isHovered: field.hovered
        isWrong: field.isWrong
        Icon {
            visible: field.glyph !== ""
            name: field.glyph
            x: Theme.snug
            anchors.verticalCenter: parent.verticalCenter
            size: Theme.smallIcon
        }
    }
    Label {
        x: field.leftPadding
        width: field.width - field.leftPadding - field.rightPadding
        anchors.verticalCenter: parent.verticalCenter
        visible: field.text === "" && field.preeditText === ""
        text: field.placeholderText
        color: Theme.muted
        font: field.font
    }
}

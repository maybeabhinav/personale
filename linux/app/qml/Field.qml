import QtQuick
import QtQuick.Templates as T

T.TextField {
    id: field
    property string glyph
    property bool leavesOnEscape: glyph === "search"
    property bool compact: false
    implicitHeight: compact ? Theme.compactHeight : Theme.controlHeight
    implicitWidth: 200
    leftPadding: glyph ? 32 : 10
    rightPadding: 10
    verticalAlignment: TextInput.AlignVCenter
    color: Theme.text
    font.family: Theme.family
    font.pixelSize: Theme.body
    placeholderTextColor: Theme.muted
    selectionColor: Theme.primary
    selectedTextColor: Theme.primaryInk
    selectByMouse: true
    Keys.onEscapePressed: event => {
        event.accepted = leavesOnEscape
        if (!leavesOnEscape)
            return
        focus = false
    }
    background: Rectangle {
        radius: Theme.controlRadius
        color: Theme.raised
        border.width: field.activeFocus ? 2 : 1
        border.color: field.activeFocus ? Theme.primaryText : field.hovered ? Theme.strongBorder : Theme.border
        Icon {
            visible: field.glyph !== ""
            name: field.glyph
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            size: 14
        }
    }
    Text {
        x: field.leftPadding
        width: field.width - field.leftPadding - field.rightPadding
        anchors.verticalCenter: parent.verticalCenter
        visible: field.text === "" && field.preeditText === ""
        text: field.placeholderText
        color: Theme.muted
        font: field.font
        elide: Text.ElideRight
    }
}

import QtQuick
import QtQuick.Templates as T

T.TextArea {
    id: field
    signal edited()
    implicitHeight: Math.max(76, contentHeight + topPadding + bottomPadding)
    leftPadding: 10
    rightPadding: 10
    topPadding: 8
    bottomPadding: 8
    wrapMode: TextEdit.Wrap
    textFormat: TextEdit.PlainText
    color: Theme.text
    font.family: Theme.family
    font.pixelSize: Theme.body
    selectionColor: Theme.primary
    selectedTextColor: Theme.primaryInk
    selectByMouse: true
    onTextChanged: if (activeFocus) edited()
    Keys.onEscapePressed: focus = false
    KeyNavigation.priority: KeyNavigation.BeforeItem
    KeyNavigation.tab: nextItemInFocusChain()
    KeyNavigation.backtab: nextItemInFocusChain(false)
    background: Rectangle {
        radius: Theme.controlRadius
        color: Theme.raised
        border.width: field.activeFocus ? 2 : 1
        border.color: field.activeFocus ? Theme.primaryText : field.hovered ? Theme.strongBorder : Theme.border
    }
}

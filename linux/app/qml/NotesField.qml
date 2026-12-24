import QtQuick
import QtQuick.Templates as T

T.TextArea {
    id: field
    signal edited
    implicitHeight: Math.max(76, contentHeight + topPadding + bottomPadding)
    padding: Theme.snug
    wrapMode: TextEdit.Wrap
    textFormat: TextEdit.PlainText
    color: Theme.text
    font.family: Theme.family
    font.pixelSize: Theme.body
    selectionColor: Theme.primary
    selectedTextColor: Theme.primaryInk
    selectByMouse: true
    opacity: enabled ? 1 : 0.5
    onTextChanged: if (activeFocus)
        edited()
    Keys.onEscapePressed: focus = false
    Keys.onTabPressed: nextItemInFocusChain().forceActiveFocus(Qt.TabFocusReason)
    Keys.onBacktabPressed: nextItemInFocusChain(false).forceActiveFocus(Qt.BacktabFocusReason)
    background: FieldEdge {
        isActive: field.activeFocus
        isHovered: field.hovered
    }
}

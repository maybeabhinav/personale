import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

/** The title and its tools, the body, then the problem and the buttons. */
T.Dialog {
    id: dialog
    default property alias body: column.data
    property string heading
    property string detail
    property alias tools: toolRow.data
    property alias buttons: foot.data
    property string problem
    property T.AbstractButton primary: null
    readonly property alias isTyping: pane.isTyping
    readonly property real headHeight: head.implicitHeight
    parent: T.Overlay.overlay
    x: Math.round((parent.width - width) / 2)
    y: Math.round(Math.min(120, (parent.height - height) / 2))
    width: Math.min(460, parent.width - Theme.wide)
    modal: true
    focus: true
    padding: Theme.loose
    height: Math.min(column.implicitHeight + [trouble, foot].filter(part => part.visible).reduce((sum, part) => sum + part.implicitHeight + pane.spacing, 0) + topPadding + bottomPadding, parent.height - Theme.loose)
    contentItem: ColumnLayout {
        id: pane
        focus: true
        readonly property T.AbstractButton focused: Window.activeFocusItem as T.AbstractButton
        readonly property bool isTyping: Window.activeFocusItem instanceof TextInput || Window.activeFocusItem instanceof TextEdit
        Keys.onReturnPressed: dialog.press()
        Keys.onEnterPressed: dialog.press()
        spacing: Theme.pad
        Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.rightMargin: -Theme.gap
            contentHeight: column.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: contentHeight > height
            T.ScrollBar.vertical: ScrollThumb {}
            ColumnLayout {
                id: column
                width: parent.width - Theme.gap
                spacing: Theme.pad
                RowLayout {
                    id: head
                    visible: dialog.heading !== ""
                    Layout.fillWidth: true
                    spacing: Theme.gap
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.tight
                        Label {
                            Layout.fillWidth: true
                            text: dialog.heading
                            font.pixelSize: Theme.heading
                            font.weight: Theme.strong
                        }
                        Label {
                            visible: text !== ""
                            Layout.fillWidth: true
                            text: dialog.detail
                            color: Theme.muted
                        }
                    }
                    RowLayout {
                        id: toolRow
                        visible: implicitWidth > 0
                        spacing: Theme.snug
                    }
                    AppButton {
                        Layout.alignment: Qt.AlignTop
                        glyph: "x"
                        variant: "quiet"
                        hint: "Close"
                        hintKeys: "Esc"
                        compact: true
                        onClicked: dialog.close()
                    }
                }
            }
        }
        Problem {
            id: trouble
            text: dialog.problem
        }
        RowLayout {
            id: foot
            visible: children.length > 0
            Layout.fillWidth: true
            spacing: Theme.snug
        }
    }
    background: Surface {
        color: Theme.card
    }

    /** Says what is wrong. The field that is wrong gets the mark and the focus. */
    function refuse(message, field) {
        problem = message
        if (!field)
            return
        field.isWrong = true
        field.forceActiveFocus()
    }

    function press() {
        const button = pane.focused?.visualFocus ? pane.focused : pane.isTyping ? null : primary
        if (button?.enabled)
            button.click()
    }
    T.Overlay.modal: Rectangle {
        color: Theme.scrim
    }
}

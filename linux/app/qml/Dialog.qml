import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

T.Dialog {
    id: dialog
    default property alias body: column.data
    property string heading
    property string detail
    property alias buttons: foot.data
    property T.AbstractButton primary: null
    readonly property alias isTyping: pane.isTyping
    parent: T.Overlay.overlay
    x: Math.round((parent.width - width) / 2)
    y: Math.round(Math.min(120, (parent.height - height) / 2))
    width: Math.min(460, parent.width - 32)
    modal: true
    focus: true
    padding: 20
    height: Math.min(column.implicitHeight + (foot.children.length ? foot.implicitHeight + 16 : 0) + topPadding + bottomPadding, parent.height - 24)
    contentItem: ColumnLayout {
        id: pane
        focus: true
        readonly property T.AbstractButton focused: Window.activeFocusItem as T.AbstractButton
        readonly property bool isTyping: Window.activeFocusItem instanceof TextInput || Window.activeFocusItem instanceof TextEdit
        Keys.onReturnPressed: dialog.press()
        Keys.onEnterPressed: dialog.press()
        spacing: 16
        Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.rightMargin: -12
            contentHeight: column.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: contentHeight > height
            T.ScrollBar.vertical: ScrollThumb {}
            ColumnLayout {
                id: column
                width: parent.width - 12
                spacing: Theme.gap
                ColumnLayout {
                    visible: dialog.heading !== ""
                    Layout.fillWidth: true
                    spacing: 2
                    Label {
                        Layout.fillWidth: true
                        text: dialog.heading
                        font.pixelSize: Theme.heading
                        font.weight: Font.DemiBold
                    }
                    Label {
                        visible: text !== ""
                        Layout.fillWidth: true
                        text: dialog.detail
                        color: Theme.muted
                    }
                }
            }
        }
        RowLayout {
            id: foot
            visible: children.length > 0
            Layout.fillWidth: true
            spacing: 8
        }
    }
    enter: Transition {
        NumberAnimation {
            property: "opacity"
            from: 0
            to: 1
            duration: Theme.quick
        }
    }
    background: Rectangle {
        color: Theme.card
        border.color: Theme.strongBorder
        radius: Theme.dialogRadius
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

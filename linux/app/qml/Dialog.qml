import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

T.Dialog {
    id: dialog
    default property alias body: column.data
    property alias buttons: foot.data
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
        readonly property T.AbstractButton focused: Window.activeFocusItem as T.AbstractButton
        Keys.onReturnPressed: dialog.press()
        Keys.onEnterPressed: dialog.press()
        spacing: 16
        Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: column.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: contentHeight > height
            T.ScrollBar.vertical: ScrollThumb {}
            ColumnLayout {
                id: column
                width: parent.width - (parent.parent.clip ? 12 : 0)
                spacing: 14
            }
        }
        RowLayout {
            id: foot
            visible: children.length > 0
            Layout.fillWidth: true
            spacing: 8
        }
    }
    background: Rectangle {
        color: Theme.card
        border.color: Theme.strongBorder
        radius: 12
    }
    function press() {
        if (pane.focused?.visualFocus)
            pane.focused.click()
    }
    T.Overlay.modal: Rectangle {
        color: "#99000000"
    }
}

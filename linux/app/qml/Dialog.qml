import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

T.Dialog {
    id: dialog
    default property alias body: column.data
    parent: T.Overlay.overlay
    x: Math.round((parent.width - width) / 2)
    y: Math.round(Math.min(120, (parent.height - height) / 2))
    width: Math.min(460, parent.width - 32)
    modal: true
    focus: true
    padding: 20
    height: Math.min(column.implicitHeight + topPadding + bottomPadding, parent.height - 24)
    contentItem: Flickable {
        contentHeight: column.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: contentHeight > height
        T.ScrollBar.vertical: ScrollThumb {}
        ColumnLayout { id: column; width: parent.width - (parent.parent.clip ? 12 : 0); spacing: 14 }
    }
    background: Rectangle { color: Theme.card; border.color: Theme.strongBorder; radius: 12 }
    T.Overlay.modal: Rectangle { color: "#99000000" }
}

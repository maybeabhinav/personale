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
    implicitHeight: column.implicitHeight + topPadding + bottomPadding
    contentItem: ColumnLayout { id: column; spacing: 14 }
    background: Rectangle { color: Theme.card; border.color: Theme.strongBorder; radius: 12 }
    T.Overlay.modal: Rectangle { color: "#99000000" }
}

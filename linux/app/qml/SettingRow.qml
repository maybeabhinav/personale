import QtQuick
import QtQuick.Layouts

GridLayout {
    id: row
    required property string label
    property string help
    default property alias content: control.data
    Layout.fillWidth: true
    Layout.minimumHeight: Theme.rowHeight
    columns: control.implicitWidth + 180 > width ? 1 : 2
    columnSpacing: Theme.loose
    rowSpacing: Theme.snug
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0
        Label {
            Layout.fillWidth: true
            text: row.label
            wrapMode: Text.WordWrap
        }
        Label {
            Layout.fillWidth: true
            visible: text !== ""
            text: row.help
            color: Theme.muted
            font.pixelSize: Theme.small
            wrapMode: Text.WordWrap
        }
    }
    RowLayout {
        id: control
        spacing: Theme.snug
    }
}

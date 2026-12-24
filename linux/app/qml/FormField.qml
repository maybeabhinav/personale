import QtQuick
import QtQuick.Layouts

/** Each field has its label above it. */
ColumnLayout {
    property alias label: caption.text
    property alias note: aside.text
    default property alias content: body.data
    Layout.fillWidth: true
    spacing: Theme.tight
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.snug
        Label {
            id: caption
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: Theme.soft
        }
        Label {
            id: aside
            visible: text !== ""
            color: Theme.muted
            font.pixelSize: Theme.small
        }
    }
    ColumnLayout {
        id: body
        Layout.fillWidth: true
        spacing: Theme.snug
    }
}

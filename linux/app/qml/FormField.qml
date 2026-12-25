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
        Paragraph {
            id: caption
            color: Theme.soft
        }
        Note {
            id: aside
            visible: text !== ""
        }
    }
    ColumnLayout {
        id: body
        Layout.fillWidth: true
        spacing: Theme.snug
    }
}

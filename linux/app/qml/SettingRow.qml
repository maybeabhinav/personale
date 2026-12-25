import QtQuick
import QtQuick.Layouts

GridLayout {
    id: row
    required property string label
    property string help
    /** Other words that the filter finds it by. */
    property string also
    property bool isOffered: true
    readonly property SettingRows group: parent as SettingRows
    readonly property bool isFound: isOffered && Format.hasWords([group?.title, label, help, also].join(" "), group?.filter ?? "")
    default property alias content: control.data
    visible: isFound
    Layout.fillWidth: true
    Layout.minimumHeight: Theme.rowHeight
    columns: control.implicitWidth + 180 > width ? 1 : 2
    columnSpacing: Theme.loose
    rowSpacing: Theme.snug
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0
        Paragraph {
            text: row.label
        }
        Paragraph {
            color: Theme.muted
            font.pixelSize: Theme.small
            visible: text !== ""
            text: row.help
        }
    }
    RowLayout {
        id: control
        spacing: Theme.snug
    }
}

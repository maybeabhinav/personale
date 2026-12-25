import QtQuick
import QtQuick.Layouts

Rectangle {
    id: card
    property string title
    property string hint
    property int spacing: Theme.gap
    default property alias content: body.data
    property alias actions: actionRow.data

    Layout.fillWidth: true
    color: Theme.card
    radius: Theme.radius
    border.color: Theme.border
    implicitHeight: column.implicitHeight + 2 * Theme.pad
    implicitWidth: column.implicitWidth + 2 * Theme.pad

    ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.margins: Theme.pad
        spacing: Theme.gap

        RowLayout {
            visible: card.title !== ""
            Layout.fillWidth: true
            Layout.minimumHeight: Theme.smallHeight
            spacing: Theme.snug
            SectionTitle {
                Layout.fillWidth: true
                Layout.minimumWidth: Math.min(Layout.maximumWidth, column.width * 0.6)
                Layout.maximumWidth: Math.ceil(implicitWidth)
                text: card.title
            }
            Parts {
                Layout.fillWidth: true
                line: card.hint
                size: Theme.body
            }
            RowLayout {
                id: actionRow
                spacing: Theme.snug
            }
        }
        ColumnLayout {
            id: body
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: card.spacing
        }
    }
}

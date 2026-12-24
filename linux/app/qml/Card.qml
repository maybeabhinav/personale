import QtQuick
import QtQuick.Layouts

Rectangle {
    id: card
    property string title
    property string hint
    property int spacing: Theme.gap
    default property alias content: body.data
    property alias actions: actionRow.data

    color: Theme.card
    radius: Theme.radius
    border.color: Theme.isLight ? Theme.border : Theme.fade(Theme.border, 0.6)
    implicitHeight: column.implicitHeight + column.anchors.topMargin + Theme.pad
    implicitWidth: column.implicitWidth + 2 * Theme.pad

    ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.margins: Theme.pad
        anchors.topMargin: card.title ? 10 : Theme.pad
        spacing: 10

        RowLayout {
            visible: card.title !== ""
            Layout.fillWidth: true
            Layout.minimumHeight: Theme.compactHeight
            spacing: 8
            SectionTitle {
                text: card.title
            }
            Label {
                Layout.fillWidth: true
                text: card.hint
                color: Theme.muted
                font.pixelSize: Theme.small
            }
            RowLayout {
                id: actionRow
                spacing: 6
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

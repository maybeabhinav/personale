import QtQuick
import QtQuick.Layouts

RowButton {
    id: row
    required property var session
    property string heading
    signal activated

    implicitHeight: Theme.tallRowHeight
    Accessible.name: (heading || session.name) + ", " + session.startTime + " to " + session.endTime
    onClicked: activated()

    contentItem: RowLayout {
        spacing: Theme.gap
        Swatch {
            tint: Theme.category(row.session.name)
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Label {
                Layout.fillWidth: true
                text: row.heading || row.session.name
            }
            Label {
                Layout.fillWidth: true
                color: Theme.muted
                font.pixelSize: Theme.small
                text: row.session.startTime + " – " + row.session.endTime + "  ·  " + (row.heading ? row.session.name + "  ·  " : "") + row.session.apps.slice(0, 3).map(app => Desktop.app(app.bundleId ?? "", app.appName, Desktop.applications).name).join(", ")
            }
        }
        Label {
            Layout.preferredWidth: Theme.figureWidth
            horizontalAlignment: Text.AlignRight
            text: Format.duration(row.session.durationSeconds)
            color: Theme.soft
        }
    }
}

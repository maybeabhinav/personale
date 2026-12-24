import QtQuick
import QtQuick.Layouts

RowButton {
    id: row
    required property var session
    property string heading
    /** What each client has of it, instead of its category. */
    property var shares: null
    signal activated

    implicitHeight: Theme.tallRowHeight
    Accessible.name: (heading || session.name) + ", " + session.startTime + " to " + session.endTime
    onClicked: activated()

    contentItem: RowLayout {
        spacing: Theme.gap
        Swatch {
            visible: !row.shares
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
                text: row.session.startTime + " – " + row.session.endTime + "  ·  " + (row.shares ? row.shares.map(share => share.name).join(", ") + "  ·  " : row.heading ? row.session.name + "  ·  " : "") + row.session.apps.slice(0, 3).map(app => Desktop.app(app.bundleId ?? "", app.appName, Desktop.applications).name).join(", ")
            }
        }
        ColumnLayout {
            Layout.fillWidth: false
            Layout.preferredWidth: Theme.figureWidth
            spacing: Theme.tight
            Label {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                text: Format.duration(row.session.durationSeconds)
                color: Theme.soft
            }
            Shares {
                visible: !!row.shares
                Layout.fillWidth: true
                parts: row.shares ?? []
            }
        }
    }
}

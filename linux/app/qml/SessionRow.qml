import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

T.AbstractButton {
    id: row
    required property var session
    property string heading
    signal activated

    Layout.fillWidth: true
    implicitHeight: 46
    leftPadding: 8
    rightPadding: 8
    focusPolicy: Qt.TabFocus
    Accessible.name: (heading || session.name) + ", " + session.startTime + " to " + session.endTime
    onClicked: activated()
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }
    background: Rectangle {
        radius: Theme.controlRadius
        color: row.hovered ? Theme.raised : "transparent"
        FocusRing {
            control: row
        }
    }

    contentItem: RowLayout {
        spacing: 12
        Rectangle {
            implicitWidth: 4
            implicitHeight: 28
            radius: 2
            color: Theme.category(row.session.name)
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1
            Label {
                Layout.fillWidth: true
                text: row.heading || row.session.name
            }
            Label {
                Layout.fillWidth: true
                color: Theme.muted
                font.pixelSize: Theme.small
                text: row.session.startTime + " – " + row.session.endTime + "  ·  " + (row.heading ? row.session.name + "  ·  " : "") + row.session.apps.slice(0, 3).map(app => Desktop.app(app.bundleId ?? "", app.appName).name).join(", ")
            }
        }
        Label {
            Layout.preferredWidth: 70
            horizontalAlignment: Text.AlignRight
            text: Format.duration(row.session.durationSeconds)
            color: Theme.soft
        }
    }
}

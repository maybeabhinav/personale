import QtQuick
import QtQuick.Layouts

Rectangle {
    id: row
    required property var session
    property string heading
    property bool current: false
    signal activated()

    Layout.fillWidth: true
    implicitHeight: 46
    radius: Theme.controlRadius
    color: current ? Theme.secondary : hover.hovered ? Theme.raised : "transparent"
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: row.activated() }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 8
        anchors.rightMargin: 8
        spacing: 12
        Rectangle { width: 4; height: 28; radius: 2; color: Theme.category(row.session.name) }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1
            Label { Layout.fillWidth: true; text: row.heading || row.session.name }
            Label {
                Layout.fillWidth: true
                color: Theme.muted
                font.pixelSize: Theme.small
                text: row.session.apps.slice(0, 3).map(app => Desktop.app(app.bundleId ?? "", app.appName).name).join(", ")
            }
        }
        Label { text: row.session.startTime + " – " + row.session.endTime; color: Theme.muted }
        Label { Layout.preferredWidth: 60; horizontalAlignment: Text.AlignRight; text: Format.duration(row.session.durationSeconds); color: Theme.soft }
    }
}

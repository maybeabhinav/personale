import QtQuick
import QtQuick.Layouts

RowLayout {
    id: root
    required property string title
    property string detail
    default property alias content: controls.data

    Layout.fillWidth: true
    Layout.minimumHeight: Theme.controlHeight
    Layout.bottomMargin: 4
    spacing: 12
    Label { text: root.title; font.pixelSize: Theme.title; font.weight: Font.DemiBold }
    Label { Layout.fillWidth: true; Layout.topMargin: 5; text: root.detail; color: Theme.muted }
    RowLayout { id: controls; spacing: 8 }
}

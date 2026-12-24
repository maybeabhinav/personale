import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root
    property string title
    property string detail
    property string action
    property string glyph
    property int minimumHeight: 120
    signal triggered

    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.minimumHeight: minimumHeight
    spacing: 6
    Item {
        Layout.fillHeight: true
    }
    Icon {
        Layout.alignment: Qt.AlignHCenter
        Layout.bottomMargin: 4
        visible: root.glyph !== ""
        name: root.glyph
        size: 20
        color: Theme.strongBorder
    }
    Label {
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        text: root.title
        color: Theme.soft
        font.weight: Font.Medium
    }
    Label {
        Layout.alignment: Qt.AlignHCenter
        Layout.fillWidth: true
        Layout.maximumWidth: 420
        visible: text !== ""
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: root.detail
        color: Theme.muted
        lineHeight: 1.3
    }
    AppButton {
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 6
        visible: root.action !== ""
        text: root.action
        onClicked: root.triggered()
    }
    Item {
        Layout.fillHeight: true
    }
}

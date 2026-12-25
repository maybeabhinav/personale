import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root
    property string title
    property string detail
    property string action
    /** The key of the action, which is then the main one of the page. */
    property string keys
    property string glyph
    property int minimumHeight: 120
    signal triggered

    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.minimumHeight: minimumHeight
    spacing: Theme.snug
    Item {
        Layout.fillHeight: true
    }
    Icon {
        Layout.alignment: Qt.AlignHCenter
        Layout.bottomMargin: Theme.tight
        visible: root.glyph !== ""
        name: root.glyph
        size: Theme.largeIcon
        color: Theme.strongBorder
    }
    Label {
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        text: root.title
        color: Theme.soft
        font.weight: Theme.strong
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
    }
    AppButton {
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: Theme.snug
        visible: root.action !== ""
        text: root.action
        keys: root.keys
        variant: root.keys ? "primary" : ""
        onClicked: root.triggered()
    }
    Item {
        Layout.fillHeight: true
    }
}

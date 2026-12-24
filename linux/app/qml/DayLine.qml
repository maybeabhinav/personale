import QtQuick
import QtQuick.Layouts

RowLayout {
    id: root
    required property string name
    property string detail
    required property real seconds
    property color swatch: "transparent"
    property string trailing: Format.duration(seconds)
    property bool strong: false
    Layout.fillWidth: true
    Layout.preferredHeight: Theme.rowHeight
    spacing: 10

    Swatch {
        visible: root.swatch.a > 0
        color: root.swatch
    }
    Label {
        Layout.fillWidth: true
        Layout.maximumWidth: Math.ceil(implicitWidth)
        text: root.name
        color: root.strong ? Theme.text : Theme.soft
        font.weight: root.strong ? Font.DemiBold : Font.Normal
    }
    Label {
        Layout.fillWidth: true
        text: root.detail
        color: Theme.muted
        font.pixelSize: Theme.small
    }
    Label {
        Layout.preferredWidth: 70
        horizontalAlignment: Text.AlignRight
        text: root.trailing
        color: root.strong ? Theme.text : Theme.soft
        font.weight: root.strong ? Font.DemiBold : Font.Normal
    }
}

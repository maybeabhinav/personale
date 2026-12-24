import QtQuick
import QtQuick.Layouts

RowLayout {
    id: root
    required property string name
    property string detail
    required property real seconds
    property color swatch: Theme.clear
    property bool isSplit: false
    property string trailing: Format.duration(seconds)
    property bool strong: false
    Layout.fillWidth: true
    Layout.preferredHeight: Theme.rowHeight
    spacing: Theme.gap

    Swatch {
        visible: root.swatch.a > 0
        tint: root.swatch
        isSplit: root.isSplit
    }
    Label {
        Layout.fillWidth: true
        Layout.minimumWidth: Math.min(implicitWidth, root.width * 0.5)
        Layout.maximumWidth: Math.ceil(implicitWidth)
        text: root.name
        color: root.strong ? Theme.text : Theme.soft
        font.weight: root.strong ? Theme.strong : Theme.regular
    }
    Label {
        Layout.fillWidth: true
        text: root.detail
        color: Theme.muted
        font.pixelSize: Theme.small
    }
    Label {
        Layout.preferredWidth: Theme.figureWidth
        horizontalAlignment: Text.AlignRight
        text: root.trailing
        color: root.strong ? Theme.text : Theme.soft
        font.weight: root.strong ? Theme.strong : Theme.regular
    }
}

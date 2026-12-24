import QtQuick
import QtQuick.Layouts

GridLayout {
    id: line
    required property bool wide
    property string name
    property string recorded
    property string hours
    property string rate
    property string amount
    property string missing
    property string detail
    property color swatch: "transparent"
    property int indent: 0
    property bool strong: false
    property bool heading: false
    property color ink: heading ? Theme.muted : Theme.text
    default property alias mark: slot.data

    component Cell: Label {
        visible: line.wide
        horizontalAlignment: Text.AlignRight
        color: line.heading ? Theme.muted : line.strong ? Theme.text : Theme.soft
        font.pixelSize: line.heading ? Theme.small : Theme.body
        font.weight: line.strong ? Font.DemiBold : Font.Normal
        font.features: Theme.figures
    }

    columns: wide ? 8 : 3
    columnSpacing: 12
    rowSpacing: 2
    Rectangle {
        Layout.leftMargin: line.indent
        implicitWidth: 8
        implicitHeight: 8
        radius: 4
        color: line.swatch
    }
    Label {
        Layout.fillWidth: true
        text: line.name
        color: line.ink
        font.pixelSize: line.heading ? Theme.small : Theme.body
        font.weight: line.strong ? Font.DemiBold : Font.Normal
    }
    Cell {
        Layout.preferredWidth: 80
        text: line.recorded
    }
    Cell {
        Layout.preferredWidth: 72
        text: line.hours
    }
    Cell {
        Layout.preferredWidth: 84
        text: line.rate
    }
    Cell {
        visible: true
        Layout.alignment: Qt.AlignRight
        Layout.preferredWidth: line.wide ? 110 : -1
        text: line.amount
    }
    Item {
        visible: !line.wide && line.detail !== ""
        implicitWidth: 1
        implicitHeight: 1
    }
    Label {
        visible: !line.wide && line.detail !== ""
        Layout.fillWidth: true
        text: line.detail
        color: Theme.muted
        font.pixelSize: Theme.small
        font.features: Theme.figures
    }
    Cell {
        Layout.preferredWidth: 64
        text: line.missing
    }
    RowLayout {
        id: slot
        visible: line.wide || children.length > 0
        Layout.fillWidth: false
        Layout.alignment: Qt.AlignRight
        Layout.preferredWidth: line.wide ? 176 : -1
        Layout.maximumWidth: line.wide ? 176 : Infinity
        Layout.leftMargin: line.wide ? 12 : 0
    }
}

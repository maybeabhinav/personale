import QtQuick

Row {
    id: root
    property int value
    property int from: 0
    property int to: 100
    property int step: 1
    property var format: value => String(value)
    signal moved(int value)

    spacing: 4
    AppButton {
        text: "–"
        hint: "Less"
        implicitWidth: 32
        enabled: root.value > root.from
        onClicked: root.moved(Math.max(root.from, root.value - root.step))
    }
    Label {
        width: 88
        height: Theme.controlHeight
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        text: root.format(root.value)
    }
    AppButton {
        text: "+"
        hint: "More"
        implicitWidth: 32
        enabled: root.value < root.to
        onClicked: root.moved(Math.min(root.to, root.value + root.step))
    }
}

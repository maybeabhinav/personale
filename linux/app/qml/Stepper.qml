import QtQuick

Row {
    id: root
    property int value
    property int from: 0
    property int to: 100
    property int step: 1
    property var format: value => String(value)
    signal moved(int value)

    spacing: Theme.tight
    AppButton {
        glyph: "minus"
        hint: "Less"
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
        glyph: "plus"
        hint: "More"
        enabled: root.value < root.to
        onClicked: root.moved(Math.min(root.to, root.value + root.step))
    }
}

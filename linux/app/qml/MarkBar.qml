import QtQuick
import QtQuick.Layouts

Flow {
    id: root
    required property Marks marks
    visible: marks.items.length > 0
    Layout.fillWidth: true
    Layout.topMargin: 8
    spacing: 6

    Label {
        height: 26
        rightPadding: 6
        verticalAlignment: Text.AlignVCenter
        text: root.marks.items.length + " selected  ·  " + Format.duration(root.marks.seconds)
        font.weight: Font.Medium
    }
    Repeater {
        model: Session.quickClients.slice(0, root.width > 420 ? 6 : 3)
        AppButton {
            required property string modelData
            required property int index
            implicitHeight: 26
            font.pixelSize: Theme.small
            text: (index + 1) + "  " + modelData
            onClicked: Session.assignMany(root.marks, modelData)
        }
    }
    AppButton {
        implicitHeight: 26
        font.pixelSize: Theme.small
        text: "0  " + Session.label(Session.internalClient)
        onClicked: Session.assignMany(root.marks, Session.internalClient)
    }
    AppButton {
        implicitHeight: 26
        font.pixelSize: Theme.small
        text: "C  Other…"
        onClicked: Session.clientRequested(root.marks.items[0])
    }
    AppButton {
        implicitHeight: 26
        font.pixelSize: Theme.small
        quiet: true
        text: "Clear"
        hint: "Esc"
        onClicked: root.marks.clear()
    }
}

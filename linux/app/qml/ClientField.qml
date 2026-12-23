import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root
    property alias text: field.text
    property string label: "Client (optional)"
    readonly property string wanted: field.text.trim()
    readonly property string client: Session.clientNamed(wanted)
    readonly property bool isNew: client !== "" && client !== Session.internalClient && !Session.clients.includes(client)
    readonly property var suggestions: Session.activeClients.filter(name => name !== client && name.toLowerCase().includes(wanted.toLowerCase())).slice(0, 5)
    signal edited
    signal accepted

    spacing: 6
    RowLayout {
        Layout.fillWidth: true
        Label {
            Layout.fillWidth: true
            text: root.label
            color: Theme.soft
        }
        Label {
            visible: root.isNew
            text: "New client"
            color: Theme.accent
            font.pixelSize: Theme.small
        }
    }
    Field {
        id: field
        Layout.fillWidth: true
        Accessible.name: "Client"
        onTextEdited: root.edited()
        onAccepted: {
            const whole = Session.completed(text)
            if (whole)
                text = whole
            else
                root.accepted()
        }
    }
    Flow {
        visible: root.suggestions.length > 0
        Layout.fillWidth: true
        spacing: 6
        Repeater {
            model: root.suggestions
            AppButton {
                required property string modelData
                text: modelData
                implicitHeight: 26
                font.pixelSize: Theme.small
                onClicked: {
                    const name = modelData
                    field.forceActiveFocus()
                    field.text = name
                }
            }
        }
    }
}

import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root
    readonly property alias text: field.text
    property string label: "Client (optional)"
    property bool offersProjects: false
    property bool offersInternal: false
    property Field project: null
    property string filled
    readonly property string wanted: field.text.trim()
    readonly property string client: Session.clientNamed(wanted)
    readonly property bool isNew: client !== "" && client !== Session.internalClient && !Session.clients.includes(client)
    readonly property var suggestions: Session.choices.filter(choice => (choice.project ? offersProjects : choice.client !== client) && Session.fullName(choice.client, choice.project).toLowerCase().includes(wanted.toLowerCase())).sort((a, b) => !!a.project - !!b.project).slice(0, 5)
    signal edited
    signal accepted

    function start() {
        field.forceActiveFocus()
    }

    function fill(client, part) {
        field.text = Session.label(client)
        filled = part ?? ""
        if (project)
            project.text = filled
    }

    function pick(client, part) {
        start()
        fill(client, part)
        edited()
    }

    /** A project that came with a client goes when another client is typed. */
    function dropProject() {
        if (filled && project?.text === filled)
            project.text = ""
        filled = ""
    }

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
        onTextEdited: {
            root.dropProject()
            root.edited()
        }
        onAccepted: {
            const whole = Session.completed(text)
            if (whole) {
                text = whole
                root.edited()
            } else
                root.accepted()
        }
    }
    Flow {
        visible: root.suggestions.length > 0 || internal.visible
        Layout.fillWidth: true
        spacing: 6
        Repeater {
            model: root.suggestions
            AppButton {
                required property var modelData
                text: Session.fullName(modelData.client, modelData.project)
                implicitHeight: 26
                font.pixelSize: Theme.small
                onClicked: root.pick(modelData.client, modelData.project)
            }
        }
        AppButton {
            id: internal
            visible: root.offersInternal && root.wanted === ""
            text: Session.label(Session.internalClient)
            implicitHeight: 26
            font.pixelSize: Theme.small
            onClicked: root.pick(Session.internalClient, "")
        }
    }
}

import QtQuick
import QtQuick.Layouts

Dialog {
    id: root
    property var entry: ({})
    property bool saving: false
    readonly property string wanted: clientField.text.trim()
    readonly property string client: Session.clients.find(name => name.toLowerCase() === wanted.toLowerCase()) ?? wanted
    readonly property var suggestions: Session.clients.filter(name => name !== client && name.toLowerCase().includes(wanted.toLowerCase())).slice(0, 5)

    function show(entry) {
        root.entry = entry
        what.text = ""
        clientField.text = ""
        fromField.text = timeOf(entry.from)
        toField.text = timeOf(entry.to)
        problem.text = ""
        open()
        what.forceActiveFocus()
    }

    function timeOf(instant) {
        return Qt.formatTime(new Date(instant), "HH:mm")
    }

    function instantOf(text, original) {
        if (text.trim().padStart(5, "0") === timeOf(original))
            return original
        const parts = text.trim().match(/^(\d{1,2}):(\d{2})$/)
        if (!parts || parts[1] > 23 || parts[2] > 59)
            return ""
        const start = new Date(entry.from)
        const moment = new Date(start.getFullYear(), start.getMonth(), start.getDate(), Number(parts[1]), Number(parts[2]))
        if (timeOf(moment) === timeOf(start))
            return entry.from
        if (moment < start)
            moment.setDate(moment.getDate() + 1)
        return moment <= new Date(entry.to) ? moment.toISOString() : ""
    }

    function save() {
        if (saving)
            return
        const from = instantOf(fromField.text, entry.from)
        const to = instantOf(toField.text, entry.to)
        const title = what.text.trim() || client
        if (!title) {
            problem.text = "Say what you did, or choose a client"
            return
        }
        if (!from || !to || Date.parse(from) >= Date.parse(to)) {
            problem.text = "Use times from " + timeOf(entry.from) + " to " + timeOf(entry.to)
            return
        }
        saving = true
        Session.describeBreak({
            breakId: entry.breakId,
            from: from,
            to: to
        }, title, client, (ok, message) => {
            saving = false
            if (ok)
                close()
            else
                problem.text = message
        })
    }

    Label {
        Layout.fillWidth: true
        text: "What did you do?"
        font.pixelSize: 15
        font.weight: Font.DemiBold
    }
    Field {
        id: what
        Layout.fillWidth: true
        Accessible.name: "What did you do?"
        placeholderText: "Call about the launch"
        onTextEdited: problem.text = ""
        onAccepted: root.save()
    }
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 6
        Label {
            text: "Client (optional)"
            color: Theme.soft
        }
        Field {
            id: clientField
            Layout.fillWidth: true
            Accessible.name: "Client"
            onTextEdited: problem.text = ""
            onAccepted: root.save()
        }
        Flow {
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
                        what.forceActiveFocus()
                        clientField.text = name
                    }
                }
            }
        }
    }
    RowLayout {
        spacing: 8
        Label {
            text: "From"
            color: Theme.soft
        }
        Field {
            id: fromField
            implicitWidth: 70
            Accessible.name: "From"
            onAccepted: root.save()
        }
        Label {
            text: "to"
            color: Theme.soft
        }
        Field {
            id: toField
            implicitWidth: 70
            Accessible.name: "To"
            onAccepted: root.save()
        }
    }
    buttons: [
        Label {
            id: problem
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: Theme.destructive
        },
        AppButton {
            text: "Cancel"
            quiet: true
            onClicked: root.close()
        },
        AppButton {
            text: "Record"
            primary: true
            enabled: Api.online && !root.saving
            onClicked: root.save()
        }
    ]
}

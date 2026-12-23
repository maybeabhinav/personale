import QtQuick
import QtQuick.Layouts

Dialog {
    id: root
    property var entry: ({})
    property bool saving: false
    property bool isPartlyTaken: false

    readonly property bool adding: !entry.breakId
    readonly property string client: clientField.client

    function show(entry) {
        root.entry = entry
        what.text = entry.detail ?? ""
        clientField.text = entry.client ? Session.label(entry.client) : ""
        projectField.text = entry.project ?? ""
        fromField.text = timeOf(entry.from)
        toField.text = timeOf(entry.to)
        problem.text = ""
        isPartlyTaken = false
        open()
        what.forceActiveFocus()
    }

    function addAt(from, to) {
        show({
            from: from,
            to: to
        })
        dateField.text = Session.date
    }

    function add() {
        const now = new Date()
        const isToday = Session.date === Session.today
        const end = isToday ? new Date(Math.floor(now / 300000) * 300000) : momentOn(Session.date, "10:00")
        show({
            from: new Date(end - 1800000).toISOString(),
            to: end.toISOString()
        })
        dateField.text = Session.date
    }

    function momentOn(date, time) {
        const parts = time.trim().match(/^(\d{1,2}):(\d{2})$/)
        if (!parts || parts[1] > 23 || parts[2] > 59)
            return null
        const day = Format.parse(date)
        const isNextDay = Number(parts[1]) < Settings.dayStartHour
        return new Date(day.getFullYear(), day.getMonth(), day.getDate() + (isNextDay ? 1 : 0), Number(parts[1]), Number(parts[2]))
    }

    function finish(ok, message) {
        saving = false
        isPartlyTaken = !ok && / min is free/.test(message)
        if (ok)
            close()
        else
            problem.text = message
    }

    function timeOf(instant) {
        return Format.timeOf(instant)
    }

    function instantOf(text, original) {
        return Format.instantIn(text, original, entry)
    }

    function save(fillGaps) {
        if (saving)
            return
        const title = what.text.trim() || (client ? Session.label(client) : "")
        const project = projectField.text.trim() || null
        const date = adding ? Format.readDate(dateField.text.trim()) : ""
        const from = adding ? (date ? momentOn(date, fromField.text)?.toISOString() : "") : instantOf(fromField.text, entry.from)
        const to = adding ? (date ? momentOn(date, toField.text)?.toISOString() : "") : instantOf(toField.text, entry.to)
        if (!title)
            problem.text = "Say what you did, or choose a client"
        else if (adding && !date)
            problem.text = "Enter a date, for example 15.11 or 2026-11-15"
        else if (!from || !to || Date.parse(from) >= Date.parse(to))
            problem.text = adding ? "Enter a start and a later end, for example 09:00 and 10:30" : "Use times from " + timeOf(entry.from) + " to " + timeOf(entry.to)
        else {
            saving = true
            const range = {
                breakId: entry.breakId,
                from: from,
                to: to
            }
            if (adding)
                Session.addEntry(Object.assign({
                    title: title,
                    client: client || null,
                    project: project,
                    fillGaps: fillGaps === true
                }, range), finish)
            else
                Session.describeBreak(range, title, client, project, entry, finish)
        }
    }

    Label {
        Layout.fillWidth: true
        text: root.adding ? "Add time" : root.entry.away === false ? "Edit offline work" : "What did you do?"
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
    ClientField {
        id: clientField
        Layout.fillWidth: true
        onEdited: problem.text = ""
        onAccepted: root.save()
    }
    ColumnLayout {
        visible: root.client !== ""
        Layout.fillWidth: true
        spacing: 6
        Label {
            text: "Project (optional)"
            color: Theme.soft
        }
        Field {
            id: projectField
            placeholderText: Session.projectsOf(root.client).join(", ")
            Layout.fillWidth: true
            Accessible.name: "Project"
            onAccepted: root.save()
        }
    }
    RowLayout {
        spacing: 8
        Label {
            visible: root.adding
            text: "On"
            color: Theme.soft
        }
        Field {
            id: dateField
            visible: root.adding
            implicitWidth: 110
            Accessible.name: "Date"
            onAccepted: root.save()
        }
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
            visible: root.isPartlyTaken
            text: "Fill the free time"
            onClicked: root.save(true)
        },
        AppButton {
            text: "Cancel"
            quiet: true
            onClicked: root.close()
        },
        AppButton {
            text: root.adding ? "Add" : "Record"
            primary: true
            enabled: Api.online && !root.saving
            onClicked: root.save()
        }
    ]
}

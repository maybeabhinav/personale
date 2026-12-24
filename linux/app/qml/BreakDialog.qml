import QtQuick
import QtQuick.Layouts

Dialog {
    id: root
    heading: editing ? "Edit added time" : isFree ? "Add time" : "Add work"
    property var entry: ({})
    property bool saving: false
    property bool isPartlyTaken: false

    readonly property bool editing: !!entry.entryId
    readonly property bool isFree: editing || !entry.breakId
    readonly property string client: clientField.client
    readonly property string ending: {
        const date = isFree && entry.from ? Format.readDate(dateField.text.trim()) : ""
        const range = !isFree ? typedRange() : date ? rangeOn(date) : {}
        if (!range.from || !range.to)
            return ""
        const [first, last] = [range.from, range.to].map(instant => Format.iso(new Date(instant)))
        if (first !== last)
            return "Ends on " + Format.shortDate(last) + " at " + timeOf(range.to) + ", " + Format.duration((Date.parse(range.to) - Date.parse(range.from)) / 1000)
        return Format.readDuration(toField.text) ? "Ends at " + timeOf(range.to) : ""
    }

    function show(entry) {
        root.entry = entry
        what.text = entry.detail ?? ""
        clientField.fill(entry.client, entry.project)
        showTimes()
        problem.text = ""
        isPartlyTaken = false
        open()
        what.forceActiveFocus()
    }

    function showTimes() {
        dateField.text = Session.dayOf(entry.from)
        fromField.text = timeOf(entry.from)
        toField.text = timeOf(entry.to)
    }

    function addAt(from, to) {
        show({
            from: from,
            to: to
        })
    }

    /** Proposes the time that the tracker counts after an action on another device. Nothing is saved until the owner agrees. */
    function addPoint(point) {
        Api.ask("GET", Session.day("/api/clients/log"), undefined, (ok, log) => {
            const start = Date.parse(point.from)
            const next = ok ? log.find(entry => !entry.point && !entry.away && Date.parse(entry.from) > start) : null
            const end = Math.min(start + Settings.remoteGapMinutes * 60000, next ? Date.parse(next.from) : Infinity, Date.now())
            const offer = Rules.offerOf(point)
            show(Object.assign({}, point, {
                to: new Date(end).toISOString(),
                detail: Session.title(point),
                client: point.client ?? offer?.client,
                project: point.client ? point.project : offer?.project
            }))
            toField.forceActiveFocus()
            toField.selectAll()
        }, true)
    }

    function add() {
        const now = new Date()
        const isToday = Session.date === Session.today
        const end = isToday ? new Date(Math.floor(now / 300000) * 300000) : momentOn(Session.date, "10:00")
        show({
            from: new Date(end - 1800000).toISOString(),
            to: end.toISOString()
        })
        const [proposed, times] = [entry, typedTimes()]
        Api.ask("GET", Session.day("/api/clients/log"), undefined, (ok, log) => {
            const gap = ok ? Entries.latestGap(log, isToday ? now : null) : null
            if (!gap || !visible || entry !== proposed || typedTimes() !== times)
                return
            entry = gap
            showTimes()
        })
    }

    function typedTimes() {
        return [dateField.text, fromField.text, toField.text].join()
    }

    /** The end field also takes a length, for example 45m. */
    function endAfter(from) {
        const length = Format.readDuration(toField.text)
        return from && length ? new Date(Date.parse(from) + length * 1000).toISOString() : ""
    }

    function typedRange() {
        const from = Format.instantIn(fromField.text, entry.from, entry)
        const to = endAfter(from) || Format.instantIn(toField.text, entry.to, entry)
        return {
            from: from,
            to: Date.parse(to) <= Date.parse(entry.to) ? to : ""
        }
    }

    /** Keeps the exact seconds of a time that nobody changed. An end before the start is on the next day. */
    function rangeOn(date) {
        const momentIn = (text, original) => date === Session.dayOf(entry.from) && text.trim().padStart(5, "0") === timeOf(original) ? original : momentOn(date, text)?.toISOString() ?? ""
        const from = momentIn(fromField.text, entry.from)
        const range = {
            from: from,
            to: endAfter(from) || momentIn(toField.text, entry.to)
        }
        if (range.from && range.to && Date.parse(range.to) < Date.parse(range.from) && timeOf(range.to) !== timeOf(range.from)) {
            const end = new Date(range.to)
            end.setDate(end.getDate() + 1)
            range.to = end.toISOString()
        }
        return range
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

    function save(fillGaps) {
        if (saving)
            return
        const title = what.text.trim() || (client ? Session.label(client) : "")
        const project = client && projectField.text.trim() || null
        const date = isFree ? Format.readDate(dateField.text.trim()) : ""
        const {
            from,
            to
        } = isFree ? rangeOn(date) : typedRange()
        if (!title)
            problem.text = "Say what you did, or choose a client"
        else if (isFree && !date)
            problem.text = "Enter a date, for example 15.11 or 2026-11-15"
        else if (!from || !to || Date.parse(from) >= Date.parse(to))
            problem.text = isFree ? "Enter a start and a later end, for example 09:00 and 10:30, or 09:00 and 45m" : "Use times from " + timeOf(entry.from) + " to " + timeOf(entry.to)
        else {
            saving = true
            const work = {
                title: title,
                from: from,
                to: to,
                client: client || null,
                project: project,
                fillGaps: fillGaps === true
            }
            if (editing)
                Entries.changeEntry(entry.entryId, work, finish)
            else if (isFree)
                Entries.addEntry(work, finish)
            else
                Entries.describeBreak({
                    breakId: entry.breakId,
                    from: from,
                    to: to
                }, title, client, project, finish)
        }
    }

    Label {
        visible: !!root.entry.point
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: ["One action at " + timeOf(root.entry.from ?? 0) + " on another device. How long it took was not measured, so the end is a proposal.", Rules.evidence(root.entry)].filter(part => part).join("\n")
        color: Theme.soft
    }
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 6
        Label {
            text: "What did you do?"
            color: Theme.soft
        }
        Field {
            id: what
            Layout.fillWidth: true
            Accessible.name: "What did you do?"
            placeholderText: "Call about the launch"
            onTextEdited: problem.text = ""
            onAccepted: root.save()
        }
    }
    ClientField {
        id: clientField
        Layout.fillWidth: true
        offersProjects: true
        project: projectField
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
            visible: root.isFree
            text: "On"
            color: Theme.soft
        }
        Field {
            id: dateField
            visible: root.isFree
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
    Label {
        visible: root.ending !== ""
        Layout.fillWidth: true
        text: root.ending
        color: Theme.muted
    }
    Label {
        visible: (root.entry.clients ?? []).length > 1
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: "This time is split between " + (root.entry.clients ?? []).map(name => Session.label(name) || "no client").join(" and ") + ". Save gives all of it to one client."
        color: Theme.muted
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
            text: root.editing ? "Save" : root.isFree ? "Add" : "Record"
            primary: true
            enabled: Api.online && !root.saving
            onClicked: root.save()
        }
    ]
}

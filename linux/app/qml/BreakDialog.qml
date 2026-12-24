import QtQuick
import QtQuick.Layouts

Dialog {
    id: root
    heading: editing ? "Edit added time" : isFree ? "Add time" : "Add work"
    property var entry: ({})
    property bool saving: false
    property bool isPartlyTaken: false
    /** The time that a length button leaves alone: the end while the time ends now, or else the start. */
    property bool keepsEnd: false
    /** The free time that "Whole gap" fills. */
    property var gap: null
    readonly property var range: {
        const date = isFree && entry.from ? Format.readDate(dateField.text.trim()) : ""
        return !isFree ? typedRange() : date ? rangeOn(date) : {}
    }

    readonly property bool editing: !!entry.entryId
    readonly property bool isFree: editing || !entry.breakId
    readonly property string client: clientField.client
    readonly property string ending: {
        const seconds = (Date.parse(range.to) - Date.parse(range.from)) / 1000
        if (!(seconds > 0))
            return ""
        const [first, last] = [range.from, range.to].map(instant => Format.iso(new Date(instant)))
        const end = first !== last ? "Ends on " + Format.shortDate(last) + " at " + timeOf(range.to) + ", " : Format.readDuration(toField.text) ? "Ends at " + timeOf(range.to) + ", " : ""
        return end + Format.duration(seconds)
    }

    function show(entry) {
        root.entry = entry
        keepsEnd = false
        gap = null
        what.text = entry.detail ?? ""
        clientField.fill(entry.client, entry.project)
        showTimes()
        problem = ""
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
        keepsEnd = true
        const [proposed, typed] = [entry, typedText()]
        Api.ask("GET", Session.day("/api/clients/log"), undefined, (ok, log) => {
            const found = ok ? Entries.latestGap(log, isToday ? now : null) : null
            if (found && visible && entry === proposed && typedText() === typed)
                propose(found)
        })
    }

    function propose(found) {
        entry = found
        gap = {
            from: found.since ?? found.from,
            to: found.to
        }
        keepsEnd = !!found.since
        showTimes()
    }

    function fits(minutes) {
        return !gap || Date.parse(gap.to) - Date.parse(gap.from) > minutes * 60000
    }

    function setTimes(from, to) {
        entry = Object.assign({}, entry, {
            from: from,
            to: to
        })
        showTimes()
        problem = ""
    }

    /** Keeps the one end that is right. An unclear time stays for the owner to correct. */
    function setLength(minutes) {
        const [from, to] = [Date.parse(range.from), Date.parse(range.to)]
        if (keepsEnd && to)
            setTimes(new Date(to - minutes * 60000).toISOString(), range.to)
        else if (from)
            setTimes(range.from, new Date(from + minutes * 60000).toISOString())
    }

    function typedText() {
        return [what.text, clientField.client, projectField.text, typedTimes()].join("\n")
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
            problem = message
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
            refuse("Say what you did, or choose a client", what)
        else if (isFree && !date)
            refuse("Enter a date, for example 15.11 or 2026-11-15", dateField)
        else if (!from || !to || Date.parse(from) >= Date.parse(to))
            refuse(isFree ? "Enter a start and a later end, for example 09:00 and 10:30, or 09:00 and 45m" : "Use times from " + timeOf(entry.from) + " to " + timeOf(entry.to), from ? toField : fromField)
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
    FormField {
        label: "What did you do?"
        Field {
            id: what
            Layout.fillWidth: true
            Accessible.name: "What did you do?"
            placeholderText: "Call about the launch"
            onTextEdited: root.problem = ""
            onAccepted: root.save()
        }
    }
    ClientField {
        id: clientField
        Layout.fillWidth: true
        offersProjects: true
        project: projectField
        onEdited: root.problem = ""
        onAccepted: root.save()
    }
    FormField {
        visible: root.client !== ""
        label: "Project (optional)"
        Field {
            id: projectField
            placeholderText: Session.projectsOf(root.client).join(", ")
            Layout.fillWidth: true
            Accessible.name: "Project"
            onAccepted: root.save()
        }
    }
    RowLayout {
        spacing: Theme.snug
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
            onTextEdited: root.keepsEnd = false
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
            onTextEdited: root.keepsEnd = !Format.readDuration(text)
            onAccepted: root.save()
        }
    }
    Label {
        visible: root.ending !== ""
        Layout.fillWidth: true
        text: root.ending
        color: Theme.muted
    }
    Flow {
        visible: root.isFree && !root.editing
        Layout.fillWidth: true
        spacing: Theme.snug
        Repeater {
            model: [[15, "15m"], [30, "30m"], [60, "1h"]].filter(([minutes]) => root.fits(minutes))
            AppButton {
                required property var modelData
                text: modelData[1]
                compact: true
                onClicked: root.setLength(modelData[0])
            }
        }
        AppButton {
            visible: root.gap !== null
            text: "Whole gap"
            hint: root.gap ? Entries.timesOf(root.gap) + ", " + Format.duration((Date.parse(root.gap.to) - Date.parse(root.gap.from)) / 1000) : ""
            compact: true
            onClicked: root.setTimes(root.gap.from, root.gap.to)
        }
    }
    Label {
        visible: (root.entry.clients ?? []).length > 1
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: "This time is split between " + (root.entry.clients ?? []).map(name => Session.label(name) || "unassigned").join(" and ") + ". Save assigns all of it to one client."
        color: Theme.muted
    }
    buttons: [
        Item {
            Layout.fillWidth: true
        },
        AppButton {
            visible: root.isPartlyTaken
            text: "Fill the free time"
            onClicked: root.save(true)
        },
        AppButton {
            text: "Cancel"
            variant: "quiet"
            onClicked: root.close()
        },
        AppButton {
            text: root.editing ? "Save" : "Add"
            variant: "primary"
            enabled: Api.online && !root.saving
            busy: root.saving
            onClicked: root.save()
        }
    ]
}

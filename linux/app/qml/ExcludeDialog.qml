import QtQuick
import QtQuick.Layouts

SaveDialog {
    id: root
    action: seconds ? "Exclude " + Format.duration(seconds) : "Exclude"
    isDanger: true
    canSave: seconds > 0
    onConfirmed: save()
    heading: range.from ? "Exclude " + Entries.timesOf(range) : ""
    property var range: ({})
    property real seconds: 0
    property int asked: 0

    function show(range) {
        root.range = range
        seconds = 0
        reason.text = ""
        problem = ""
        open()
        reason.input.forceActiveFocus()
        const request = ++asked
        Api.ask("GET", "/api/clients/exclusions/preview" + Format.query({
            from: range.from,
            to: range.to
        }), undefined, (ok, answer) => {
            if (request !== asked)
                return
            if (ok && !Session.isBilled(answer))
                seconds = answer.seconds
            problem = !ok ? Session.reasonOf(answer.message, answer) : Session.isBilled(answer) ? Session.billedText : answer.seconds > 0 ? "" : "No time is recorded here"
        }, true)
    }

    function save() {
        if (saving || !canSave || !Api.online)
            return
        saving = true
        Entries.excludeTime({
            from: range.from,
            to: range.to,
            reason: reason.text.trim()
        }, finish)
    }

    Paragraph {
        text: (root.seconds ? Format.duration(root.seconds) : "This time") + " will count nowhere: not in the day, for a client or in Insights. It stays stored, and you can restore it in Activity."
        color: Theme.soft
    }
    Entry {
        id: reason
        label: "Reason (optional)"
        name: "Reason"
        maximumLength: 200
        placeholder: "Private, or the computer was left on"
        onAccepted: root.save()
    }
    Paragraph {
        color: Theme.muted
        font.pixelSize: Theme.small
        text: "“Not client work” is different: it stays in your recorded time."
    }
}

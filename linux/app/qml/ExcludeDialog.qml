import QtQuick
import QtQuick.Layouts

Dialog {
    id: root
    heading: range.from ? "Exclude " + Entries.timesOf(range) : ""
    property var range: ({})
    property real seconds: 0
    property bool saving: false
    property int asked: 0

    function show(range) {
        root.range = range
        seconds = 0
        reason.text = ""
        problem = ""
        open()
        reason.forceActiveFocus()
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
        if (saving || !confirm.enabled)
            return
        saving = true
        Entries.excludeTime({
            from: range.from,
            to: range.to,
            reason: reason.text.trim()
        }, (ok, message) => {
            saving = false
            if (ok)
                close()
            else
                problem = message
        })
    }

    Label {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: (root.seconds ? Format.duration(root.seconds) : "This time") + " will count nowhere: not in the day, for a client or in Insights. It stays stored, and you can restore it in Activity."
        color: Theme.soft
    }
    FormField {
        label: "Reason (optional)"
        Field {
            id: reason
            Layout.fillWidth: true
            maximumLength: 200
            placeholderText: "Private, or the computer was left on"
            Accessible.name: "Reason"
            onAccepted: root.save()
        }
    }
    Label {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: "“Not client work” is different: it stays in your recorded time."
        color: Theme.muted
        font.pixelSize: Theme.small
    }
    buttons: [
        Item {
            Layout.fillWidth: true
        },
        AppButton {
            text: "Cancel"
            variant: "quiet"
            onClicked: root.close()
        },
        AppButton {
            id: confirm
            text: root.seconds ? "Exclude " + Format.duration(root.seconds) : "Exclude"
            variant: "primary"
            enabled: Api.online && !root.saving && root.seconds > 0
            busy: root.saving
            onClicked: root.save()
        }
    ]
}

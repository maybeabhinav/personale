import QtQuick
import QtQuick.Layouts

Dialog {
    id: root
    property var range: ({})
    property real seconds: 0
    property bool saving: false
    property int asked: 0

    function show(range) {
        root.range = range
        seconds = 0
        reason.text = ""
        problem.text = ""
        open()
        reason.forceActiveFocus()
        const request = ++asked
        Api.ask("GET", "/api/clients/exclusions/preview" + Format.query({
            from: range.from,
            to: range.to
        }), undefined, (ok, answer) => {
            if (request !== asked)
                return
            if (ok && !answer.billed)
                seconds = answer.seconds
            problem.text = !ok ? answer?.message ?? "The server did not answer" : answer.billed ? "A part of this time is billed. Reopen its period in Billing first." : answer.seconds > 0 ? "" : "No time is recorded here"
        }, true)
    }

    function save() {
        if (saving || !confirm.enabled)
            return
        saving = true
        Session.excludeTime({
            from: range.from,
            to: range.to,
            reason: reason.text.trim()
        }, (ok, message) => {
            saving = false
            if (ok)
                close()
            else
                problem.text = message
        })
    }

    Label {
        Layout.fillWidth: true
        text: root.range.from ? "Exclude " + Session.timesOf(root.range) : ""
        font.pixelSize: 15
        font.weight: Font.DemiBold
    }
    Label {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: (root.seconds ? Format.duration(root.seconds) : "This time") + " will count nowhere: not in the day, for a client, on an invoice or in Insights. It stays stored, and you can restore it in Activity."
        color: Theme.soft
    }
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 6
        Label {
            text: "Reason (optional)"
            color: Theme.soft
        }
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
            id: confirm
            text: root.seconds ? "Exclude " + Format.duration(root.seconds) : "Exclude"
            primary: true
            enabled: Api.online && !root.saving && root.seconds > 0
            onClicked: root.save()
        }
    ]
}

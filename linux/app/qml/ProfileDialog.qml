import QtQuick
import QtQuick.Layouts

Dialog {
    id: root
    property string client
    property bool saving: false
    property string part: "client"
    readonly property ProfileTerms terms: termsLoader.item as ProfileTerms
    readonly property var projects: terms?.projects ?? Session.projectsOf(client)

    function show(name) {
        const profile = Billing.profileOf(name)
        client = name
        part = "client"
        nameField.text = name
        hoursField.text = Format.typed(profile.monthlyHours)
        archived.checked = profile.archived
        terms?.load(profile)
        problem.text = ""
        open()
        nameField.forceActiveFocus()
    }

    function refuse(where, message) {
        part = where
        problem.text = message
    }

    function save() {
        if (saving)
            return
        const name = nameField.text.trim()
        const hours = Format.number(hoursField.text)
        const wrong = terms?.problem()
        if (!name)
            return refuse("client", "Enter a name")
        if (hours !== null && !(hours >= 0))
            return refuse("client", "Hours per month are a number, for example 60")
        if (wrong)
            return refuse(...wrong)
        saving = true
        const done = (ok, message) => {
            saving = false
            if (ok)
                close()
            else
                problem.text = message
        }
        const before = Billing.profileOf(client)
        const profile = Object.assign({}, before, {
            client: name,
            monthlyHours: hours,
            archived: archived.checked
        }, terms?.values())
        const ratesOf = known => JSON.stringify(Object.entries(known.projectRates ?? {}).sort())
        const isChanged = ratesOf(profile) !== ratesOf(before) || Object.keys(profile).some(key => !["client", "projectRates"].includes(key) && (profile[key] ?? null) !== (before[key] ?? null))
        const saveRest = () => isChanged || !client ? Billing.saveProfile(Object.assign({}, before, {
                client: name
            }), profile, done) : done(true, "")
        if (!client && Session.clients.some(known => known.toLowerCase() === name.toLowerCase()))
            done(false, name + " already exists")
        else if (!client || name === client)
            saveRest()
        else
            Session.renameClient(client, name, (ok, message) => {
                if (!ok) {
                    done(ok, message)
                    return
                }
                client = name
                saveRest()
            })
    }

    component Entry: ColumnLayout {
        property alias label: caption.text
        spacing: 6
        Label {
            id: caption
            Layout.fillWidth: true
            color: Theme.soft
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 12
        Label {
            Layout.fillWidth: true
            text: root.client || "New client"
            font.pixelSize: Theme.heading
            font.weight: Font.DemiBold
        }
        Segmented {
            visible: Settings.billing
            options: [["client", "Client"], ["invoices", "Invoices"]].map(([value, label]) => ({
                        value,
                        label
                    }))
            value: root.part
            onPicked: value => root.part = value
        }
    }
    RowLayout {
        visible: root.part === "client"
        Layout.fillWidth: true
        spacing: 12
        Entry {
            label: "Name"
            Layout.fillWidth: true
            Field {
                id: nameField
                Layout.fillWidth: true
                Accessible.name: "Name"
                onAccepted: root.save()
            }
        }
        Entry {
            label: "Hours per month"
            Field {
                id: hoursField
                implicitWidth: 124
                Accessible.name: "Hours per month"
                placeholderText: "No limit"
                onAccepted: root.save()
            }
        }
    }
    Loader {
        id: termsLoader
        active: Settings.billing
        visible: active
        Layout.fillWidth: true
        sourceComponent: ProfileTerms {
            client: root.client
            part: root.part
            onAccepted: root.save()
        }
        onLoaded: root.terms.load(Billing.profileOf(root.client))
    }
    Entry {
        visible: !Settings.billing && root.projects.length > 0
        label: "Projects"
        Layout.fillWidth: true
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: root.projects.join(", ")
        }
    }
    SettingRow {
        visible: root.client !== "" && root.part === "client"
        label: "Archived"
        help: "Keeps the rules and past time, and frees the number key."
        Toggle {
            id: archived
            Accessible.name: "Archived"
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
            text: "Save"
            primary: true
            enabled: Api.online && !root.saving
            onClicked: root.save()
        }
    ]
}

import QtQuick
import QtQuick.Layouts

Dialog {
    id: root
    property string client
    property bool saving: false
    property string part: "client"
    readonly property ProfileTerms terms: termsLoader.item as ProfileTerms
    /** The place of the client among the keys, or -1. */
    readonly property int keyNow: Session.quickClients.indexOf(client)
    readonly property var projects: terms?.projects ?? Session.projectsOf(client)

    function show(name) {
        const profile = Billing.profileOf(name)
        client = name
        part = "client"
        nameField.text = name
        hoursField.text = Format.typed(profile.monthlyHours)
        keyPicker.currentIndex = keyNow
        archived.checked = profile.archived
        terms?.load(profile)
        problem = ""
        open()
        nameField.forceActiveFocus()
    }

    function refuseIn(where, message, field) {
        part = where
        refuse(message, field)
    }

    function save() {
        if (saving)
            return
        const name = nameField.text.trim()
        const hours = Format.number(hoursField.text)
        const wrong = terms?.problem()
        if (!name)
            return refuseIn("client", "Enter a name", nameField)
        if (hours !== null && !(hours >= 0))
            return refuseIn("client", "Hours per month are a number, for example 60", hoursField)
        if (wrong)
            return refuseIn(...wrong)
        saving = true
        const key = keyPicker.currentIndex === keyNow || archived.checked ? 0 : keyPicker.currentIndex + 1
        const done = (ok, message) => {
            saving = false
            if (ok && key > 0)
                Session.giveKey(name, key)
            if (ok)
                close()
            else
                problem = message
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

    heading: client || "New client"
    tools: Segmented {
        visible: Settings.billing
        options: [["client", "Client"], ["invoices", "Invoices"]].map(([value, label]) => ({
                    value,
                    label
                }))
        value: root.part
        onPicked: value => root.part = value
    }

    RowLayout {
        visible: root.part === "client"
        Layout.fillWidth: true
        spacing: Theme.gap
        FormField {
            label: "Name"
            Field {
                id: nameField
                Layout.fillWidth: true
                Accessible.name: "Name"
                onAccepted: root.save()
            }
        }
        FormField {
            label: "Hours per month"
            Layout.fillWidth: false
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
    FormField {
        visible: !Settings.billing && root.projects.length > 0
        label: "Projects"
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: root.projects.join(", ")
        }
    }
    SettingRow {
        visible: root.client !== "" && root.part === "client" && !archived.checked && Session.activeClients.length > 1
        label: "Number key"
        help: "The others move on. The colors stay."
        Picker {
            id: keyPicker
            implicitWidth: 124
            model: Session.quickClients.map((name, at) => ({
                        label: String(at + 1),
                        detail: name,
                        value: at
                    }))
            displayText: "None"
            Accessible.name: "Number key"
        }
    }
    SettingRow {
        visible: root.client !== "" && root.part === "client"
        label: "Archived"
        help: "Keeps the rules and past time, and frees the number key."
        CheckBox {
            id: archived
            Accessible.name: "Archived"
        }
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
            text: "Save"
            variant: "primary"
            enabled: Api.online && !root.saving
            busy: root.saving
            onClicked: root.save()
        }
    ]
}

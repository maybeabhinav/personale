import QtQuick
import QtQuick.Layouts

Dialog {
    id: root
    property string client
    property bool saving: false
    property var projects: []
    property var projectTexts: ({})

    function show(name) {
        const profile = Session.profileOf(name)
        client = name
        nameField.text = name
        rateField.text = profile.rate ?? ""
        currencyField.text = profile.currency ?? ""
        const rates = profile.projectRates ?? {}
        projects = [...new Set([...Session.projectsOf(name), ...Object.keys(rates)])].sort()
        projectTexts = Object.assign({}, rates)
        hoursField.text = profile.monthlyHours ?? ""
        archived.checked = profile.archived
        addressField.text = profile.address ?? ""
        problem.text = ""
        open()
        nameField.forceActiveFocus()
    }

    function numberOf(text) {
        const plain = String(text).trim().replace(",", ".")
        return plain === "" ? null : Number(plain)
    }

    function save() {
        const rate = numberOf(rateField.text)
        const hours = numberOf(hoursField.text)
        const name = nameField.text.trim()
        const projectRates = {}
        for (const project of projects) {
            const value = numberOf(projectTexts[project] ?? "")
            if (value !== null)
                projectRates[project] = value
        }
        if (saving)
            return
        if (!name || isNaN(rate) || rate < 0 || isNaN(hours) || hours < 0 || Object.values(projectRates).some(value => isNaN(value) || value < 0)) {
            problem.text = name ? "Enter numbers, for example 85 or 85.50" : "Enter a name"
            return
        }
        saving = true
        const done = (ok, message) => {
            saving = false
            if (ok)
                close()
            else
                problem.text = message
        }
        const profile = {
            client: name,
            rate: rate,
            monthlyHours: hours,
            archived: archived.checked,
            address: addressField.text.trim() || null,
            currency: currencyField.text.trim() || null,
            projectRates: projectRates
        }
        const before = Session.profileOf(client)
        const rates = known => JSON.stringify(projects.map(project => known?.[project] ?? null))
        const isChanged = profile.currency !== (before.currency ?? null) || rates(projectRates) !== rates(before.projectRates) || rate !== (before.rate ?? null) || hours !== (before.monthlyHours ?? null) || archived.checked !== before.archived || profile.address !== (before.address ?? null)
        const saveRest = () => isChanged || !client ? Session.saveProfile(profile, done) : done(true, "")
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

    Label {
        text: root.client ? "Client" : "New client"
        font.pixelSize: 15
        font.weight: Font.DemiBold
    }
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 6
        Label {
            text: "Name"
            color: Theme.soft
        }
        Field {
            id: nameField
            Layout.fillWidth: true
            Accessible.name: "Name"
            onAccepted: root.save()
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 12
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            Label {
                text: "Hourly rate"
                color: Theme.soft
            }
            Field {
                id: rateField
                Layout.fillWidth: true
                Accessible.name: "Hourly rate"
                placeholderText: "85"
                onAccepted: root.save()
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            Label {
                text: "Currency"
                color: Theme.soft
            }
            Field {
                id: currencyField
                Layout.fillWidth: true
                Accessible.name: "Currency"
                placeholderText: Settings.currency
                maximumLength: 10
                onAccepted: root.save()
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            Label {
                text: "Hours per month"
                color: Theme.soft
            }
            Field {
                id: hoursField
                Layout.fillWidth: true
                Accessible.name: "Hours per month"
                placeholderText: "60"
                onAccepted: root.save()
            }
        }
    }
    ColumnLayout {
        visible: root.projects.length > 0
        Layout.fillWidth: true
        spacing: 6
        Label {
            Layout.fillWidth: true
            text: "Rate per project. Empty means the hourly rate."
            color: Theme.soft
        }
        Repeater {
            model: root.projects
            RowLayout {
                id: line
                required property string modelData
                Layout.fillWidth: true
                spacing: 12
                Label {
                    Layout.fillWidth: true
                    text: line.modelData
                }
                Field {
                    implicitWidth: 110
                    text: root.projectTexts[line.modelData] ?? ""
                    placeholderText: rateField.text
                    Accessible.name: "Hourly rate of " + line.modelData
                    onTextEdited: root.projectTexts[line.modelData] = text
                    onAccepted: root.save()
                }
            }
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 6
        Label {
            text: "Billing address, for invoices"
            color: Theme.soft
        }
        NotesField {
            id: addressField
            Layout.fillWidth: true
            Accessible.name: "Billing address"
        }
    }
    SettingRow {
        visible: root.client !== ""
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

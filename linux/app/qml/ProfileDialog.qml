import QtQuick
import QtQuick.Layouts

Dialog {
    id: root
    property string client
    property bool saving: false
    property string part: "client"
    property var rates: ({})
    property string layout
    readonly property var projects: {
        const known = client ? (projectsQuery.data ?? []).filter(entry => entry.client === client).map(entry => entry.project) : []
        return [...new Set([...known, ...Object.keys(rates)])].sort()
    }
    readonly property var layouts: [["day", "Per day"], ["project", "Per project"], ["line", "One line"]].map(([value, label]) => ({
                value,
                label
            }))

    function show(name) {
        const profile = Billing.profileOf(name)
        client = name
        part = "client"
        nameField.text = name
        rateField.text = Format.typed(profile.rate)
        currencyField.text = profile.currency ?? ""
        rates = ratesFrom(profile.projectRates ?? {}, Format.typed)
        projectField.text = ""
        projectRateField.text = ""
        hoursField.text = Format.typed(profile.monthlyHours)
        archived.checked = profile.archived
        addressField.text = profile.address ?? ""
        taxField.text = Format.typed(profile.taxPercent)
        dueField.text = Format.typed(profile.dueDays)
        noteField.text = profile.invoiceNote ?? ""
        layout = profile.invoiceLayout ?? "day"
        problem.text = ""
        open()
        nameField.forceActiveFocus()
    }

    /** Leaves out a project without a rate. */
    function ratesFrom(known, read) {
        const found = {}
        for (const project of Object.keys(known).filter(project => read(known[project]) !== null))
            found[project] = read(known[project])
        return found
    }

    function setRate(project, text) {
        rates = Object.assign({}, rates, {
            [project]: text
        })
    }

    /** Takes the typed project into the list. A known name keeps its spelling. */
    function addProject() {
        const name = projectField.text.trim()
        if (!name)
            return
        setRate(projects.find(project => project.toLowerCase() === name.toLowerCase()) ?? name, projectRateField.text)
        projectField.text = ""
        projectRateField.text = ""
    }

    function refuse(where, message) {
        part = where
        problem.text = message
    }

    function save() {
        if (saving)
            return
        const isBelow = (value, limit) => value === null || value >= 0 && value < limit
        const name = nameField.text.trim()
        const [rate, hours, tax, days] = [rateField, hoursField, taxField, dueField].map(field => Format.number(field.text))
        const example = "Enter numbers, for example 85 or " + Format.decimal(85.5)
        if (!name)
            return refuse("client", "Enter a name")
        if (projectField.text.trim() && !projectRateField.text.trim())
            return refuse("client", "Enter a rate for " + projectField.text.trim())
        addProject()
        const projectRates = ratesFrom(rates, Format.number)
        if (![rate, hours, ...Object.values(projectRates)].every(value => isBelow(value, Infinity)))
            return refuse("client", example)
        if (!isBelow(tax, 100))
            return refuse("invoices", "The tax is a number from 0 to 99")
        if (!isBelow(days, 366) || days !== null && !Number.isInteger(days))
            return refuse("invoices", "Days to pay are a whole number from 0 to 365")
        saving = true
        const done = (ok, message) => {
            saving = false
            if (ok)
                close()
            else
                problem.text = message
        }
        const before = Billing.profileOf(client)
        const profile = {
            client: name,
            rate: rate,
            monthlyHours: hours,
            archived: archived.checked,
            address: addressField.text.trim() || null,
            currency: currencyField.text.trim() || null,
            projectRates: projectRates,
            taxPercent: tax,
            dueDays: days,
            invoiceNote: noteField.text.trim() || null,
            invoiceLayout: layout === "day" ? null : layout
        }
        const ratesOf = known => JSON.stringify(Object.entries(known.projectRates ?? {}).sort())
        const isChanged = ratesOf(profile) !== ratesOf(before) || Object.keys(profile).some(key => !["client", "projectRates"].includes(key) && profile[key] !== (before[key] ?? null))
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

    Query {
        id: projectsQuery
        live: false
        path: root.visible ? "/api/clients/projects" : ""
    }

    component Entry: ColumnLayout {
        property alias label: caption.text
        Layout.fillWidth: true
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
            font.pixelSize: 15
            font.weight: Font.DemiBold
        }
        Segmented {
            options: [["client", "Client"], ["invoices", "Invoices"]].map(([value, label]) => ({
                        value,
                        label
                    }))
            value: root.part
            onPicked: value => root.part = value
        }
    }
    ColumnLayout {
        visible: root.part === "client"
        Layout.fillWidth: true
        spacing: 14
        Entry {
            label: "Name"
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
            uniformCellSizes: true
            Entry {
                label: "Hourly rate"
                Field {
                    id: rateField
                    Layout.fillWidth: true
                    Accessible.name: "Hourly rate"
                    placeholderText: "85"
                    onAccepted: root.save()
                }
            }
            Entry {
                label: "Currency"
                Field {
                    id: currencyField
                    Layout.fillWidth: true
                    Accessible.name: "Currency"
                    placeholderText: Settings.currency
                    maximumLength: 10
                    onAccepted: root.save()
                }
            }
            Entry {
                label: "Hours per month"
                Field {
                    id: hoursField
                    Layout.fillWidth: true
                    Accessible.name: "Hours per month"
                    placeholderText: "60"
                    onAccepted: root.save()
                }
            }
        }
        Entry {
            label: "Rate per project. Empty means the hourly rate."
            Repeater {
                model: root.projects
                RowLayout {
                    id: line
                    required property string modelData
                    readonly property string known: root.rates[modelData] ?? ""
                    Layout.fillWidth: true
                    spacing: 12
                    Label {
                        Layout.fillWidth: true
                        leftPadding: 10
                        text: line.modelData
                    }
                    Field {
                        implicitWidth: 110
                        text: line.known
                        placeholderText: rateField.text
                        Accessible.name: "Hourly rate of " + line.modelData
                        onTextEdited: root.setRate(line.modelData, text)
                        onAccepted: root.save()
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Field {
                    id: projectField
                    Layout.fillWidth: true
                    placeholderText: "Another project"
                    maximumLength: 200
                    Accessible.name: "Another project"
                    onAccepted: projectRateField.forceActiveFocus()
                }
                Field {
                    id: projectRateField
                    implicitWidth: 110
                    placeholderText: "Rate"
                    Accessible.name: "Rate of the other project"
                    onAccepted: {
                        root.addProject()
                        projectField.forceActiveFocus()
                    }
                }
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
    }
    ColumnLayout {
        visible: root.part === "invoices"
        Layout.fillWidth: true
        spacing: 14
        Entry {
            label: "Billing address"
            NotesField {
                id: addressField
                Layout.fillWidth: true
                Accessible.name: "Billing address"
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            uniformCellSizes: true
            Entry {
                label: "Tax, %"
                Field {
                    id: taxField
                    Layout.fillWidth: true
                    placeholderText: Format.typed(Settings.taxPercent)
                    Accessible.name: "Tax percent"
                    onAccepted: root.save()
                }
            }
            Entry {
                label: "Days to pay"
                Field {
                    id: dueField
                    Layout.fillWidth: true
                    placeholderText: String(Settings.dueDays)
                    Accessible.name: "Days to pay"
                    onAccepted: root.save()
                }
            }
        }
        Entry {
            label: "Lines on an invoice"
            Segmented {
                options: root.layouts
                value: root.layout
                onPicked: value => root.layout = value
            }
        }
        Entry {
            label: "Text below the total"
            NotesField {
                id: noteField
                Layout.fillWidth: true
                Accessible.name: "Text on invoices"
            }
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: "Gray values are the defaults from Settings. 0 days prints no due date."
            color: Theme.muted
            font.pixelSize: 12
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

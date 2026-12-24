import QtQuick
import QtQuick.Layouts

/** The rates and the invoice terms of one client. */
ColumnLayout {
    id: root
    required property string client
    property string part: "client"
    property var rates: ({})
    property string layout
    readonly property var projects: [...new Set([...(client ? Session.projectsOf(client) : []), ...Object.keys(rates)])].sort()
    readonly property var layouts: [["day", "Per day"], ["project", "Per project"], ["line", "One line"]].map(([value, label]) => ({
                value,
                label
            }))
    signal accepted

    spacing: 14

    function load(profile) {
        rateField.text = Format.typed(profile.rate)
        currencyField.text = profile.currency ?? ""
        rates = ratesFrom(profile.projectRates ?? {}, Format.typed)
        projectField.text = ""
        projectRateField.text = ""
        addressField.text = profile.address ?? ""
        taxField.text = Format.typed(profile.taxPercent)
        dueField.text = Format.typed(profile.dueDays)
        noteField.text = profile.invoiceNote ?? ""
        layout = profile.invoiceLayout ?? "day"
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

    /** The first wrong value as the part it is in and a message, or null. */
    function problem() {
        const isBelow = (value, limit) => value === null || value >= 0 && value < limit
        if (projectField.text.trim() && !projectRateField.text.trim())
            return ["client", "Enter a rate for " + projectField.text.trim()]
        addProject()
        const [rate, tax, days] = [rateField, taxField, dueField].map(field => Format.number(field.text))
        if (![rate, ...Object.values(ratesFrom(rates, Format.number))].every(value => isBelow(value, Infinity)))
            return ["client", "Enter numbers, for example 85 or " + Format.decimal(85.5)]
        if (!isBelow(tax, 100))
            return ["invoices", "The tax is a number from 0 to 99"]
        if (!isBelow(days, 366) || days !== null && !Number.isInteger(days))
            return ["invoices", "Days to pay are a whole number from 0 to 365"]
        return null
    }

    function values() {
        return {
            rate: Format.number(rateField.text),
            address: addressField.text.trim() || null,
            currency: currencyField.text.trim() || null,
            projectRates: ratesFrom(rates, Format.number),
            taxPercent: Format.number(taxField.text),
            dueDays: Format.number(dueField.text),
            invoiceNote: noteField.text.trim() || null,
            invoiceLayout: layout === "day" ? null : layout
        }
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

    ColumnLayout {
        visible: root.part === "client"
        Layout.fillWidth: true
        spacing: 14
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
                    onAccepted: root.accepted()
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
                    onAccepted: root.accepted()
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
                        onAccepted: root.accepted()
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
                    onAccepted: root.accepted()
                }
            }
            Entry {
                label: "Days to pay"
                Field {
                    id: dueField
                    Layout.fillWidth: true
                    placeholderText: String(Settings.dueDays)
                    Accessible.name: "Days to pay"
                    onAccepted: root.accepted()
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
            font.pixelSize: Theme.small
        }
    }
}

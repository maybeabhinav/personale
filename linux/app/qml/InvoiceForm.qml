import QtQuick
import QtQuick.Layouts

/** What the owner types for one invoice. An empty field means the value of the client or the default, which the statement knows. */
ColumnLayout {
    id: root
    required property string client
    required property string currency
    required property var statement
    required property var numbers
    property bool narrow: false
    property string layout
    property var extras: []
    property bool asksBusiness: false

    readonly property var typedRate: Format.number(rateField.text)
    readonly property var typedTax: Format.number(taxField.text)
    readonly property bool isRateWrong: isNaN(typedRate ?? 0) || typedRate < 0
    readonly property bool isTaxWrong: isNaN(typedTax ?? 0) || typedTax < 0 || typedTax >= 100
    readonly property var rate: isRateWrong || typedRate === null ? undefined : typedRate
    readonly property var terms: Object.assign({}, rate === undefined ? {} : {
        rate: rate
    }, typedTax === null || isTaxWrong ? {} : {
        tax: typedTax
    }, layout ? {
        layout: layout
    } : {})

    readonly property string nextNumber: Billing.nextNumber(numbers, issuedOn || Session.today)
    readonly property string number: numberField.text.trim() || nextNumber
    readonly property string issuedOn: issuedField.text.trim() ? Format.readDate(issuedField.text.trim()) : Session.today
    readonly property var usualDueOn: dueAfter(statement?.dueDays ?? Settings.dueDays)
    /** Null means that no due date is printed. An empty text is not a date. */
    readonly property var dueOn: {
        const text = dueField.text.trim()
        return !text ? usualDueOn : /^\d{1,3}$/.test(text) ? dueAfter(Number(text)) : Format.readDate(text, issuedOn)
    }
    readonly property bool areDatesWrong: !issuedOn || dueOn === "" || dueOn !== null && dueOn < issuedOn
    readonly property string business: asksBusiness ? businessField.text.trim() : Settings.business

    readonly property var lines: extras.map(line => ({
                text: line.text.trim(),
                quantity: Format.number(line.quantity),
                price: Format.number(line.price)
            }))
    readonly property var items: lines.filter(isComplete)
    readonly property bool areItemsWrong: lines.some((line, at) => !isComplete(line) && (line.text || extras[at].price.trim()))
    readonly property bool isWrong: isRateWrong || isTaxWrong || areDatesWrong || areItemsWrong || !business
    readonly property var problems: [[isRateWrong, "The rate is not a number"], [isTaxWrong, "The tax is a number from 0 to 99"], [areDatesWrong, "Enter dates like 2026-11-30. The due date is not before the invoice date."], [areItemsWrong, "An extra line needs a text, a quantity above 0 and a price."]].filter(([isWrong]) => isWrong).map(([, text]) => text)

    spacing: Theme.gap

    function dueAfter(days) {
        return issuedOn && days > 0 ? Format.addDays(issuedOn, days) : null
    }
    function isComplete(line) {
        return !!line.text && line.quantity > 0 && line.price !== null && !isNaN(line.price)
    }
    function change(at, values) {
        extras = extras.map((line, index) => index === at ? Object.assign({}, line, values) : line)
    }
    function clear() {
        for (const field of [numberField, issuedField, dueField, rateField, taxField])
            field.text = ""
        layout = ""
        extras = []
        asksBusiness = !Settings.business
        businessField.text = Settings.business
    }
    function start() {
        const first = asksBusiness && !business ? businessField : numberField.input
        first.forceActiveFocus()
    }
    function keepBusiness() {
        if (asksBusiness && business)
            Settings.business = business
    }

    component Cell: Field {
        property string known
        text: known
        onKnownChanged: if (text !== known)
            text = known
    }

    FormField {
        visible: root.asksBusiness
        label: "Your business: name, address, tax number and bank details. Needed once, and kept in Settings."
        NotesField {
            id: businessField
            Layout.fillWidth: true
            Accessible.name: "Your business"
            onActiveFocusChanged: if (!activeFocus)
                root.keepBusiness()
        }
    }
    GridLayout {
        Layout.fillWidth: true
        uniformCellWidths: true
        columns: root.narrow ? 3 : 5
        columnSpacing: Theme.gap
        rowSpacing: Theme.gap
        Entry {
            id: numberField
            label: "Number"
            placeholder: root.nextNumber
            name: "Invoice number"
        }
        Entry {
            id: issuedField
            label: "Date"
            placeholder: Session.today
            name: "Invoice date"
        }
        FormField {
            label: "Due"
            Field {
                id: dueField
                Layout.fillWidth: true
                placeholderText: root.usualDueOn ?? "None"
                Accessible.name: "Due date"
                Hint {
                    visible: dueField.hovered
                    text: "A date, or the days to pay. 0 prints no due date"
                }
            }
        }
        Entry {
            id: rateField
            label: "Rate, " + root.currency
            name: "Hourly rate"
            enabled: !root.statement?.billedId
            placeholder: !root.statement ? "" : root.statement.uniformRate ? Format.decimal(root.statement.rate) : "Mixed"
        }
        Entry {
            id: taxField
            label: "Tax, %"
            placeholder: Format.typed(root.statement?.taxPercent)
            name: "Tax percent"
        }
    }
    GridLayout {
        Layout.fillWidth: true
        columns: root.narrow ? 1 : 2
        columnSpacing: Theme.gap
        rowSpacing: Theme.snug
        Segmented {
            options: [["day", "Per day"], ["project", "Per project"], ["line", "One line"]]
            value: root.layout || (root.statement?.layout ?? "day")
            onPicked: value => root.layout = value
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.snug
            Label {
                Layout.fillWidth: true
                text: "Counts only for this invoice"
                color: Theme.muted
                horizontalAlignment: root.narrow ? Text.AlignLeft : Text.AlignRight
            }
            QuietButton {
                text: "Terms of " + root.client
                hint: "The rates, tax, days to pay and text for each invoice"
                onClicked: Session.profileRequested(root.client)
            }
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        spacing: Theme.snug
        Repeater {
            model: root.extras.length
            RowLayout {
                id: extra
                required property int index
                readonly property var typed: root.extras[index] ?? ({
                        text: "",
                        quantity: "",
                        price: ""
                    })
                readonly property var line: root.lines[index]
                readonly property var priced: line && root.isComplete(line) ? root.statement?.items?.[root.lines.slice(0, index).filter(root.isComplete).length] : undefined
                Layout.fillWidth: true
                spacing: Theme.snug
                Cell {
                    known: extra.typed.text
                    Layout.fillWidth: true
                    placeholderText: "Hosting, expense or discount"
                    maximumLength: 500
                    Accessible.name: "Text of extra line " + (extra.index + 1)
                    onTextEdited: root.change(extra.index, {
                        text: text
                    })
                    Component.onCompleted: if (!text)
                        forceActiveFocus()
                }
                Cell {
                    known: extra.typed.quantity
                    implicitWidth: 56
                    placeholderText: "1"
                    horizontalAlignment: Text.AlignRight
                    font.features: Theme.figures
                    Accessible.name: "Quantity of extra line " + (extra.index + 1)
                    onTextEdited: root.change(extra.index, {
                        quantity: text
                    })
                }
                Cell {
                    known: extra.typed.price
                    implicitWidth: 92
                    placeholderText: "Price"
                    horizontalAlignment: Text.AlignRight
                    font.features: Theme.figures
                    Accessible.name: "Price of extra line " + (extra.index + 1)
                    onTextEdited: root.change(extra.index, {
                        price: text
                    })
                }
                Label {
                    visible: !root.narrow
                    Layout.preferredWidth: 100
                    horizontalAlignment: Text.AlignRight
                    font.features: Theme.figures
                    text: extra.priced ? Format.money(extra.priced.amount, root.currency) : ""
                    color: Theme.soft
                }
                QuietButton {
                    glyph: "x"
                    hint: "Remove this line"
                    onClicked: root.extras = root.extras.filter((_, at) => at !== extra.index)
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.snug
            QuietButton {
                text: "Add line"
                glyph: "plus"
                hint: "A fixed price or an expense"
                enabled: root.extras.length < 50
                onClicked: root.extras = [...root.extras,
                    {
                        text: "",
                        quantity: "1",
                        price: ""
                    }
                ]
            }
            Note {
                visible: root.extras.length > 0
                Layout.fillWidth: true
                text: "A price below 0 is a discount."
            }
        }
    }
}

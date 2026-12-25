import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root
    required property var clients
    property bool isWrong: false
    signal done

    Component.onCompleted: Qt.callLater(() => (rateFields.itemAt(0) as Entry)?.input.forceActiveFocus())

    function save() {
        const rates = clients.map((_, at) => Format.number((rateFields.itemAt(at) as Entry).text))
        isWrong = rates.some(rate => isNaN(rate) || rate < 0)
        if (isWrong)
            return
        const [currency, business] = [currencyField.text.trim(), businessField.text.trim()]
        Settings.currency = currency || Settings.currency
        Settings.business = business || Settings.business
        clients.forEach((client, at) => {
            const before = Billing.profileOf(client)
            if (rates[at] !== null)
                Billing.saveProfile(before, Object.assign({}, before, {
                    rate: rates[at]
                }))
        })
        done()
    }

    spacing: Theme.gap
    Paragraph {
        text: "For your invoices, optional. You can change this later."
    }
    GridLayout {
        Layout.fillWidth: true
        columns: root.width > 560 ? 4 : 2
        columnSpacing: Theme.gap
        rowSpacing: Theme.snug
        Repeater {
            id: rateFields
            model: root.clients
            Entry {
                required property string modelData
                label: modelData + ", per hour"
                name: "Hourly rate of " + modelData
                Layout.preferredWidth: 100
                placeholder: "85"
                onAccepted: root.save()
            }
        }
        Entry {
            id: currencyField
            label: "Currency"
            text: Settings.currency
            Layout.preferredWidth: 100
            maximumLength: 10
            onAccepted: root.save()
        }
    }
    FormField {
        label: "Your business: name, address, tax number and bank details"
        NotesField {
            id: businessField
            text: Settings.business
            Layout.fillWidth: true
            Accessible.name: "Your business"
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.snug
        Problem {
            text: root.isWrong ? "Enter numbers, for example 85 or " + Format.decimal(85.5) : ""
        }
        Item {
            Layout.fillWidth: true
        }
        AppButton {
            text: "Skip"
            variant: "quiet"
            onClicked: root.done()
        }
        AppButton {
            text: "Save"
            variant: "primary"
            enabled: Api.online
            onClicked: root.save()
        }
    }
}

import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root
    required property var clients
    property bool isWrong: false
    signal done

    Component.onCompleted: Qt.callLater(() => (rateFields.itemAt(0) as RateField)?.start())

    function save() {
        const rates = clients.map((_, at) => Format.number((rateFields.itemAt(at) as RateField).text))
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

    component RateField: FormField {
        id: rate
        required property string modelData
        property alias text: field.text
        function start() {
            field.forceActiveFocus()
        }
        label: modelData + ", per hour"
        Field {
            id: field
            Layout.fillWidth: true
            implicitWidth: 100
            placeholderText: "85"
            Accessible.name: "Hourly rate of " + rate.modelData
            onAccepted: root.save()
        }
    }

    spacing: Theme.gap
    Label {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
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
            RateField {}
        }
        FormField {
            label: "Currency"
            Field {
                id: currencyField
                text: Settings.currency
                Layout.fillWidth: true
                implicitWidth: 100
                maximumLength: 10
                Accessible.name: "Currency"
                onAccepted: root.save()
            }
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

import QtQuick
import QtQuick.Layouts

ColumnLayout {
    spacing: Theme.pad
    SettingRow {
        label: "Currency"
        help: "For clients without a currency of their own. Old invoices keep theirs."
        Field {
            implicitWidth: 70
            text: Settings.currency
            Accessible.name: "Currency"
            onEditingFinished: if (text.trim())
                Settings.currency = text
        }
    }
    SettingRow {
        label: "Amounts"
        Picker {
            implicitWidth: 150
            model: [
                {
                    label: "€ 1,234.50".replace("€", Settings.currency),
                    value: false
                },
                {
                    label: "1.234,50 €".replace("€", Settings.currency),
                    value: true
                }
            ]
            currentIndex: Settings.decimalComma ? 1 : 0
            Accessible.name: "Amounts"
            onActivated: Settings.decimalComma = currentValue
        }
    }
    SettingRow {
        label: "Days to pay"
        help: "Printed as the due date, for clients without their own. 0 leaves it out."
        Stepper {
            value: Settings.dueDays
            from: 0
            to: 120
            step: 7
            onMoved: value => Settings.dueDays = value
        }
    }
    SettingRow {
        label: "Tax"
        help: "Percent added on invoices, for clients without their own. 0 leaves it out."
        Field {
            implicitWidth: 70
            text: Format.typed(Settings.taxPercent)
            Accessible.name: "Tax percent"
            onEditingFinished: {
                const value = Format.number(text) ?? 0
                if (value >= 0 && value < 100)
                    Settings.taxPercent = value
                else
                    text = Format.typed(Settings.taxPercent)
            }
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        spacing: Theme.snug
        Label {
            text: "Your business"
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: "Name, address, tax number and bank details. It is printed at the top of a PDF and stays on this computer."
            color: Theme.muted
            font.pixelSize: Theme.small
        }
        NotesField {
            Layout.fillWidth: true
            text: Settings.business
            Accessible.name: "Your business"
            onActiveFocusChanged: if (!activeFocus)
                Settings.business = text
        }
    }
}

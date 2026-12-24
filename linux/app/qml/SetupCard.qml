import QtQuick
import QtQuick.Layouts

Card {
    id: root
    required property bool hasTime
    property var items: []
    readonly property var suggestions: {
        const places = {}
        for (const item of items.filter(item => !["Media", "Entertainment", "Gaming", "Utilities"].includes(item.category)))
            for (const word of Session.title(item).toLowerCase().match(/[a-z][a-z0-9-]{3,}/g) ?? [])
                places[word] = new Set([...(places[word] ?? []), item.domain || item.app])
        return Object.keys(places).filter(word => places[word].size > 1 && !names.some(name => name.toLowerCase() === word)).sort((a, b) => places[b].size - places[a].size).slice(0, 6)
    }
    readonly property var names: namesField.text.split(",").map(name => name.trim()).filter(name => name.length >= 2 && Session.clientNamed(name) !== Session.internalClient)
    property var figures: ({})
    readonly property bool canAdd: Api.online && names.length > 0 && names.every(name => figures[name])
    onNamesChanged: later.restart()

    function loadFigures() {
        for (let at = 0; at < names.length; at += 10)
            Rules.preview(names.slice(at, at + 10).map(name => ({
                        client: name,
                        keyword: name
                    })), null, answers => {
                const found = Object.assign({}, figures)
                for (const answer of answers)
                    found[answer.keyword] = Rules.figures(answer)
                figures = found
            })
    }

    Timer {
        id: later
        interval: 250
        onTriggered: root.loadFigures()
    }

    readonly property var steps: [
        {
            done: Api.online && (Desktop.trackerRunning || !Desktop.installed),
            title: "Recording runs",
            help: "The tracker notes which window you use. Nothing leaves this computer.",
            action: Desktop.installed && !Desktop.trackerRunning ? "Start" : "",
            run: () => Desktop.startTracker()
        },
        {
            done: root.hasTime,
            title: "First window recorded",
            help: "Use any app for a minute. It then appears here.",
            action: ""
        },
        {
            done: (browsers.data ?? []).length > 0,
            title: "Browser extension, optional",
            help: "Tells websites apart by address. Without it, Personale uses the window title.",
            action: "How to",
            run: () => Desktop.openUrl("https://github.com/maybeabhinav/personale#browser-extension")
        },
        {
            done: Settings.askAfterMinutes > 0,
            title: "Ask about breaks, optional",
            help: "After 15 minutes away, one notification asks if it was work, for example a call.",
            action: "Turn on",
            run: () => Settings.askAfterMinutes = 15
        }
    ]

    /** The clients that were added just now. Their rates are asked once. */
    property var added: []
    property bool areRatesWrong: false
    readonly property bool asksRates: added.length > 0 && !Session.hasNoRules
    onAsksRatesChanged: {
        currencyField.text = Settings.currency
        businessField.text = Settings.business
        Qt.callLater(startRates)
    }

    function startRates() {
        if (asksRates && visible)
            rateFields.itemAt(0)?.start()
    }

    readonly property bool isDone: !Session.hasNoRules && hasTime && !asksRates

    function saveTerms() {
        const rates = []
        for (let at = 0; at < added.length; at++)
            rates.push(Format.number(rateFields.itemAt(at).text))
        areRatesWrong = rates.some(rate => isNaN(rate) || rate < 0)
        if (areRatesWrong)
            return
        const [currency, business] = [currencyField.text.trim(), businessField.text.trim()]
        Settings.currency = currency || Settings.currency
        Settings.business = business || Settings.business
        added.forEach((client, at) => {
            const before = Billing.profileOf(client)
            if (rates[at] !== null)
                Billing.saveProfile(before, Object.assign({}, before, {
                    rate: rates[at]
                }))
        })
        added = []
    }

    title: "Get started"
    onVisibleChanged: if (!visible)
        namesField.focus = false
    actions: AppButton {
        visible: !Session.hasNoRules
        glyph: "x"
        quiet: true
        hint: "Do not show this again"
        implicitHeight: 24
        implicitWidth: 24
        onClicked: Settings.setupDone = true
    }
    spacing: 14

    Query {
        id: browsers
        snapshot: false
        live: false
        path: root.visible ? "/api/events/browsers" : ""
    }

    Repeater {
        model: root.asksRates ? [] : root.steps
        RowLayout {
            id: step
            required property var modelData
            Layout.fillWidth: true
            spacing: 12
            Icon {
                name: step.modelData.done ? "circle-check" : "square"
                color: step.modelData.done ? Theme.success : Theme.muted
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Label {
                    Layout.fillWidth: true
                    text: step.modelData.title
                }
                Label {
                    visible: !step.modelData.done
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: step.modelData.help
                    color: Theme.muted
                    font.pixelSize: 12
                }
            }
            AppButton {
                visible: !step.modelData.done && step.modelData.action !== ""
                text: step.modelData.action
                onClicked: step.modelData.run()
            }
        }
    }
    ColumnLayout {
        visible: Session.hasNoRules
        Layout.fillWidth: true
        spacing: 6
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: "Who do you work for? Time with these words in a title or address then counts for that client."
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Field {
                id: namesField
                Layout.fillWidth: true
                Accessible.name: "Clients"
                placeholderText: "Acme, Globex"
                onAccepted: if (root.canAdd)
                    addClients.clicked()
            }
            AppButton {
                id: addClients
                text: root.names.length > 1 ? "Add " + root.names.length + " clients" : "Add client"
                primary: true
                enabled: root.canAdd
                onClicked: {
                    const names = root.names
                    Rules.addClients(names, () => root.added = names)
                }
            }
        }
        Label {
            visible: root.canAdd
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: root.names.map(name => "“" + name + "” " + root.figures[name]).join("  ·  ") + " in the last 12 months"
            color: Theme.muted
            font.pixelSize: Theme.small
        }
        Flow {
            visible: root.suggestions.length > 0
            Layout.fillWidth: true
            spacing: 6
            Label {
                height: 26
                verticalAlignment: Text.AlignVCenter
                text: "From your recorded time:"
                color: Theme.muted
                font.pixelSize: Theme.small
            }
            Repeater {
                model: root.suggestions
                AppButton {
                    required property string modelData
                    text: modelData
                    implicitHeight: 26
                    font.pixelSize: Theme.small
                    onClicked: namesField.text = [...root.names, modelData].join(", ")
                }
            }
        }
    }
    ColumnLayout {
        visible: root.asksRates
        Layout.fillWidth: true
        spacing: 12
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: "For your invoices, optional. You can change this later."
        }
        GridLayout {
            Layout.fillWidth: true
            columns: root.width > 560 ? 4 : 2
            columnSpacing: 12
            rowSpacing: 8
            Repeater {
                id: rateFields
                model: root.asksRates ? root.added : []
                ColumnLayout {
                    id: rate
                    required property string modelData
                    property alias text: rateField.text
                    function start() {
                        rateField.forceActiveFocus()
                    }
                    Layout.fillWidth: true
                    spacing: 6
                    Label {
                        Layout.fillWidth: true
                        text: rate.modelData + ", per hour"
                        color: Theme.soft
                    }
                    Field {
                        id: rateField
                        Layout.fillWidth: true
                        implicitWidth: 100
                        placeholderText: "85"
                        Accessible.name: "Hourly rate of " + rate.modelData
                        onAccepted: root.saveTerms()
                    }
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
                    implicitWidth: 100
                    maximumLength: 10
                    Accessible.name: "Currency"
                    onAccepted: root.saveTerms()
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: "Your business: name, address, tax number and bank details"
                color: Theme.soft
            }
            NotesField {
                id: businessField
                Layout.fillWidth: true
                Accessible.name: "Your business"
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Label {
                Layout.fillWidth: true
                text: root.areRatesWrong ? "Enter numbers, for example 85 or " + Format.decimal(85.5) : ""
                color: Theme.destructive
            }
            AppButton {
                text: "Skip"
                quiet: true
                onClicked: root.added = []
            }
            AppButton {
                text: "Save"
                primary: true
                enabled: Api.online
                onClicked: root.saveTerms()
            }
        }
    }
}

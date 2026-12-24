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

    /** Not before the figures of each name are shown. */
    function addNames() {
        const wanted = names
        if (canAdd)
            Rules.addClients(wanted, () => added = wanted)
        else if (wanted.length === 0) {
            namesField.isWrong = true
            namesField.forceActiveFocus()
        }
    }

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

    readonly property var extension: visible && Session.clock ? Apps.extensionStep() : {
        help: "",
        action: ""
    }
    readonly property var steps: [
        {
            done: Api.online && Tracking.hasAnswer && Tracking.hasReported && (Desktop.trackerRunning || !Desktop.installed),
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
            title: browsers.ready && browsers.data.length === 0 ? "Browser extension not connected" : "Browser extension",
            help: "Optional, it tells websites apart by address. " + extension.help,
            action: extension.action,
            run: extension.run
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
    readonly property bool asksRates: Settings.billing && added.length > 0 && !Session.hasNoRules
    readonly property bool isDone: !Session.hasNoRules && hasTime && !asksRates

    title: "Get started"
    onVisibleChanged: if (!visible)
        namesField.focus = false
    actions: AppButton {
        visible: !Session.hasNoRules
        glyph: "x"
        variant: "quiet"
        hint: "Do not show this again"
        compact: true
        onClicked: Settings.setupDone = true
    }
    spacing: Theme.gap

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
            spacing: Theme.gap
            Icon {
                name: step.modelData.done ? "circle-check" : "square"
                color: step.modelData.done ? Theme.success : Theme.muted
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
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
                    font.pixelSize: Theme.small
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
        spacing: Theme.snug
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: "Who do you work for? Time with these words in a title or address then counts for that client."
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.snug
            Field {
                id: namesField
                Layout.fillWidth: true
                Accessible.name: "Clients"
                placeholderText: "Acme, Globex"
                onAccepted: root.addNames()
            }
            AppButton {
                text: root.names.length > 1 ? "Add " + root.names.length + " clients" : "Add client"
                variant: "primary"
                enabled: Api.online
                busy: root.names.length > 0 && !root.canAdd
                onClicked: root.addNames()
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
            spacing: Theme.snug
            Label {
                height: Theme.smallHeight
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
                    compact: true
                    onClicked: namesField.text = [...root.names, modelData].join(", ")
                }
            }
        }
    }
    Loader {
        active: root.asksRates
        visible: active
        Layout.fillWidth: true
        sourceComponent: SetupTerms {
            clients: root.added
            onDone: root.added = []
        }
    }
}

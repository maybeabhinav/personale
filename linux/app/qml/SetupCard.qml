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

    readonly property bool isDone: !Session.hasNoRules && (!browsers.ready || steps.slice(0, 3).every(step => step.done))

    title: "Get started"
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
        path: "/api/events/browsers"
    }

    Repeater {
        model: root.steps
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
                onAccepted: addClients.clicked()
            }
            AppButton {
                id: addClients
                text: root.names.length > 1 ? "Add " + root.names.length + " clients" : "Add client"
                primary: true
                enabled: Api.online && root.names.length > 0
                onClicked: Session.addClients(root.names)
            }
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
}

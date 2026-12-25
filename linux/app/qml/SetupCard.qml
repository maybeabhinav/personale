import QtQuick
import QtQuick.Layouts

Card {
    id: root
    required property bool hasTime
    property var items: []
    /** Names of folders, repositories and projects first, then words that several apps or websites have. */
    readonly property var suggestions: {
        const known = places.data ?? []
        const taken = [...names, ...known.map(place => place.name)].map(name => name.toLowerCase())
        return [...known.filter(place => !names.some(name => name.toLowerCase() === place.name.toLowerCase())).map(place => ({
                        name: place.name,
                        why: Format.sentence(place.why) + ", " + Format.duration(place.seconds) + " on " + Format.plural(place.days, "day", "days")
                    })), ...commonWords().filter(word => !taken.includes(word)).map(word => ({
                        name: word,
                        why: "A word in your titles"
                    }))].slice(0, 6)
    }
    function commonWords() {
        const places = {}
        for (const item of items.filter(item => !["Media", "Entertainment", "Gaming", "Utilities"].includes(item.category)))
            for (const word of Session.title(item).toLowerCase().match(/[a-z][a-z0-9-]{3,}/g) ?? [])
                places[word] = new Set([...(places[word] ?? []), item.domain || item.app])
        return Object.keys(places).filter(word => places[word].size > 1).sort((a, b) => places[b].size - places[a].size)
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
        actions: []
    }
    /** The largest places without a client when the card opened. They stay in their order while they get one. */
    property var offered: []
    readonly property var folders: offered.map(name => (openPlaces.data ?? []).find(place => place.name === name)).filter(place => place && place.state !== "shared")
    /** What a rule for each of them covers. */
    property var effects: ({})
    function offerFolders() {
        if (offered.length || !openPlaces.ready)
            return
        offered = openPlaces.data.filter(place => place.state === "open" && place.openSeconds > 0).sort((a, b) => b.openSeconds - a.openSeconds).slice(0, 5).map(place => place.name)
        if (offered.length)
            Rules.preview(offered.map(name => Rules.bodyOf({
                    client: "?",
                    keyword: name,
                    scope: "project"
                })), null, answers => effects = Object.assign({}, ...answers.map(answer => ({
                        [answer.keyword]: answer
                    }))))
    }

    readonly property var steps: [...(Session.hasNoRules ? [] : [
                {
                    done: true,
                    title: "You work for " + Format.list(Session.clients)
                }
            ]), ...(folders.length ? [
                {
                    done: folders.every(place => place.state === "mapped"),
                    title: "Your largest unassigned folders, optional",
                    help: "All work in a folder then counts for its client, in the past too.",
                    folders: folders
                }
            ] : []),
        {
            done: Api.online && Tracking.hasReported && (Desktop.trackerRunning || !Desktop.installed),
            title: "Recording runs",
            help: "The tracker notes which window you use. Nothing leaves this computer.",
            actions: Desktop.installed && !Desktop.trackerRunning ? [
                {
                    text: "Start",
                    run: () => Desktop.startTracker()
                }
            ] : []
        },
        {
            done: root.hasTime,
            title: "First window recorded",
            help: "Use any app for a minute. It then appears here."
        },
        {
            done: (browsers.data ?? []).length > 0,
            title: (browsers.data ?? []).length > 0 ? "Browser extension connected" : "Browser extension, optional",
            help: "It tells websites apart by address. " + extension.help,
            actions: extension.actions
        },
        {
            done: Settings.askAfterMinutes > 0,
            title: "Ask about breaks, optional",
            help: "After 15 minutes away, one notification asks if it was work, for example a call.",
            actions: [
                {
                    text: "Turn on",
                    run: () => Settings.askAfterMinutes = 15
                }
            ]
        }
    ]

    /** The clients that were added just now. Their rates are asked once. */
    property var added: []
    readonly property bool asksRates: Settings.billing && added.length > 0 && !Session.hasNoRules
    readonly property bool isDone: !Session.hasNoRules && !asksRates && openPlaces.ready && steps.every(step => step.done)
    onIsDoneChanged: Qt.callLater(() => Settings.setupDone = Settings.setupDone || isDone)
    /** After the first client the card comes back at the next start, until its steps are done. */
    readonly property bool hasNoClient: Session.hasNoRules
    onHasNoClientChanged: if (!hasNoClient)
        Settings.setupStarted = true

    title: "Get started"
    onVisibleChanged: if (!visible)
        namesField.focus = false
    actions: AppButton {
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
        path: root.visible ? "/api/events/browsers" : ""
    }
    Query {
        id: places
        snapshot: false
        path: root.visible && Session.hasNoRules ? Session.range("/api/clients/names/suggestions", Session.lastMonth().from, Session.today) : ""
    }

    Query {
        id: openPlaces
        snapshot: false
        waits: !Session.hasStarted
        path: root.visible && Session.hasRulesAnswer && !Session.hasNoRules ? Session.range("/api/clients/places", Session.lastMonth().from, Session.today) : ""
        onDataChanged: root.offerFolders()
    }

    ColumnLayout {
        visible: Session.hasNoRules
        Layout.fillWidth: true
        Layout.bottomMargin: Theme.snug
        spacing: Theme.snug
        Label {
            Layout.fillWidth: true
            text: "Who do you work for?"
            font.pixelSize: Theme.heading
            font.weight: Theme.strong
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: "Time with this name in a title, folder or address then counts for the client."
            color: Theme.muted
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
                    required property var modelData
                    text: modelData.name
                    hint: modelData.why
                    compact: true
                    onClicked: namesField.text = [...root.names, modelData.name].join(", ")
                }
            }
        }
    }
    Repeater {
        model: root.asksRates ? [] : root.steps
        RowLayout {
            id: step
            required property var modelData
            Layout.fillWidth: true
            spacing: Theme.gap
            Icon {
                Layout.alignment: Qt.AlignTop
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
                    text: step.modelData.help ?? ""
                    color: Theme.muted
                    font.pixelSize: Theme.small
                }
                Repeater {
                    model: step.modelData.folders ?? []
                    GridLayout {
                        id: folder
                        required property var modelData
                        readonly property var effect: root.effects[modelData.name]
                        readonly property bool isMapped: modelData.state === "mapped"
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.snug
                        columns: root.width > Theme.sized(640) ? 2 : 1
                        columnSpacing: Theme.gap
                        rowSpacing: Theme.tight
                        ColumnLayout {
                            Layout.preferredWidth: Theme.sized(240)
                            Layout.fillWidth: folder.columns === 1
                            spacing: 0
                            Label {
                                Layout.fillWidth: true
                                text: folder.modelData.name
                            }
                            Label {
                                Layout.fillWidth: true
                                text: folder.isMapped ? "Counts for " + Session.fullName(folder.modelData.client, folder.modelData.project) : folder.effect ? Rules.refusalText(folder.effect) || Rules.figures(folder.effect) + " in 12 months" : Format.duration(folder.modelData.openSeconds) + " in 30 days"
                                color: Theme.muted
                                font.pixelSize: Theme.small
                            }
                        }
                        Flow {
                            visible: !folder.isMapped
                            Layout.fillWidth: true
                            spacing: Theme.snug
                            Repeater {
                                model: [...Session.quickClients.slice(0, 5), Session.internalClient]
                                AppButton {
                                    required property string modelData
                                    text: Session.label(modelData)
                                    hint: "Everything in “" + folder.modelData.name + "”"
                                    enabled: Api.online && !!folder.effect && Rules.isFree(folder.effect)
                                    compact: true
                                    onClicked: Rules.assignAlways(Rules.wholePlace(folder.modelData.name), modelData, folder.effect, "")
                                }
                            }
                        }
                    }
                }
                Flow {
                    visible: !step.modelData.done && step.modelData.actions?.length > 0
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.tight
                    spacing: Theme.snug
                    Repeater {
                        model: step.modelData.actions ?? []
                        AppButton {
                            required property var modelData
                            text: modelData.text
                            compact: true
                            onClicked: modelData.run()
                        }
                    }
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

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Dialog {
    id: root
    property var item: ({})
    property var keywords: []
    property string keyword
    property var preview: ({})
    property bool onlyApp: false
    property bool picked: false
    property int asked: 0
    readonly property bool isGeneral: appLimit === ""
    property var editing
    property bool once: false
    property bool saving: false
    readonly property bool isNewClient: clientField.text.trim() !== "" && clientName() !== Session.internalClient && !Session.clients.includes(clientName())
    readonly property string heading: editing ? "Edit rule" : item.heading || (isGeneral ? "New client rule" : Session.title(item) || Session.appName(item))
    readonly property string appLimit: item.domain || item.bundleId || item.app || ""
    readonly property var suggestions: Session.clients.filter(name => name.toLowerCase().includes(clientField.text.trim().toLowerCase()) && name !== clientField.text.trim()).slice(0, 5)

    function show(item) {
        root.item = item
        keywords = Session.keywords(item)
        keyword = keywords[0] ?? ""
        customField.text = ""
        clientField.text = Session.label(item.newClient)
        projectField.text = ""
        appField.text = ""
        editing = undefined
        once = !!item.once || !!item.assigned
        preview = {}
        onlyApp = false
        picked = false
        problem.text = ""
        open()
        clientField.forceActiveFocus()
        if (item.app || item.detail)
            loadPreview()
    }

    function edit(saved) {
        show({
            app: "",
            detail: ""
        })
        item = {
            app: saved.app ?? "",
            detail: ""
        }
        editing = saved
        keywords = []
        clientField.text = Session.label(saved.client)
        projectField.text = saved.project ?? ""
        customField.text = saved.keyword
        keyword = saved.keyword
        onlyApp = !!saved.app
        loadPreview()
    }

    function pickClient(name) {
        later.restart()
        clientField.forceActiveFocus()
        clientField.text = name
    }

    function clientName() {
        const typed = clientField.text.trim()
        if (typed.toLowerCase() === Session.label(Session.internalClient).toLowerCase())
            return Session.internalClient
        return Session.clients.find(name => name.toLowerCase() === typed.toLowerCase()) ?? typed
    }

    function rule(keyword) {
        return {
            client: clientName() || "?",
            project: projectField.text.trim() || null,
            keyword: keyword,
            app: isGeneral ? appField.text.trim() || null : onlyApp ? appLimit : null
        }
    }

    function loadPreview() {
        const candidates = [...new Set([...keywords, customField.text.trim()])].filter(word => word.length >= 2)
        if (!visible || candidates.length === 0)
            return
        const request = ++asked
        Session.preview(candidates.map(rule), editing?.id ?? null, answers => {
            if (request !== asked)
                return
            const found = {}
            for (const answer of answers)
                found[answer.keyword] = answer
            preview = found
            if (!picked && !customField.text)
                keyword = Session.narrowest(answers)?.keyword ?? keyword
        })
    }

    function effect(keyword) {
        const answer = preview[keyword]
        if (!answer)
            return ""
        const moved = answer.movedSeconds > 0 ? ", " + Format.duration(answer.movedSeconds) + " from " + answer.movedFrom.map(Session.label).join(", ") : ""
        const lost = answer.lostSeconds > 0 ? ", " + Format.duration(answer.lostSeconds) + " loses its client" : ""
        return Format.duration(editing ? answer.matchedSeconds : answer.seconds) + moved + (editing ? lost : "")
    }

    function save() {
        if (saving)
            return
        if (!clientField.text.trim()) {
            problem.text = "Enter a client"
            clientField.forceActiveFocus()
            return
        }
        if (once) {
            saving = true
            Session.assignBlock(item.from, item.to, clientName(), projectField.text.trim() || null, finish)
            return
        }
        if (keyword.trim().length < 2) {
            problem.text = "Enter a word of at least 2 characters"
            customField.forceActiveFocus()
            return
        }
        const wanted = rule(keyword.trim())
        const other = editing ? Session.clientRules.find(saved => saved.id !== editing.id && Session.sameRule(saved, wanted)) : undefined
        if (other) {
            problem.text = "This word already counts for " + Session.label(other.client)
            return
        }
        saving = true
        if (editing)
            Session.replaceRule(editing, wanted, finish)
        else
            Session.saveRule(wanted, preview[wanted.keyword]?.seconds, finish)
    }

    function finish(ok, message) {
        saving = false
        if (ok)
            close()
        else
            problem.text = message
    }

    Timer {
        id: later
        interval: 250
        onTriggered: root.loadPreview()
    }

    ColumnLayout {
        spacing: 2
        Layout.fillWidth: true
        Label {
            Layout.fillWidth: true
            text: root.heading
            font.pixelSize: 15
            font.weight: Font.DemiBold
        }
        Label {
            Layout.fillWidth: true
            visible: !root.isGeneral && !root.editing
            text: Session.appName(root.item) + (root.item.seconds ? "  ·  " + Format.duration(root.item.seconds) : "") + (root.item.client ? "  ·  Now " + Session.label(root.item.client) : "")
            color: Theme.muted
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 6
        RowLayout {
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                text: "Client"
                color: Theme.soft
            }
            Label {
                visible: root.isNewClient
                text: "New client"
                color: Theme.accent
                font.pixelSize: Theme.small
            }
        }
        Field {
            id: clientField
            Layout.fillWidth: true
            Accessible.name: "Client"
            onTextEdited: {
                problem.text = ""
                later.restart()
            }
            onAccepted: root.save()
        }
        Flow {
            visible: root.suggestions.length > 0 || clientField.text === ""
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: root.suggestions
                AppButton {
                    required property string modelData
                    text: modelData
                    implicitHeight: 26
                    font.pixelSize: Theme.small
                    onClicked: root.pickClient(modelData)
                }
            }
            AppButton {
                visible: clientField.text === ""
                text: "Not client work"
                implicitHeight: 26
                font.pixelSize: Theme.small
                onClicked: root.pickClient(Session.label(Session.internalClient))
            }
        }
    }

    Segmented {
        visible: !!root.item.from && !root.item.heading && !root.item.assigned
        options: [
            {
                label: "Everything that matches",
                value: "rule"
            },
            {
                label: "Only this time",
                value: "once"
            }
        ]
        value: root.once ? "once" : "rule"
        onPicked: value => root.once = value === "once"
    }
    Label {
        visible: root.once
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        color: Theme.muted
        text: root.item.from ? Qt.formatTime(new Date(root.item.from), "HH:mm") + " – " + Qt.formatTime(new Date(root.item.to), "HH:mm") + " goes to this client, whatever the rules say." : ""
    }

    ColumnLayout {
        visible: !root.once
        Layout.fillWidth: true
        spacing: 2
        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: 4
            Label {
                Layout.fillWidth: true
                text: "When the title or address contains"
                color: Theme.soft
            }
            Label {
                text: "Last 12 months"
                color: Theme.muted
                font.pixelSize: Theme.small
            }
        }
        Repeater {
            model: root.keywords
            KeywordOption {
                required property string modelData
                text: modelData
                effect: root.effect(modelData)
                checked: root.keyword === modelData
                onClicked: {
                    root.picked = true
                    root.keyword = modelData
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 10
            Field {
                id: customField
                Layout.fillWidth: true
                placeholderText: root.keywords.length ? "Other words" : "For example a project name"
                Accessible.name: "Other words"
                onTextEdited: {
                    root.keyword = text
                    later.restart()
                }
                onAccepted: root.save()
            }
            Label {
                visible: text !== ""
                text: customField.text ? root.effect(customField.text.trim()) : ""
                color: Theme.muted
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 6
        Label {
            text: "Project (optional)"
            color: Theme.soft
        }
        Field {
            id: projectField
            Layout.fillWidth: true
            Accessible.name: "Project"
            onAccepted: root.save()
        }
    }

    ColumnLayout {
        visible: root.isGeneral && !root.once
        Layout.fillWidth: true
        spacing: 6
        Label {
            text: "Only in this app or website (optional)"
            color: Theme.soft
        }
        Field {
            id: appField
            Layout.fillWidth: true
            Accessible.name: "Only in this app or website"
            placeholderText: "firefox or github.com"
            onTextEdited: later.restart()
            onAccepted: root.save()
        }
    }

    RowLayout {
        visible: !root.isGeneral && !root.once
        Layout.fillWidth: true
        Label {
            Layout.fillWidth: true
            text: "Only in " + Session.appName(root.item)
            color: Theme.soft
        }
        Toggle {
            checked: root.onlyApp
            Accessible.name: "Only in this app"
            onToggled: {
                root.onlyApp = checked
                root.loadPreview()
            }
        }
    }

    buttons: [
        AppButton {
            visible: !!root.editing
            text: "Remove"
            danger: true
            quiet: true
            onClicked: {
                root.close()
                Session.deleteRule(root.editing)
            }
        },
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
            text: root.editing ? "Save" : root.isNewClient ? "Create and assign" : "Assign"
            primary: true
            enabled: Api.online && !root.saving && clientField.text.trim() !== ""
            onClicked: root.save()
        }
    ]
}

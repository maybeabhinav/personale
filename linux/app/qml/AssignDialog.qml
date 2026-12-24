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
    readonly property bool isGeneral: appLimit === "" || !!editing
    readonly property string wholeApp: editing ? "" : Session.wholeApp(item)
    property var editing
    property bool once: false
    readonly property bool isDay: (item.times ?? []).length > 0
    property bool saving: false
    readonly property bool isNewClient: clientField.text.trim() !== "" && clientName() !== Session.internalClient && !Session.clients.includes(clientName())
    readonly property string heading: editing ? "Edit rule" : item.heading || (isGeneral ? "New client rule" : Session.title(item) || Session.appName(item))
    readonly property string appLimit: item.domain || item.bundleId || item.app || ""
    readonly property var suggestions: Session.activeClients.filter(name => name.toLowerCase().includes(clientField.text.trim().toLowerCase()) && name !== clientField.text.trim()).slice(0, 5)

    function show(item) {
        root.item = item
        editing = undefined
        keywords = [...new Set([...(item.keyword ? [item.keyword] : []), ...Session.keywords(item), wholeApp])].filter(word => word.length >= 2)
        keyword = keywords[0] ?? ""
        customField.text = ""
        clientField.text = Session.label(item.newClient)
        projectField.text = ""
        appField.text = ""
        fromField.text = item.from ? Format.timeOf(item.from) : ""
        toField.text = item.to ? Format.timeOf(item.to) : ""
        once = item.once ?? (!!item.assigned || !item.client && isDay)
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
        appField.text = saved.app ?? ""
        loadPreview()
    }

    function pickClient(name) {
        later.restart()
        clientField.forceActiveFocus()
        clientField.text = name
    }

    function clientName() {
        return Session.clientNamed(clientField.text)
    }

    function rule(keyword) {
        return {
            client: clientName() || "?",
            project: projectField.text.trim() || null,
            keyword: keyword,
            app: isGeneral ? appField.text.trim() || null : onlyApp || keyword === wholeApp ? appLimit : null
        }
    }

    function loadPreview() {
        const candidates = [...new Set([...keywords, customField.text.trim()])].filter(word => word.length >= 2)
        if (!visible || candidates.length === 0)
            return
        const request = ++asked
        const rules = candidates.map(rule)
        Session.preview(rules, editing?.id ?? null, answers => {
            if (request !== asked)
                return
            const found = {}
            answers.forEach((answer, at) => found[answer.keyword] = Object.assign({
                rule: rules[at]
            }, answer))
            preview = found
            problem.text = ""
            if (!picked && !customField.text)
                keyword = item.keyword && found[item.keyword] ? item.keyword : Session.narrowest(answers.filter(answer => answer.keyword !== wholeApp))?.keyword ?? keyword
        })
    }

    function effect(keyword) {
        const answer = preview[keyword]
        if (!answer)
            return ""
        if (item.keyword && keyword !== item.keyword && answer.seconds === 0 && answer.matchedSeconds === 0)
            return "“" + item.keyword + "” is longer and wins"
        const moved = answer.movedSeconds > 0 ? ", " + Format.duration(answer.movedSeconds) + " from " + answer.movedFrom.map(Session.label).join(", ") : ""
        const lost = answer.lostSeconds > 0 ? ", " + Format.duration(answer.lostSeconds) + " loses its client" : ""
        return Session.figures({
            seconds: editing ? answer.matchedSeconds : answer.seconds,
            days: answer.days
        }) + moved + (editing ? lost : "")
    }

    function chosenRange() {
        const from = Format.instantIn(fromField.text, item.from, item)
        const to = Format.instantIn(toField.text, item.to, item)
        if (from && to && Date.parse(from) < Date.parse(to))
            return {
                from: from,
                to: to
            }
        problem.text = "Use times from " + Format.timeOf(item.from) + " to " + Format.timeOf(item.to)
        return null
    }

    function exclude() {
        const range = chosenRange()
        if (!range)
            return
        close()
        Session.exclusionRequested(range)
    }

    function save() {
        if (saving)
            return
        if (!clientField.text.trim()) {
            problem.text = "Enter a client"
            clientField.forceActiveFocus()
            return
        }
        if (once && isDay) {
            saving = true
            Session.assignBlocks([item], clientName(), finish, projectField.text.trim() || null)
            return
        }
        if (once) {
            const range = chosenRange()
            if (!range)
                return
            saving = true
            Session.assignBlock(range.from, range.to, clientName(), projectField.text.trim() || null, finish)
            return
        }
        if (keyword.trim().length < 2) {
            problem.text = "Enter a word of at least 2 characters"
            customField.forceActiveFocus()
            return
        }
        const wanted = rule(keyword.trim())
        const shown = preview[wanted.keyword]
        if (JSON.stringify(shown?.rule) !== JSON.stringify(wanted)) {
            problem.text = "Wait until the time it covers is shown"
            loadPreview()
            return
        }
        const other = editing ? Session.clientRules.find(saved => saved.id !== editing.id && Session.sameRule(saved, wanted)) : undefined
        if (other) {
            problem.text = "This word already counts for " + Session.label(other.client)
            return
        }
        saving = true
        if (editing)
            Session.replaceRule(editing, wanted, finish)
        else
            Session.saveRule(wanted, shown.seconds, finish)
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
            onAccepted: {
                const whole = Session.completed(text)
                if (whole)
                    root.pickClient(whole)
                else
                    root.save()
            }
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
        visible: (!!root.item.from || root.isDay) && !root.item.heading && !root.item.assigned
        options: [
            {
                label: root.isDay ? "Only " + (Session.date === Session.today ? "today" : Format.shortDate(Session.date)) + "  ·  " + Format.duration(root.item.seconds) : "Only this time",
                value: "once"
            },
            {
                label: "Always, with a rule",
                value: "rule"
            }
        ]
        value: root.once ? "once" : "rule"
        onPicked: value => root.once = value === "once"
    }
    Label {
        visible: root.once && root.isDay
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: "Other days stay as they are. This makes no rule."
        color: Theme.muted
    }
    RowLayout {
        visible: root.once && !root.isDay
        spacing: 8
        Label {
            text: "From"
            color: Theme.soft
        }
        Field {
            id: fromField
            implicitWidth: 70
            Accessible.name: "From"
            onAccepted: root.save()
        }
        Label {
            text: "to"
            color: Theme.soft
        }
        Field {
            id: toField
            implicitWidth: 70
            Accessible.name: "To"
            onAccepted: root.save()
        }
        Label {
            Layout.fillWidth: true
            text: "goes to this client, whatever the rules say."
            color: Theme.muted
        }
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
                text: modelData === root.wholeApp ? "All time in " + Session.appName(root.item) : "“" + modelData + "”"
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
            onTextEdited: later.restart()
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
        visible: !root.isGeneral && !root.once && root.keyword !== root.wholeApp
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
            enabled: Api.online && !root.saving
            onClicked: {
                root.saving = true
                Session.deleteRule(root.editing, root.finish)
            }
        },
        AppButton {
            visible: root.once && !root.isDay && !root.editing && Session.canExcludeTime(root.item)
            text: "Exclude this time…"
            quiet: true
            enabled: Api.online && !root.saving
            onClicked: root.exclude()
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

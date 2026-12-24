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
    readonly property string wholeApp: editing ? "" : Rules.wholeApp(item)
    property var editing
    property bool once: false
    readonly property bool isDay: (item.times ?? []).length > 0
    property bool saving: false
    readonly property bool isNewClient: clientField.isNew
    heading: editing ? "Edit rule" : item.heading || (isGeneral ? "New client rule" : Session.nameOf(item))
    detail: isGeneral ? "" : Session.appName(item) + (item.seconds ? "  ·  " + Format.duration(item.seconds) : "") + (item.client ? "  ·  Now " + Session.label(item.client) : "")
    readonly property var ruleNow: editing ? undefined : Session.clientRules.find(rule => rule.id === item.ruleId)
    readonly property string appLimit: item.domain || item.bundleId || item.app || ""

    function show(item) {
        root.item = item
        editing = undefined
        keywords = [...new Set([...(item.keyword ? [item.keyword] : []), ...Rules.keywords(item), wholeApp])].filter(word => word.length >= 2)
        keyword = keywords[0] ?? ""
        customField.text = ""
        const given = item.newClient || item.client ? null : item.suggestion
        clientField.fill(given?.client ?? item.newClient, given ? given.project : item.newProject)
        appField.text = ""
        fromField.text = item.from ? Format.timeOf(item.from) : ""
        toField.text = item.to ? Format.timeOf(item.to) : ""
        once = item.once ?? Rules.isTimed(item)
        preview = {}
        onlyApp = false
        picked = false
        problem.text = ""
        open()
        clientField.start()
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
        clientField.fill(saved.client, saved.project)
        customField.text = saved.keyword
        keyword = saved.keyword
        appField.text = saved.app ?? ""
        loadPreview()
    }

    function clientName() {
        return clientField.client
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
        Rules.preview(rules, editing?.id ?? null, answers => {
            if (request !== asked)
                return
            const found = {}
            answers.forEach((answer, at) => found[answer.keyword] = Object.assign({
                    rule: rules[at]
                }, answer))
            preview = found
            problem.text = ""
            if (!picked && !customField.text)
                keyword = item.keyword && found[item.keyword] ? item.keyword : Rules.best(item, answers.filter(answer => answer.keyword !== wholeApp))?.keyword ?? keyword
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
        return Rules.figures({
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
            clientField.start()
            return
        }
        if (once && isDay) {
            saving = true
            Rules.assignBlocks([item], clientName(), finish, projectField.text.trim() || null)
            return
        }
        if (once) {
            const range = chosenRange()
            if (!range)
                return
            saving = true
            Rules.assignBlock(range.from, range.to, clientName(), projectField.text.trim() || null, finish)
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
        const other = editing ? Session.clientRules.find(saved => saved.id !== editing.id && Rules.sameRule(saved, wanted)) : undefined
        if (other) {
            problem.text = "This word already counts for " + Session.label(other.client)
            return
        }
        saving = true
        if (editing)
            Rules.replaceRule(editing, wanted, finish)
        else
            Rules.saveRule(wanted, shown.seconds, finish)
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

    RowLayout {
        visible: !!root.ruleNow
        Layout.fillWidth: true
        spacing: 8
        Label {
            Layout.fillWidth: true
            text: root.ruleNow ? "The rule “" + root.ruleNow.keyword + "” gives it to " + Session.fullName(root.ruleNow.client, root.ruleNow.project) : ""
            color: Theme.soft
        }
        AppButton {
            text: "Edit rule"
            compact: true
            onClicked: root.edit(root.ruleNow)
        }
    }
    Label {
        visible: text !== "" && !root.item.newClient
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: Rules.evidence(root.item)
        color: Theme.soft
    }
    ClientField {
        id: clientField
        Layout.fillWidth: true
        label: "Client"
        offersProjects: true
        offersInternal: true
        project: projectField
        onEdited: {
            problem.text = ""
            later.restart()
        }
        onAccepted: root.save()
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
            wrapMode: Text.WordWrap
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
                text: root.item.folder ? "When the title, address or folder contains" : "When the title or address contains"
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
                text: modelData === root.wholeApp ? "Time in " + Session.appName(root.item) + " without a more exact rule" : modelData === root.item.folder ? "Everything in “" + modelData + "”" : "“" + modelData + "”"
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
                Rules.deleteRule(root.editing, root.finish)
            }
        },
        AppButton {
            visible: root.once && !root.isDay && !root.editing && Entries.canExcludeTime(root.item)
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

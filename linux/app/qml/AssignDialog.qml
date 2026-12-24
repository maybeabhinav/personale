import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Dialog {
    id: root
    property var item: ({})
    /** Each has a keyword and a scope: a project or folder, a thread, or words. */
    property var choices: []
    property var choice: ({
            keyword: "",
            scope: null
        })
    readonly property string keyword: choice.keyword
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
    /** The parts of the range that belong to others, until the owner decides about them. */
    property var split: null
    readonly property bool hasWords: !editing?.scope && !item.isPlace
    readonly property bool hasEvidence: choices.some(choice => choice.scope)
    heading: editing ? "Edit rule" : item.heading || (isGeneral ? "New client rule" : Session.nameOf(item))
    detail: isGeneral ? "" : Session.appName(item) + (item.seconds ? "  ·  " + Format.duration(item.seconds) : "") + (item.client ? "  ·  Now " + Session.label(item.client) : "")
    readonly property var ruleNow: editing ? undefined : Session.clientRules.find(rule => rule.id === (item.ruleId ?? item.reason?.ruleId))
    readonly property bool followsThread: ruleNow?.scope !== "thread" && (item.scope ?? item.reason?.kind) === "thread"
    readonly property string appLimit: item.domain || item.bundleId || item.app || ""

    function show(item) {
        root.item = item
        editing = undefined
        const own = item.keyword && item.scope !== "thread" ? [
            {
                keyword: item.keyword,
                scope: item.scope ?? null
            }
        ] : []
        const known = item.isPlace ? Rules.evidenceOf(item) : [...own, ...Rules.evidenceOf(item), ...[...Rules.keywords(item), wholeApp].filter(word => word.length >= 2).map(wordsOf)]
        choices = known.filter((choice, at) => known.findIndex(other => idOf(other) === idOf(choice)) === at)
        choice = choices.find(known => item.choice && idOf(known) === idOf(item.choice)) ?? choices.find(choice => !isShared(choice)) ?? wordsOf("")
        split = null
        saving = false
        customField.text = ""
        const given = item.newClient || item.client ? null : item.suggestion
        clientField.fill(given?.client ?? item.newClient, given ? given.project : item.newProject)
        appField.text = ""
        fromField.text = item.from ? Format.timeOf(item.from) : ""
        toField.text = item.to ? Format.timeOf(item.to) : ""
        once = item.once ?? Rules.isTimed(item)
        preview = {}
        onlyApp = false
        picked = !!item.choice
        problem.text = ""
        open()
        clientField.start()
        if (item.app || item.detail || item.isPlace)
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
        choice = {
            keyword: saved.keyword,
            scope: saved.scope ?? null,
            label: saved.label
        }
        choices = saved.scope ? [choice] : []
        clientField.fill(saved.client, saved.project)
        customField.text = saved.scope ? "" : saved.keyword
        appField.text = saved.app ?? ""
        loadPreview()
    }

    function clientName() {
        return clientField.client
    }

    function wordsOf(text) {
        return {
            keyword: text,
            scope: null
        }
    }

    function idOf(choice) {
        return (choice.scope ?? "") + "\n" + choice.keyword
    }

    function rule(choice) {
        const isApp = onlyApp || choice.keyword === wholeApp
        return {
            client: clientName() || "?",
            project: projectField.text.trim() || null,
            keyword: choice.keyword,
            app: choice.scope ? null : isGeneral ? appField.text.trim() || null : isApp ? appLimit : null,
            scope: choice.scope
        }
    }

    function isShared(choice) {
        return !editing && choice.scope === "project" && !!(preview[idOf(choice)]?.shared ?? item.place?.shared)
    }

    function loadPreview() {
        const candidates = [...choices, wordsOf(customField.text.trim())].filter((choice, at, all) => choice.keyword.length >= 2 && all.findIndex(other => idOf(other) === idOf(choice)) === at)
        if (!visible || candidates.length === 0)
            return
        const request = ++asked
        const rules = candidates.map(rule)
        Rules.preview(rules, editing?.id ?? null, answers => {
            if (request !== asked)
                return
            const found = {}
            answers.forEach((answer, at) => found[idOf(answer)] = Object.assign({
                    rule: rules[at]
                }, answer))
            preview = found
            problem.text = ""
            if (picked && !isShared(choice) || customField.text || editing)
                return
            const own = item.keyword ? choices.find(choice => choice.keyword === item.keyword) : undefined
            choice = own ?? Rules.best(answers.filter(answer => answer.scope || answer.keyword !== wholeApp)) ?? choices.find(choice => !isShared(choice)) ?? choice
        })
    }

    function effect(choice) {
        const answer = preview[idOf(choice)]
        if (isShared(choice))
            return Rules.sharedText(answer?.shared ?? {}, item)
        if (!answer)
            return ""
        if (item.keyword && choice.keyword !== item.keyword && answer.seconds === 0 && answer.matchedSeconds === 0)
            return item.scope ? "The rule it has now wins" : "“" + item.keyword + "” is longer and wins"
        const lost = editing && answer.lostSeconds > 0 ? Format.duration(answer.lostSeconds) + " loses its client" : ""
        return [Rules.figures({
                seconds: editing ? answer.matchedSeconds : answer.seconds,
                days: answer.days
            }), Rules.takes(answer), lost].filter(part => part).join(", ")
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
            if (split?.apart.length)
                giveRange(split.apart)
            else if (range && !split)
                askRange(range)
            return
        }
        if (isShared(choice)) {
            problem.text = effect(choice)
            return
        }
        if (keyword.trim().length < 2) {
            problem.text = "Enter a word of at least 2 characters"
            customField.forceActiveFocus()
            return
        }
        const wanted = rule(Object.assign({}, choice, {
            keyword: keyword.trim()
        }))
        const shown = preview[idOf(wanted)]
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

    /** A range can hold time of other clients. The client of the row itself is what the owner corrects. */
    function askRange(range) {
        saving = true
        const asked = item
        Api.ask("POST", "/api/clients/blocks/preview", Object.assign({
            client: clientName(),
            project: projectField.text.trim() || null
        }, range), (ok, answer) => {
            if (item !== asked)
                return
            saving = false
            if (!visible)
                return
            const others = ok ? answer.conflicts.filter(part => part.client !== item.client) : []
            if (!ok)
                problem.text = Session.outcomeOf(answer)
            else if (others.length)
                split = Object.assign({
                    conflicts: others,
                    apart: answer.apart
                }, range)
            else
                giveRange()
        }, true)
    }

    function giveRange(parts) {
        const range = split ?? chosenRange()
        saving = true
        Rules.assignBlock(range.from, range.to, clientName(), projectField.text.trim() || null, finish, parts)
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
            wrapMode: Text.WordWrap
            text: !root.ruleNow ? "" : root.followsThread ? "This thread follows the rule " + Rules.textOf(root.ruleNow) + " for " + Session.fullName(root.ruleNow.client, root.ruleNow.project) : "The rule " + (root.ruleNow.scope ? "for " : "") + Rules.textOf(root.ruleNow) + " gives it to " + Session.fullName(root.ruleNow.client, root.ruleNow.project)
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
            root.split = null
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
        onPicked: value => {
            root.once = value === "once"
            root.split = null
        }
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
            onTextEdited: root.split = null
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
            onTextEdited: root.split = null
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
        visible: !!root.split
        Layout.fillWidth: true
        spacing: 0
        Label {
            Layout.fillWidth: true
            Layout.bottomMargin: 4
            wrapMode: Text.WordWrap
            text: root.split?.apart.length ? "Others have a part of this time:" : "All of this time has another client:"
        }
        Repeater {
            model: (root.split?.conflicts ?? []).slice(0, 6)
            RowLayout {
                id: conflict
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.rowHeight
                spacing: 10
                Label {
                    text: Entries.timesOf(conflict.modelData)
                    color: Theme.soft
                }
                Swatch {
                    color: Session.clientColor(conflict.modelData.client)
                }
                Label {
                    Layout.fillWidth: true
                    text: [Session.fullName(conflict.modelData.client, conflict.modelData.project), Session.title(conflict.modelData)].filter(part => part).join("  ·  ")
                }
                Label {
                    text: Format.duration(conflict.modelData.seconds)
                    color: Theme.muted
                }
            }
        }
        Label {
            visible: root.split?.conflicts.length > 6
            text: root.split ? Format.plural(root.split.conflicts.length - 6, "more part", "more parts") : ""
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
                text: root.hasEvidence ? "What always counts for this client" : "When the title or address contains"
                color: Theme.soft
            }
            Label {
                text: "Last 12 months"
                color: Theme.muted
                font.pixelSize: Theme.small
            }
        }
        Repeater {
            model: root.choices
            KeywordOption {
                required property var modelData
                text: modelData.keyword === root.wholeApp && !modelData.scope ? "Time in " + Session.appName(root.item) + " without a more exact rule" : modelData.scope || !root.hasEvidence ? Format.sentence(Rules.textOf(modelData, root.item)) : "The words " + Rules.textOf(modelData)
                effect: root.effect(modelData)
                enabled: !root.isShared(modelData)
                checked: root.idOf(root.choice) === root.idOf(modelData)
                onClicked: {
                    root.picked = true
                    root.choice = modelData
                }
            }
        }
        RowLayout {
            visible: root.hasWords
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 10
            Field {
                id: customField
                Layout.fillWidth: true
                placeholderText: root.choices.length ? "Other words" : "For example a project name"
                Accessible.name: "Other words"
                onTextEdited: {
                    root.choice = root.wordsOf(text)
                    later.restart()
                }
                onAccepted: root.save()
            }
            Label {
                visible: text !== ""
                text: customField.text ? root.effect(root.wordsOf(customField.text.trim())) : ""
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
            onTextEdited: {
                root.split = null
                later.restart()
            }
            onAccepted: root.save()
        }
    }

    ColumnLayout {
        visible: root.isGeneral && !root.once && root.hasWords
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
        visible: !root.isGeneral && !root.once && !root.choice.scope && root.keyword !== root.wholeApp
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
            visible: root.once && !root.isDay && !root.editing && !root.split && Entries.canExcludeTime(root.item)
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
            visible: !!root.split
            text: "Give all of it"
            quiet: true
            enabled: Api.online && !root.saving
            onClicked: root.giveRange()
        },
        AppButton {
            visible: !!root.split && root.split.apart.length > 0
            text: "Keep them apart"
            primary: true
            enabled: Api.online && !root.saving
            onClicked: root.save()
        },
        AppButton {
            visible: !root.split
            text: root.editing ? "Save" : root.isNewClient ? "Create and assign" : "Assign"
            primary: true
            enabled: Api.online && !root.saving && clientField.text.trim() !== ""
            onClicked: root.save()
        }
    ]
}

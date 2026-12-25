import QtQuick
import QtQuick.Layouts

/** Gives time to a client with one click or one key. The same for a row, for several rows and for the item of the review. */
Item {
    id: root
    /** The chosen row: an activity, time away, an action without a time, excluded time or several short visits. */
    property var entry: null
    property Marks marks: null
    /** The day whose breaks and short visits can be settled here. */
    property DayWork dayWork: null
    /** The clients before and after the row. They are context and never a proposal. */
    property string nearby
    /** One item at a time, with its rules in view from the start. */
    property bool isReview: false
    /** The row is one part of an item, so only its time can be given. */
    property bool isPart: false

    readonly property bool isShown: isMany || !!entry
    readonly property bool isMany: (marks?.items.length ?? 0) > 0
    readonly property var item: isMany || !entry || entry.away || entry.excluded || entry.point || entry.visits || entry.pauses || entry.untouched || entry.group ? null : entry
    readonly property string itemKey: item ? [Rules.itemKey(item), item.from].join("\n") : ""
    readonly property bool isTimed: !!item && Rules.isTimed(item)
    /** A row of many days that has no rule. Its days are in Activity. */
    readonly property bool isByHand: !!item && !isTimed && !!item.client && !item.ruleId
    readonly property bool isOpen: isMany || !!item && !Session.isBilled(item)
    readonly property var choices: isOpen && !isMany ? Rules.conflictOf(item) : []
    readonly property var suggested: !item || !isOpen ? null : always ? Rules.ruleOfferOf(item) : Rules.offerOf(item)
    readonly property string reason: !item || item.client || isReview ? "" : Rules.conflictText(item) || Rules.evidence(item) || Format.sentence(nearby)
    readonly property bool canFinish: !isMany && !!dayWork && !!entry && !item && !entry.excluded && !entry.group

    /** The time of the row, or a rule for all time that it matches. */
    property bool always: false
    property var rule: null
    /** What can count always, from the whole project to the words. A goes through them. */
    property var rules: []
    property var shared: null
    /** Why the server would refuse a rule that this row could have. */
    property string refusal
    property int asked: 0
    readonly property string scope: !item ? "" : always ? "always" + (rule ? ", " + Rules.figures(rule) + "," : "") : isPart ? Entries.timesOf(item) + " (" + Format.duration(item.seconds) + ")" : Format.duration(item.seconds) + " " + Session.dayName()
    readonly property string text: {
        if (isMany)
            return marks.items.length + " selected  ·  " + Format.duration(marks.seconds)
        if (item)
            return !isOpen ? Session.billedText : [isReview ? Rules.conflictText(item) : reason.replace(/\.$/, ""), isTimed ? "Assign " + (always ? "always" : scope) + " to" : isByHand ? "Assigned by hand. Correct it in Activity" : "Make a rule that assigns “" + Session.nameOf(item) + "” to"].filter(part => part).join(". ")
        if (!entry)
            return ""
        if (entry.excluded)
            return Entries.excludedText(entry)
        if (entry.untouched)
            return (entry.client ? "It counts for " + Session.fullName(entry.client, entry.project) + ". " : "It counts, but for nobody yet. ") + "If it was a break, " + Format.duration(entry.seconds) + " will not count"
        if (entry.pauses)
            return dayWork.nameOf(entry) + ", " + Format.duration(entry.seconds) + " in total, not in recorded time"
        if (entry.point)
            return "Activity at " + Format.timeOf(entry.from) + ", time not measured"
        return entry.away ? "Away " + Entries.timesOf(entry) + ", not in recorded time" : Format.plural(entry.count, "short visit", "short visits") + ", " + Format.duration(entry.seconds) + " in total"
    }
    readonly property var countable: entry?.pauses ? Entries.pausesOfOne(entry) : []
    /** After each key, so the review can go on. */
    signal given
    /** Shows the short visits, or the parts of the short pauses. */
    signal opened

    Layout.fillWidth: true
    visible: isShown
    implicitHeight: content.implicitHeight
    implicitWidth: content.implicitWidth

    onItemKeyChanged: {
        always = !isPart && !!Given.failureOf(item)?.isRule
        loadRules()
    }
    onAlwaysChanged: if (always && rules.length === 0)
        loadRules()
    onIsPartChanged: loadRules()
    onVisibleChanged: if (visible)
        loadRules()
    Connections {
        target: Api
        function onWritesChanged() {
            if (root.visible && Api.writes === 0)
                root.loadRules()
        }
    }

    function loadRules() {
        const choices = item && Rules.isTimed(item) && !isPart && (isReview || always) ? Rules.narrowChoices(item) : []
        refusal = ""
        const request = ++asked
        rule = null
        rules = []
        shared = null
        if (choices.length)
            Rules.preview(choices.map(choice => Rules.bodyOf(Object.assign({
                    client: "?"
                }, choice))), null, answers => {
                if (request !== asked)
                    return
                const best = Rules.best(answers)
                const known = answers.filter(answer => answer.scope && Rules.isFree(answer) && answer.seconds > 0)
                rules = known.length ? known : best ? [best] : []
                rule = best ?? null
                shared = answers.find(answer => answer.shared)?.shared ?? null
                refusal = Rules.refusalText(answers.find(answer => answer.conflict))
            })
    }

    /** The figures of a rule are old while another rule is on its way, or when the row has changed since the choice. */
    function give(client, project, target) {
        const wanted = target ?? item
        if (isMany)
            Rules.assignMany(marks, client, project)
        else if (wanted?.pause)
            Entries.answerPauses([wanted], () => ({
                        client: client,
                        project: project
                    }))
        else if (always && wanted)
            Rules.assignAlways(wanted, client, Rules.itemKey(wanted) === Rules.itemKey(item ?? {}) && !Given.isRuleWaiting ? rule : null, project)
        else if (wanted)
            Rules.assignClient(wanted, client, project)
        given()
    }

    /** For a row that matches the rules of several clients, the first numbers are these clients. */
    function press(number) {
        const choice = choices[number]
        if (choice)
            give(choice.client, choice.project ?? "")
        else if (Session.quickClients[number])
            give(Session.quickClients[number])
    }

    function accept() {
        if (suggested)
            give(suggested.client, suggested.project ?? "")
        else if (isMany || item?.pause)
            choose()
        else if (isByHand)
            Session.entryOpened(item)
        else if (item)
            Session.assignRequested(always ? Object.assign({}, item, {
                once: false,
                choice: rule
            }) : item)
        else if (entry.untouched) {
            Entries.answerInput(entry, "there")
            given()
        } else if (countable.length) {
            Entries.answerPauses(countable, pause => pause.suggestion)
            given()
        } else if (entry.away)
            Session.breakRequested(entry)
        else if (entry.point)
            Session.pointRequested(entry)
        else if (entry.excluded)
            Entries.restoreTime(entry)
        else
            opened()
    }

    function choose() {
        Session.clientRequested(isMany ? marks.items[0] : item)
    }

    /** Not client work, or a break or an action that needs nothing more. */
    function finish() {
        if (item?.pause) {
            Entries.answerPauses([item], () => null)
            given()
        } else if (isMany || item)
            give(Session.internalClient)
        else if (canFinish) {
            if (entry.visits)
                Rules.assignBlocks([entry], Session.internalClient)
            else
                dayWork.settle(entry)
            given()
        }
    }

    function toggleScope() {
        if (!item || isPart || Rules.refuseBilled(item))
            return
        if (!isTimed) {
            Session.assignRequested(Object.assign({}, item, {
                once: false
            }))
            return
        }
        const next = always && rule ? rules.findIndex(other => Rules.sameRule(other, rule)) + 1 : always ? rules.length || 1 : 0
        always = next < Math.max(1, rules.length)
        rule = rules[always ? next : 0] ?? null
    }

    function chooseRule(answer) {
        rule = answer
        always = true
    }

    /** The bar can appear below the pointer, so the second click of a double click does nothing. */
    function hold() {
        held.restart()
    }
    Timer {
        id: held
        interval: Application.styleHints.mouseDoubleClickInterval
    }

    component Choice: AppButton {
        width: Math.min(implicitWidth, root.width, 240)
        compact: !root.isReview
    }

    /** Made after the first page, so the first key does not wait for it. */
    Loader {
        id: content
        width: parent.width
        active: root.isShown || Session.hasStarted
        sourceComponent: ColumnLayout {
            spacing: root.isReview ? Theme.gap : Theme.snug
            Label {
                visible: !root.isReview || !!root.item || !!root.entry?.untouched
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                maximumLineCount: 3
                text: root.text
                color: root.isReview ? Theme.soft : Theme.muted
                font.pixelSize: root.isReview ? Theme.body : Theme.small
            }
            ColumnLayout {
                visible: root.isTimed && root.isOpen && !root.isPart && (root.isReview || root.always)
                Layout.fillWidth: true
                spacing: 0
                KeywordOption {
                    text: "Only " + (Session.date === Session.today ? "today" : Format.shortDate(Session.date))
                    effect: root.item ? Format.duration(root.item.seconds) + ", no rule" : ""
                    checked: !root.always
                    onClicked: root.always = false
                }
                KeywordOption {
                    visible: root.rules.length === 0
                    keys: "A"
                    text: "Always, with words you choose"
                    checked: root.always
                    onClicked: root.always = true
                }
                Repeater {
                    model: root.rules
                    KeywordOption {
                        required property var modelData
                        required property int index
                        keys: index === 0 ? "A" : ""
                        text: (modelData.scope ? "Always, " : root.width > 520 ? "Always match " : "Always ") + Rules.textOf(modelData, root.item)
                        effect: Rules.figures(modelData)
                        checked: root.always && !!root.rule && Rules.sameRule(root.rule, modelData)
                        onClicked: root.chooseRule(root.rules[index])
                    }
                }
                Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.wide
                    visible: root.always
                    wrapMode: Text.WordWrap
                    text: !root.rule ? "Choose a client. You then see what the words cover before you save." : (Rules.takes(root.rule) ? "It takes " + Rules.takes(root.rule) + ". " : "") + (root.rule.scope ? Format.sentence(Rules.textOf(root.rule, root.item)) + " counts" : "Matches “" + root.rule.keyword + "”") + " in the last 12 months and from now on."
                    color: Theme.muted
                    font.pixelSize: Theme.small
                }
                Label {
                    Layout.fillWidth: true
                    visible: text !== ""
                    wrapMode: Text.WordWrap
                    text: [root.shared ? Rules.sharedText(root.shared, root.item) : "", root.refusal].filter(part => part).join("\n")
                    color: Theme.muted
                    font.pixelSize: Theme.small
                }
            }
            Flow {
                id: buttons
                Layout.fillWidth: true
                spacing: Theme.snug
                Choice {
                    readonly property int key: root.suggested && !root.suggested.project ? Session.quickClients.indexOf(root.suggested.client) + 1 : 0
                    visible: root.suggested !== null
                    keys: key ? "Enter or " + key : "Enter"
                    text: root.suggested ? Session.fullName(root.suggested.client, root.suggested.project) : ""
                    hint: Rules.evidence(root.item)
                    variant: root.isReview ? "primary" : ""
                    onClicked: root.accept()
                }
                Repeater {
                    model: root.choices
                    Choice {
                        required property var modelData
                        required property int index
                        keys: String(index + 1)
                        text: Session.fullName(modelData.client, modelData.project) + "  “" + modelData.keyword + "”"
                        hint: Rules.evidence(root.item)
                        onClicked: root.press(index)
                    }
                }
                Repeater {
                    model: root.isOpen ? Session.quickClients.slice(0, root.width > 900 ? 9 : root.width > 420 ? 6 : 3) : []
                    Choice {
                        required property string modelData
                        required property int index
                        visible: index >= root.choices.length && modelData !== root.item?.client && ![root.suggested, ...root.choices].some(choice => choice?.client === modelData && !choice.project)
                        keys: String(index + 1)
                        text: modelData
                        hint: root.scope
                        onClicked: root.give(modelData)
                    }
                }
                Choice {
                    visible: root.isOpen && root.item?.client !== Session.internalClient
                    keys: "0"
                    text: root.item?.pause ? "It was a break" : Session.label(Session.internalClient)
                    hint: root.scope
                    onClicked: root.finish()
                }
                Choice {
                    visible: root.isOpen
                    keys: "C"
                    text: "Other…"
                    onClicked: root.choose()
                }
                Choice {
                    visible: !root.isReview && root.isOpen && !root.isMany && !root.always
                    variant: "quiet"
                    keys: "A"
                    text: "Always…"
                    hint: "Makes a rule. Shows what it covers first"
                    onClicked: root.toggleScope()
                }
                Choice {
                    visible: !root.isMany && !!root.item && !root.item.pause
                    variant: "quiet"
                    keys: "M"
                    text: "More…"
                    hint: "Category, exclude, privacy"
                    onClicked: Session.menuRequested(root.item)
                }
                Choice {
                    visible: !root.isMany && !!root.entry && (!root.item || root.isByHand)
                    width: Math.min(implicitWidth, root.width)
                    keys: "Enter"
                    variant: root.isReview && !root.entry?.visits ? "primary" : ""
                    text: root.isByHand ? "Show in Activity" : root.entry?.untouched ? "I was there" : root.entry?.away ? "Say what you did" : root.entry?.point ? "Add time…" : root.entry?.excluded ? "Restore" : root.countable.length ? Entries.countText(root.countable) : root.entry?.pauses ? "Show each pause" : "Show them"
                    onClicked: root.accept()
                }
                Choice {
                    visible: root.canFinish
                    keys: "0"
                    variant: root.isReview && root.entry?.visits ? "primary" : ""
                    text: root.entry?.pauses ? "They were breaks" : root.entry?.away || root.entry?.untouched ? "It was a break" : root.entry?.point ? "Leave it without a time" : "Not client work"
                    onClicked: root.finish()
                }
                Choice {
                    visible: !root.isReview && root.countable.length > 0
                    variant: "quiet"
                    keys: "P"
                    text: "Parts"
                    hint: "Give each pause to its own client"
                    onClicked: root.opened()
                }
                Choice {
                    visible: root.isMany
                    variant: "quiet"
                    keys: "Esc"
                    text: "Clear"
                    onClicked: root.marks.clear()
                }
            }
        }
    }
    MouseArea {
        anchors.fill: parent
        visible: held.running
    }
}

import QtQuick
import QtQuick.Layouts

Page {
    id: root
    maximumWidth: Theme.narrowPage
    property var passed: []
    property var visited: []
    property string shown
    property bool hasStarted: false
    readonly property bool isConfirmed: day.confirmed
    property bool always: false
    property var rule: null
    /** What can count always, from the whole project to the words. A goes through them. */
    property var rules: []
    property var shared: null
    property int asked: 0
    isBlank: !day.ready
    readonly property string problem: day.error
    readonly property var queue: !day.ready ? [] : day.open.filter(entry => !passed.includes(day.keyOf(entry)))
    readonly property var entry: queue.find(entry => day.keyOf(entry) === shown)
    readonly property string entryKey: entry ? day.keyOf(entry) : ""
    readonly property bool isThrough: day.ready && queue.length === 0
    /** The end is shown only when every change is saved and the server's answers hold it. */
    readonly property bool isDone: isThrough && day.isSettled
    readonly property bool isItem: !!entry && !entry.away && !entry.visits && !entry.point
    readonly property var choices: isItem ? Rules.conflictOf(entry) : []
    readonly property int unsettled: day.open.length - queue.length
    readonly property var suggested: !isItem ? null : Rules.offerOf(entry) ?? (place.client && choices.length === 0 ? {
            client: place.client
        } : null)
    readonly property bool hasKey: !!suggested && !suggested.project
    readonly property var suggestions: queue.filter(entry => entry.times?.length && !entry.visits && Rules.offerOf(entry))
    readonly property string scope: !isItem ? "" : always ? "always" + (rule ? ", " + Format.duration(rule.seconds) : "") : Format.duration(entry.seconds) + " " + Session.dayName()
    readonly property QtObject list: QtObject {
        readonly property var current: root.isItem ? root.entry : null
        readonly property var currentBreak: root.entry?.away ? root.entry : null
        readonly property var currentPoint: root.entry?.point ? root.entry : null
        readonly property string currentGroup: root.entry?.visits ? "visits" : !root.isDone || !days.ready && !days.error ? "" : root.nextDay ? "next" : delivered.canWrite ? "delivered" : ""
        readonly property Item currentRow: heading
        function step(count) {
            if (count > 0 && root.isDone && delivered.canWrite)
                delivered.write(0)
            else if (count > 0)
                root.skip()
            else
                root.unskip()
        }
    }

    readonly property var nextDay: {
        const open = Session.openDays(days.data ?? []).filter(day => day.date !== Session.date && !visited.includes(day.date))
        return open.find(day => day.date < Session.date) ?? open[0] ?? null
    }
    readonly property string nextText: {
        if (!nextDay)
            return ""
        const isNear = nextDay.date > Format.addDays(Session.today, -7)
        const name = nextDay.date === Session.today ? "today" : Qt.formatDate(Format.parse(nextDay.date), isNear ? "dddd" : "ddd d MMM")
        return "Next day to review: " + name + ", " + Format.duration(nextDay.seconds)
    }

    onQueueChanged: Qt.callLater(keepShown)
    onIsConfirmedChanged: Qt.callLater(keepShown)

    onEntryKeyChanged: {
        always = !!Given.failureOf(entry)?.isRule
        visitRows.visible = false
        loadRule()
    }

    /** The first item of the last known data is only a proposal, until the server answers or the owner acts. */
    function keepShown() {
        const isProposal = !hasStarted && passed.length === 0 && !always
        hasStarted = hasStarted || isConfirmed
        if (isProposal || !queue.some(entry => day.keyOf(entry) === shown))
            shown = queue.length ? day.keyOf(queue[0]) : ""
    }

    onVisibleChanged: {
        if (visible)
            loadRule()
        else
            visited = []
    }
    Connections {
        target: Api
        function onWritesChanged() {
            if (root.visible && Api.writes === 0)
                root.loadRule()
        }
    }

    function loadRule() {
        const choices = isItem ? Rules.narrowChoices(entry) : []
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
                const known = answers.filter(answer => answer.scope && !answer.shared && answer.seconds > 0)
                rules = known.length ? known : best ? [best] : []
                rule = best ?? null
                shared = answers.find(answer => answer.shared)?.shared ?? null
            })
    }

    function back() {
        Session.show("today")
    }

    /** The next item is there for the next key. The figures of a rule are old while another rule is on its way. */
    function pick(client, item, project) {
        const target = item ?? entry
        if (always)
            Rules.assignAlways(target, client, day.keyOf(target) === entryKey && !Given.isRuleWaiting ? rule : null, project)
        else
            Rules.assignClient(target, client, project)
        moveOn()
    }

    function moveOn() {
        hasStarted = true
        keepShown()
    }

    function accept() {
        if (suggested)
            pick(suggested.client, entry, suggested.project ?? "")
        else
            Session.clientRequested(entry)
    }

    function acceptAll() {
        if (suggestions.length < 2)
            return
        if (!shows(acceptButton))
            reveal(acceptButton)
        else
            Rules.takeAll(suggestions)
        moveOn()
    }

    function toggleScope() {
        const next = always && rule ? rules.findIndex(other => Rules.sameRule(other, rule)) + 1 : always ? rules.length || 1 : 0
        always = next < Math.max(1, rules.length)
        rule = rules[always ? next : 0] ?? null
    }

    function chooseRule(answer) {
        rule = answer
        always = true
    }

    function skip() {
        if (entry)
            passed = [...passed, entryKey]
        keepShown()
    }

    function unskip() {
        shown = passed[passed.length - 1] ?? shown
        passed = passed.slice(0, -1)
    }

    function finish() {
        const [date, key] = [Session.date, entryKey]
        if (entry?.visits)
            Rules.assignBlocks([entry], Session.internalClient)
        else if (entry?.away || entry?.point)
            answer(date, key, entry.away ? "It was a break" : "It stays without a time")
        moveOn()
    }

    function answer(date, key, message) {
        Entries.answer(key)
        Session.toast(message, done => {
            Entries.takeBack(date, key)
            done(true)
        })
    }

    function openNext() {
        visited = [...visited, Session.date]
        Session.date = nextDay.date
    }

    function openGroup(group) {
        if (group === "visits")
            visitRows.visible = !visitRows.visible
        else if (group === "next")
            openNext()
        else
            delivered.write(0)
    }

    function nameOf(entry) {
        return entry.visits ? Format.plural(entry.count, "short visit", "short visits") : entry.away ? "Away " + Format.timeOf(entry.from) + " – " + Format.timeOf(entry.to) : Session.nameOf(entry)
    }

    readonly property var totals: {
        const sums = {}
        for (const entry of day.report?.clients ?? [])
            sums[entry.client] = (sums[entry.client] ?? 0) + entry.seconds
        const clients = Object.keys(sums).filter(name => name !== Session.internalClient).sort((a, b) => sums[b] - sums[a])
        const line = (name, seconds, color, detail) => ({
                    name: name,
                    seconds: seconds,
                    color: color,
                    detail: detail
                })
        const openItems = [[day.items.length, "item", "items"], [day.visits.count, "short visit", "short visits"]].filter(part => part[0] > 0).map(part => Format.plural(...part)).join(", ")
        return [Object.assign(line("Recorded", day.totalSeconds), {
                strong: true
            }), ...clients.map(name => line(name, sums[name], Session.clientColor(name))), ...(day.internalSeconds ? [line("Not client work", day.internalSeconds, Theme.muted)] : []), ...(day.openSeconds ? [line("No client", day.openSeconds, Theme.strongBorder, openItems)] : []), ...(day.breaks.length ? [line("Breaks", day.sum(day.breaks), undefined, "not in recorded time")] : [])]
    }

    readonly property var place: {
        const log = day.log.filter(other => !other.away && !other.point)
        const main = !entry || entry.visits ? undefined : entry.away || entry.point ? entry : [...(entry.times ?? [])].sort((a, b) => Date.parse(b.to) - Date.parse(b.from) - Date.parse(a.to) + Date.parse(a.from))[0]
        if (!main)
            return {
                text: "",
                client: ""
            }
        const isNear = (from, to) => Date.parse(to) >= Date.parse(from) && Date.parse(to) - Date.parse(from) <= 900000
        const before = [...log].reverse().find(other => other.client && isNear(other.to, main.from))
        const after = log.find(other => other.client && isNear(main.to, other.from))
        const sides = [...new Set([before, after].filter(other => other).map(other => Session.label(other.client)))]
        const time = (entry.times?.length > 1 ? "Longest " : "") + Format.timeOf(main.from) + " – " + Format.timeOf(main.to)
        const between = sides.length === 2 ? "between " + sides.join(" and ") : sides.length ? "next to " + sides[0] : ""
        return {
            text: entry.away || entry.point ? Format.sentence(between) : [time, between].filter(part => part).join(", "),
            client: before && after && before.client === after.client && !entry.away && !entry.point && before.client !== Session.internalClient ? before.client : ""
        }
    }

    function step(direction) {
        Session.stepDate(direction, 1)
    }

    Connections {
        target: Session
        function onDateChanged() {
            root.passed = []
            root.shown = ""
            root.hasStarted = false
            Qt.callLater(root.keepShown)
        }
    }

    Connections {
        target: Given
        function onReturned(item) {
            const back = root.queue.find(entry => day.keyOf(entry) === Rules.itemKey(item))
            if (back)
                root.shown = day.keyOf(back)
        }
    }

    DayWork {
        id: day
    }
    Query {
        id: days
        live: false
        snapshot: false
        path: root.isDone ? Session.recentDaysPath() : ""
    }

    header: PageHeader {
        title: "Review"
        detail: Format.longDate(Session.date)
        shortDetail: Qt.formatDate(Format.parse(Session.date), "ddd, d MMM")
        isTimed: true
        isNow: Session.date === Session.today
        onStepped: direction => root.step(direction)
        origin: "Today"
        onReturned: root.back()
    }

    Card {
        visible: !root.isBlank && day.log.length > 0
        Layout.fillWidth: true
        DayTimeline {
            Layout.fillWidth: true
            byClient: true
            log: day.log
            marked: !root.entry ? [] : root.entry.away || root.entry.point ? [root.entry] : root.entry.times
            onPicked: time => Session.momentRequested(Session.date, time)
            onOpened: (from, to) => Session.stretchRequested(Session.date, from, to)
        }
    }

    Card {
        visible: !!root.entry
        Layout.fillWidth: true
        spacing: Theme.pad
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap
            Label {
                Layout.fillWidth: true
                text: root.queue.length + " to go" + (day.openSeconds ? "  ·  " + Format.duration(day.openSeconds) + " with no client" : "")
                color: Theme.muted
            }
            AppButton {
                keys: "S"
                text: "Skip"
                hint: "It keeps no client. K shows the last one again"
                variant: "quiet"
                compact: true
                onClicked: root.skip()
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.snug
            Label {
                id: heading
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                maximumLineCount: 3
                font.pixelSize: Theme.title
                font.weight: Theme.strong
                text: root.entry ? root.nameOf(root.entry) : ""
            }
            Label {
                Layout.fillWidth: true
                readonly property int count: root.entry?.times?.length ?? 0
                text: !root.entry ? "" : root.entry.point ? "Activity at " + Format.timeOf(root.entry.from) + ", time not measured  ·  " + Session.appName(root.entry) : Format.duration(root.entry.seconds) + (root.entry.visits ? " in total, each item under 2 minutes" : root.entry.away ? ", not in your recorded time" : (count > 1 ? " in " + count + " parts" : "") + "  ·  " + Session.appName(root.entry))
                color: Theme.soft
            }
            Label {
                Layout.fillWidth: true
                visible: text !== ""
                text: root.place.text
                color: Theme.muted
            }
            Label {
                Layout.fillWidth: true
                visible: text !== ""
                wrapMode: Text.WordWrap
                text: [root.isItem || root.entry?.point ? Rules.evidence(root.entry) || [Session.fullName(root.entry.client, root.entry.project), Rules.reasonText(root.entry.reason)].filter(part => part).join(", ") : "", root.shared ? Rules.sharedText(root.shared, root.entry) : ""].filter(part => part).join("\n")
                color: Theme.muted
            }
        }
        ColumnLayout {
            visible: root.isItem
            Layout.fillWidth: true
            spacing: 0
            KeywordOption {
                text: "Only " + (Session.date === Session.today ? "today" : Format.shortDate(Session.date))
                effect: root.isItem ? Format.duration(root.entry.seconds) + ", no rule" : ""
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
                    text: (modelData.scope ? "Always, " : root.width > 520 ? "Always match " : "Always ") + Rules.textOf(modelData, root.entry)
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
                text: !root.rule ? "Choose a client. You then see what the words cover before you save." : (Rules.takes(root.rule) ? "It takes " + Rules.takes(root.rule) + ". " : "") + (root.rule.scope ? Format.sentence(Rules.textOf(root.rule, root.entry)) + " counts" : "Matches “" + root.rule.keyword + "”") + " in the last 12 months and from now on."
                color: Theme.muted
                font.pixelSize: Theme.small
            }
        }
        Flow {
            visible: root.isItem
            Layout.fillWidth: true
            spacing: Theme.snug
            AppButton {
                visible: root.suggested !== null
                readonly property int key: root.hasKey ? Session.quickClients.indexOf(root.suggested.client) + 1 : 0
                keys: key ? "Enter or " + key : "Enter"
                text: root.suggested ? Session.fullName(root.suggested.client, root.suggested.project) + "  ·  " + root.scope : ""
                variant: "primary"
                onClicked: root.accept()
            }
            Repeater {
                model: root.choices
                AppButton {
                    required property var modelData
                    required property int index
                    keys: String(index + 1)
                    text: Session.fullName(modelData.client, modelData.project) + "  “" + modelData.keyword + "”"
                    hint: root.scope
                    onClicked: root.pick(modelData.client, root.entry, modelData.project ?? "")
                }
            }
            Repeater {
                model: Session.quickClients
                AppButton {
                    required property string modelData
                    required property int index
                    visible: index >= root.choices.length && (!root.hasKey || modelData !== root.suggested.client)
                    keys: String(index + 1)
                    text: modelData
                    hint: root.scope
                    onClicked: root.pick(modelData)
                }
            }
            AppButton {
                keys: "0"
                text: Session.label(Session.internalClient)
                hint: root.scope
                onClicked: root.pick(Session.internalClient)
            }
            AppButton {
                keys: "C"
                text: "Other…"
                onClicked: Session.clientRequested(root.entry)
            }
        }
        Flow {
            visible: !!root.entry && !root.isItem
            Layout.fillWidth: true
            spacing: Theme.snug
            AppButton {
                visible: !!root.entry?.away
                keys: "Enter"
                text: "Say what you did"
                variant: "primary"
                onClicked: Session.breakRequested(root.entry)
            }
            AppButton {
                visible: !!root.entry?.away
                keys: "0"
                text: "It was a break"
                onClicked: root.finish()
            }
            AppButton {
                visible: !!root.entry?.point
                keys: "Enter"
                text: "Add time…"
                hint: "Say how long it took"
                variant: "primary"
                onClicked: Session.pointRequested(root.entry)
            }
            AppButton {
                visible: !!root.entry?.point
                keys: "0"
                text: "Leave it without a time"
                onClicked: root.finish()
            }
            AppButton {
                visible: !!root.entry?.visits
                keys: "0"
                text: "Not client work  ·  " + Format.duration(root.entry?.seconds ?? 0)
                variant: "primary"
                onClicked: root.finish()
            }
            AppButton {
                visible: !!root.entry?.visits
                keys: "Enter"
                text: visitRows.visible ? "Hide them" : "Show them"
                onClicked: root.openGroup("visits")
            }
        }
        ColumnLayout {
            id: visitRows
            visible: false
            Layout.fillWidth: true
            spacing: 0
            Repeater {
                model: root.entry?.visits ? root.entry.rows : []
                DayLine {
                    required property var modelData
                    name: root.nameOf(modelData)
                    detail: Session.appName(modelData)
                    seconds: modelData.seconds
                }
            }
        }
    }

    Card {
        visible: root.queue.length > 1
        Layout.fillWidth: true
        title: "Next"
        hint: root.queue.length > 6 && (root.width > 520 || root.suggestions.length < 2) ? Format.plural(root.queue.length - 6, "more item", "more items") + " after these" : ""
        actions: AppButton {
            id: acceptButton
            visible: root.suggestions.length > 1
            compact: true
            keys: "Shift Enter"
            text: "Accept " + root.suggestions.length + " suggestions  ·  " + Format.duration(day.sum(root.suggestions))
            hint: [...root.suggestions.slice(0, 12).map(item => root.nameOf(item).slice(0, 60) + ": " + Rules.suggested(item)), ...(root.suggestions.length > 12 ? [root.suggestions.length - 12 + " more"] : [])].join("\n")
            onClicked: root.acceptAll()
        }
        spacing: 0
        Repeater {
            model: root.queue.filter(entry => day.keyOf(entry) !== root.entryKey).slice(0, 5)
            DayLine {
                required property var modelData
                name: root.nameOf(modelData)
                detail: Rules.suggested(modelData) || Rules.conflictText(modelData)
                trailing: modelData.point ? "–" : Format.duration(seconds)
                seconds: modelData.seconds
            }
        }
    }

    Card {
        visible: root.isThrough && !root.isDone
        Layout.fillWidth: true
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: Api.writes > 0 ? "Saving " + Format.plural(Api.writes, "change", "changes") + "…" : day.error ? "The end of the review needs an answer of the server. " + day.error : "Checking the day…"
            color: Theme.soft
        }
    }
    Card {
        visible: root.isDone && day.totalSeconds > 0
        Layout.fillWidth: true
        spacing: Theme.pad
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap
            Icon {
                visible: root.unsettled === 0
                name: "circle-check"
                size: Theme.largeIcon
                color: Theme.success
            }
            Label {
                Layout.fillWidth: true
                text: root.unsettled === 0 ? "Finished" : day.openSeconds ? Format.duration(day.openSeconds) + " with no client" : day.openText + " left"
                font.pixelSize: Theme.title
                font.weight: Theme.strong
            }
        }
        Flow {
            visible: root.nextText !== "" || root.unsettled > 0
            Layout.fillWidth: true
            spacing: Theme.snug
            AppButton {
                visible: root.nextText !== ""
                keys: "Enter"
                text: root.nextText
                variant: "primary"
                onClicked: root.openNext()
            }
            AppButton {
                visible: root.unsettled > 0
                text: "Show skipped again"
                variant: root.nextText === "" ? "primary" : ""
                onClicked: root.passed = []
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Repeater {
                model: root.totals
                DayLine {
                    required property var modelData
                    name: modelData.name
                    detail: modelData.detail ?? ""
                    seconds: modelData.seconds
                    swatch: modelData.color ?? Theme.clear
                    strong: !!modelData.strong
                }
            }
        }
    }
    DeliveredCard {
        id: delivered
        startKey: root.nextDay ? "↓" : "Enter"
        isShown: (root.isDone || isWriting) && day.clientSeconds > 0
        Layout.fillWidth: true
    }

    Card {
        visible: root.isDone && day.totalSeconds === 0
        Layout.fillWidth: true
        EmptyState {
            minimumHeight: 200
            glyph: "calendar"
            title: "Nothing recorded"
            action: root.nextText
            onTriggered: root.openNext()
        }
    }
}

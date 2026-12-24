import QtQuick
import QtQuick.Layouts

Card {
    id: root
    required property var report
    required property var page
    required property string from
    required property string to
    property string client
    property var project
    property int limit: 6
    property var items: report?.unmatched ?? []
    property int shortest: 60
    property bool showsSmall: false
    /** False while a change is on its way or the server has not answered. */
    property bool isSettled: true
    property int index: 0
    property string chosen

    readonly property var known: client ? matched.data ?? [] : items
    /** The list of one day keeps its short visits behind a row, as the review does. */
    property bool isOneDay: false
    /** One or two items are shown. Only more of them go behind a row. */
    readonly property var parts: {
        const all = [...known]
        const large = all.filter(item => item.seconds >= shortest)
        const isShort = large.length <= limit + 2
        const isWhole = showsSmall || isShort && !isOneDay && all.length - large.length < 3
        const rows = isWhole ? all : isShort ? large : large.slice(0, limit)
        return {
            rows: rows,
            hidden: all.filter(item => !rows.includes(item))
        }
    }
    readonly property var rows: parts.rows
    readonly property var hidden: parts.hidden
    readonly property real total: !client ? report?.unmatchedSeconds ?? 0 : (report?.clients ?? []).filter(entry => entry.client === client && (project === undefined || (entry.project ?? "") === project)).reduce((sum, entry) => sum + entry.seconds, 0)
    readonly property real rest: Math.max(0, total - rows.reduce((sum, item) => sum + item.seconds, 0))
    readonly property Marks marks: Marks {
        rows: root.rows
        keyOf: root.keyOf
        enabled: root.client === ""
    }
    readonly property Item currentRow: repeater.count ? repeater.itemAt(index) : null
    readonly property bool canAssign: rows.length > 0 && marks.items.length === 0 && !Session.isBilled(current)
    readonly property bool isDay: !client && !!current?.times?.length
    readonly property string scopeHint: isDay ? "Only this day, no rule" : "Shows what the rule covers first"
    readonly property var current: rows[Math.min(index, rows.length - 1)]

    title: client ? Session.label(client) + (project === undefined ? "" : " · " + (project || "No project")) : "No client"
    hint: total ? Format.duration(total) + (showsSmall && rest >= 60 ? "  ·  " + Format.duration(rest) + " not shown" : "") : ""

    Query {
        id: matched
        live: root.to === Session.today
        path: root.client ? Session.range("/api/clients/activities", root.from, root.to, project === undefined ? {
            client: root.client
        } : {
            client: root.client,
            project: root.project
        }) : ""
    }
    spacing: 0

    onRowsChanged: {
        const at = rows.findIndex(row => keyOf(row) === chosen)
        select(at >= 0 ? at : index)
    }

    function ruleText(row) {
        return row.scope ? Rules.reasonText({
            kind: row.scope,
            keyword: row.keyword
        }) : "“" + row.keyword + "”"
    }
    function isByHand(row) {
        return root.client !== "" && !row?.ruleId
    }
    function keyOf(row) {
        return row ? Rules.itemKey(row) : ""
    }
    function select(at) {
        index = Math.max(0, Math.min(rows.length - 1, at))
        chosen = keyOf(rows[index])
    }
    function step(count) {
        select(index + count)
        page.reveal(repeater.itemAt(index))
    }

    onClientChanged: {
        marks.clear()
        showsSmall = false
        select(0)
    }
    onProjectChanged: select(0)
    onFromChanged: marks.clear()
    onToChanged: marks.clear()
    Connections {
        target: Given
        function onReturned(item) {
            const at = root.rows.findIndex(row => root.keyOf(row) === Rules.itemKey(item))
            if (at >= 0)
                root.select(at)
        }
    }
    Connections {
        target: root.page
        function onVisibleChanged() {
            root.marks.clear()
        }
    }

    function show(name, part) {
        const isOpen = client === name && project === part
        project = part
        client = isOpen ? "" : name
    }

    property string period
    readonly property bool canEdit: period !== "" && client !== "" && client !== Session.internalClient

    actions: [
        AppButton {
            visible: Settings.billing && root.canEdit
            text: "Timesheet"
            hint: "Hours per day with descriptions, for a CSV, a PDF or an invoice"
            compact: true
            onClicked: Session.timesheetRequested(root.client, root.project, root.from, root.to, root.period, false)
        },
        AppButton {
            visible: root.showsSmall
            text: "Show less"
            variant: "quiet"
            compact: true
            onClicked: root.showsSmall = false
        },
        AppButton {
            visible: root.canEdit
            glyph: "pencil"
            variant: "quiet"
            hint: Settings.billing ? "Rates, hours per month, address" : "Name, hours per month, archive"
            compact: true
            onClicked: Session.profileRequested(root.client)
        },
        AppButton {
            visible: root.client !== ""
            glyph: "x"
            variant: "quiet"
            hint: "Close  Esc"
            compact: true
            onClicked: root.client = ""
        }
    ]

    Repeater {
        id: repeater
        model: Rows {
            keys: ["app", "bundleId", "domain", "detail", "folder", "threadId", "ruleId"]
            items: root.rows
        }
        ItemRow {
            required property var modelData
            required property int index
            item: modelData
            heading: Session.nameOf(modelData)
            subheading: Session.appName(modelData) + (modelData.ruleId ? "  ·  " + root.ruleText(modelData) + (modelData.project ? " → " + modelData.project : "") : Session.isBilled(modelData) ? "  ·  billed" : root.client ? "  ·  set by hand" : suggestion ? "  ·  " + suggestion : "")
            readonly property string suggestion: Rules.evidence(modelData)
            verb: root.isByHand(modelData) ? "Show" : root.client ? "Change" : Rules.suggested(modelData) && modelData.times?.length ? "Give to " + Rules.offerOf(modelData).client : "Assign"
            tint: Theme.muted
            assignable: true
            current: root.index === index
            marked: root.marks.has(modelData)
            onPicked: root.select(index)
            onMarkToggled: {
                root.select(index)
                root.marks.toggle(modelData)
            }
            onActivated: {
                root.select(index)
                root.isByHand(modelData) ? Session.entryOpened(modelData) : Rules.settle(modelData)
            }
        }
    }
    AppButton {
        visible: root.hidden.length > 0
        Layout.fillWidth: true
        variant: "quiet"
        readonly property var visits: root.hidden.every(item => item.seconds < root.shortest) ? [].concat(...root.hidden.map(item => item.times ?? [])) : []
        text: (visits.length ? Format.plural(visits.length, "short visit", "short visits") : Format.plural(root.hidden.length, "smaller item", "smaller items")) + "  ·  " + Format.duration(root.rest)
        onClicked: root.showsSmall = true
    }
    EmptyState {
        readonly property bool isComplete: !root.client && root.report?.totalSeconds > 0
        visible: (root.client ? matched.ready : !!root.report) && root.rows.length === 0 && root.hidden.length === 0
        glyph: isComplete && root.isSettled ? "circle-check" : ""
        title: !isComplete ? "Nothing recorded" : root.isSettled ? "All time has a client" : Api.writes ? "Saving…" : "Checking…"
    }
    Placeholder {
        query: root.client ? matched : null
    }
    MarkBar {
        Layout.topMargin: Theme.snug
        marks: root.marks
    }
    Label {
        visible: root.canAssign && text !== ""
        Layout.fillWidth: true
        Layout.topMargin: Theme.gap
        color: Theme.muted
        font.pixelSize: Theme.small
        text: !root.current || root.isByHand(root.current) ? "" : root.isDay ? "Give " + Format.duration(root.current.seconds) + " " + Session.dayName() + " to" : "Make a rule that gives “" + Session.nameOf(root.current) + "” to"
    }
    GiveBar {
        visible: root.canAssign
        Layout.topMargin: Theme.snug
        hint: root.scopeHint
        except: root.client
        item: root.current
        onGiven: client => Rules.assignClient(root.current, client)
        onChosen: Session.clientRequested(root.current)
        AppButton {
            visible: root.isDay
            compact: true
            variant: "quiet"
            keys: "A"
            text: "Always…"
            hint: "Makes a rule. Shows what it covers first"
            onClicked: Session.assignRequested(Object.assign({}, root.current, {
                once: false
            }))
        }
    }
    Item {
        Layout.fillHeight: true
    }
}

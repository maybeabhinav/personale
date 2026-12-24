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
    /** Nothing is chosen until the owner chooses a row. */
    property int index: -1
    property string chosen
    /** Breaks and actions without a time, after the items. */
    property var others: []
    readonly property string othersText: {
        const breaks = others.filter(entry => entry.away).length
        return [[breaks, "break", "breaks"], [others.length - breaks, "action without a time", "actions without a time"]].filter(part => part[0] > 0).map(part => Format.plural(...part)).join(", ")
    }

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
    readonly property var entries: client ? rows : [...rows, ...others]
    readonly property var selected: entries[index] ?? null
    readonly property var current: selected?.away || selected?.point ? null : selected
    readonly property Item currentRow: index >= 0 && index < repeater.count ? repeater.itemAt(index) : null
    /** A row was clicked, so its actions can appear below the pointer. */
    signal clicked
    /** Stands above the time of a client. */
    property alias summary: summaryColumn.data

    title: client ? Session.label(client) + (project === undefined ? "" : " · " + (project || "No project")) : isOneDay ? "Needs review" : "Unassigned"
    hint: [total ? Format.duration(total) + (isOneDay && !client ? " unassigned" : "") : "", total && showsSmall && rest >= 60 ? Format.duration(rest) + " not shown" : "", !client && others.length ? othersText : ""].filter(part => part).join("  ·  ")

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

    /** After an edit that removed the row, the next one is chosen. */
    onEntriesChanged: {
        const at = entries.findIndex(row => keyOf(row) === chosen)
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
        return !row ? "" : row.away || row.point ? row.from : Rules.itemKey(row)
    }
    function select(at) {
        index = Math.max(-1, Math.min(entries.length - 1, at))
        chosen = keyOf(entries[index])
    }
    function step(count) {
        select(Math.max(0, index + count))
        page.reveal(repeater.itemAt(index))
    }
    function pick(at) {
        select(at)
        clicked()
        Qt.callLater(() => page.reveal(repeater.itemAt(index)))
    }
    function leave() {
        select(-1)
    }
    /** First the row, then the client. */
    function back() {
        if (index >= 0)
            leave()
        else
            client = ""
    }

    onClientChanged: {
        marks.clear()
        showsSmall = false
        leave()
    }
    onProjectChanged: leave()
    onFromChanged: {
        marks.clear()
        leave()
    }
    onToChanged: marks.clear()
    Connections {
        target: Given
        function onReturned(item) {
            const at = root.entries.findIndex(row => root.keyOf(row) === Rules.itemKey(item))
            if (at >= 0)
                root.select(at)
        }
    }
    Connections {
        target: root.page
        function onVisibleChanged() {
            root.marks.clear()
        }
        function onDockHeightChanged() {
            root.page.reveal(root.currentRow)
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
            hint: "Close"
            hintKeys: "Esc"
            compact: true
            onClicked: root.client = ""
        }
    ]

    ColumnLayout {
        id: summaryColumn
        visible: root.client !== ""
        Layout.fillWidth: true
        Layout.bottomMargin: Theme.snug
        spacing: Theme.gap
    }
    Repeater {
        id: repeater
        model: Rows {
            keys: ["app", "bundleId", "domain", "detail", "folder", "threadId", "ruleId", "from"]
            items: root.entries
        }
        ItemRow {
            required property var modelData
            required property int index
            item: modelData
            readonly property bool isOther: !!modelData.away || !!modelData.point
            heading: modelData.away ? "Away " + Entries.timesOf(modelData) : Session.nameOf(modelData)
            subheading: modelData.away ? "Not in recorded time" : modelData.point ? "Activity at " + Format.timeOf(modelData.from) + ", time not measured" : Session.appName(modelData) + (modelData.ruleId ? "  ·  " + root.ruleText(modelData) + (modelData.project ? " → " + modelData.project : "") : Session.isBilled(modelData) ? "  ·  billed" : root.client ? "  ·  assigned by hand" : suggestion ? "  ·  " + suggestion : "")
            trailing: modelData.point ? "–" : Format.duration(modelData.seconds)
            glyph: modelData.away ? "timer" : ""
            readonly property string suggestion: isOther ? "" : Rules.evidence(modelData)
            verb: modelData.away ? "Check" : modelData.point ? "Add time" : root.isByHand(modelData) ? "Show" : root.client ? "Change" : Rules.suggested(modelData) && modelData.times?.length ? "Assign to " + Rules.offerOf(modelData).client : "Assign"
            tint: Theme.muted
            assignable: true
            current: root.index === index
            marked: root.marks.has(modelData)
            onPicked: visualFocus ? root.select(index) : root.pick(index)
            onMarkToggled: {
                root.select(index)
                root.marks.toggle(modelData)
            }
            onActivated: {
                root.select(index)
                root.page.bar.accept()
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
        visible: (root.client ? matched.ready : !!root.report) && root.entries.length === 0 && root.hidden.length === 0
        glyph: isComplete && root.isSettled ? "circle-check" : ""
        title: !isComplete ? "Nothing recorded" : root.isSettled ? "All time is assigned" : Api.writes ? "Saving…" : "Checking…"
    }
    Placeholder {
        query: root.client ? matched : null
    }
    Item {
        Layout.fillHeight: true
    }
}

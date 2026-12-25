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
    /** The day of the list. Its breaks, times without input and actions without a time come after the items. */
    property DayWork dayWork: null

    readonly property var known: client ? Format.adding(matched.data ?? [], total) : items
    /** The list of one day keeps its short visits behind a row, as the review does. */
    property bool isOneDay: false
    /** One or two items are shown. Only more of them go behind a row. */
    readonly property var parts: {
        const all = [...known]
        const large = all.filter(item => item.exact >= shortest)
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
    readonly property real total: !client ? report?.unmatchedSeconds ?? 0 : Format.total((report?.clients ?? []).filter(entry => entry.client === client && (project === undefined || (entry.project ?? "") === project)))
    readonly property real rest: Math.max(hidden.length ? 1 : 0, total - Format.total(rows))
    readonly property Marks marks: Marks {
        rows: root.rows
        keyOf: root.keyOf
        enabled: root.client === ""
    }
    readonly property var others: client || !dayWork ? [] : dayWork.others
    readonly property var entries: [...rows, ...others]
    readonly property var rowKeys: ["app", "bundleId", "domain", "detail", "folder", "threadId", "ruleId", "from", "untouched", "pauses"]
    readonly property var selected: entries[index] ?? null
    readonly property var current: isOther(selected) ? null : selected
    readonly property Item currentRow: index < 0 ? null : index < workRows.count ? workRows.itemAt(index) : otherRows.itemAt(index - rows.length)
    /** A row was clicked, so its actions can appear below the pointer. */
    signal clicked
    /** Stands above the time of a client. */
    property alias summary: summaryColumn.data

    title: client ? Session.label(client) + (project === undefined ? "" : " · " + (project || "No project")) : isOneDay ? "Needs review" : "Unassigned"
    hint: [total ? Format.duration(total) + (isOneDay && !client ? " unassigned" : "") : "", total && showsSmall && rest >= 60 ? Format.duration(rest) + " not shown" : "", client ? "" : dayWork?.othersText].filter(part => part).join("  ·  ")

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

    /** After an edit that removed the row, the next one is chosen. An action that gets its time is still the same row, also when its item comes a moment later. */
    onEntriesChanged: {
        const at = entries.findIndex(row => keyOf(row) === chosen || row.times?.some(time => "point" + time.from === chosen))
        if (at < 0 && /^point\d/.test(chosen) && !dayWork?.answered.includes(chosen))
            index = -1
        else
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
    function isOther(row) {
        return !!(row?.away || row?.point || row?.untouched || row?.pauses)
    }
    function keyOf(row) {
        return !row ? "" : isOther(row) ? dayWork?.keyOf(row) ?? "" : Rules.itemKey(row)
    }
    function select(at) {
        index = Math.max(-1, Math.min(entries.length - 1, at))
        chosen = keyOf(entries[index])
    }
    function step(count) {
        select(Math.max(0, index + count))
        page.reveal(currentRow)
    }
    function pick(at) {
        select(at)
        clicked()
        Qt.callLater(() => page.reveal(currentRow))
    }
    /** Opens the short visits if the item is one of them. */
    function showItem(item) {
        client = ""
        showsSmall = showsSmall || !rows.some(row => keyOf(row) === keyOf(item))
        pick(entries.findIndex(row => keyOf(row) === keyOf(item)))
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
        QuietButton {
            visible: root.showsSmall
            text: "Show less"
            onClicked: root.showsSmall = false
        },
        QuietButton {
            visible: root.canEdit
            glyph: "pencil"
            hint: Settings.billing ? "Rates, hours per month, address, number key" : "Name, hours per month, number key"
            onClicked: Session.profileRequested(root.client)
        },
        CloseButton {
            visible: root.client !== ""
            onClicked: root.client = ""
        }
    ]

    component WorkRow: ItemRow {
        id: item
        required property var modelData
        required property int index
        /** Among all rows of the list. */
        property int place
        readonly property bool isOther: root.isOther(modelData)
        readonly property string suggestion: isOther ? "" : Rules.evidence(modelData)
        item: modelData
        heading: isOther ? root.dayWork?.nameOf(modelData) ?? "" : Session.nameOf(modelData)
        subheading: modelData.away || modelData.pauses ? "Not in recorded time" : modelData.untouched ? "Counts for " + (Session.label(modelData.client) || "nobody yet") + "  ·  " + Session.nameOf(modelData) : modelData.point ? "Activity at " + Format.timeOf(modelData.from) + ", time not measured" : Session.appName(modelData) + (modelData.ruleId ? "  ·  " + root.ruleText(modelData) + (modelData.project ? " → " + modelData.project : "") : Session.isBilled(modelData) ? "  ·  billed" : root.client ? "  ·  assigned by hand" : suggestion ? "  ·  " + suggestion : "")
        trailing: modelData.point ? "–" : Format.duration(modelData.seconds)
        glyph: modelData.away || modelData.pauses ? "timer" : modelData.untouched ? "keyboard" : ""
        verb: modelData.away ? "Check" : modelData.untouched ? "I was there" : modelData.point ? "Add time" : modelData.pauses ? (Entries.pausesOfOne(modelData).length ? "Count" : "Show") : root.isByHand(modelData) ? "Show" : root.client ? "Change" : Rules.suggested(modelData) && modelData.times?.length ? "Assign to " + Rules.offerOf(modelData).client : "Assign"
        tint: Theme.muted
        assignable: true
        current: root.index === place
        marked: root.marks.has(modelData)
        onPicked: visualFocus ? root.select(place) : root.pick(place)
        onMarkToggled: {
            root.select(place)
            root.marks.toggle(modelData)
        }
        onActivated: {
            root.select(place)
            root.page.bar.accept()
        }
    }

    ColumnLayout {
        id: summaryColumn
        visible: root.client !== ""
        Layout.fillWidth: true
        Layout.bottomMargin: Theme.snug
        spacing: Theme.gap
    }
    Repeater {
        id: workRows
        model: Rows {
            keys: root.rowKeys
            items: root.rows
        }
        WorkRow {
            place: index
        }
    }
    AppButton {
        visible: root.hidden.length > 0
        Layout.fillWidth: true
        variant: "quiet"
        readonly property var visits: root.hidden.every(item => item.exact < root.shortest) ? [].concat(...root.hidden.map(item => item.times ?? [])) : []
        text: (visits.length ? Format.plural(visits.length, "short visit", "short visits") : Format.plural(root.hidden.length, "smaller item", "smaller items")) + "  ·  " + Format.duration(root.rest)
        onClicked: root.showsSmall = true
    }
    Repeater {
        id: otherRows
        model: Rows {
            keys: root.rowKeys
            items: root.others
        }
        WorkRow {
            id: other
            place: root.rows.length + index
            Line {
                visible: other.index === 0 && (root.rows.length > 0 || root.hidden.length > 0)
                x: Theme.snug
                width: parent.width - 2 * Theme.snug
            }
        }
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

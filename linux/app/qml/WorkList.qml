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
    property bool showsSmall: false
    property int index: 0
    property string chosen

    readonly property var known: client ? matched.data ?? [] : report?.unmatched ?? []
    readonly property var large: known.filter(item => item.seconds >= 60)
    readonly property var rows: showsSmall ? known : large.slice(0, limit)
    readonly property var hidden: showsSmall ? [] : [...large.slice(limit), ...known.filter(item => item.seconds < 60)]
    readonly property real total: !client ? report?.unmatchedSeconds ?? 0 : (report?.clients ?? []).filter(entry => entry.client === client && (project === undefined || (entry.project ?? "") === project)).reduce((sum, entry) => sum + entry.seconds, 0)
    readonly property real rest: Math.max(0, total - rows.reduce((sum, item) => sum + item.seconds, 0))
    readonly property Marks marks: Marks {
        rows: root.rows
        keyOf: root.keyOf
        enabled: root.client === ""
    }
    readonly property Item currentRow: repeater.count ? repeater.itemAt(index) : null
    readonly property var current: rows[Math.min(index, rows.length - 1)]

    title: client ? Session.label(client) + (project === undefined ? "" : " · " + (project || "No project")) : "Needs a client"
    hint: total ? Format.duration(total) + (showsSmall && rest >= 60 ? "  ·  " + Format.duration(rest) + " in smaller items not shown" : "") : ""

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
    spacing: 2

    onRowsChanged: {
        const at = rows.findIndex(row => keyOf(row) === chosen)
        select(at >= 0 ? at : index)
    }

    function isByHand(row) {
        return root.client !== "" && !row.ruleId
    }
    function keyOf(row) {
        return row ? [row.app, row.domain, row.detail].join("\n") : ""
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

    function show(name, part) {
        const isOpen = client === name && project === part
        project = part
        client = isOpen ? "" : name
    }

    property string period
    readonly property var billedPeriod: client ? Session.coveringPeriod(client, project, from, to) : undefined
    readonly property var billedParts: client && !billedPeriod ? Session.billedPeriods(client, project, from, to) : []
    readonly property bool canBill: period !== "" && client !== "" && client !== Session.internalClient

    actions: [
        AppButton {
            visible: root.canBill
            text: "Timesheet"
            hint: "Hours per day with descriptions, as CSV or PDF"
            implicitHeight: 24
            onClicked: Session.timesheetRequested(root.client, root.project, root.from, root.to, root.period)
        },
        AppButton {
            visible: root.billedParts.length > 0
            text: root.billedParts.length + " billed"
            glyph: "circle-check"
            hint: "Parts of this period are billed. Click to reopen one"
            implicitHeight: 24
            onClicked: Session.choiceRequested("Reopen which period?", root.billedParts.map(period => ({
                        label: period.client + (period.project ? " · " + period.project : ""),
                        detail: Format.shortDate(period.fromDate) + " – " + Format.shortDate(period.toDate) + "  ·  " + Format.duration(period.seconds),
                        glyph: "circle-check",
                        value: () => Session.reopen(period)
                    })))
        },
        AppButton {
            visible: root.canBill && root.billedParts.length === 0 && (!!root.billedPeriod || root.to < Session.today)
            text: root.billedPeriod ? "Reopen" : "Mark as billed"
            glyph: root.billedPeriod ? "circle-check" : ""
            hint: root.billedPeriod ? "Billed " + Format.shortDate(root.billedPeriod.fromDate) + " – " + Format.shortDate(root.billedPeriod.toDate) + ". Reopen to change it" : "Fixes these hours, so no rule changes them later"
            implicitHeight: 24
            onClicked: root.billedPeriod ? Session.reopen(root.billedPeriod) : Session.bill(root.client, root.project, root.from, root.to, root.period)
        },
        AppButton {
            visible: root.showsSmall
            text: "Show less"
            quiet: true
            implicitHeight: 24
            onClicked: root.showsSmall = false
        },
        AppButton {
            visible: root.canBill
            glyph: "pencil"
            quiet: true
            hint: "Rate, hours per month, address"
            implicitHeight: 24
            implicitWidth: 24
            onClicked: Session.profileRequested(root.client)
        },
        AppButton {
            visible: root.client !== ""
            glyph: "x"
            quiet: true
            hint: "Close  Esc"
            implicitHeight: 24
            implicitWidth: 24
            onClicked: root.client = ""
        }
    ]

    Repeater {
        id: repeater
        model: Rows {
            keys: ["app", "bundleId", "domain", "detail", "ruleId"]
            items: root.rows
        }
        ItemRow {
            required property var modelData
            required property int index
            item: modelData
            heading: Session.title(modelData) || Session.appName(modelData)
            subheading: Session.appName(modelData) + (modelData.keyword ? "  ·  “" + modelData.keyword + "”" + (modelData.project ? " → " + modelData.project : "") : modelData.billed ? "  ·  billed" : root.client ? "  ·  set by hand" : "")
            verb: root.isByHand(modelData) ? "Show" : root.client ? "Change" : "Assign"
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
                root.isByHand(modelData) ? Session.entryOpened(modelData) : Session.assignRequested(modelData)
            }
        }
    }
    AppButton {
        visible: root.hidden.length > 0
        Layout.fillWidth: true
        quiet: true
        text: Format.plural(root.hidden.length, "smaller item", "smaller items") + "  ·  " + Format.duration(root.rest)
        onClicked: root.showsSmall = true
    }
    EmptyState {
        visible: title !== "" && root.rows.length === 0 && root.hidden.length === 0
        title: root.client ? (matched.ready ? "Nothing recorded" : "") : !root.report ? "" : root.report.totalSeconds ? "All time has a client" : "Nothing recorded"
    }
    MarkBar {
        marks: root.marks
    }
    Flow {
        visible: root.rows.length > 0 && root.marks.items.length === 0 && !root.current?.billed
        Layout.fillWidth: true
        Layout.topMargin: 8
        spacing: 6
        Repeater {
            model: Session.quickClients.slice(0, root.width > 420 ? 6 : 3)
            AppButton {
                required property string modelData
                required property int index
                visible: modelData !== root.client
                implicitHeight: 26
                font.pixelSize: Theme.small
                text: (index + 1) + "  " + modelData
                hint: "Assign the selected row"
                onClicked: Session.assignClient(root.current, modelData)
            }
        }
        AppButton {
            visible: root.client !== Session.internalClient
            implicitHeight: 26
            font.pixelSize: Theme.small
            text: "0  " + Session.label(Session.internalClient)
            hint: "Assign the selected row"
            onClicked: Session.assignClient(root.current, Session.internalClient)
        }
        AppButton {
            implicitHeight: 26
            font.pixelSize: Theme.small
            text: "C  Other…"
            onClicked: Session.clientRequested(root.current)
        }
    }
}

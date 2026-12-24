import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Page {
    id: root
    maximumWidth: 1160
    property string month
    readonly property string from: month || Format.month(Session.today, -1)
    readonly property string to: Session.monthSpan(from).to
    readonly property string period: Session.monthSpan(from).period
    readonly property bool isOver: to < Session.today
    readonly property bool wide: width > 860
    readonly property var billing: billingQuery.data
    readonly property bool isBlank: !billingQuery.ready
    readonly property string problem: billingQuery.error || invoicesQuery.error
    readonly property var invoices: invoicesQuery.data ?? []
    readonly property var lines: {
        const clients = {}
        for (const row of billing?.rows ?? [])
            clients[row.client] = [...(clients[row.client] ?? []), row]
        return [].concat(...Object.entries(clients).map(([client, rows]) => {
            const isSplit = rows.some(row => row.project)
            return [lineOf(client, undefined, rows, isSplit, wholeOf(client, rows)), ...(isSplit ? rows.map(row => lineOf(client, row.project ?? "", [row], false)) : [])]
        }))
    }
    readonly property QtObject list: QtObject {
        property int index: 0
        readonly property var current: null
        readonly property var line: root.lines[Math.min(index, root.lines.length - 1)]
        readonly property string currentGroup: line ? "timesheet" : ""
        readonly property Item currentRow: rows.count ? rows.itemAt(Math.min(index, rows.count - 1)) : null
        function select(at) {
            index = Math.max(0, Math.min(root.lines.length - 1, at))
        }
        function step(count) {
            select(index + count)
            root.reveal(currentRow)
        }
        function openMenu() {
            if (line)
                root.choose(line)
        }
    }

    /** One client with all its projects, or one project. A client that is billed in parts has no amount of its own. */
    function lineOf(client, project, parts, isSplit, whole) {
        const isPart = project !== undefined
        const isBilled = parts.every(part => part.billed && (!isSplit || part.billed.project === null))
        const periods = [].concat(...parts.map(part => part.billed ? [part.billed] : part.billedParts))
        return {
            client: client,
            project: project,
            isPart: isPart,
            isSplit: isSplit,
            source: whole ? (whole.perProject && isSplit ? null : whole) : isSplit ? null : parts[0],
            seconds: whole?.seconds ?? parts.reduce((sum, part) => sum + part.seconds, 0),
            missing: whole?.missing ?? parts.reduce((sum, part) => sum + part.missing, 0),
            billed: isBilled ? parts[0].billed : null,
            invoice: isBilled ? parts[0].invoice : null,
            periods: periods.filter((period, at) => periods.findIndex(other => other.id === period.id) === at),
            followsClient: isPart && parts[0].billed?.project === null,
            allBilled: parts.every(part => part.billed)
        }
    }

    function wholeOf(client, rows) {
        const whole = billing.clients?.find(entry => entry.client === client)
        return whole ? Object.assign({}, whole, {
            rate: rows[0].rate
        }) : undefined
    }

    function stateOf(line) {
        if (line.followsClient)
            return ""
        if (line.invoice)
            return [line.invoice.number, stateWords[recordOf(line.invoice.id)?.state]].filter(text => text).join(" ")
        return line.billed ? "Billed" : line.allBilled ? "Billed by project" : line.periods.length ? "Partly billed" : "Open"
    }

    readonly property var stateWords: ({
            open: "not paid",
            overdue: "overdue",
            paid: "paid"
        })
    function recordOf(id) {
        return invoices.find(invoice => invoice.id === id)
    }

    function step(direction) {
        const next = Format.month(from, direction)
        if (direction > 0 && next > Session.today)
            return
        month = direction === 0 || next === Format.month(Session.today, -1) ? "" : next
    }
    function back() {
        Session.show("clients")
    }
    function openGroup() {
        openTimesheet(list.line, false)
    }
    function openTimesheet(line, asInvoice) {
        Session.timesheetRequested(line.client, line.project, from, to, period, asInvoice)
    }

    function dates(range) {
        const [first, last] = [range.from ?? range.fromDate, range.to ?? range.toDate].map(Format.shortDate)
        return first === last ? first : first + " – " + last
    }

    /** The ranges of this month that no billed period holds. */
    function openRanges(periods) {
        const found = []
        let at = from
        for (const period of [...periods].sort((a, b) => a.fromDate.localeCompare(b.fromDate))) {
            if (period.fromDate > at)
                found.push({
                    from: at,
                    to: Format.addDays(period.fromDate, -1)
                })
            if (period.toDate >= at)
                at = Format.addDays(period.toDate, 1)
        }
        return at <= to ? [...found,
            {
                from: at,
                to: to
            }
        ] : found
    }

    function choose(line) {
        const option = (label, glyph, value) => ({
                    label: label,
                    glyph: glyph,
                    value: value
                })
        const reopen = period => {
            const invoice = invoices.find(invoice => !invoice.canceled && invoice.billedId === period.id)
            const what = (period.project ? period.project + ", " : "") + dates(period)
            return invoice ? option("Invoice " + invoice.number + ", " + what, "circle-check", () => Billing.chooseForInvoice(invoice)) : option("Reopen " + what, "undo", () => Billing.reopen(Object.assign({
                    client: line.client
                }, period)))
        }
        const isExact = line.billed?.fromDate === from && line.billed?.toDate === to
        const create = option("Create invoice", "plus", () => openTimesheet(line, true))
        const isFree = line.periods.length === 0 && isOver
        const actions = isFree ? [create, option("Mark as billed", "circle-check", () => Billing.bill(line.client, line.project, from, to, period, line.source?.currency ?? Settings.currency))] : line.billed && !line.invoice && isExact && !line.followsClient ? [create] : []
        const ranges = line.isSplit || line.billed || line.periods.length === 0 ? [] : openRanges(line.periods)
        Session.choiceRequested(line.client + (line.isPart ? " · " + (line.project || "No project") : "") + ", " + period, [option("Timesheet", "calendar", () => openTimesheet(line, false)), ...actions, ...ranges.map(range => option("Timesheet " + dates(range), "calendar", () => Session.timesheetRequested(line.client, line.project, range.from, range.to, dates(range), false))), ...(line.invoice && recordOf(line.invoice.id) ? Billing.invoiceOptions(recordOf(line.invoice.id)) : line.periods.map(reopen)), option("Rates, terms and address", "pencil", () => Session.profileRequested(line.client))])
    }

    Query {
        id: billingQuery
        live: false
        path: Billing.billingPath(root.from, root.to)
    }
    Query {
        id: invoicesQuery
        live: false
        path: Billing.invoicesPath()
    }

    PageHeader {
        title: "Clients"
        detail: root.period + (root.isOver ? "" : ", so far")
        ViewSwitch {}
        ExportButton {
            visible: root.lines.length > 0
            from: root.from
            to: root.to
            period: root.period
        }
        DateNavigator {
            isNow: !root.isOver || root.from === Format.month(Session.today, 0)
            isHome: root.month === ""
            nowLabel: "Last month"
            onStepped: direction => root.step(direction)
        }
    }

    Card {
        Layout.fillWidth: true
        spacing: 0
        RowLayout {
            visible: (root.billing?.unassignedSeconds ?? 0) >= 60
            Layout.fillWidth: true
            Layout.bottomMargin: 12
            spacing: 12
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: Format.duration(root.billing?.unassignedSeconds ?? 0) + " of this month has no client yet"
                color: Theme.soft
            }
            AppButton {
                text: "Show it"
                hint: "Opens “Needs a client” of " + root.period
                implicitHeight: 28
                onClicked: Session.monthRequested(root.from)
            }
        }
        BillingLine {
            visible: root.wide && root.lines.length > 0
            wide: true
            heading: true
            Layout.fillWidth: true
            Layout.preferredHeight: 28
            name: "Client"
            recorded: "Recorded"
            hours: "Billable"
            rate: "Rate"
            amount: "Amount"
            missing: "No text"
            Label {
                Layout.leftMargin: 8
                text: "State"
                color: Theme.muted
                font.pixelSize: Theme.small
            }
        }
        Rectangle {
            visible: root.lines.length > 0
            Layout.fillWidth: true
            Layout.bottomMargin: 4
            implicitHeight: 1
            color: Theme.border
        }
        Repeater {
            id: rows
            model: Rows {
                keys: ["client", "project", "isPart"]
                items: root.lines
            }
            T.AbstractButton {
                id: row
                required property var modelData
                required property int index
                readonly property var source: modelData.source
                readonly property var record: modelData.invoice && modelData.billed.fromDate === root.from && modelData.billed.toDate === root.to && !modelData.followsClient ? modelData.invoice : null
                readonly property real rate: source?.rate ?? 0
                readonly property real amount: record?.net ?? source?.amount ?? 0
                readonly property bool isMixed: !record && !!source?.mixedCurrency
                readonly property string money: isMixed ? "Several currencies" : amount > 0 ? Format.money(amount, record?.currency ?? source.currency) : source ? "–" : ""
                readonly property string status: root.stateOf(modelData)
                readonly property string name: modelData.isPart ? modelData.project || "No project" : modelData.client
                Layout.fillWidth: true
                Layout.leftMargin: -8
                Layout.rightMargin: -8
                implicitHeight: root.wide ? (modelData.isPart ? 36 : 42) : 52
                leftPadding: 8
                rightPadding: 8
                focusPolicy: Qt.TabFocus
                Accessible.name: [name, Format.duration(modelData.seconds), money, status].filter(text => text).join(", ")
                onVisualFocusChanged: if (visualFocus)
                    root.list.select(index)
                onClicked: {
                    root.list.select(index)
                    root.openTimesheet(modelData, false)
                }
                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                }
                background: Rectangle {
                    radius: Theme.controlRadius
                    color: root.list.index === row.index ? Theme.raised : row.hovered ? Theme.fade(Theme.raised, 0.6) : "transparent"
                    FocusRing {
                        control: row
                    }
                }
                contentItem: BillingLine {
                    wide: root.wide
                    name: row.name
                    indent: row.modelData.isPart ? 16 : 0
                    ink: row.modelData.isPart ? Theme.soft : Theme.text
                    swatch: row.modelData.isPart ? "transparent" : Session.clientColor(row.modelData.client)
                    recorded: Format.duration(row.modelData.seconds)
                    hours: row.source ? Format.decimal(row.source.hours) : ""
                    rate: !row.source || row.isMixed ? "" : row.source.uniformRate === false ? "Mixed" : row.rate > 0 ? Format.money(row.rate, row.source.currency) : "No rate"
                    amount: row.money
                    missing: row.modelData.allBilled ? "" : row.modelData.missing || ""
                    detail: [recorded, hours ? hours + " h" : "", missing ? missing + " no text" : ""].filter(text => text).join("  ·  ")
                    T.AbstractButton {
                        id: mark
                        visible: row.status !== ""
                        Layout.fillWidth: root.wide
                        implicitHeight: root.wide ? 28 : 22
                        implicitWidth: markRow.implicitWidth
                        focusPolicy: Qt.TabFocus
                        Accessible.name: row.name + ", " + row.status + ", actions"
                        onClicked: {
                            root.list.select(row.index)
                            root.choose(row.modelData)
                        }
                        HoverHandler {
                            cursorShape: Qt.PointingHandCursor
                        }
                        background: Rectangle {
                            radius: Theme.controlRadius
                            color: mark.hovered ? Theme.hover : "transparent"
                            FocusRing {
                                control: mark
                            }
                        }
                        Hint {
                            readonly property var invoice: row.record
                            visible: mark.hovered && !!invoice?.tax
                            text: invoice ? Format.money(invoice.net, invoice.currency) + "  +  " + Format.money(invoice.tax, invoice.currency) + " tax  =  " + Format.money(invoice.gross, invoice.currency) : ""
                        }
                        contentItem: RowLayout {
                            id: markRow
                            readonly property bool isPaid: row.status.endsWith(" paid")
                            readonly property bool isLate: row.status.endsWith(" overdue")
                            spacing: 7
                            Icon {
                                visible: !!row.modelData.billed || row.modelData.allBilled
                                Layout.leftMargin: 8
                                name: "circle-check"
                                size: 13
                                color: markRow.isPaid ? Theme.success : Theme.muted
                            }
                            Rectangle {
                                visible: !row.modelData.billed && !row.modelData.allBilled
                                Layout.leftMargin: 8
                                Layout.rightMargin: 2
                                implicitWidth: 11
                                implicitHeight: 11
                                radius: 6
                                color: "transparent"
                                border.width: 1.5
                                border.color: row.status === "Open" ? Theme.strongBorder : Theme.primaryText
                            }
                            Label {
                                Layout.fillWidth: true
                                text: row.status
                                color: markRow.isLate ? Theme.destructive : Theme.soft
                                font.pixelSize: root.wide ? Theme.body : Theme.small
                            }
                            Icon {
                                Layout.rightMargin: 6
                                name: "chevron-down"
                                size: 13
                            }
                        }
                    }
                }
            }
        }
        Rectangle {
            visible: root.lines.length > 0
            Layout.fillWidth: true
            Layout.topMargin: 4
            Layout.bottomMargin: 8
            implicitHeight: 1
            color: Theme.border
        }
        Repeater {
            model: root.billing?.totals ?? []
            ColumnLayout {
                id: total
                required property var modelData
                required property int index
                readonly property var money: value => Format.money(value, modelData.currency)
                Layout.fillWidth: true
                Layout.topMargin: index ? 14 : 0
                spacing: 4
                BillingLine {
                    Layout.fillWidth: true
                    wide: root.wide
                    strong: true
                    name: root.billing.totals.length > 1 ? "Total " + total.modelData.currency : "Total"
                    recorded: root.billing.rows.some(row => row.mixedCurrency) ? "" : Format.duration(root.billing.rows.filter(row => row.currency === total.modelData.currency).reduce((sum, row) => sum + row.seconds, 0))
                    hours: Format.decimal(total.modelData.hours)
                    amount: total.modelData.amount > 0 ? total.money(total.modelData.amount) : "–"
                    detail: [recorded, hours + " h"].filter(text => text).join("  ·  ")
                }
                Repeater {
                    model: total.modelData.amount > 0 ? [["Billed", total.modelData.billedAmount], ["Open", total.modelData.openAmount]] : []
                    BillingLine {
                        required property var modelData
                        Layout.fillWidth: true
                        wide: root.wide
                        name: modelData[0]
                        ink: Theme.muted
                        amount: total.money(modelData[1])
                    }
                }
            }
        }
        EmptyState {
            visible: root.lines.length === 0
            title: "No client time in " + root.period
        }
    }

    InvoicesCard {
        Layout.fillWidth: true
        invoices: root.invoices
    }
}

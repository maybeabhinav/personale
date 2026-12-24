import QtQuick
import QtQuick.Layouts

Dialog {
    id: root
    property string client
    property var project
    property string from
    property string to
    property string period
    property bool wantsInvoice: false
    property bool creating: false
    property var made: null
    property string madePage
    property string saved
    property string problem
    /** The texts that are on their way, and those the server refused with its reason. */
    property var edited: ({})
    property int visit: 0
    property var statement: null
    property int asked: 0
    property int priced: 0
    /** The lines that had no text when the switch was turned on. They stay, so the line above can be repeated. */
    property var emptyOnly: null
    readonly property bool narrow: width < 620
    readonly property string currency: statement?.currency ?? Settings.currency
    readonly property bool isMixed: Settings.billing && rows.some(row => row.currency !== currency)
    readonly property bool hasMoney: isMixed || Settings.billing && (statement?.net ?? 0) > 0
    readonly property InvoiceForm form: formLoader.item as InvoiceForm

    readonly property var invoices: invoicesQuery.data ?? []
    readonly property var billed: statement?.billedId ? Session.billed.find(period => period.id === statement.billedId) : undefined
    readonly property var invoice: billed ? invoices.find(invoice => !invoice.canceled && invoice.billedId === billed.id) : undefined
    readonly property var periods: Billing.billedPeriods(client, project, from, to)
    readonly property bool isExact: billed?.fromDate === from && billed?.toDate === to && (billed?.project ?? undefined) === project
    readonly property bool isOver: to < Session.today
    readonly property bool canBill: Settings.billing && !!statement && !statement.billedId && isOver && rows.length > 0 && periods.length === 0
    readonly property bool canInvoice: canBill || Settings.billing && rows.length > 0 && !!billed && isExact && !invoice
    readonly property bool invoicing: wantsInvoice && (canInvoice || !!made)
    readonly property var items: form && invoicing && !made ? form.items : []

    readonly property var rows: (statement?.lines ?? []).map(line => {
        const draft = edited[keyOf(line)]
        const typed = (draft && !draft.problem ? draft.text : line.note) ?? ""
        const written = line.descriptions.join(", ")
        const shown = typed || (line.raw ? "" : written)
        return {
            date: line.date,
            project: line.project ?? "",
            typed: shown,
            wanted: draft?.problem ? draft.text : shown,
            problem: draft?.problem ?? "",
            text: Billing.printed(line, typed),
            titles: written,
            note: line.note ?? "",
            raw: line.raw,
            isMissing: line.raw && !typed,
            isFixed: !!statement.billedId || periods.some(period => (period.project ?? line.project ?? "") === (line.project ?? "") && period.fromDate <= line.date && period.toDate >= line.date),
            hours: line.hours,
            rate: line.rate,
            amount: line.amount,
            currency: line.currency ?? statement.currency
        }
    })
    readonly property var refused: rows.filter(row => row.problem)
    readonly property var problems: [...(problem ? [problem] : []), ...(refused.length ? ["The text of " + refused.map(row => Format.shortDate(row.date)).join(", ") + " is not saved, so nothing is exported. Press Enter in the line to try again, or use the saved text."] : [])]
    readonly property int missing: rows.filter(row => row.isMissing && !row.isFixed).length
    readonly property int printedTitles: Settings.windowTitles && !made && (!invoicing || statement?.layout === "day") ? rows.filter(row => row.isMissing && row.titles).length : 0
    readonly property var warnings: [...(invoicing && !made ? form?.problems ?? [] : []), ...(invoicing && !made && statement && !hasMoney ? [statement.net < 0 ? "The discount is larger than the rest of the invoice." : "An invoice needs a rate or an extra line."] : []), ...(printedTitles ? [Format.plural(printedTitles, "line shows", "lines show") + " window titles. They can show private names."] : [])]
    readonly property string note: saved ? "Saved in Documents as " + saved.split("/").pop() : invoicing || !statement || rows.length === 0 ? "" : !Settings.billing ? (rows.some(row => row.isFixed) ? Session.billedText : "") : invoice ? "Invoice " + invoice.number + ", " + Format.money(invoice.gross, invoice.currency) + ", holds this time. Its text is fixed." : billed ? "This time is billed" + (isExact ? "" : " with " + Format.shortDate(billed.fromDate) + " – " + Format.shortDate(billed.toDate)) + ". Its text is fixed." : !isOver ? "You can make an invoice when this period is over." : !canBill ? "A part of this time is billed already, so it cannot enter an invoice." : ""

    width: Math.min(840, parent.width - 32)
    primary: invoicing ? null : canInvoice ? next : Settings.billing ? savePdf : saveCsv

    onInvoicingChanged: cancel()
    onItemsChanged: {
        cancel()
        if (!made)
            price()
    }
    onClosed: leave()

    function keyOf(line) {
        return line.date + (line.project ?? "")
    }

    /** An answer that is still on its way belongs to the visit that asked for it. */
    function leave() {
        visit++
        creating = false
        cancel()
    }

    function show(name, part, start, end, label, asInvoice) {
        leave()
        client = name
        project = part
        from = start
        to = end
        period = label
        wantsInvoice = false
        made = null
        saved = ""
        problem = ""
        edited = {}
        emptyOnly = null
        statement = null
        form?.clear()
        open()
        contentItem.forceActiveFocus()
        if (asInvoice)
            startInvoice()
    }

    function startInvoice() {
        if (!form || refused.length)
            return
        wantsInvoice = true
        saved = ""
        Qt.callLater(() => form.start())
    }

    /** Asks for the statement on screen. Only a statement with items needs a body. */
    function ask(isWanted, done) {
        const current = visit
        const body = items.length ? Object.assign({}, sheet.request, {
            items: items
        }) : undefined
        Api.ask(body ? "POST" : "GET", body ? "/api/clients/statement" : sheet.path, body, (ok, answer) => {
            if (current !== visit || !isWanted())
                return
            problem = ok ? "" : answer?.message ?? "The server did not answer. Nothing was saved."
            if (!ok)
                return
            takeStatement(answer)
            done?.()
        }, true)
    }

    function price() {
        const request = ++priced
        if (items.length)
            ask(() => request === priced)
        else if (sheet.ready)
            takeStatement(sheet.data)
    }

    /** Runs an action with the statement that the server answers after the last write. Any change before that answer cancels it. */
    function whenReady(action) {
        const request = ++asked
        Billing.whenSaved(() => {
            if (request === asked && refused.length === 0)
                ask(() => request === asked, action)
        })
    }

    function cancel() {
        asked++
    }

    /** A text that is still on its way or was refused stays on screen. */
    function takeStatement(answer) {
        statement = answer
        if (Api.writes === 0)
            keepDrafts(key => edited[key].problem)
    }

    function keepDrafts(isKept) {
        const kept = {}
        for (const key of Object.keys(edited).filter(isKept))
            kept[key] = edited[key]
        edited = kept
    }

    function table(isFile) {
        const amount = (value, unit) => isMixed ? [value, unit] : hasMoney ? [value] : []
        return Format.table([["Date", "Project", "Description", "Hours", ...amount(isMixed ? "Amount" : "Amount " + currency, "Currency")], ...rows.map(row => [row.date, row.project, row.text, row.hours.toFixed(2), ...amount(row.amount.toFixed(2), row.currency)]), ...(Settings.billing ? statement.items : []).map(item => ["", "", item.text, "", ...amount(item.amount.toFixed(2), currency)]), ["Total", "", "", statement.hours.toFixed(2), ...amount(isMixed ? "" : statement.net.toFixed(2), "Several currencies")]], isFile)
    }

    /** The invoice prints the lines of the server for its layout. In the layout per day they match the lines of the timesheet. */
    function printedLines() {
        if (statement.layout === "day")
            return statement.invoiceLines.map((line, at) => Object.assign({}, rows[at], {
                    hours: line.hours,
                    rate: line.rate,
                    amount: line.amount
                }))
        return statement.invoiceLines.map(line => Object.assign({}, line, {
                text: statement.layout === "line" ? (project || "Work") + ", " + period : line.text ?? "Work"
            }))
    }

    function page(number) {
        return Paper.page({
            number: number,
            issuedOn: form.issuedOn,
            dueOn: form.dueOn,
            business: form.business,
            client: client,
            project: project,
            address: Billing.profileOf(client).address,
            period: period,
            note: statement.invoiceNote,
            currency: currency,
            isMixed: isMixed,
            hasMoney: hasMoney,
            statement: statement,
            lines: number ? printedLines() : rows
        })
    }

    function draft(row, text, problem) {
        cancel()
        edited = Object.assign({}, edited, {
            [keyOf(row)]: {
                text: text,
                problem: problem
            }
        })
    }

    function write(row, wanted) {
        const current = visit
        draft(row, wanted, "")
        Billing.describeDay(client, row, wanted, (ok, message) => {
            if (!ok && current === visit && edited[keyOf(row)]?.text === wanted)
                draft(row, wanted, message)
        })
    }

    function useSaved(row) {
        cancel()
        keepDrafts(key => key !== keyOf(row))
    }

    function save(kind) {
        const name = client + " " + from + " to " + to
        saved = kind === "pdf" ? Desktop.savePdf(name + ".pdf", page("")) : Desktop.saveText(name + ".csv", table(true))
    }

    function createInvoice() {
        if (creating || !canInvoice || !hasMoney || form.isWrong)
            return
        const [current, number] = [visit, form.number]
        creating = true
        madePage = page(number)
        Billing.createInvoice({
            number: number,
            bill: Billing.billOf(client, project, from, to, statement.rounding, currency, form.rate),
            issuedOn: form.issuedOn,
            dueOn: form.dueOn,
            net: statement.net,
            tax: statement.tax,
            taxPercent: statement.taxPercent,
            currency: currency,
            layout: statement.layout,
            items: items,
            page: madePage
        }, (ok, message, invoice) => {
            const isHere = current === visit
            if (isHere) {
                creating = false
                problem = ok ? "" : message
                made = ok ? invoice : null
            } else if (!ok)
                Api.failed("Invoice " + number + " is not saved. " + message)
            if (ok)
                Billing.saveInvoicePage(invoice, path => {
                    if (current === visit)
                        saved = path
                })
        })
    }

    Connections {
        target: Session
        function onClientRenamed(from, to) {
            if (root.client === from)
                root.client = to
        }
    }
    Connections {
        target: root.form
        function onNumberChanged() {
            root.cancel()
        }
        function onIssuedOnChanged() {
            root.cancel()
        }
        function onDueOnChanged() {
            root.cancel()
        }
        function onBusinessChanged() {
            root.cancel()
        }
    }
    Query {
        id: invoicesQuery
        snapshot: false
        live: false
        path: root.visible && Settings.billing ? Billing.invoicesPath() : ""
    }
    Query {
        id: sheet
        readonly property var request: Billing.statementOf(root.client, root.project, root.from, root.to, root.form?.terms ?? {})
        snapshot: false
        live: false
        path: root.visible ? Billing.pathOf(request) : ""
        onPathChanged: root.cancel()
        onDataChanged: if (ready)
            root.price()
    }
    Shortcut {
        sequence: "Down"
        enabled: root.opened && !root.invoicing && lines.count > 0 && !root.isTyping
        onActivated: lines.writeEmpty(0)
    }

    RowLayout {
        id: head
        Layout.fillWidth: true
        spacing: 10
        Label {
            text: root.invoicing ? "Invoice" : Settings.billing ? "Timesheet" : "Hours"
            font.pixelSize: Theme.heading
            font.weight: Font.DemiBold
        }
        Label {
            Layout.fillWidth: true
            text: root.client + (root.project === undefined ? "" : " · " + (root.project || "No project")) + ", " + root.period
            color: Theme.muted
        }
        AppButton {
            glyph: "x"
            quiet: true
            hint: "Close  Esc"
            compact: true
            onClicked: root.close()
        }
    }

    GridLayout {
        id: options
        visible: Settings.billing && !root.invoicing
        Layout.fillWidth: true
        columns: root.narrow ? 1 : 2
        columnSpacing: 12
        rowSpacing: 6
        Label {
            Layout.fillWidth: true
            text: "Round each line up to"
            color: Theme.soft
        }
        Segmented {
            options: [0, 6, 15, 30].map(minutes => ({
                        label: minutes ? minutes + " min" : "Exact",
                        value: String(minutes)
                    }))
            value: String(root.statement?.rounding ?? Settings.rounding)
            enabled: !root.statement?.billedId
            opacity: enabled ? 1 : 0.5
            onPicked: value => Settings.rounding = Number(value)
        }
    }
    RowLayout {
        id: titlesRow
        visible: !root.invoicing && (root.missing > 0 || Settings.windowTitles && root.printedTitles > 0)
        Layout.fillWidth: true
        spacing: 12
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: "Use window titles where nothing is written. They can show private names."
            color: Theme.soft
        }
        Toggle {
            checked: Settings.windowTitles
            Accessible.name: "Use window titles"
            onToggled: Settings.windowTitles = checked
        }
    }
    RowLayout {
        id: emptyRow
        visible: !root.invoicing && (root.missing > 0 || root.emptyOnly !== null)
        Layout.fillWidth: true
        spacing: 12
        Label {
            text: root.missing ? Format.plural(root.missing, "line has", "lines have") + " no text" : "Every line has a text"
        }
        Label {
            Layout.fillWidth: true
            text: root.narrow || root.missing === 0 ? "" : "↓ starts, Enter goes to the next, Ctrl+D repeats the line above"
            color: Theme.muted
            font.pixelSize: Theme.small
        }
        Label {
            text: root.narrow ? "Only these" : "Only lines without text"
            color: Theme.soft
        }
        Toggle {
            checked: root.emptyOnly !== null
            Accessible.name: "Only lines without text"
            onToggled: root.emptyOnly = checked ? root.rows.filter(row => row.isMissing).map(root.keyOf) : null
        }
    }
    TimesheetLines {
        id: lines
        readonly property real rest: head.implicitHeight + [options, titlesRow, emptyRow].filter(row => row.visible).reduce((sum, row) => sum + row.implicitHeight + 14, 0) + closing.implicitHeight + 96
        visible: !root.invoicing
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(contentHeight, Math.max(108, root.parent.height - rest))
        lines: root.emptyOnly ? root.rows.filter(row => root.emptyOnly.includes(root.keyOf(row))) : root.rows
        narrow: root.narrow
        showsProject: root.project === undefined && root.rows.some(row => row.project)
        showsMoney: root.hasMoney
        isOneMonth: root.from.slice(0, 7) === root.to.slice(0, 7)
        onWritten: (line, text) => root.write(line, text)
        onDropped: line => root.useSaved(line)
        onFinished: root.contentItem.forceActiveFocus()
    }
    EmptyState {
        visible: root.rows.length === 0
        title: sheet.error || root.problem || (root.statement ? "No time in this period" : "Loading…")
    }

    Loader {
        id: formLoader
        active: Settings.billing
        visible: root.invoicing && !root.made
        enabled: !root.creating
        opacity: enabled ? 1 : 0.5
        Layout.fillWidth: true
        sourceComponent: InvoiceForm {
            client: root.client
            currency: root.currency
            statement: root.statement
            numbers: [...root.invoices].sort((a, b) => b.id - a.id).map(invoice => invoice.number)
            narrow: root.narrow
        }
        onLoaded: root.form.clear()
    }
    Loader {
        active: root.invoicing
        visible: active
        Layout.fillWidth: true
        sourceComponent: ColumnLayout {
            spacing: 8
            RowLayout {
                spacing: 8
                SectionTitle {
                    text: root.made ? "Saved" : "Draft"
                }
                Label {
                    Layout.fillWidth: true
                    text: root.made ? "Invoice " + root.made.number : "Not an invoice until you create it"
                    color: Theme.muted
                    font.pixelSize: Theme.small
                }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: preview.implicitHeight * preview.scale + 56
                radius: Theme.controlRadius
                color: "#fafafa"
                Text {
                    id: preview
                    readonly property real space: parent.width - 56
                    x: 28
                    y: 28
                    width: Math.max(360, Math.min(Paper.width, space))
                    scale: space / width
                    transformOrigin: Item.TopLeft
                    textFormat: Text.RichText
                    wrapMode: Text.WordWrap
                    color: "#101014"
                    text: root.made ? root.madePage : root.form && root.invoicing && root.statement ? root.page(root.form.number) : ""
                }
            }
        }
    }

    buttons: ColumnLayout {
        id: closing
        Layout.fillWidth: true
        spacing: 10
        Repeater {
            model: [...root.problems, ...root.warnings]
            Label {
                required property string modelData
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: modelData
                color: root.problems.includes(modelData) ? Theme.destructive : Theme.warning
                font.pixelSize: Theme.small
            }
        }
        RowLayout {
            visible: root.note !== ""
            Layout.fillWidth: true
            spacing: 8
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: root.note
                color: Theme.muted
                font.pixelSize: Theme.small
            }
            AppButton {
                visible: root.saved !== ""
                text: "Open"
                compact: true
                onClicked: Desktop.openUrl("file://" + root.saved)
            }
            AppButton {
                visible: root.saved === "" && !root.invoicing && !!root.billed && !root.invoice && Settings.billing
                text: "Reopen"
                hint: "Makes this time open again, so you can change it"
                compact: true
                onClicked: Billing.reopen(root.billed)
            }
        }
        GridLayout {
            visible: Settings.billing && root.rows.length > 0
            Layout.fillWidth: true
            columns: root.narrow ? 1 : 2
            rowSpacing: 2
            Label {
                Layout.fillWidth: true
                text: !root.statement ? "" : (root.statement.rounding ? Format.duration(root.statement.seconds) + " recorded  ·  " : "") + Format.decimal(root.statement.hours) + " h" + (root.statement.rounding ? " billable" : "")
                color: Theme.soft
            }
            Label {
                visible: root.hasMoney
                Layout.fillWidth: root.narrow
                text: !root.statement || !root.hasMoney ? "" : root.isMixed ? "Several currencies" : Format.money(root.statement.net, root.currency) + (root.statement.taxPercent ? "  +  " + Format.money(root.statement.tax, root.currency) + " tax  =  " + Format.money(root.statement.gross, root.currency) : "")
                font.weight: Font.DemiBold
                font.features: Theme.figures
            }
        }
        RowLayout {
            visible: !root.invoicing
            Layout.fillWidth: true
            spacing: 8
            Label {
                visible: !Settings.billing
                Layout.fillWidth: true
                text: root.statement && root.rows.length ? Format.decimal(root.statement.hours) + " hours" : ""
                font.weight: Font.DemiBold
            }
            AppButton {
                text: "Copy"
                quiet: true
                enabled: root.rows.length > 0
                onClicked: root.whenReady(() => {
                    Desktop.copy(root.table(false))
                    Session.toast("Copied the timesheet of " + root.client, undefined)
                })
            }
            AppButton {
                id: saveCsv
                text: "Save CSV"
                primary: !Settings.billing
                enabled: root.rows.length > 0
                onClicked: root.whenReady(() => root.save("csv"))
            }
            AppButton {
                id: savePdf
                visible: Settings.billing
                text: "Save PDF"
                hint: "The timesheet without an invoice number"
                primary: !root.canInvoice
                enabled: root.rows.length > 0
                onClicked: root.whenReady(() => root.save("pdf"))
            }
            Item {
                visible: Settings.billing
                Layout.fillWidth: true
            }
            AppButton {
                id: next
                visible: root.canInvoice
                text: "Invoice…"
                hint: "Number, rate, tax and a preview  Enter"
                primary: true
                onClicked: root.startInvoice()
            }
        }
        RowLayout {
            visible: root.invoicing
            Layout.fillWidth: true
            spacing: 8
            AppButton {
                visible: !root.made
                text: "Back"
                glyph: "chevron-left"
                quiet: true
                onClicked: root.wantsInvoice = false
            }
            Item {
                Layout.fillWidth: true
            }
            AppButton {
                visible: !root.made && root.canBill
                text: "Mark as billed"
                hint: "For an invoice you write elsewhere. Fixes the hours, the rate and the rounding"
                enabled: Api.online && !root.form?.isRateWrong && !root.creating
                onClicked: root.whenReady(() => {
                    if (root.canBill)
                        Billing.bill(root.client, root.project, root.from, root.to, root.period, root.currency, form.rate)
                })
            }
            AppButton {
                visible: !root.made
                text: root.creating ? "Saving…" : "Create invoice"
                hint: root.form?.business ? "Keeps the invoice, fixes its hours and saves the PDF" : "Write your business first"
                primary: true
                enabled: Api.online && !root.creating && invoicesQuery.ready && root.hasMoney && !root.form?.isWrong
                onClicked: root.whenReady(root.createInvoice)
            }
            AppButton {
                visible: !!root.made
                text: "Done"
                primary: true
                onClicked: root.close()
            }
        }
    }
}

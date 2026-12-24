import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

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
    property string saved
    property string problem
    property var edited: ({})
    property var statement: null
    property int asked: 0
    readonly property bool narrow: width < 620
    readonly property var profile: Session.profileOf(client)
    readonly property string currency: statement?.currency ?? Settings.currency
    readonly property bool isMixed: rows.some(row => row.currency !== currency)
    readonly property bool hasMoney: isMixed || (statement?.net ?? 0) > 0

    readonly property var typedRate: Format.number(rateField.text)
    readonly property var typedTax: Format.number(taxField.text)
    readonly property bool isRateWrong: isNaN(typedRate ?? 0) || typedRate < 0
    readonly property bool isTaxWrong: isNaN(typedTax ?? 0) || typedTax < 0 || typedTax >= 100
    readonly property var otherRate: isRateWrong || typedRate === null || typedRate === ownRate ? undefined : typedRate
    readonly property var ownRate: {
        const rates = profile.projectRates ?? {}
        return project ? rates[project] ?? profile.rate : project === "" || Object.keys(rates).length === 0 ? profile.rate : undefined
    }

    readonly property var invoices: invoicesQuery.data ?? []
    readonly property string nextNumber: {
        const last = [...invoices].sort((a, b) => b.id - a.id)[0]?.number ?? Session.today.slice(0, 4) + "-0";
        return last.replace(/(\d+)(?!.*\d)/, digits => String(Number(digits) + 1).padStart(digits.length, "0"))
    }
    readonly property string number: made?.number ?? (numberField.text.trim() || nextNumber)
    readonly property string issuedOn: issuedField.text.trim() ? Format.readDate(issuedField.text.trim()) : Session.today
    readonly property string dueOn: dueField.text.trim() ? Format.readDate(dueField.text.trim()) : issuedOn ? Format.addDays(issuedOn, Settings.dueDays) : ""
    readonly property bool areDatesWrong: !issuedOn || !dueOn || dueOn < issuedOn

    readonly property var billed: statement?.billedId ? Session.billed.find(period => period.id === statement.billedId) : undefined
    readonly property var invoice: billed ? invoices.find(invoice => !invoice.canceled && invoice.billedId === billed.id) : undefined
    readonly property bool isExact: billed?.fromDate === from && billed?.toDate === to && (billed?.project ?? undefined) === project
    readonly property bool isOver: to < Session.today
    readonly property bool canBill: !!statement && !statement.billedId && isOver && rows.length > 0 && Session.billedPeriods(client, project, from, to).length === 0
    readonly property bool canInvoice: canBill || rows.length > 0 && !!billed && isExact && !invoice
    readonly property bool invoicing: wantsInvoice && (canInvoice || !!made)
    readonly property int printedTitles: Settings.windowTitles && !statement?.billedId ? statement?.missing ?? 0 : 0

    readonly property var rows: (statement?.lines ?? []).map(line => ({
                date: line.date,
                project: line.project ?? "",
                text: (edited[line.date + (line.project ?? "")] ?? line.note) || (line.raw && !Settings.windowTitles ? line.project ?? "Work" : line.descriptions.join(", ")),
                titles: line.descriptions.join(", "),
                note: line.note ?? "",
                hours: line.hours,
                rate: line.rate,
                amount: line.amount,
                currency: line.currency ?? statement.currency
            }))
    readonly property var warnings: [...(isRateWrong && invoicing ? ["The rate is not a number"] : []), ...(isTaxWrong && invoicing ? ["The tax is a number from 0 to 99"] : []), ...(areDatesWrong && invoicing ? ["Enter dates like 2026-11-30. The due date is not before the invoice date."] : []), ...(invoicing && !made && statement && !hasMoney ? ["An invoice needs a rate."] : []), ...(invoicing && !Settings.business ? ["This invoice has no sender. Add your business in Settings first."] : []), ...(printedTitles ? ["Window titles are printed on " + Format.plural(printedTitles, "line", "lines") + ". They can show private names."] : [])]
    readonly property string note: saved ? "Saved in Documents as " + saved.split("/").pop() : invoicing || !statement || rows.length === 0 ? "" : invoice ? "Invoice " + invoice.number + " holds this time. Its text is fixed." : billed ? "This time is billed" + (isExact ? "" : " with " + Format.shortDate(billed.fromDate) + " – " + Format.shortDate(billed.toDate)) + ". Its text is fixed." : !isOver ? "You can make an invoice when this period is over." : !canBill ? "A part of this time is billed already, so it cannot enter an invoice." : statement.missing && !printedTitles ? Format.plural(statement.missing, "line has", "lines have") + " no description yet. Click a line to write one." : ""

    width: Math.min(840, parent.width - 32)
    primary: invoicing ? null : canInvoice ? next : savePdf

    onInvoicingChanged: cancel()
    onNumberChanged: cancel()
    onIssuedOnChanged: cancel()
    onDueOnChanged: cancel()
    onClosed: cancel()

    function show(name, part, start, end, label, asInvoice) {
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
        statement = null
        cancel()
        for (const field of [numberField, issuedField, dueField, rateField, taxField])
            field.text = ""
        open()
        if (asInvoice)
            startInvoice()
    }

    function startInvoice() {
        wantsInvoice = true
        saved = ""
        Qt.callLater(() => numberField.forceActiveFocus())
    }

    /** Runs an action with the statement that the server answers after the last write. Any change before that answer cancels it. */
    function whenReady(action) {
        const request = ++asked
        Session.whenSaved(() => {
            if (request === asked)
                Api.ask("GET", sheet.path, undefined, (ok, answer) => {
                    if (!ok || request !== asked)
                        return
                    takeStatement(answer)
                    action()
                })
        })
    }

    function cancel() {
        asked++
    }

    function takeStatement(answer) {
        statement = answer
        edited = {}
    }

    function table(isFile) {
        const amount = (value, unit) => isMixed ? [value, unit] : hasMoney ? [value] : []
        return Format.table([["Date", "Project", "Description", "Hours", ...amount(isMixed ? "Amount" : "Amount " + currency, "Currency")], ...rows.map(row => [row.date, row.project, row.text, row.hours.toFixed(2), ...amount(row.amount.toFixed(2), row.currency)]), ["Total", "", "", statement.hours.toFixed(2), ...amount(isMixed ? "" : statement.net.toFixed(2), "Several currencies")]], isFile)
    }

    function page(number) {
        const safe = text => String(text).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\n/g, "<br>")
        const money = (value, unit) => Format.money(value, unit ?? currency)
        const longDate = date => Qt.formatDate(Format.parse(date), "d MMMM yyyy")
        const withProject = rows.some(row => row.project)
        const withRate = isMixed || hasMoney && !statement.uniformRate
        const withTax = hasMoney && !isMixed && statement.taxPercent > 0
        const numbers = withProject ? 3 : 2
        const widths = withProject ? ["12%", "16%", withRate ? "34%" : "42%"] : ["14%", withRate ? "44%" : "58%"]
        const cells = (values, tag) => "<tr>" + values.map((value, at) => "<" + tag + (tag === "th" ? " style='border-bottom: 1px solid #999999'" : "") + " align='" + (at >= numbers ? "right" : "left") + "' width='" + (widths[at] ?? "") + "'>" + safe(value) + "</" + tag + ">").join("") + "</tr>"
        const line = (first, part, text, hours, rate, amount) => [first, ...(withProject ? [part] : []), text, hours, ...(withRate ? [rate] : []), ...(hasMoney ? [amount] : [])]
        const dates = number ? "<p>" + longDate(issuedOn) + (dueOn > issuedOn ? "<br>Due " + longDate(dueOn) : "") + "</p>" : ""
        const head = "<table width='100%'><tr><td width='55%'><h1>" + (number ? "Invoice " + safe(number) : "Timesheet") + "</h1><p>" + safe(period) + (hasMoney && !withRate ? "<br>Hourly rate " + money(statement.rate) : "") + "</p><p><b>" + safe(client) + "</b>" + (project ? "<br>" + safe(project) : "") + (profile.address ? "<br>" + safe(profile.address) : "") + "</p></td><td align='right'>" + safe(Settings.business) + dates + "</td></tr></table><p></p>"
        const titles = "<thead>" + cells(line("Date", "Project", "Description", "Hours", "Rate", "Amount"), "th") + "</thead>"
        const lines = rows.map(row => cells(line(Qt.formatDate(Format.parse(row.date), row.date.slice(0, 4) === Session.today.slice(0, 4) ? "d MMM" : "d MMM yyyy").replace(/ /g, "\u00a0"), row.project, row.text, Format.decimal(row.hours), money(row.rate, row.currency), money(row.amount, row.currency)), "td")).join("")
        const sums = cells(line(withTax ? "Subtotal" : "Total", "", "", Format.decimal(statement.hours), "", isMixed ? "Several currencies" : money(statement.net)), "th") + (withTax ? cells(line("Tax " + statement.taxPercent + "%", "", "", "", "", money(statement.tax)), "td") + cells(line("To pay", "", "", "", "", money(statement.gross)), "th") : "")
        return head + "<table width='100%' cellpadding='5' cellspacing='0'>" + titles + lines + sums + "</table>"
    }

    function write(row, wanted) {
        if (wanted === row.text)
            return
        cancel()
        edited = Object.assign({}, edited, {
            [row.date + row.project]: wanted
        })
        Session.describeDay(client, row, wanted, ok => {
            if (!ok)
                cancel()
        })
    }

    function save(kind) {
        const name = client + " " + from + " to " + to
        saved = kind === "pdf" ? Desktop.savePdf(name + ".pdf", page("")) : Desktop.saveText(name + ".csv", table(true))
    }

    function createInvoice() {
        if (creating || !canInvoice || !hasMoney || areDatesWrong || isRateWrong || isTaxWrong)
            return
        creating = true
        problem = ""
        Session.createInvoice({
            number: number,
            bill: Session.billOf(client, project, from, to, statement.rounding, currency, otherRate),
            issuedOn: issuedOn,
            dueOn: dueOn,
            net: statement.net,
            tax: statement.tax,
            taxPercent: statement.taxPercent,
            currency: currency,
            page: page(number)
        }, (ok, message, invoice) => {
            creating = false
            if (!ok) {
                problem = message
                return
            }
            made = invoice
            Session.saveInvoicePage(invoice, path => saved = path)
        })
    }

    Query {
        id: invoicesQuery
        snapshot: false
        live: false
        path: root.visible ? "/api/invoices" : ""
    }
    Query {
        id: sheet
        snapshot: false
        live: false
        path: !root.visible ? "" : Session.statementPath(root.client, root.project, root.from, root.to, Object.assign({}, root.otherRate === undefined ? {} : {
            rate: root.otherRate
        }, root.typedTax === null || root.isTaxWrong ? {} : {
            taxPercent: root.typedTax
        }))
        onPathChanged: root.cancel()
        onDataChanged: if (ready)
            root.takeStatement(data)
    }

    component Entry: ColumnLayout {
        property alias label: caption.text
        Layout.fillWidth: true
        spacing: 6
        Label {
            id: caption
            Layout.fillWidth: true
            color: Theme.soft
        }
    }

    RowLayout {
        id: head
        Layout.fillWidth: true
        spacing: 10
        Label {
            text: root.invoicing ? "Invoice" : "Timesheet"
            font.pixelSize: 15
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
            implicitHeight: 28
            implicitWidth: 28
            onClicked: root.close()
        }
    }

    GridLayout {
        id: options
        visible: !root.invoicing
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
        visible: !root.invoicing && !root.statement?.billedId && (root.statement?.missing ?? 0) > 0
        Layout.fillWidth: true
        spacing: 12
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: "Print window titles where nothing is written. They can show private names."
            color: Theme.soft
        }
        Toggle {
            checked: Settings.windowTitles
            Accessible.name: "Print window titles"
            onToggled: Settings.windowTitles = checked
        }
    }
    ListView {
        readonly property real rest: head.implicitHeight + options.implicitHeight + (titlesRow.visible ? titlesRow.implicitHeight + 14 : 0) + closing.implicitHeight + 110
        visible: !root.invoicing
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(contentHeight, Math.max(108, root.parent.height - rest))
        clip: true
        model: Rows {
            keys: ["date", "project"]
            items: root.rows
        }
        boundsBehavior: Flickable.StopAtBounds
        T.ScrollBar.vertical: ScrollThumb {}
        delegate: RowLayout {
            id: line
            required property var modelData
            width: ListView.view.width - 14
            height: 36
            spacing: 12
            Label {
                Layout.preferredWidth: 48
                text: Qt.formatDate(Format.parse(line.modelData.date), root.from.slice(0, 7) === root.to.slice(0, 7) ? "ddd d" : "d MMM")
                color: Theme.muted
            }
            Label {
                visible: root.project === undefined && line.modelData.project !== ""
                Layout.maximumWidth: root.narrow ? 70 : 120
                text: line.modelData.project
                color: Theme.soft
            }
            Field {
                Layout.fillWidth: true
                implicitHeight: 28
                text: line.modelData.text
                readOnly: !!root.statement?.billedId
                Accessible.name: "Description, " + Format.longDate(line.modelData.date)
                readonly property string known: line.modelData.text
                onKnownChanged: text = known
                onEditingFinished: root.write(line.modelData, text.trim())
                onActiveFocusChanged: if (!activeFocus)
                    cursorPosition = 0
                Hint {
                    visible: textHover.hovered && line.modelData.text !== line.modelData.titles
                    delay: 500
                    text: line.modelData.titles
                }
                HoverHandler {
                    id: textHover
                }
                Component.onCompleted: cursorPosition = 0
            }
            Label {
                Layout.preferredWidth: 44
                horizontalAlignment: Text.AlignRight
                text: Format.decimal(line.modelData.hours)
                color: Theme.soft
            }
            Label {
                visible: root.hasMoney && !root.narrow
                Layout.preferredWidth: 90
                horizontalAlignment: Text.AlignRight
                font.features: Theme.figures
                text: Format.money(line.modelData.amount, line.modelData.currency)
                color: Theme.soft
            }
        }
    }
    EmptyState {
        visible: root.rows.length === 0
        title: sheet.error || (root.statement ? "No time in this period" : "Loading…")
    }

    GridLayout {
        visible: root.invoicing
        enabled: !root.made && !root.creating
        opacity: enabled ? 1 : 0.5
        Layout.fillWidth: true
        uniformCellWidths: true
        columns: root.narrow ? 3 : 5
        columnSpacing: 12
        rowSpacing: 12
        Entry {
            label: "Number"
            Field {
                id: numberField
                Layout.fillWidth: true
                placeholderText: root.nextNumber
                Accessible.name: "Invoice number"
            }
        }
        Entry {
            label: "Date"
            Field {
                id: issuedField
                Layout.fillWidth: true
                placeholderText: Session.today
                Accessible.name: "Invoice date"
            }
        }
        Entry {
            label: "Due"
            Field {
                id: dueField
                Layout.fillWidth: true
                placeholderText: root.issuedOn ? Format.addDays(root.issuedOn, Settings.dueDays) : ""
                Accessible.name: "Due date"
            }
        }
        Entry {
            label: "Rate, " + root.currency
            Field {
                id: rateField
                Layout.fillWidth: true
                enabled: !root.statement?.billedId
                placeholderText: !root.statement ? "" : root.statement.uniformRate ? root.statement.rate.toFixed(2) : "By project"
                Accessible.name: "Hourly rate"
            }
        }
        Entry {
            label: "Tax, %"
            Field {
                id: taxField
                Layout.fillWidth: true
                placeholderText: Settings.taxPercent
                Accessible.name: "Tax percent"
            }
        }
    }
    RowLayout {
        visible: root.invoicing && !root.made && !root.statement?.billedId
        Layout.fillWidth: true
        spacing: 12
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: "A rate you type here counts only for this time."
            color: Theme.muted
        }
        AppButton {
            text: "Rates of " + root.client
            quiet: true
            implicitHeight: 28
            onClicked: Session.profileRequested(root.client)
        }
    }
    ColumnLayout {
        visible: root.invoicing
        Layout.fillWidth: true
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
            implicitHeight: preview.implicitHeight * preview.scale + 40
            radius: Theme.controlRadius
            color: "#fafafa"
            Text {
                id: preview
                x: 20
                y: 20
                width: Math.max(460, parent.width - 40)
                scale: (parent.width - 40) / width
                transformOrigin: Item.TopLeft
                textFormat: Text.RichText
                wrapMode: Text.WordWrap
                color: "#101014"
                font.pixelSize: 12
                text: root.invoicing && root.statement ? root.page(root.number) : ""
            }
        }
    }

    buttons: ColumnLayout {
        id: closing
        Layout.fillWidth: true
        spacing: 10
        Repeater {
            model: root.problem ? [root.problem, ...root.warnings] : root.warnings
            Label {
                required property string modelData
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: modelData
                color: modelData === root.problem ? Theme.destructive : Theme.warning
                font.pixelSize: 12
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
                font.pixelSize: 12
            }
            AppButton {
                visible: root.saved !== ""
                text: "Open"
                implicitHeight: 28
                onClicked: Desktop.openUrl("file://" + root.saved)
            }
            AppButton {
                visible: root.saved === "" && !root.invoicing && !!root.billed && !root.invoice
                text: "Reopen"
                hint: "Makes this time open again, so you can change it"
                implicitHeight: 28
                onClicked: Session.reopen(root.billed)
            }
        }
        GridLayout {
            visible: root.rows.length > 0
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
                text: "Save CSV"
                enabled: root.rows.length > 0
                onClicked: root.whenReady(() => root.save("csv"))
            }
            AppButton {
                id: savePdf
                text: "Save PDF"
                hint: "The timesheet without an invoice number"
                primary: !root.canInvoice
                enabled: root.rows.length > 0
                onClicked: root.whenReady(() => root.save("pdf"))
            }
            Item {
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
                enabled: Api.online && !root.isRateWrong && !root.creating
                onClicked: root.whenReady(() => {
                    if (root.canBill)
                        Session.bill(root.client, root.project, root.from, root.to, root.period, root.currency, root.otherRate)
                })
            }
            AppButton {
                visible: !root.made
                text: root.creating ? "Saving…" : "Create invoice"
                hint: "Keeps the invoice, fixes its hours and saves the PDF"
                primary: true
                enabled: Api.online && !root.creating && invoicesQuery.ready && root.hasMoney && !root.areDatesWrong && !root.isRateWrong && !root.isTaxWrong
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

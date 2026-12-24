import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

Dialog {
    id: root
    property string client
    property string from
    property string to
    property string period
    readonly property var profile: Session.profileOf(client)
    property var project
    property string saved
    property bool creating: false
    readonly property var invoices: invoicesQuery.data ?? []
    readonly property string nextNumber: {
        const last = invoices[0]?.number ?? Session.today.slice(0, 4) + "-0";
        return last.replace(/(\d+)(?!.*\d)/, digits => String(Number(digits) + 1).padStart(digits.length, "0"))
    }
    readonly property bool canInvoice: numberField.text.trim() !== "" && rate > 0 && to < Session.today && rows.length > 0 && !invoices.some(invoice => !invoice.canceled && invoice.billedId === billed?.id)
    readonly property var billed: Session.coveringPeriod(client, project, from, to)
    readonly property real rate: billed ? billed.rate ?? 0 : Number(rateField.text.trim().replace(",", ".")) || 0
    readonly property int rounding: billed ? billed.rounding ?? 0 : Settings.rounding
    readonly property real subtotal: rows.reduce((sum, row) => sum + row.amount, 0)
    readonly property bool isRateWrong: !billed && !(Number(rateField.text.trim().replace(",", ".")) >= 0)
    readonly property bool isLong: from.slice(0, 7) !== to.slice(0, 7)
    readonly property real tax: Math.round(subtotal * Settings.taxPercent) / 100
    readonly property var rows: {
        let [before, shown] = [0, 0]
        return (sheet.data ?? []).map(row => {
            before += row.seconds
            const hours = rounding ? Session.roundedHours(row.seconds, rounding) : Math.round(before / 36) / 100 - shown
            shown += hours
            return {
                date: row.date,
                project: row.project ?? "",
                text: edited[row.date + (row.project ?? "")] ?? row.note ?? (row.raw && !Settings.windowTitles ? row.project ?? "Work" : row.descriptions.join(", ")),
                titles: row.descriptions.join(", "),
                note: row.note ?? "",
                hours: hours,
                amount: Math.round(hours * rate * 100) / 100
            }
        })
    }
    readonly property real hours: rows.reduce((sum, row) => sum + row.hours, 0)

    width: Math.min(840, parent.width - 32)

    function show(name, part, start, end, label) {
        client = name
        project = part
        saved = ""
        problem = ""
        edited = {}
        numberField.text = ""
        from = start
        to = end
        period = label
        rateField.text = profile.rate ?? ""
        open()
        numberField.forceActiveFocus()
    }

    function table(separator, quote) {
        const cell = value => quote ? "\"" + String(value).replace(/"/g, "\"\"") + "\"" : String(value).replace(/\s+/g, " ")
        const line = values => values.map(cell).join(separator)
        const amount = row => rate ? [row.amount.toFixed(2)] : []
        return [line(["Date", "Project", "Description", "Hours", ...(rate ? ["Amount " + Settings.currency] : [])]), ...rows.map(row => line([row.date, row.project, row.text, row.hours.toFixed(2), ...amount(row)])), line(["Total", "", "", hours.toFixed(2), ...(rate ? [subtotal.toFixed(2)] : [])])].join("\n") + "\n"
    }

    function page() {
        const safe = text => String(text).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\n/g, "<br>")
        const withProject = rows.some(row => row.project)
        const numbers = withProject ? 3 : 2
        const widths = withProject ? ["14%", "16%", "42%"] : ["14%", "58%"]
        const cells = (values, tag) => "<tr>" + values.map((value, at) => "<" + tag + (tag === "th" ? " style='border-bottom: 1px solid #999999'" : "") + " align='" + (at >= numbers ? "right" : "left") + "' width='" + (widths[at] ?? "") + "'>" + safe(value) + "</" + tag + ">").join("") + "</tr>"
        const part = name => withProject ? [name] : []
        const amount = value => rate ? [Format.money(value)] : []
        const total = (label, value, tag) => cells([label, ...part(""), "", "", Format.money(value)], tag)
        const number = numberField.text.trim()
        const head = "<table width='100%'><tr><td width='55%'><h1>" + (number ? "Invoice " + safe(number) : "Timesheet") + "</h1><p>" + safe(period) + (rate ? "<br>Hourly rate " + Format.money(rate) : "") + "</p><p><b>" + safe(client) + "</b>" + (project ? "<br>" + safe(project) : "") + (profile.address ? "<br>" + safe(profile.address) : "") + "</p></td><td align='right'>" + safe(Settings.business) + (number ? "<p>" + Qt.formatDate(Format.parse(Session.today), "d MMMM yyyy") + (Settings.dueDays ? "<br>Due " + Qt.formatDate(Format.parse(Format.addDays(Session.today, Settings.dueDays)), "d MMMM yyyy") : "") + "</p>" : "") + "</td></tr></table><p></p>"
        const titles = "<thead>" + cells(["Date", ...part("Project"), "Description", "Hours", ...(rate ? ["Amount"] : [])], "th") + "</thead>"
        const lines = rows.map(row => cells([Qt.formatDate(Format.parse(row.date), row.date.slice(0, 4) === Session.today.slice(0, 4) ? "d MMM" : "d MMM yyyy"), ...part(row.project), row.text, Format.decimal(row.hours), ...amount(row.amount)], "td")).join("")
        const sums = cells([rate && Settings.taxPercent ? "Subtotal" : "Total", ...part(""), "", Format.decimal(hours), ...amount(subtotal)], "th") + (rate && Settings.taxPercent ? total("Tax " + Settings.taxPercent + "%", tax, "td") + total("To pay", subtotal + tax, "th") : "")
        return head + "<table width='100%' cellpadding='5' cellspacing='0'>" + titles + lines + sums + "</table>"
    }

    function write(row, wanted) {
        if (wanted === row.text)
            return
        Session.describeDay(client, row, wanted)
        edited = Object.assign({}, edited, {
            [row.date + row.project]: wanted || undefined
        })
    }

    function createInvoice() {
        creating = true
        problem = ""
        const html = page()
        Session.createInvoice({
            number: numberField.text.trim(),
            bill: {
                client: client,
                project: project ?? null,
                from: from,
                to: to,
                dayStartHour: Settings.dayStartHour,
                rate: rate,
                rounding: rounding
            },
            issuedOn: Session.today,
            dueOn: Format.addDays(Session.today, Settings.dueDays),
            net: subtotal,
            tax: tax,
            currency: Settings.currency,
            page: html
        }, (ok, message) => {
            creating = false
            if (ok)
                saved = Desktop.savePdf("Invoice " + numberField.text.trim() + " " + client + ".pdf", html)
            else
                problem = message
        })
    }
    property string problem
    property var edited: ({})

    Query {
        id: invoicesQuery
        snapshot: false
        live: false
        path: root.visible ? "/api/invoices" : ""
    }

    function save(kind) {
        const name = (numberField.text.trim() ? "Invoice " + numberField.text.trim() + " " : "") + client + " " + from + " to " + to
        saved = kind === "pdf" ? Desktop.savePdf(name + ".pdf", page()) : Desktop.saveText(name + ".csv", table(",", true))
    }

    Query {
        id: sheet
        snapshot: false
        onDataChanged: root.edited = {}
        live: false
        path: root.visible ? Session.range("/api/clients/timesheet", root.from, root.to, Object.assign({
            client: root.client
        }, root.project === undefined ? {} : {
            project: root.project
        })) : ""
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        Label {
            text: "Timesheet"
            font.pixelSize: 15
            font.weight: Font.DemiBold
        }
        Label {
            Layout.fillWidth: true
            text: root.client + (root.project === undefined ? "" : " · " + (root.project || "No project")) + ", " + root.period + (root.billed ? "  ·  Billed" : "")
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
    Flow {
        Layout.fillWidth: true
        spacing: 20
        Row {
            spacing: 8
            Label {
                height: Theme.controlHeight
                verticalAlignment: Text.AlignVCenter
                text: "Invoice no."
                color: Theme.soft
            }
            Field {
                id: numberField
                implicitWidth: 110
                placeholderText: root.nextNumber
                Accessible.name: "Invoice number"
            }
            AppButton {
                visible: numberField.text === ""
                text: "Use " + root.nextNumber
                quiet: true
                onClicked: numberField.text = root.nextNumber
            }
        }
        Row {
            spacing: 8
            Label {
                height: Theme.controlHeight
                verticalAlignment: Text.AlignVCenter
                text: "Round each line up to"
                color: Theme.soft
            }
            Segmented {
                options: [0, 6, 15, 30].map(minutes => ({
                            label: minutes ? minutes + " min" : "Exact",
                            value: String(minutes)
                        }))
                value: String(root.rounding)
                enabled: !root.billed
                onPicked: value => Settings.rounding = Number(value)
            }
        }
        Row {
            spacing: 8
            Label {
                height: Theme.controlHeight
                verticalAlignment: Text.AlignVCenter
                text: "Rate, " + Settings.currency + (root.billed ? "  " + root.rate.toFixed(2) : "")
                color: Theme.soft
            }
            Field {
                id: rateField
                implicitWidth: 80
                visible: !root.billed
                Accessible.name: "Hourly rate"
                onEditingFinished: if (root.visible && !root.isRateWrong && root.rate !== Number(root.profile.rate ?? 0))
                    Session.saveProfile(Object.assign({}, root.profile, {
                        rate: root.rate || null
                    }))
            }
        }
    }
    RowLayout {
        visible: !root.billed && (sheet.data ?? []).some(row => row.raw && !row.note)
        Layout.fillWidth: true
        spacing: 10
        Label {
            Layout.fillWidth: true
            text: "Print window titles where nothing is written. They can show private names."
            color: Theme.muted
        }
        Toggle {
            checked: Settings.windowTitles
            Accessible.name: "Print window titles"
            onToggled: Settings.windowTitles = checked
        }
    }
    ListView {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(contentHeight, Math.max(120, root.parent.height - 360))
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
                Layout.preferredWidth: 64
                text: Qt.formatDate(Format.parse(line.modelData.date), root.isLong ? "d MMM" : "ddd d")
                color: Theme.muted
            }
            Label {
                visible: line.modelData.project !== ""
                Layout.maximumWidth: 120
                text: line.modelData.project
                color: Theme.soft
            }
            Field {
                Layout.fillWidth: true
                implicitHeight: 28
                text: line.modelData.text
                readOnly: !!root.billed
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
                Layout.preferredWidth: 56
                horizontalAlignment: Text.AlignRight
                text: Format.decimal(line.modelData.hours)
                color: Theme.soft
            }
            Label {
                visible: root.rate > 0
                Layout.preferredWidth: 90
                horizontalAlignment: Text.AlignRight
                text: Format.money(line.modelData.amount)
                color: Theme.soft
            }
        }
    }
    EmptyState {
        visible: root.rows.length === 0
        title: sheet.error || (sheet.ready ? "No time in this period" : "Loading…")
    }
    RowLayout {
        visible: root.rows.length > 0
        Layout.fillWidth: true
        Label {
            Layout.fillWidth: true
            text: "Total"
            font.weight: Font.DemiBold
        }
        Label {
            text: Format.decimal(root.hours) + " h" + (root.rate ? "   " + Format.money(root.subtotal) + (Settings.taxPercent ? "  +  " + Format.money(root.tax) + " tax" : "") : "")
            font.weight: Font.DemiBold
        }
    }
    buttons: [
        Label {
            Layout.fillWidth: true
            color: root.problem ? Theme.destructive : Theme.muted
            text: root.problem ? root.problem : root.isRateWrong ? "The rate is not a number" : root.canInvoice && !Settings.business ? "This invoice has no sender. Add your business in Settings first." : root.saved ? "Saved in Documents as " + root.saved.split("/").pop() : root.billed ? "This period is billed. Its text is fixed." : "Click a description to change it. Your address and tax are in Settings."
            wrapMode: Text.WordWrap
            font.pixelSize: Theme.small
        },
        AppButton {
            visible: root.saved !== ""
            text: "Open"
            onClicked: Desktop.openUrl("file://" + root.saved)
        },
        AppButton {
            visible: !root.billed && root.to < Session.today && root.rows.length > 0 && !root.canInvoice
            text: "Mark as billed"
            hint: "Fixes the hours, the rate and the rounding"
            onClicked: Session.whenSaved(() => Session.bill(root.client, root.project, root.from, root.to, root.period, root.rate))
        },
        AppButton {
            text: "Copy"
            enabled: root.rows.length > 0
            onClicked: {
                Desktop.copy(root.table("\t", false))
                Session.toast("Copied the timesheet of " + root.client, undefined)
            }
        },
        AppButton {
            text: "Save CSV"
            enabled: root.rows.length > 0
            onClicked: Session.whenSaved(() => root.save("csv"))
        },
        AppButton {
            text: "Save PDF"
            primary: !root.canInvoice
            enabled: root.rows.length > 0
            onClicked: Session.whenSaved(() => root.save("pdf"))
        },
        AppButton {
            visible: root.canInvoice
            text: root.creating ? "Saving…" : "Create invoice"
            hint: "Saves the PDF, keeps the invoice and fixes the hours"
            primary: true
            enabled: Api.online && !root.creating
            onClicked: Session.whenSaved(root.createInvoice)
        }
    ]
}

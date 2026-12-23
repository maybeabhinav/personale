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
            const hours = rounding ? hoursOf(row.seconds) : Math.round(before / 36) / 100 - shown
            shown += hours
            return {
                date: row.date,
                project: row.project ?? "",
                text: row.note ?? row.descriptions.join(", "),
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
        numberField.text = ""
        from = start
        to = end
        period = label
        rateField.text = profile.rate ?? ""
        open()
        numberField.forceActiveFocus()
    }

    function hoursOf(seconds) {
        const step = rounding * 60
        return Math.round((step ? Math.ceil(Math.round(seconds) / step) * step : seconds) / 36) / 100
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
        const cells = (values, tag) => "<tr>" + values.map((value, at) => "<" + tag + " align='" + (at >= numbers ? "right" : "left") + "' width='" + (widths[at] ?? "") + "'>" + safe(value) + "</" + tag + ">").join("") + "</tr>"
        const part = name => withProject ? [name] : []
        const amount = value => rate ? [Format.money(value)] : []
        const total = (label, value, tag) => cells([label, ...part(""), "", "", Format.money(value)], tag)
        const number = numberField.text.trim()
        const head = "<table width='100%'><tr><td width='55%'><h1>" + (number ? "Invoice " + safe(number) : "Timesheet") + "</h1><p>" + safe(period) + "</p><p><b>" + safe(client) + "</b>" + (project ? "<br>" + safe(project) : "") + (profile.address ? "<br>" + safe(profile.address) : "") + "</p></td><td align='right'>" + safe(Settings.business) + (number ? "<p>" + Qt.formatDate(Format.parse(Session.today), "d MMMM yyyy") + "</p>" : "") + "</td></tr></table><p></p>"
        const titles = "<thead>" + cells(["Date", ...part("Project"), "Description", "Hours", ...(rate ? ["Amount"] : [])], "th") + "</thead>"
        const lines = rows.map(row => cells([Qt.formatDate(Format.parse(row.date), "d MMM"), ...part(row.project), row.text, row.hours.toFixed(2), ...amount(row.amount)], "td")).join("")
        const sums = cells([rate && Settings.taxPercent ? "Subtotal" : "Total", ...part(""), "", hours.toFixed(2), ...amount(subtotal)], "th") + (rate && Settings.taxPercent ? total("Tax " + Settings.taxPercent + "%", tax, "td") + total("To pay", subtotal + tax, "th") : "")
        return head + "<table width='100%' cellpadding='5' cellspacing='0'>" + titles + lines + sums + "</table>"
    }

    function save(kind) {
        const name = (numberField.text.trim() ? "Invoice " + numberField.text.trim() + " " : "") + client + " " + from + " to " + to
        saved = kind === "pdf" ? Desktop.savePdf(name + ".pdf", page()) : Desktop.saveText(name + ".csv", table(",", true))
    }

    Query {
        id: sheet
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
            text: root.client + (root.project ? " · " + root.project : "") + ", " + root.period + (root.billed ? "  ·  Billed" : "")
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
                placeholderText: "Optional"
                Accessible.name: "Invoice number"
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
    ListView {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(contentHeight, Math.max(120, root.parent.height - 360))
        clip: true
        model: root.rows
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
                Accessible.name: "Description, " + Format.longDate(line.modelData.date)
                onEditingFinished: if (text.trim() !== line.modelData.text)
                    Session.describeDay(root.client, line.modelData, text.trim())
                onActiveFocusChanged: if (!activeFocus)
                    cursorPosition = 0
                Component.onCompleted: cursorPosition = 0
            }
            Label {
                Layout.preferredWidth: 56
                horizontalAlignment: Text.AlignRight
                text: line.modelData.hours.toFixed(2)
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
            text: root.hours.toFixed(2) + " h" + (root.rate ? "   " + Format.money(root.subtotal) + (Settings.taxPercent ? "  +  " + Format.money(root.tax) + " tax" : "") : "")
            font.weight: Font.DemiBold
        }
    }
    buttons: [
        Label {
            Layout.fillWidth: true
            text: root.isRateWrong ? "The rate is not a number" : root.saved ? "Saved in Documents as " + root.saved.split("/").pop() : "Click a description to change it. Your address and tax are in Settings."
            wrapMode: Text.WordWrap
            color: Theme.muted
            font.pixelSize: Theme.small
        },
        AppButton {
            visible: root.saved !== ""
            text: "Open"
            onClicked: Desktop.openUrl("file://" + root.saved)
        },
        AppButton {
            visible: !root.billed && root.to < Session.today && root.rows.length > 0
            text: "Mark as billed"
            hint: "Fixes the hours, the rate and the rounding"
            onClicked: Session.bill(root.client, root.project, root.from, root.to, root.period)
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
            onClicked: root.save("csv")
        },
        AppButton {
            text: "Save PDF"
            primary: true
            enabled: root.rows.length > 0
            onClicked: root.save("pdf")
        }
    ]
}

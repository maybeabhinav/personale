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
    readonly property real rate: Number(rateField.text.trim().replace(",", ".")) || 0
    readonly property var rows: (sheet.data ?? []).map(row => ({
                date: row.date,
                project: row.project ?? "",
                text: row.descriptions.join(", "),
                hours: hoursOf(row.seconds)
            }))
    readonly property real hours: rows.reduce((sum, row) => sum + row.hours, 0)

    width: Math.min(720, parent.width - 32)

    function show(name, start, end, label) {
        client = name
        from = start
        to = end
        period = label
        rateField.text = profile.rate ?? ""
        open()
        rateField.forceActiveFocus()
    }

    function hoursOf(seconds) {
        const step = Settings.rounding * 60
        return Math.round((step ? Math.ceil(Math.round(seconds) / step) * step : seconds) / 36) / 100
    }

    function money(value) {
        return Settings.currency + " " + value.toFixed(2)
    }

    function table(separator, quote) {
        const cell = value => quote ? "\"" + String(value).replace(/"/g, "\"\"") + "\"" : String(value)
        const line = values => values.map(cell).join(separator)
        const amount = row => rate ? [(row.hours * rate).toFixed(2)] : []
        return [line(["Date", "Project", "Description", "Hours", ...(rate ? ["Amount " + Settings.currency] : [])]), ...rows.map(row => line([row.date, row.project, row.text, row.hours.toFixed(2), ...amount(row)])), line(["Total", "", "", hours.toFixed(2), ...(rate ? [(hours * rate).toFixed(2)] : [])])].join("\n") + "\n"
    }

    function page() {
        const safe = text => String(text).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
        const cells = (values, tag) => "<tr>" + values.map((value, at) => "<" + tag + " align='" + (at > (withProject ? 2 : 1) ? "right" : "left") + "' width='" + (widths[at] ?? "") + "'>" + safe(value) + "</" + tag + ">").join("") + "</tr>"
        const amount = value => rate ? [money(value * rate)] : []
        const withProject = rows.some(row => row.project)
        const widths = withProject ? ["15%", "15%", "42%"] : ["15%", "57%"]
        const project = name => withProject ? [name] : []
        return "<h1>" + safe(client) + "</h1><p>" + safe(period) + "</p><table width='100%' cellpadding='6' cellspacing='0'>" + cells(["Date", ...project("Project"), "Description", "Hours", ...(rate ? ["Amount"] : [])], "th") + rows.map(row => cells([Qt.formatDate(Format.parse(row.date), "ddd d MMM"), ...project(row.project), row.text, row.hours.toFixed(2), ...amount(row.hours)], "td")).join("") + cells(["Total", ...project(""), "", hours.toFixed(2), ...amount(hours)], "th") + "</table>"
    }

    function save(kind) {
        const name = client + " " + from + " to " + to
        const path = kind === "pdf" ? Desktop.savePdf(name + ".pdf", page()) : Desktop.saveText(name + ".csv", table(",", true))
        if (path)
            Session.toast("Saved " + path, undefined)
    }

    Query {
        id: sheet
        live: false
        path: root.visible ? Session.range("/api/clients/timesheet", root.from, root.to, {
            client: root.client
        }) : ""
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
            text: root.client + ", " + root.period
            color: Theme.muted
        }
    }
    Flow {
        Layout.fillWidth: true
        spacing: 12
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
            value: String(Settings.rounding)
            onPicked: value => Settings.rounding = Number(value)
        }
        Label {
            height: Theme.controlHeight
            verticalAlignment: Text.AlignVCenter
            text: "Rate, " + Settings.currency
            color: Theme.soft
        }
        Field {
            id: rateField
            implicitWidth: 80
            Accessible.name: "Hourly rate"
            onEditingFinished: if (root.visible && root.rate !== Number(root.profile.rate ?? 0))
                Session.saveProfile(Object.assign({}, root.profile, {
                    rate: root.rate || null
                }))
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
                text: Qt.formatDate(Format.parse(line.modelData.date), "ddd d")
                color: Theme.muted
            }
            Label {
                id: lineText
                Layout.fillWidth: true
                text: (line.modelData.project ? line.modelData.project + "  ·  " : "") + line.modelData.text
                HoverHandler {
                    id: lineHover
                }
                Hint {
                    visible: lineHover.hovered && lineText.truncated
                    text: line.modelData.text
                }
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
                text: root.money(line.modelData.hours * root.rate)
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
            text: root.hours.toFixed(2) + " h" + (root.rate ? "   " + root.money(root.hours * root.rate) : "")
            font.weight: Font.DemiBold
        }
    }
    buttons: [
        Label {
            Layout.fillWidth: true
            text: "Descriptions come from session titles, offline work, or the largest activities."
            wrapMode: Text.WordWrap
            color: Theme.muted
            font.pixelSize: Theme.small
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

import QtQuick

AppButton {
    id: root
    required property string from
    required property string to
    required property string period
    property string client
    property var project
    readonly property string scope: period + ", " + (client ? client + (project === undefined ? "" : " · " + (project || "No project")) : "all clients")
    readonly property string rounding: Settings.rounding ? "Each line up to " + Settings.rounding + " min" : "Exact hours"

    text: "Export"
    quiet: true
    hint: scope + ". " + rounding
    onClicked: Session.choiceRequested("Export " + scope, [["Copy totals", loadTotals, copy], ["Copy hours per day", loadDays, copy], ["Save totals as CSV", loadTotals, save], ["Save hours per day as CSV", loadDays, save]].map(([label, load, deliver]) => ({
                label: label,
                detail: rounding,
                glyph: "briefcase",
                value: () => load(deliver)
            })))

    function loadRows(done) {
        Api.ask("GET", Billing.billingPath(from, to), undefined, (ok, billing) => {
            if (ok)
                done(billing.rows.filter(row => !client || row.client === client && (project === undefined || (row.project ?? "") === project)))
        })
    }

    function amounts(row, currency) {
        if (row.mixedCurrency)
            return [row.seconds, row.hours.toFixed(2), "", "", "Several currencies"]
        return [row.seconds, row.hours.toFixed(2), row.rate.toFixed(2), row.amount.toFixed(2), currency]
    }

    function loadTotals(deliver) {
        loadRows(rows => deliver("totals", [["Client", "Project", "Recorded seconds", "Hours", "Rate", "Amount", "Currency"], ...rows.map(row => [row.client, row.project ?? "", ...amounts(row, row.currency)])]))
    }

    function loadDays(deliver) {
        loadRows(rows => {
            const lines = []
            const next = at => {
                if (at === rows.length) {
                    lines.sort((a, b) => a[0].localeCompare(b[0]))
                    deliver("days", [["Date", "Client", "Project", "Recorded seconds", "Hours", "Rate", "Amount", "Currency"], ...lines])
                    return
                }
                const row = rows[at]
                Api.ask("GET", Billing.statementPath(row.client, row.project ?? "", from, to), undefined, (ok, statement) => {
                    if (!ok)
                        return
                    lines.push(...statement.lines.map(line => [line.date, row.client, row.project ?? "", ...amounts(line, line.currency ?? statement.currency)]))
                    next(at + 1)
                })
            }
            next(0)
        })
    }

    function copy(kind, table) {
        Desktop.copy(Format.table(table, false))
        Session.toast("Copied " + Format.plural(table.length - 1, "row", "rows") + ", " + scope, undefined)
    }

    function save(kind, table) {
        if (Desktop.saveText((client || "Clients") + " " + from + " to " + to + " " + kind + ".csv", Format.table(table, true)))
            Session.toast("Saved in Documents, " + scope, undefined)
    }
}

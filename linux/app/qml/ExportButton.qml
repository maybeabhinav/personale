import QtQuick

AppButton {
    id: root
    required property string from
    required property string to
    required property string period
    property string client
    property var project
    property var clients: []
    readonly property string scope: period + ", " + (client ? client + (project === undefined ? "" : " · " + (project || "No project")) : "all clients")
    readonly property string rounding: Settings.rounding ? "Each line up to " + Settings.rounding + " min" : "Exact hours"

    text: Settings.billing ? "Export" : "Export hours"
    variant: Settings.billing ? "quiet" : enabled ? "primary" : ""
    hint: Settings.billing ? scope + ". " + rounding : "Hours and descriptions, " + scope
    onClicked: Settings.billing ? chooseTable() : client ? openHours(client, project) : chooseHours()

    function openHours(client, project) {
        Session.timesheetRequested(client, project, from, to, period, false)
    }

    function chooseHours() {
        const names = [...new Set(clients)]
        const load = deliver => loadLines(names.map(name => ({
                        client: name
                    })), line => [line.hours.toFixed(2)], lines => deliver("hours", [["Date", "Client", "Project", "Description", "Hours"], ...lines]))
        Session.choiceRequested("Hours, " + period, [...names.map(name => ({
                        label: name,
                        detail: "Write descriptions, copy, CSV",
                        color: Session.clientColor(name),
                        value: () => openHours(name, undefined)
                    })),
            {
                label: "Copy the hours of all clients",
                glyph: "briefcase",
                value: () => load(copy)
            },
            {
                label: "Save the hours of all clients as CSV",
                glyph: "briefcase",
                value: () => load(save)
            }
        ])
    }

    function chooseTable() {
        Session.choiceRequested("Export " + scope, [["Copy totals", loadTotals, copy], ["Copy hours per day", loadDays, copy], ["Save totals as CSV", loadTotals, save], ["Save hours per day as CSV", loadDays, save]].map(([label, load, deliver]) => ({
                    label: label,
                    detail: rounding,
                    glyph: "briefcase",
                    value: () => load(deliver)
                })))
    }

    function loadBilling(done) {
        Api.ask("GET", Billing.billingPath(from, to), undefined, (ok, billing) => {
            if (ok)
                done(billing.rows.filter(row => !client || row.client === client && (project === undefined || (row.project ?? "") === project)), billing.clients)
        })
    }

    /** One entry per statement: the whole client, or each project of a client that is billed per project. */
    function statementsOf(rows, clients) {
        const byProject = row => project !== undefined || clients.some(entry => entry.client === row.client && entry.perProject)
        return rows.filter((row, at) => byProject(row) || rows.findIndex(other => other.client === row.client) === at).map(row => ({
                    client: row.client,
                    project: byProject(row) ? row.project ?? "" : undefined
                }))
    }

    function amounts(row, currency) {
        if (row.mixedCurrency)
            return [row.seconds, row.hours.toFixed(2), "", "", "Several currencies"]
        return [row.seconds, row.hours.toFixed(2), row.rate.toFixed(2), row.amount.toFixed(2), currency]
    }

    function loadTotals(deliver) {
        loadBilling(rows => deliver("totals", [["Client", "Project", "Recorded seconds", "Hours", "Rate", "Amount", "Currency"], ...rows.map(row => [row.client, row.project ?? "", ...amounts(row, row.currency)])]))
    }

    function loadDays(deliver) {
        loadBilling((rows, clients) => loadLines(statementsOf(rows, clients), (line, statement) => amounts(line, line.currency ?? statement.currency), lines => deliver("days", [["Date", "Client", "Project", "Description", "Recorded seconds", "Hours", "Rate", "Amount", "Currency"], ...lines])))
    }

    /** The lines of all statements, one request after the other. */
    function loadLines(statements, figures, done) {
        const lines = []
        const next = at => {
            if (at === statements.length) {
                done(lines.sort((a, b) => a[0].localeCompare(b[0])))
                return
            }
            const wanted = statements[at]
            Api.ask("GET", Billing.statementPath(wanted.client, wanted.project, from, to), undefined, (ok, statement) => {
                if (!ok)
                    return
                lines.push(...statement.lines.map(line => [line.date, wanted.client, line.project ?? "", Billing.printed(line), ...figures(line, statement)]))
                next(at + 1)
            })
        }
        next(0)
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

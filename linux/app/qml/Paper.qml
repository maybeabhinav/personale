pragma Singleton
import QtQuick

/** The printed page of a timesheet or an invoice. One pixel here is one point on A4. */
QtObject {
    readonly property int width: 482
    readonly property string line: "1px solid #dedee4"
    readonly property string space: "<p style='font-size: 10px; margin: 0'>&nbsp;</p>"

    function safe(text) {
        return String(text).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\n/g, "<br>")
    }

    function label(text) {
        return "<span style='font-size: 7px; font-weight: 600; color: #7c7c88'>" + safe(text.toUpperCase()) + "</span>"
    }

    function longDate(date) {
        return Qt.formatDate(Format.parse(date), "d MMMM yyyy")
    }

    /** Columns with a number are aligned to the right and never wrap. */
    function table(columns, rows, total) {
        const row = (values, tag, style) => "<tr>" + columns.map((column, at) => "<" + tag + " width='" + column.width + "%' align='" + (column.isNumber ? "right" : "left") + "' style='" + style + (at === 0 ? "; padding-left: 0" : at === columns.length - 1 ? "; padding-right: 0" : "") + "'>" + (tag === "th" ? label(column.title) : column.isNumber ? safe(values[at]).replace(/ /g, "\u00a0") : safe(values[at])) + "</" + tag + ">").join("") + "</tr>"
        return "<table width='100%' cellpadding='5' cellspacing='0'><thead>" + row([], "th", "border-bottom: 1px solid #8e8e9a") + "</thead>" + rows.map(values => row(values, "td", "border-bottom: " + line)).join("") + (total ? row(total, "td", "font-weight: 600") : "") + "</table>"
    }

    function head(sheet, facts) {
        const block = (title, text) => label(title) + "<br>" + text
        const from = sheet.business ? "<td width='34%'>" + block("From", safe(sheet.business)) + "</td>" : ""
        const to = "<td width='" + (sheet.business ? 32 : 66) + "%'>" + block(sheet.number ? "Bill to" : "Client", "<span style='font-weight: 600'>" + safe(sheet.client) + "</span>" + (sheet.address ? "<br>" + safe(sheet.address) : "")) + "</td>"
        const details = "<td width='34%'><table width='100%' cellspacing='0' cellpadding='0'>" + facts.map(([name, value]) => "<tr><td><span style='color: #7c7c88'>" + safe(name) + "</span></td><td align='right'>" + safe(value) + "</td></tr>").join("") + "</table></td>"
        return "<p style='font-size: 20px; font-weight: 600; margin: 0'>" + (sheet.number ? "Invoice" : "Timesheet") + "</p>" + space + "<table width='100%' cellspacing='0' cellpadding='0'><tr>" + from + to + details + "</tr></table>"
    }

    function sums(rows) {
        const row = ([name, value], at) => {
            const isLast = at === rows.length - 1
            const style = isLast ? "font-size: 11px; font-weight: 600" + (at ? "; border-top: 1px solid #8e8e9a" : "") : ""
            return "<tr><td style='" + style + "'>" + safe(name) + "</td><td align='right' style='" + style + "'>" + safe(value).replace(/ /g, "\u00a0") + "</td></tr>"
        }
        return "<table width='100%' cellspacing='0' cellpadding='0'><tr><td width='52%'></td><td width='48%' bgcolor='#f4f4f7'><table width='100%' cellspacing='0' cellpadding='6'>" + rows.map(row).join("") + "</table></td></tr></table>"
    }

    /** Prints the lines, items and sums it gets. It calculates nothing. */
    function page(sheet) {
        const statement = sheet.statement
        const money = (value, unit) => Format.money(value, unit ?? sheet.currency)
        const hasDates = sheet.lines.some(line => line.date)
        const hasProjects = sheet.lines.some(line => line.project)
        const oneRate = statement.uniformRate && !sheet.isMixed
        const hasRates = sheet.hasMoney && !(oneRate && hasDates)
        const column = (title, width, isNumber) => ({
                    title,
                    width,
                    isNumber
                })
        const numbers = [column("Hours", 11, true), ...(hasRates ? [column("Rate", 16, true)] : []), ...(sheet.hasMoney ? [column("Amount", 19, true)] : [])]
        const start = [...(hasDates ? [column("Date", 12)] : []), ...(hasProjects ? [column("Project", 16)] : [])]
        const rest = 100 - [...start, ...numbers].reduce((sum, column) => sum + column.width, 0)
        const dateOf = date => Qt.formatDate(Format.parse(date), date.slice(0, 4) === Session.today.slice(0, 4) ? "d MMM" : "d MMM yyyy").replace(/ /g, "\u00a0")
        const values = (first, project, text, hours, rate, amount) => [...(hasDates ? [first] : []), ...(hasProjects ? [project] : []), text, hours, ...(hasRates ? [rate] : []), ...(sheet.hasMoney ? [amount] : [])]
        const lines = sheet.lines.map(line => values(line.date ? dateOf(line.date) : "", line.project, line.text, Format.decimal(line.hours), line.rate === null ? "Mixed" : money(line.rate, line.currency), money(line.amount, line.currency)))
        const total = values(hasDates ? "Total" : "", "", hasDates ? "" : "Total", Format.decimal(statement.hours), "", sheet.isMixed ? "Several currencies" : money(statement.timeNet ?? statement.net))
        const items = (statement.items ?? []).map(item => [item.text, Format.typed(item.quantity), money(item.price), money(item.amount)])
        const facts = [...(sheet.number ? [["Number", sheet.number], ["Date", longDate(sheet.issuedOn)]] : []), ...(sheet.number && sheet.dueOn ? [["Due", longDate(sheet.dueOn)]] : []), ["Period", sheet.period], ...(sheet.project ? [["Project", sheet.project]] : []), ...(sheet.hasMoney && !hasRates ? [["Hourly rate", money(statement.rate)]] : [])]
        const withTax = statement.taxPercent > 0
        return "<div style='font-size: 9px; color: #17171c'>" + head(sheet, facts) + space + table([...start, column("Description", rest), ...numbers], lines, lines.length > 1 ? total : null) + (items.length ? space + table([column("Item", 54), column("Quantity", 11, true), column("Price", 16, true), column("Amount", 19, true)], items) : "") + (sheet.hasMoney && !sheet.isMixed ? space + sums([...(withTax ? [["Subtotal", money(statement.net)], ["Tax " + Format.typed(statement.taxPercent) + "%", money(statement.tax)]] : []), [sheet.number ? "To pay" : "Total", money(statement.gross)]]) : "") + (sheet.number && sheet.note ? space + "<p>" + safe(sheet.note) + "</p>" : "") + "</div>"
    }
}

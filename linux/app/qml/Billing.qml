pragma Singleton
import QtQuick

Item {
    id: root

    property var waiting: []

    Connections {
        target: Api
        function onWritesChanged() {
            if (Api.writes > 0 || root.waiting.length === 0)
                return
            const actions = root.waiting
            root.waiting = []
            actions.forEach(action => action())
        }
    }

    function billingPath(from, to) {
        return Session.range("/api/clients/billing", from, to, terms())
    }

    /** No project means all projects of the client, an empty one means the time without a project. */
    function statementOf(client, project, from, to, extra) {
        return Object.assign({
            from: from,
            to: to,
            dayStartHour: Settings.dayStartHour,
            client: client
        }, project === undefined ? {} : {
            project: project
        }, terms(), Settings.billing ? {
            dueDays: Settings.dueDays
        } : {}, extra)
    }

    function pathOf(statement) {
        return "/api/clients/statement" + Format.query(statement)
    }

    function statementPath(client, project, from, to, extra) {
        return pathOf(statementOf(client, project, from, to, extra))
    }

    function invoicesPath() {
        return "/api/invoices" + Format.query({
            today: Session.today
        })
    }

    function summaryPath() {
        return "/api/invoices/summary" + Format.query({
            today: Session.today
        })
    }

    function monthsPath(count) {
        return "/api/clients/billing/months" + Format.query(Object.assign({
            count: count,
            today: Session.today,
            dayStartHour: Settings.dayStartHour
        }, terms()))
    }

    /** The text of a line on paper. Window titles are private, so they are printed only when the owner wants them. */
    function printed(line, typed) {
        return (typed ?? line.note) || (line.raw && !Settings.windowTitles ? line.project ?? "Work" : line.descriptions.join(", "))
    }

    /** Without Billing the statement is asked for plain hours. */
    function terms() {
        return !Settings.billing ? {} : {
            rounding: Settings.rounding,
            taxPercent: Settings.taxPercent,
            currency: Settings.currency
        }
    }

    function profileOf(client) {
        return Session.profiles.find(profile => profile.client === client) ?? {
            client: client,
            rate: null,
            monthlyHours: null,
            archived: false,
            address: null,
            currency: null,
            projectRates: {},
            taxPercent: null,
            dueDays: null,
            invoiceNote: null,
            invoiceLayout: null
        }
    }

    function saveProfile(before, profile, done) {
        Api.send("PUT", "/api/clients/profiles", profile, (ok, data) => {
            Session.reply(done, ok, data)
            if (ok)
                Session.toast("Saved " + profile.client, done => Api.send("PUT", "/api/clients/profiles", before, done))
        })
    }

    function billedPeriods(client, project, from, to) {
        return Session.billed.filter(period => period.client === client && (project === undefined || (period.project ?? project) === project) && period.fromDate <= to && period.toDate >= from)
    }

    function coveringPeriod(client, project, from, to) {
        return billedPeriods(client, project, from, to).find(period => (period.project === null || period.project === project) && period.fromDate <= from && period.toDate >= to)
    }

    /** Runs an action after the writes that are on their way, so it never works on older text or rates. */
    function whenSaved(action) {
        if (Api.writes === 0)
            action()
        else
            waiting = [...waiting, action]
    }

    /** Without a rate the server uses the rates of the client and its projects. */
    function billOf(client, project, from, to, rounding, currency, rate) {
        return Object.assign({
            client: client,
            project: project ?? null,
            from: from,
            to: to,
            dayStartHour: Settings.dayStartHour,
            rounding: rounding,
            currency: currency
        }, rate === undefined ? {} : {
            rate: rate
        })
    }

    function bill(client, project, from, to, period, currency, rate) {
        Api.send("POST", "/api/clients/billed", billOf(client, project, from, to, Settings.rounding, currency, rate), (ok, saved) => {
            if (ok)
                Session.toast(client + (project ? " · " + project : "") + ", " + period + " is billed. Its " + Format.duration(saved.seconds) + " cannot change now", done => Api.send("DELETE", "/api/clients/billed/" + saved.id, undefined, done))
        })
    }

    function reopen(period) {
        Api.send("DELETE", "/api/clients/billed/" + period.id, undefined, ok => {
            if (ok)
                Session.toast(period.client + " is open again", done => Api.send("POST", "/api/clients/billed/" + period.id + "/restore", undefined, done))
        })
    }

    function describeDay(client, row, note, saved) {
        const path = "/api/clients/timesheet/note";
        const body = text => ({
                    client: client,
                    project: row.project,
                    date: row.date,
                    note: text
                })
        Api.send("PUT", path, body(note), (ok, data) => {
            Session.reply(saved, ok, data)
            if (ok)
                Session.toast("Description saved", done => Api.send("PUT", path, body(row.note), done))
        })
    }

    /** The next free number. Takes the known ones, latest first. Numbers that start with a year begin again at 1 in another year. */
    function nextNumber(numbers, date) {
        const year = date.slice(0, 4)
        if (numbers.length === 0)
            return year + "-1"
        const split = number => number.match(/^((?:19|20)\d\d(?!\d))?(.*)$/).slice(1)
        const digits = /(\d+)(?!.*\d)/;
        const after = number => {
            const [start, rest] = split(number)
            const next = digits.test(rest) ? (start ?? "") + rest.replace(digits, found => String(Number(found) + 1).padStart(found.length, "0")) : number + "-2";
            return numbers.includes(next) ? after(next) : next
        }
        const [start, rest] = split(numbers[0])
        const last = start && start !== year ? numbers.find(number => split(number)[0] === year) : numbers[0]
        if (last || !digits.test(rest))
            return after(last ?? numbers[0])
        const widths = numbers.map(split).filter(([other]) => other === start).map(([, rest]) => rest.match(digits)?.[0].length ?? Infinity)
        return year + rest.replace(digits, "1".padStart(Math.min(...widths), "0"))
    }

    function createInvoice(invoice, done) {
        Api.send("POST", invoicesPath(), invoice, (ok, saved) => {
            Session.reply(done, ok, saved)
            if (ok)
                Session.toast("Invoice " + saved.number + (saved.madePeriod === false ? " is saved. Its hours were billed before, so they stay billed if you undo" : " is saved and its hours are fixed"), done => Api.send("DELETE", "/api/invoices/" + saved.id, undefined, done))
        }, true)
    }

    function changeInvoice(invoice, paidOn, canceled) {
        const path = "/api/invoices/" + invoice.id + Format.query({
            today: Session.today
        })
        const message = canceled ? " is canceled. Its hours " + (invoice.madePeriod === false ? "stay billed" : "are open again") : paidOn ? " is paid, " + Format.shortDate(paidOn) : " is not paid"
        Api.send("PUT", path, {
            paidOn: paidOn,
            canceled: canceled
        }, ok => {
            if (ok)
                Session.toast("Invoice " + invoice.number + message, done => Api.send("PUT", path, {
                        paidOn: invoice.paidOn,
                        canceled: invoice.canceled
                    }, done))
        })
    }

    function saveInvoicePage(invoice, done) {
        Api.ask("GET", "/api/invoices/" + invoice.id + "/page", undefined, (ok, answer) => {
            const path = ok ? Desktop.savePdf("Invoice " + invoice.number + " " + invoice.client + ".pdf", answer.page) : ""
            if (path)
                done(path)
        })
    }

    function printInvoice(invoice) {
        saveInvoicePage(invoice, path => {
            Session.toast("Saved in Documents", undefined)
            Desktop.openUrl("file://" + path)
        })
    }

    /** A due date on the invoice date was never printed. */
    function invoiceState(invoice) {
        const hasDueDate = invoice.dueOn && invoice.dueOn !== invoice.issuedOn
        return ({
                canceled: "Canceled",
                paid: "Paid",
                overdue: "Overdue"
            })[invoice.state] ?? (hasDueDate ? "Due " + Format.shortDate(invoice.dueOn) : "Not paid")
    }

    function choosePaidDate(invoice) {
        const days = [["Today", Session.today], ["Yesterday", Format.addDays(Session.today, -1)]].filter(([, date]) => date >= invoice.issuedOn)
        Session.dateRequested("Paid on? Type another date, for example 19 Dec", "Paid on %1", days.map(([label, date]) => ({
                    label: label,
                    detail: date,
                    value: date,
                    glyph: "calendar"
                })), date => changeInvoice(invoice, date, false))
    }

    function invoiceOptions(invoice) {
        const option = (label, glyph, value) => ({
                    label: label,
                    glyph: glyph,
                    value: value
                })
        const save = option("Save the invoice PDF again", "briefcase", () => printInvoice(invoice))
        if (invoice.canceled)
            return [save, ...(invoice.restorable ? [option("Use this invoice again", "undo", () => changeInvoice(invoice, null, false))] : [])]
        const paid = invoice.paidOn ? option("Mark as not paid", "circle-check", () => changeInvoice(invoice, null, false)) : option("Mark as paid…", "circle-check", () => choosePaidDate(invoice))
        return [save, paid, option(invoice.madePeriod === false ? "Cancel this invoice, its hours stay billed" : "Cancel this invoice and reopen its hours", "x", () => changeInvoice(invoice, null, true))]
    }

    function chooseForInvoice(invoice) {
        Session.choiceRequested("Invoice " + invoice.number + ", " + invoice.client, invoiceOptions(invoice))
    }
}

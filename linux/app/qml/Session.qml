pragma Singleton
import QtQuick

Item {
    id: session

    property string page: "today"
    readonly property string today: Format.iso(new Date(clock.getTime() - Settings.dayStartHour * 3600000))
    property string date: today
    property bool followToday: true
    property date clock: new Date()
    property var summaries: ({})
    property Hint hint
    property string summarizing
    property string writingSession
    readonly property string internalClient: "Internal"

    readonly property bool rulesReady: rulesQuery.ready
    readonly property var untitled: (trackingQuery.data ?? []).filter(rule => !rule.trackTitles)
    readonly property bool hasNoRules: rulesQuery.ready && clientRules.length === 0
    readonly property var clientRules: rulesQuery.data ?? []
    readonly property var categoryNames: (categoriesQuery.data ?? []).map(category => category.name)
    readonly property var focusCategories: (categoriesQuery.data ?? []).filter(category => category.focus).map(category => category.name)
    readonly property var clients: {
        const names = (monthQuery.data?.clients ?? []).map(entry => entry.client)
        for (const rule of clientRules)
            names.push(rule.client)
        names.push(...(namesQuery.data ?? []))
        return [...new Set(names)].filter(name => name !== internalClient)
    }
    readonly property bool hasTime: (monthQuery.data?.totalSeconds ?? 0) > 0
    readonly property var sortedClients: [...clients].sort()
    readonly property var profiles: profilesQuery.data ?? []
    readonly property var billed: billedQuery.data ?? []
    readonly property var activeClients: clients.filter(name => !profileOf(name).archived)
    readonly property var quickClients: Settings.clientOrder.filter(name => activeClients.includes(name)).slice(0, 9)
    readonly property bool clientsReady: rulesQuery.ready && monthQuery.ready && namesQuery.ready

    signal toast(string message, var undo)
    signal assignRequested(var item)
    signal clientRequested(var item)
    signal categoryRequested(var item)
    signal menuRequested(var item)
    signal breakRequested(var entry)
    signal ruleOpened(var rule)
    signal entryOpened(var item)
    signal privacyRequested(var options, var named)
    signal serverEditRequested
    signal pauseRequested
    signal choiceRequested(string placeholder, var options)
    signal clientRenamed(string from, string to)
    signal activityRequested(string start)
    signal momentRequested(string date, string time)
    signal timeRequested
    signal rangeAdded(string from, string to)
    signal exclusionRequested(var range)
    signal profileRequested(string client)
    signal timesheetRequested(string client, var project, string from, string to, string period, bool asInvoice)
    signal billingRequested(string month)
    signal monthRequested(string month)

    Query {
        id: namesQuery
        live: false
        path: "/api/clients/names"
    }
    Query {
        id: profilesQuery
        live: false
        path: "/api/clients/profiles"
    }
    Query {
        id: billedQuery
        live: false
        path: "/api/clients/billed"
    }
    Query {
        id: trackingQuery
        live: false
        path: "/api/tracking-rules"
    }
    Query {
        id: rulesQuery
        live: false
        path: "/api/clients/rules"
    }
    Query {
        id: categoriesQuery
        live: false
        path: "/api/categories"
    }
    Query {
        id: monthQuery
        live: false
        path: session.range("/api/clients/report", session.lastMonth().from, session.today)
    }

    Timer {
        interval: 1500
        running: Api.online
        onTriggered: Api.ask("GET", session.range("/api/clients/report", session.lastYear().from, session.today, {
            unmatchedLimit: 0
        }), undefined, () => {})
    }

    onTodayChanged: if (followToday)
        date = today
    onDateChanged: followToday = date === today

    onClientsReadyChanged: Qt.callLater(numberClients)
    onClientsChanged: Qt.callLater(numberClients)

    Connections {
        target: Settings
        function onChanged() {
            Qt.callLater(session.numberClients)
        }
    }

    function numberClients() {
        if (!clientsReady || Settings.problem)
            return
        const added = clients.filter(name => !Settings.clientOrder.includes(name))
        if (added.length)
            Settings.clientOrder = [...Settings.clientOrder, ...added]
    }

    function tick() {
        clock = new Date()
    }

    function lastYear() {
        return {
            from: Format.addDays(today, -365),
            to: today
        }
    }

    function lastMonth() {
        return {
            from: Format.addDays(today, -29),
            to: today
        }
    }

    function day(path) {
        return path + Format.query({
            date: date,
            dayStartHour: Settings.dayStartHour
        })
    }

    function range(path, from, to, extra) {
        return path + Format.query(Object.assign({
            from: from,
            to: to,
            dayStartHour: Settings.dayStartHour
        }, extra))
    }

    function monthSpan(first) {
        const last = Format.addDays(Format.month(first, 1), -1)
        return {
            from: first,
            to: last > today ? today : last,
            period: Qt.formatDate(Format.parse(first), "MMMM yyyy")
        }
    }

    function billingPath(from, to) {
        return range("/api/clients/billing", from, to, terms())
    }

    /** No project means all projects of the client, an empty one means the time without a project. */
    function statementPath(client, project, from, to, extra) {
        return range("/api/clients/statement", from, to, Object.assign({
            client: client
        }, project === undefined ? {} : {
            project: project
        }, terms(), extra))
    }

    function terms() {
        return {
            rounding: Settings.rounding,
            taxPercent: Settings.taxPercent,
            currency: Settings.currency
        }
    }

    function stepDate(direction, days) {
        const next = direction === 0 ? today : Format.addDays(date, direction * days)
        date = next > today ? today : next
    }

    function show(name) {
        page = name
    }

    function label(client) {
        return client === internalClient ? "Not client work" : client ?? ""
    }
    function clientNamed(text) {
        const typed = text.trim()
        if ([internalClient, label(internalClient)].some(name => name.toLowerCase() === typed.toLowerCase()))
            return internalClient
        return clients.find(name => name.toLowerCase() === typed.toLowerCase()) ?? typed
    }
    function completed(text) {
        const typed = text.trim().toLowerCase()
        const found = typed ? activeClients.filter(name => name.toLowerCase().startsWith(typed)) : []
        return found.length === 1 && found[0].toLowerCase() !== typed ? found[0] : ""
    }
    function headingOf(block, reviews) {
        const review = (reviews ?? []).find(review => review.startTime === block.startTime && review.endTime === block.endTime)
        const main = block.main
        return review?.title || review?.aiTitle || (main ? title(main) || appName(main) : "")
    }
    function clientColor(name) {
        return name === internalClient ? Theme.muted : Theme.clients[Math.max(0, Settings.clientOrder.indexOf(name)) % Theme.clients.length]
    }

    function appName(item) {
        return item.domain || Desktop.app(item.bundleId ?? "", item.app).name || item.app
    }

    /** The server groups open time by these values, so one item and its parts have one key. */
    function itemKey(item) {
        return [item.app, item.bundleId, item.domain, item.detail, item.category].join("\n")
    }

    function title(item) {
        const detail = item.detail ?? ""
        const start = [" - ", " — "].map(dash => item.domain + dash).find(start => item.domain && detail.startsWith(start))
        const text = (start ? detail.slice(start.length) : detail).replace(/ - \d+ new items?(?= - |$)/, "")
        const last = text.match(/^(.+)\s[-–—]\s([^-–—]+)$/)
        return last && isAppName(item, last[2]) ? last[1] : text
    }

    function isAppName(item, text) {
        const plain = name => (name ?? "").toLowerCase().replace(/[-_]/g, " ").trim()
        return [item.app, item.bundleId, Desktop.app(item.bundleId ?? "", item.app).name].some(name => plain(name) === plain(text))
    }

    function keywords(item) {
        const text = title(item)
        const parts = text.split(/\s+[-–—|·•:/]\s+/).map(part => part.trim().replace(/[….]+$/, "")).filter(part => part.length >= 3 && part.length <= 200 && !isAppName(item, part) && !/^\(?\d+\)?( new items?)?$/.test(part))
        const ranked = [...new Set(parts)].sort((a, b) => b.length - a.length).slice(0, 3)
        if (item.domain && !ranked.includes(item.domain))
            ranked.push(item.domain)
        if (ranked.length === 0 && (item.app ?? "").length >= 2)
            ranked.push(item.app)
        return ranked
    }

    function saveReview(path, review, before, failed) {
        Api.send("PUT", path, review, (ok, answer) => {
            if (ok)
                session.toast("Session saved", done => Api.send("PUT", path, before, done))
            else
                failed(answer)
        })
    }

    function sameRule(rule, other) {
        return rule.keyword.toLowerCase() === other.keyword.toLowerCase() && (rule.app ?? "").toLowerCase() === (other.app ?? "").toLowerCase()
    }

    function reply(done, ok, data) {
        done?.(ok, data?.message ?? "The server did not answer. Nothing was saved.", data)
    }

    function saveRule(rule, seconds, done) {
        const replaced = clientRules.find(saved => sameRule(saved, rule))
        Api.send("POST", "/api/clients/rules", [rule], (ok, data) => {
            reply(done, ok, data)
            if (!ok)
                return
            session.toast("“" + rule.keyword + "” counts for " + label(rule.client) + (seconds ? "  ·  " + Format.duration(seconds) + " in 12 months" : ""), done => {
                if (replaced)
                    Api.send("POST", "/api/clients/rules", [
                        {
                            client: replaced.client,
                            project: replaced.project,
                            keyword: replaced.keyword,
                            app: replaced.app
                        }
                    ], done)
                else
                    forgetRule(rule, done)
            })
        })
    }

    function forgetRule(rule, done) {
        Api.ask("GET", "/api/clients/rules", undefined, (ok, rules) => {
            const saved = ok ? rules.find(other => sameRule(other, rule)) : undefined
            if (saved)
                Api.send("DELETE", "/api/clients/rules/" + saved.id, undefined, done)
            else
                done(ok)
        })
    }

    function replaceRule(old, rule, done) {
        const path = "/api/clients/rules/" + old.id
        const before = {
            client: old.client,
            project: old.project,
            keyword: old.keyword,
            app: old.app
        }
        Api.send("PUT", path, rule, (ok, data) => {
            reply(done, ok, data)
            if (ok)
                session.toast("Rule saved", done => Api.send("PUT", path, before, done))
        })
    }

    function profileOf(client) {
        return profiles.find(profile => profile.client === client) ?? {
            client: client,
            rate: null,
            monthlyHours: null,
            archived: false,
            address: null,
            currency: null,
            projectRates: {}
        }
    }

    function saveProfile(profile, done) {
        const before = profileOf(profile.client)
        Api.send("PUT", "/api/clients/profiles", profile, (ok, data) => {
            reply(done, ok, data)
            if (ok)
                session.toast("Saved " + profile.client, done => Api.send("PUT", "/api/clients/profiles", before, done))
        })
    }

    function addClients(names) {
        const rules = names.map(name => ({
                    client: name,
                    keyword: name
                }))
        Api.send("POST", "/api/clients/rules", rules, ok => {
            if (ok)
                session.toast("Added " + names.join(", "), done => forgetRules(rules, done))
        })
    }

    function billedPeriods(client, project, from, to) {
        return billed.filter(period => period.client === client && (project === undefined || (period.project ?? project) === project) && period.fromDate <= to && period.toDate >= from)
    }

    function coveringPeriod(client, project, from, to) {
        return billedPeriods(client, project, from, to).find(period => (period.project === null || period.project === project) && period.fromDate <= from && period.toDate >= to)
    }

    property var waiting: []

    /** Runs an action after the writes that are on their way, so it never works on older text or rates. */
    function whenSaved(action) {
        if (Api.writes === 0)
            action()
        else
            waiting = [...waiting, action]
    }
    Connections {
        target: Api
        function onWritesChanged() {
            if (Api.writes > 0 || session.waiting.length === 0)
                return
            const actions = session.waiting
            session.waiting = []
            actions.forEach(action => action())
        }
        function onBaseUrlChanged() {
            session.renewed = {}
        }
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
                session.toast(client + (project ? " · " + project : "") + ", " + period + " is billed. Its " + Format.duration(saved.seconds) + " cannot change now", done => Api.send("DELETE", "/api/clients/billed/" + saved.id, undefined, done))
        })
    }

    function reopen(period) {
        Api.send("DELETE", "/api/clients/billed/" + period.id, undefined, ok => {
            if (ok)
                session.toast(period.client + " is open again", done => Api.send("POST", "/api/clients/billed/" + period.id + "/restore", undefined, done))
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
        Api.send("PUT", path, body(note), ok => {
            saved?.(ok)
            if (ok)
                session.toast("Description saved", done => Api.send("PUT", path, body(row.note), done))
        })
    }

    function answer(key) {
        const oldest = Format.addDays(today, -60)
        const known = Object.assign({}, Settings.answered)
        for (const day of Object.keys(known))
            if (day < oldest)
                delete known[day]
        known[date] = [...(known[date] ?? []), key]
        Settings.answered = known
    }

    function takeBack(date, key) {
        Settings.answered = Object.assign({}, Settings.answered, {
            [date]: (Settings.answered[date] ?? []).filter(other => other !== key)
        })
    }

    function addEntry(entry, done) {
        Api.send("POST", "/api/clients/entries", entry, (ok, data) => {
            reply(done, ok, data)
            if (!ok)
                return
            session.toast("Added “" + entry.title + "”", undoEntry(data))
        }, true)
    }

    function undoEntry(answer) {
        return done => Api.send("POST", "/api/clients/entries/undo", answer, done)
    }

    function changeEntry(id, entry, done) {
        Api.send("PUT", "/api/clients/entries/" + id, entry, (ok, data) => {
            reply(done, ok, data)
            if (ok)
                session.toast("Saved “" + entry.title + "”", undoEntry(data))
        }, true)
    }

    function deleteEntry(item) {
        Api.send("DELETE", "/api/clients/entries/" + item.entryId, undefined, (ok, data) => {
            if (ok)
                session.toast("Deleted “" + item.detail + "”, " + timesOf(data.entries[0]), undoEntry(data))
        })
    }

    /** The log cuts long rows at the start of the day and between clients. This puts one back together from the days around it. */
    function whole(item, key, done) {
        const logs = []
        const days = [-1, 0, 1].map(shift => Format.addDays(date, shift))
        days.forEach(day => Api.ask("GET", "/api/clients/log" + Format.query({
                date: day,
                dayStartHour: Settings.dayStartHour
            }), undefined, (ok, log) => {
                if (!ok)
                    return
                logs.push(log)
                if (logs.length < days.length)
                    return
                const parts = [item, ...[].concat(...logs).filter(row => row[key] === item[key])]
                done(Object.assign({}, item, {
                    from: parts.map(row => row.from).sort((a, b) => Date.parse(a) - Date.parse(b))[0],
                    to: parts.map(row => row.to).sort((a, b) => Date.parse(b) - Date.parse(a))[0],
                    clients: [...new Set(parts.map(row => row.client ?? ""))]
                }))
            }))
    }

    function timesOf(range) {
        return Format.timeOf(range.from) + " – " + Format.timeOf(range.to)
    }

    function excludedText(row) {
        return ["Excluded " + timesOf(row), Format.duration(row.seconds), row.detail].filter(part => part).join("  ·  ")
    }

    function canExcludeTime(item) {
        return !!item?.from && !item.away && !item.excluded && !item.entryId && !item.billed
    }

    function exclude(range, done) {
        Api.send("POST", "/api/clients/exclusions", {
            from: range.from,
            to: range.to,
            reason: range.reason || null
        }, done, true)
    }

    function excludeTime(range, done) {
        exclude(range, (ok, data) => {
            reply(done, ok, data)
            if (ok)
                session.toast(timesOf(range) + " is excluded  ·  " + Format.duration(data.seconds), done => Api.send("DELETE", exclusionPath(data.id), undefined, done))
        })
    }

    property var renewed: ({})

    /** Time that is excluded again gets a new id. An earlier undo must still find it. */
    function exclusionPath(id) {
        while (renewed[id])
            id = renewed[id]
        return "/api/clients/exclusions/" + id
    }

    function restoreTime(row) {
        whole(row, "exclusionId", range => Api.send("DELETE", exclusionPath(row.exclusionId), undefined, ok => {
                if (ok)
                    session.toast(timesOf(range) + " counts again", done => exclude({
                            from: range.from,
                            to: range.to,
                            reason: range.detail
                        }, (ok, data) => {
                            if (ok)
                                renewed[row.exclusionId] = data.id
                            done(ok, data)
                        }))
            }))
    }

    function renameClient(from, to, done) {
        const path = "/api/clients/name";
        const before = [...Settings.clientOrder]
        const put = (old, name, order, done) => Api.send("PUT", path, {
                from: old,
                to: name
            }, (ok, data) => {
                if (ok) {
                    Settings.clientOrder = order
                    clientRenamed(old, name)
                }
                reply(done, ok, data)
            })
        put(from, to, [...new Set(before.map(name => name === from ? to : name))], (ok, message, data) => {
            if (ok)
                session.toast(from + " is now " + to, done => put(to, from, before, done))
            done?.(ok, message)
        })
    }

    function assignBlock(from, to, client, project, done) {
        const path = "/api/clients/blocks";
        const time = Qt.formatTime(new Date(from), "HH:mm") + " – " + Qt.formatTime(new Date(to), "HH:mm")
        Api.send("PUT", path, [
            {
                from: from,
                to: to,
                client: client,
                project: project
            }
        ], (ok, replaced) => {
            reply(done, ok, replaced)
            if (ok)
                session.toast(time + (client ? " counts for " + label(client) : " follows the rules again"), done => Api.send("PUT", path, [
                        {
                            from: from,
                            to: to,
                            client: null
                        },
                        ...replaced], done))
        })
    }

    function deleteRule(rule, done) {
        if (!rule)
            return
        Api.send("DELETE", "/api/clients/rules/" + rule.id, undefined, (ok, data) => {
            reply(done, ok, data)
            if (ok)
                session.toast("Removed “" + rule.keyword + "” from " + label(rule.client), done => Api.send("POST", "/api/clients/rules", [
                        {
                            client: rule.client,
                            project: rule.project,
                            keyword: rule.keyword,
                            app: rule.app
                        }
                    ], done))
        })
    }

    function preview(rules, replaces, done, failed) {
        const year = lastYear()
        Api.ask("POST", "/api/clients/rules/preview", {
            from: year.from,
            to: today,
            dayStartHour: Settings.dayStartHour,
            rules: rules,
            replaces: replaces
        }, (ok, answers) => {
            if (ok)
                done(answers)
            else
                failed?.()
        })
    }

    function search(text, done) {
        const year = lastYear()
        Api.ask("GET", range("/api/clients/search", year.from, today, {
            text: text,
            limit: 12
        }), undefined, (ok, items) => done(ok ? items : []))
    }

    function narrowest(answers) {
        return [...answers].filter(answer => answer.seconds > 0).sort((a, b) => a.seconds - b.seconds)[0]
    }

    function wholeApp(item) {
        return item.domain || (item.bundleId === "offline" ? "" : item.app ?? "")
    }

    function assignMany(marks, client) {
        const wanted = marks.items.filter(item => item.client !== client)
        const items = wanted.filter(item => !item.billed)
        const left = wanted.length - items.length
        const done = ok => {
            if (ok)
                marks.clear()
        }
        if (items.length === 0) {
            if (!refuseBilled(wanted[0]))
                marks.clear()
        } else if (items[0].from || items[0].times?.length)
            assignBlocks(items, client, done, undefined, left)
        else
            assignRules(items, client, done)
    }

    function showGiven(focus) {
        const ranges = focus.given ?? []
        if (ranges.length === 0)
            return
        const seconds = ranges.reduce((sum, range) => sum + (Date.parse(range.to) - Date.parse(range.from)) / 1000, 0)
        toast(Format.duration(seconds) + " of this session counts for " + label(focus.client), done => Api.send("PUT", "/api/clients/blocks", ranges.map(range => ({
                        from: range.from,
                        to: range.to
                    })), done))
    }

    function createInvoice(invoice, done) {
        Api.send("POST", "/api/invoices", invoice, (ok, saved) => {
            reply(done, ok, saved)
            if (ok)
                session.toast("Invoice " + saved.number + " is saved and its hours are fixed", done => Api.send("DELETE", "/api/invoices/" + saved.id, undefined, done))
        }, true)
    }

    function changeInvoice(invoice, paidOn, canceled) {
        const path = "/api/invoices/" + invoice.id
        Api.send("PUT", path, {
            paidOn: paidOn,
            canceled: canceled
        }, ok => {
            if (ok)
                session.toast("Invoice " + invoice.number + (canceled ? " is canceled" : paidOn ? " is paid" : " is open"), done => Api.send("PUT", path, {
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
            session.toast("Saved in Documents", undefined)
            Desktop.openUrl("file://" + path)
        })
    }

    function invoiceState(invoice) {
        return invoice.canceled ? "Canceled" : invoice.paidOn ? "Paid" : invoice.dueOn < today ? "Overdue" : "Due " + Format.shortDate(invoice.dueOn)
    }

    function invoiceOptions(invoice) {
        const option = (label, glyph, value) => ({
                    label: label,
                    glyph: glyph,
                    value: value
                })
        const paid = option(invoice.paidOn ? "Mark as not paid" : "Mark as paid", "circle-check", () => changeInvoice(invoice, invoice.paidOn ? null : today, false))
        return [option("Save the invoice PDF again", "briefcase", () => printInvoice(invoice)), ...(invoice.canceled ? [] : [paid]), option(invoice.canceled ? "Use this invoice again" : "Cancel this invoice and reopen its hours", "x", () => changeInvoice(invoice, null, !invoice.canceled))]
    }

    function chooseForInvoice(invoice) {
        choiceRequested("Invoice " + invoice.number + ", " + invoice.client, invoiceOptions(invoice))
    }

    function projectsOf(client) {
        return [...new Set(clientRules.filter(rule => rule.client === client && rule.project).map(rule => rule.project))].sort()
    }

    function dayName() {
        return date === today ? "today" : "on " + Format.shortDate(date)
    }

    function covered(items) {
        const [item] = items
        const what = items.length > 1 ? " in " + items.length + " rows" : item.visits ? " in " + Format.plural(item.count, "short visit", "short visits") : " of “" + (title(item) || appName(item)) + "”"
        return Format.duration(items.reduce((sum, item) => sum + item.seconds, 0)) + what + " " + dayName()
    }

    /** The server takes at most 200 blocks in one request. */
    function putBlocks(blocks, done, before) {
        const known = before ?? []
        Api.send("PUT", "/api/clients/blocks", blocks.slice(0, 200), (ok, answer) => {
            const replaced = ok ? [...known, ...answer] : known
            if (ok && blocks.length > 200)
                putBlocks(blocks.slice(200), done, replaced)
            else
                done(ok, ok ? replaced : answer, replaced)
        })
    }

    /** Gives exact time on the day on screen and makes no rule. */
    function assignBlocks(items, client, done, project, left) {
        const ranges = [].concat(...items.map(item => item.times ?? [
                {
                    from: item.from,
                    to: item.to
                }
            ]))
        const message = covered(items) + (client === internalClient ? " is not client work" : " counts for " + client) + (left ? ". " + Format.plural(left, "billed row was", "billed rows were") + " left out" : "")
        putBlocks(ranges.map(range => Object.assign({
                client: client,
                project: project
            }, range)), (ok, answer, replaced) => {
            reply(done, ok, answer)
            if (ok)
                session.toast(message, done => putBlocks([...ranges, ...replaced], (ok, answer) => done(ok, answer)))
            else if (ranges.length > 200)
                putBlocks([...ranges, ...replaced], () => {})
        })
    }

    function figures(answer) {
        return Format.duration(answer.seconds) + (answer.days ? " on " + Format.plural(answer.days, "day", "days") : "")
    }

    /** Saves the rule whose figures are on screen. Asks if it takes time from another client. */
    function assignAlways(item, client, shown) {
        if (shown?.movedFrom.every(name => name === client))
            saveRule({
                client: client,
                keyword: shown.keyword
            }, shown.seconds)
        else
            assignRequested(Object.assign({}, item, {
                newClient: client,
                once: false
            }))
    }

    function narrowWords(item) {
        return keywords(item).filter(word => word !== item.domain && word !== item.app)
    }

    /** Offers one rule for each item with its figures and saves only what the user picks there. */
    function assignRules(items, client, done) {
        const found = []
        let waiting = items.length
        let left = 0
        const save = rules => Api.send("POST", "/api/clients/rules", rules.map(rule => ({
                        client: client,
                        keyword: rule.keyword
                    })), ok => {
                done(ok)
                if (ok)
                    session.toast(Format.plural(rules.length, "rule", "rules") + " added for " + label(client), done => forgetRules(rules, done))
            })
        const finish = () => {
            if (found.length === 0) {
                session.toast("Assign these one by one. Their words are too general or belong to another client", undefined)
                return
            }
            session.choiceRequested("Always match for " + label(client) + (left ? ". " + left + " need a closer look" : ""), [...(found.length > 1 ? [
                        {
                            label: "Save these " + found.length + " rules",
                            glyph: "check",
                            value: () => save(found)
                        }
                    ] : []), ...found.map(rule => ({
                            label: "“" + rule.keyword + "”",
                            detail: figures(rule),
                            glyph: "plus",
                            value: () => save([rule])
                        }))])
        }
        items.map(narrowWords).forEach(choices => {
            const next = answers => {
                const best = narrowest(answers)
                if (best && best.movedSeconds === 0 && !found.some(rule => rule.keyword.toLowerCase() === best.keyword.toLowerCase()))
                    found.push(best)
                else if (!best || best.movedSeconds > 0)
                    left += 1
                if (--waiting === 0)
                    finish()
            }
            if (choices.length === 0)
                next([])
            else
                preview(choices.map(word => ({
                            client: client,
                            keyword: word
                        })), null, next, () => next([]))
        })
    }

    function forgetRules(rules, done) {
        if (rules.length === 0)
            done(true)
        else
            forgetRule(rules[0], (ok, data) => ok ? forgetRules(rules.slice(1), done) : done(false, data))
    }

    function refuseBilled(item) {
        if (item?.billed)
            toast("This time is billed. Reopen its period in Clients, Billing to change it", undefined)
        return !!item?.billed
    }

    function assignClient(item, client) {
        if (item.client === client)
            return
        if (refuseBilled(item))
            return
        if (item.client && !item.ruleId && item.lastDate) {
            entryOpened(item)
            return
        }
        if (!item.client && (item.from || item.times?.length))
            assignBlocks([item], client)
        else
            assignRequested(Object.assign({}, item, {
                newClient: client
            }))
    }

    function assignCategories(assignments, message, previous) {
        Api.send("PUT", "/api/categories/assignments", assignments, ok => {
            if (ok)
                session.toast(message, done => Api.send("PUT", "/api/categories/assignments", previous, done))
        })
    }

    function setBreak(entry, title, blocks, done) {
        Api.send("PUT", "/api/clients/breaks/" + entry.breakId, {
            title: title,
            from: entry.from,
            to: entry.to,
            blocks: blocks
        }, done)
    }

    function describeBreak(range, title, client, project, done) {
        const block = {
            from: range.from,
            to: range.to
        }
        const blocks = client ? [Object.assign({
                client: client,
                project: project
            }, block)] : []
        setBreak(range, title, blocks, (ok, data) => {
            reply(done, ok, data)
            if (ok)
                session.toast("“" + title + "” is recorded as offline work", done => setBreak(range, null, blocks.length ? [block, ...data] : [], done))
        })
    }

    function clearBreak(item) {
        setBreak(item, null, [
            {
                from: item.from,
                to: item.to
            }
        ], (ok, replaced) => {
            if (ok)
                session.toast("Marked as away", done => setBreak(item, item.detail, replaced, done))
        })
    }

    function summarize(from, to) {
        const key = from + to
        summarizing = key
        Api.ask("POST", range("/api/insights/narrative", from, to), undefined, (ok, answer) => {
            summarizing = ""
            if (ok)
                summaries = Object.assign({}, summaries, {
                    [key]: answer
                })
        })
    }

    function writeSession(key, path) {
        writingSession = key
        Api.send("POST", path, undefined, () => writingSession = "")
    }

    function setFocus(category, focus) {
        const path = "/api/categories/" + encodeURIComponent(category)
        Api.send("PUT", path, {
            focus: focus
        }, ok => {
            if (ok)
                session.toast(category + (focus ? " is a focus category" : " is no longer a focus category"), done => Api.send("PUT", path, {
                        focus: !focus
                    }, done))
        })
    }

    function target(item) {
        return {
            kind: item.domain ? "website" : "app",
            name: item.domain || item.bundleId || item.app
        }
    }

    function assignCategory(item, category) {
        if (category === item.category)
            return
        assignCategories([Object.assign({
                category: category
            }, target(item))], "All time in " + appName(item) + " is now " + category, [Object.assign({
                category: item.category || "Other"
            }, target(item))])
    }

    function recordTitles(item, enabled) {
        const rule = Object.assign({
            enabled: !enabled
        }, target(item))
        const what = item.domain ? "Titles of " + item.domain + " and of browser windows" : "Titles of " + appName(item)
        Api.send("PUT", "/api/tracking-rules/titles", Object.assign({
            enabled: enabled
        }, target(item)), ok => {
            if (ok)
                session.toast(what + (enabled ? " are recorded again" : " are no longer recorded"), done => Api.send("PUT", "/api/tracking-rules/titles", rule, done))
        })
    }

    function canExclude(item) {
        return !!item.bundleId && !item.domain && !item.breakId && item.bundleId !== "offline"
    }

    function extensionBrowser(id) {
        const name = id.toLowerCase()
        return name.includes("brave") ? "brave" : name.includes("edge") ? "edge" : name.includes("chrom") ? "chrome" : ""
    }

    function isIgnored(item) {
        return Settings.ignoredApps.includes(item.bundleId || item.app)
    }

    function isUntitled(item) {
        const name = (target(item).name ?? "").toLowerCase()
        return untitled.some(rule => rule.appName.toLowerCase() === name && (rule.source === "browser") === !!item.domain)
    }

    function setIgnored(apps, browser, recorded, done) {
        const save = () => {
            Settings.ignoredApps = apps
            done(Settings.ignoredApps.join() === apps.join())
        }
        if (!browser)
            save()
        else
            Api.send("PUT", "/api/tracking-rules/browsers", {
                browser: browser,
                enabled: recorded
            }, (ok, answer) => ok ? save() : done(false, answer))
    }

    function ignoreApp(item, ignored) {
        const id = item.bundleId || item.app
        if (isIgnored(item) === ignored)
            return
        const before = [...Settings.ignoredApps]
        const after = ignored ? [...before, id] : before.filter(other => other !== id)
        const browser = /^(brave|chrome|chromium|msedge)-.+__/.test(id) ? "" : extensionBrowser(id)
        setIgnored(after, browser, !ignored, ok => {
            if (ok)
                session.toast(ignored ? appName(item) + " is no longer recorded" : appName(item) + " is recorded again", done => setIgnored(before, browser, ignored, done))
        })
    }
}

pragma Singleton
import QtQuick

Item {
    id: session

    property string page: "today"
    readonly property string today: dayOf(clock)
    property string date: today
    property bool followToday: true
    property date clock: new Date()
    property var summaries: ({})
    property Hint hint
    property string summarizing
    property string writingSession
    readonly property string internalClient: "Internal"

    readonly property string billedText: "This time is billed. " + (Settings.billing ? "Reopen its period in Clients, Billing to change it." : "Turn on Billing in Settings to reopen it.")

    readonly property var untitled: (trackingQuery.data ?? []).filter(rule => !rule.trackTitles)
    readonly property bool hasNoRules: rulesQuery.data?.length === 0
    readonly property bool hasRulesAnswer: rulesQuery.ready
    readonly property var clientRules: rulesQuery.data ?? []
    readonly property var categoryNames: (categoriesQuery.data ?? []).map(category => category.name)
    readonly property var focusCategories: (categoriesQuery.data ?? []).filter(category => category.focus).map(category => category.name)
    readonly property var clients: {
        const names = clientRules.map(rule => rule.client)
        return [...new Set([...names, ...(namesQuery.data ?? [])])].filter(name => name !== internalClient)
    }
    /** In 30 days. Undefined until it is known. */
    readonly property var recordedSeconds: monthQuery.data?.totalSeconds
    readonly property var sortedClients: [...clients].sort()
    readonly property var profiles: profilesQuery.data ?? []
    readonly property var knownPeriods: billedQuery.data ?? []
    /** Without Billing a billed period is not shown and stops nothing. */
    readonly property var billed: Settings.billing ? knownPeriods : []
    readonly property var activeClients: clients.filter(name => !profiles.some(profile => profile.client === name && profile.archived))
    readonly property var projects: projectsQuery.data ?? []
    readonly property var choices: [].concat(...activeClients.map(name => ["", ...projectsOf(name)].map(project => ({
                    client: name,
                    project: project
                }))))
    /** The order of the number keys. A new client comes last. */
    readonly property var keyedClients: [...new Set([...Settings.keyOrder, ...Settings.clientOrder])]
    readonly property var quickClients: keyedClients.filter(name => activeClients.includes(name)).slice(0, 9)
    readonly property bool clientsReady: rulesQuery.ready && namesQuery.ready

    signal toast(string message, var undo)
    signal problemFound(string message)
    /** A rule that can follow from the change with this undo. */
    signal offered(var undo, var offer)
    /** The change of this undo was not saved, so there is nothing to undo. */
    signal takenOff(var undo)
    signal assignRequested(var item)
    signal clientRequested(var item)
    signal workRequested
    signal categoryRequested(var item)
    signal menuRequested(var item)
    signal breakRequested(var entry)
    signal pointRequested(var point)
    signal pausesRequested
    signal ruleOpened(var rule)
    signal entryOpened(var item)
    signal privacyRequested(string question, string label, var options, var named)
    signal focusCategoriesRequested
    signal pauseRequested
    signal choiceRequested(string heading, var options)
    signal dateRequested(string question, string label, var options, var handler)
    signal clientRenamed(string from, string to)
    signal activityRequested(string start)
    signal momentRequested(string date, string instant)
    /** The part of a day between two hours, counted from the start of the day. */
    signal stretchRequested(string date, real from, real to)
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
        id: projectsQuery
        live: false
        waits: !session.hasStarted
        path: "/api/clients/projects"
    }
    Query {
        id: profilesQuery
        live: false
        path: "/api/clients/profiles"
    }
    Query {
        id: billedQuery
        live: false
        waits: !session.hasStarted && !Settings.billing
        path: "/api/clients/billed"
    }
    Query {
        id: trackingQuery
        live: false
        waits: !session.hasStarted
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
        waits: !session.hasStarted
        path: "/api/categories"
    }
    Query {
        id: monthQuery
        live: false
        waits: !session.hasStarted
        path: Settings.setupDone ? "" : session.range("/api/clients/report", session.lastMonth().from, session.today, {
            unmatchedLimit: 0
        })
    }

    /** The first frame is on screen. */
    property bool isDrawn: false
    /** What the first page does not show is asked for after it. Another page needs it sooner. */
    property bool hasStarted: false
    Timer {
        interval: session.page === "today" ? 600 : 50
        running: Api.answered
        onTriggered: session.hasStarted = true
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

    /** The server protects billed periods only while Billing is on, so it must know the switch. */
    readonly property bool isAnswered: hasStarted && Api.online && rulesQuery.confirmed
    readonly property bool usesBilling: Settings.billing
    onIsAnsweredChanged: if (isAnswered)
        Api.ask("GET", "/api/settings/billing", undefined, (ok, saved) => {
            if (ok && saved.enabled !== usesBilling)
                tellBilling(true)
        }, true)
    onUsesBillingChanged: if (isAnswered)
        tellBilling(false)

    function tellBilling(quiet) {
        Api.send("PUT", "/api/settings/billing", {
            enabled: usesBilling
        }, undefined, quiet)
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

    /** The day begins at an hour of the clock on the wall, also when it has 23 or 25 hours. */
    function dayOf(instant) {
        const time = new Date(instant)
        const date = Format.iso(time)
        return time < startOf(date) ? Format.addDays(date, -1) : date
    }

    function startOf(date) {
        const start = Format.parse(date)
        start.setHours(Settings.dayStartHour)
        return start
    }

    /** A day of the last week by its weekday, and an earlier one by its date. */
    function nameOfDay(date) {
        return date === today ? "today" : Qt.formatDate(Format.parse(date), date > Format.addDays(today, -7) ? "dddd" : "ddd d MMM")
    }

    function recentPath(path) {
        return range(path, Format.addDays(today, -14), today)
    }

    /** Days with at least a minute of unassigned time or with an open question about time without input, the newest first. */
    function openDays(days, untouched) {
        const open = {}
        for (const day of days.filter(day => !day.client && day.seconds >= 60))
            open[day.date] = {
                date: day.date,
                text: Format.duration(day.seconds)
            }
        for (const time of untouched.filter(time => time.review))
            open[time.date] = open[time.date] ?? {
                date: time.date,
                text: Format.duration(time.seconds) + " without input"
            }
        return Object.values(open).sort((a, b) => a.date < b.date ? 1 : -1)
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

    function stepDate(direction, days) {
        const next = direction === 0 ? today : Format.addDays(date, direction * days)
        date = next > today ? today : next
    }

    /** The page that opened Categories. */
    property string categoriesFrom: "settings"
    function show(name) {
        if (name === "categories" && ["settings", "insights"].includes(page))
            categoriesFrom = page
        page = name === "billing" && !Settings.billing ? "clients" : name
    }

    /** The server refuses a change of billed time with the period, and any change of a billed description. */
    function isBilledRefusal(answer) {
        return answer?.status === 409 && (answer.path === "/api/clients/timesheet/note" || knownPeriods.some(period => answer.message.startsWith(period.client + " is billed from " + period.fromDate)))
    }

    function isBilled(item) {
        return Settings.billing && !!item?.billed
    }

    /** Without Billing the reason of the server names a page that is not there. */
    function reasonOf(message, answer) {
        return !Settings.billing && isBilledRefusal(answer) ? billedText : message
    }

    function label(client) {
        return client === internalClient ? "Not client work" : client ?? ""
    }
    function fullName(client, project) {
        return label(client) + (project ? " · " + project : "")
    }
    function isClient(name) {
        return name !== "" && name !== internalClient
    }
    /** The clients in the order of their number keys, then not client work, then unassigned time. */
    function inOrder(names) {
        const rank = name => name === "" ? 2000 : name === internalClient ? 1000 : (keyedClients.indexOf(name) + 1000) % 1000
        return [...names].sort((a, b) => rank(a) - rank(b))
    }
    function projectsOf(client) {
        return projects.filter(entry => entry.client === client).map(entry => entry.project).sort()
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
        const work = block.work
        if (review?.title || review?.aiTitle || !work)
            return review?.title || review?.aiTitle || ""
        const text = title(work)
        const isNamed = text.toLowerCase().includes((label(work.client) || work.place || "").toLowerCase())
        return [isNamed && text ? "" : fullName(work.client, work.project) || work.place, text].filter(part => part).join(" · ") || appName(work)
    }
    /** A client that has no number yet has no color of its own, and never that of another one. */
    function clientColor(name) {
        const at = Settings.clientOrder.indexOf(name)
        return name === internalClient ? Theme.muted : at < 0 ? Theme.soft : Theme.clients[at % Theme.clients.length]
    }

    /** There are more clients than colors. Such a client has a line through its color. */
    function sharesColor(name) {
        return isClient(name) && Settings.clientOrder.indexOf(name) >= Theme.clients.length
    }

    function appName(item) {
        return item.domain || Desktop.app(item.bundleId ?? "", item.app, Desktop.applications).name || item.app
    }

    function title(item) {
        const detail = item.detail ?? ""
        const start = [" - ", " — "].map(dash => item.domain + dash).find(start => item.domain && detail.startsWith(start))
        const text = (start ? detail.slice(start.length) : detail).replace(/ - \d+ new items?(?= - |$)/, "")
        const last = text.match(/^(.+)\s[-–—]\s([^-–—]+)$/)
        return last && isAppName(item, last[2]) ? last[1] : text
    }

    /** The title, and the folder of the window when the title does not say it. */
    function titled(item) {
        const text = title(item)
        return !item.folder || text.toLowerCase().includes(item.folder.toLowerCase()) ? text : [text, item.folder].filter(part => part).join(" · ")
    }

    function nameOf(item) {
        return titled(item) || appName(item)
    }

    function isAppName(item, text) {
        const plain = name => (name ?? "").toLowerCase().replace(/[-_]/g, " ").trim()
        return [item.app, item.bundleId, Desktop.app(item.bundleId ?? "", item.app, Desktop.applications).name].some(name => plain(name) === plain(text))
    }

    function saveReview(path, review, before, failed) {
        Api.send("PUT", path, review, (ok, answer) => {
            if (ok)
                session.toast("Session saved", done => Api.send("PUT", path, before, done))
            else
                failed(answer)
        })
    }

    function reply(done, ok, data) {
        done?.(ok, ok ? "" : outcomeOf(data), data)
    }

    /** What happened to the data and what to do. The server's own words already say what is wrong. */
    function outcomeOf(answer) {
        const reason = reasonOf(answer.message, answer)
        const sentence = /[.!?]$/.test(reason) ? reason : reason + "."
        return answer.unsure ? sentence + " Look if it was saved before you try again." : answer.status >= 400 && answer.status < 500 ? reason : sentence + " Nothing was saved. Try again."
    }

    /** One break in the connection stops all changes that wait. It has one message. */
    function lostText(answer) {
        return answer.lost + " changes are not saved: " + answer.message + " " + (answer.wasSent ? "One of them was sent, so look if it was saved. " : "")
    }

    /** An assignment that failed is back in its list, with the client as the first choice. */
    function notSaved(what, answer) {
        if (answer.lost) {
            problemFound(lostText(answer) + "Enter on each item tries again.")
            return
        }
        const count = Given.problems.length
        const reason = reasonOf(answer.message, answer).replace(/\.$/, "")
        problemFound((count > 1 ? count + " changes are not saved: " : "Not saved: " + what + ". ") + reason + ". " + (answer.unsure ? "Look at the day first. Enter on the item tries again." : count > 1 ? "The items are back in the list. Enter on each tries again." : "It is back in the list. Enter on it tries again."))
    }

    readonly property var subjects: [["/api/clients/rules/preview", "The time of a rule could not be calculated"], ["/api/clients/rules/offer", "The answer was not saved"], ["/api/clients/rules", "The rule was not changed"], ["/api/clients/blocks", "The time was not assigned"], ["/api/clients/places", "The place was not changed"], ["/api/clients/work", "The work for a client was not changed"], ["/api/clients/entries", "The added time was not changed"], ["/api/clients/exclusions", "The excluded time was not changed"], ["/api/clients/no-input", "The time without input was not changed"], ["/api/clients/pauses", "The short pauses were not changed"], ["/api/clients/breaks", "The break was not changed"], ["/api/clients/name", "The name was not changed"], ["/api/clients/profiles", "The client was not saved"], ["/api/clients/timesheet", "The description was not saved"], ["/api/categories", "The category was not changed"], ["/api/tracking-rules", "The privacy setting was not changed"], ["/api/pomodoro", "The focus session was not changed"], ["/api/reviews", "The session was not saved"], ["/api/insights/narrative", "The summary was not written"], ["/api/clients/search", "The search did not work"], ["/api/backup", "The backup was not made"], ["/api/invoices", "The invoice was not changed"]]

    function failureText(path, isWrite, answer) {
        if (answer.lost)
            return lostText(answer) + "Try again."
        const what = subjects.find(([start]) => path.startsWith(start))?.[1] ?? (isWrite ? "Nothing was saved" : "This could not be loaded")
        const reason = reasonOf(answer.message, answer)
        if (reason === billedText)
            return reason
        return what + ". " + reason + (answer.unsure && isWrite ? " Look if it was saved before you try again." : answer.status >= 400 && answer.status < 500 ? "" : (/[.!?]$/.test(reason) ? "" : ".") + " Try again.")
    }

    function renameClient(from, to, done) {
        const path = "/api/clients/name";
        const before = [[...Settings.clientOrder], [...Settings.keyOrder]]
        const put = (old, name, orders, done) => Api.send("PUT", path, {
                from: old,
                to: name
            }, (ok, data) => {
                if (ok) {
                    [Settings.clientOrder, Settings.keyOrder] = orders
                    clientRenamed(old, name)
                }
                reply(done, ok, data)
            })
        put(from, to, before.map(order => [...new Set(order.map(name => name === from ? to : name))]), (ok, message, data) => {
            if (ok)
                session.toast(from + " is now " + to, done => put(to, from, before, done))
            done?.(ok, message)
        })
    }

    /** The clients from this key on move one key. The colors stay. */
    function giveKey(client, key) {
        const before = [...Settings.keyOrder]
        const others = keyedClients.filter(name => name !== client)
        const next = others.filter(name => activeClients.includes(name))[key - 1]
        others.splice(next ? others.indexOf(next) : others.length, 0, client)
        Settings.keyOrder = others
        toast(client + " has key " + key, done => {
            Settings.keyOrder = before
            done(true)
        })
    }

    function search(text, done) {
        const year = lastYear()
        Api.ask("GET", range("/api/clients/search", year.from, today, {
            text: text,
            limit: 12
        }), undefined, (ok, items) => done(ok ? items : []))
    }

    function dayName() {
        return date === today ? "today" : "on " + Format.shortDate(date)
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
        Api.ask("POST", path, undefined, ok => {
            writingSession = ""
            if (ok)
                Api.changed()
        })
    }
}

pragma Singleton
import QtQuick

Item {
    id: session

    property string page: "today"
    property string today: Format.iso(new Date(Date.now() - Settings.dayStartHour * 3600000))
    property string date: today
    property bool followToday: true
    property date clock: new Date()
    property var summaries: ({})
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
        for (const rule of clientRules) names.push(rule.client)
        return [...new Set(names)]
    }
    readonly property var sortedClients: [...clients].sort()
    readonly property var quickClients: clients.slice(0, 9)

    signal toast(string message, var undo)
    signal assignRequested(var item)
    signal clientRequested(var item)
    signal categoryRequested(var item)
    signal menuRequested(var item)
    signal breakRequested(var entry)
    signal ruleOpened(var rule)
    signal entryOpened(var item)
    signal privacyRequested(var options)
    signal renameRequested(string client)
    signal activityRequested(string start)

    Query { id: trackingQuery; live: false; path: "/api/tracking-rules" }
    Query { id: rulesQuery; live: false; path: "/api/clients/rules" }
    Query { id: categoriesQuery; live: false; path: "/api/categories" }
    Query { id: monthQuery; live: false; path: session.range("/api/clients/report", session.lastMonth().from, session.today) }

    Timer {
        interval: 1500
        running: Api.online
        onTriggered: Api.ask("GET", session.range("/api/clients/report", session.lastYear().from, session.today, { unmatchedLimit: 0 }), undefined, () => {})
    }

    onTodayChanged: if (followToday) date = today
    onDateChanged: followToday = date === today

    function tick() { clock = new Date(); today = Format.iso(new Date(Date.now() - Settings.dayStartHour * 3600000)) }

    function lastYear() { return { from: Format.addDays(today, -365), to: today } }

    function lastMonth() { return { from: Format.addDays(today, -29), to: today } }

    function day(path) { return path + Format.query({ date: date, dayStartHour: Settings.dayStartHour }) }

    function range(path, from, to, extra) {
        return path + Format.query(Object.assign({ from: from, to: to, dayStartHour: Settings.dayStartHour }, extra))
    }

    function stepDate(direction, days) {
        const next = direction === 0 ? today : Format.addDays(date, direction * days)
        date = next > today ? today : next
    }

    function show(name) { page = name }

    function clientColor(name) { return Theme.clients[Math.max(0, sortedClients.indexOf(name)) % Theme.clients.length] }

    function appName(item) {
        return item.domain || Desktop.app(item.bundleId ?? "", item.app).name || item.app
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
        const parts = text.split(/\s+[-–—|·•:/]\s+/).map(part => part.trim().replace(/[….]+$/, ""))
            .filter(part => part.length >= 3 && part.length <= 200 && !isAppName(item, part) && !/^\(?\d+\)?( new items?)?$/.test(part))
        const ranked = [...new Set(parts)].sort((a, b) => b.length - a.length).slice(0, 3)
        if (item.domain && !ranked.includes(item.domain)) ranked.push(item.domain)
        if (ranked.length === 0 && (item.app ?? "").length >= 2) ranked.push(item.app)
        return ranked
    }

    function saveReview(path, review, before, failed) {
        Api.send("PUT", path, review, ok => {
            if (ok) session.toast("Session saved", done => Api.send("PUT", path, before, done))
            else failed()
        })
    }

    function sameRule(rule, other) {
        return rule.keyword.toLowerCase() === other.keyword.toLowerCase()
            && (rule.app ?? "").toLowerCase() === (other.app ?? "").toLowerCase()
    }

    function saveRule(rule, seconds) {
        const replaced = clientRules.find(saved => sameRule(saved, rule))
        Api.send("POST", "/api/clients/rules", [rule], ok => {
            if (!ok) return
            session.toast("“" + rule.keyword + "” counts for " + rule.client + (seconds ? "  ·  " + Format.duration(seconds) + " in 12 months" : ""), done => {
                if (replaced)
                    Api.send("POST", "/api/clients/rules", [{ client: replaced.client, project: replaced.project, keyword: replaced.keyword, app: replaced.app }], done)
                else
                    forgetRule(rule, done)
            })
        })
    }

    function forgetRule(rule, done) {
        const saved = clientRules.find(other => sameRule(other, rule))
        if (saved) Api.send("DELETE", "/api/clients/rules/" + saved.id, undefined, done)
        else done(true)
    }

    function replaceRule(old, rule) {
        const isSame = sameRule(old, rule)
        const before = { client: old.client, project: old.project, keyword: old.keyword, app: old.app }
        Api.send("POST", "/api/clients/rules", [rule], (ok, rules) => {
            if (!ok) return
            const undo = done => Api.send("POST", "/api/clients/rules", [before], ok => {
                if (!ok || isSame) done(ok)
                else forgetRule(rule, done)
            })
            if (isSame) session.toast("Rule saved", undo)
            else Api.send("DELETE", "/api/clients/rules/" + old.id, undefined, ok => { if (ok) session.toast("Rule saved", undo) })
        })
    }

    function renameClient(from, to) {
        const path = "/api/clients/name"
        Api.send("PUT", path, { from: from, to: to }, ok => {
            if (ok) session.toast(from + " is now " + to, done => Api.send("PUT", path, { from: to, to: from }, done))
        })
    }

    function assignBlock(from, to, client, project) {
        const path = "/api/clients/blocks"
        const time = Qt.formatTime(new Date(from), "HH:mm") + " – " + Qt.formatTime(new Date(to), "HH:mm")
        Api.send("PUT", path, [{ from: from, to: to, client: client, project: project }], (ok, replaced) => {
            if (ok) session.toast(time + (client ? " counts for " + client : " follows the rules again"),
                done => Api.send("PUT", path, [{ from: from, to: to, client: null }, ...replaced], done))
        })
    }

    function deleteRule(rule) {
        if (!rule) return
        Api.send("DELETE", "/api/clients/rules/" + rule.id, undefined, ok => {
            if (ok) session.toast("Removed “" + rule.keyword + "” from " + rule.client, done =>
                Api.send("POST", "/api/clients/rules", [{ client: rule.client, project: rule.project, keyword: rule.keyword, app: rule.app }], done))
        })
    }

    function preview(rules, done) {
        const year = lastYear()
        Api.ask("POST", "/api/clients/rules/preview", { from: year.from, to: today, dayStartHour: Settings.dayStartHour, rules: rules },
            (ok, answers) => { if (ok) done(answers) })
    }

    function narrowest(answers) {
        return [...answers].filter(answer => answer.seconds > 0).sort((a, b) => a.seconds - b.seconds)[0]
    }

    function assignClient(item, client) {
        if (item.client && !item.ruleId && item.lastDate) { entryOpened(item); return }
        if (item.client) { assignRequested(Object.assign({}, item, { newClient: client })); return }
        const words = keywords(item)
        const ask = () => assignRequested(Object.assign({}, item, { newClient: client }))
        if (words.length === 0) { ask(); return }
        preview(words.map(word => ({ client: client, keyword: word })), answers => {
            const best = narrowest(answers)
            if (best && best.movedSeconds === 0) saveRule({ client: client, keyword: best.keyword }, best.seconds)
            else ask()
        })
    }

    function assignCategories(assignments, message, previous) {
        Api.send("PUT", "/api/categories/assignments", assignments, ok => {
            if (ok) session.toast(message, done => Api.send("PUT", "/api/categories/assignments", previous, done))
        })
    }

    function describeBreak(id, title, client) {
        const path = "/api/clients/breaks/" + id
        const rule = { client: client, keyword: title, app: "offline" }
        const needsRule = client && !clientRules.some(saved => sameRule(saved, rule))
        const undo = done => Api.send("PUT", path, { title: null }, ok => { if (ok && needsRule) forgetRule(rule, done); else done(ok) })
        const announce = () => session.toast("“" + title + "” is recorded as offline work", undo)
        Api.send("PUT", path, { title: title }, ok => {
            if (!ok) return
            if (needsRule) Api.send("POST", "/api/clients/rules", [rule], saved => { if (saved) announce() })
            else announce()
        })
    }

    function clearBreak(item) {
        Api.send("PUT", "/api/clients/breaks/" + item.breakId, { title: null }, ok => {
            if (ok) session.toast("Marked as away", done => Api.send("PUT", "/api/clients/breaks/" + item.breakId, { title: item.detail }, done))
        })
    }

    function summarize(from, to) {
        const key = from + to
        summarizing = key
        Api.ask("POST", range("/api/insights/narrative", from, to), undefined, (ok, answer) => {
            summarizing = ""
            if (ok) summaries = Object.assign({}, summaries, { [key]: answer })
        })
    }

    function writeSession(key, path) {
        writingSession = key
        Api.send("POST", path, undefined, () => writingSession = "")
    }

    function setFocus(category, focus) {
        const path = "/api/categories/" + encodeURIComponent(category)
        Api.send("PUT", path, { focus: focus }, ok => {
            if (ok) session.toast(category + (focus ? " counts as focus work" : " no longer counts as focus work"), done => Api.send("PUT", path, { focus: !focus }, done))
        })
    }

    function target(item) { return { kind: item.domain ? "website" : "app", name: item.domain || item.bundleId || item.app } }

    function assignCategory(item, category) {
        assignCategories([Object.assign({ category: category }, target(item))], "All time in " + appName(item) + " is now " + category,
            [Object.assign({ category: item.category || "Other" }, target(item))])
    }

    function recordTitles(item, enabled) {
        const rule = Object.assign({ enabled: !enabled }, target(item))
        const what = item.domain ? "Titles of " + item.domain + " and of browser windows" : "Titles of " + appName(item)
        Api.send("PUT", "/api/tracking-rules/titles", Object.assign({ enabled: enabled }, target(item)), ok => {
            if (ok) session.toast(what + (enabled ? " are recorded again" : " are no longer recorded"),
                done => Api.send("PUT", "/api/tracking-rules/titles", rule, done))
        })
    }

    function isIgnored(item) { return Settings.ignoredApps.includes(item.bundleId || item.app) }

    function isUntitled(item) {
        const name = (target(item).name ?? "").toLowerCase()
        return untitled.some(rule => rule.appName.toLowerCase() === name && (rule.source === "browser") === !!item.domain)
    }

    function ignoreApp(item, ignored) {
        const id = item.bundleId || item.app
        if (isIgnored(item) === ignored) return
        const before = [...Settings.ignoredApps]
        Settings.ignoredApps = ignored ? [...Settings.ignoredApps, id] : Settings.ignoredApps.filter(other => other !== id)
        if (Settings.ignoredApps.includes(id) !== ignored) return
        session.toast(ignored ? appName(item) + " is no longer recorded" : appName(item) + " is recorded again",
            done => { Settings.ignoredApps = before; done(Settings.ignoredApps.length === before.length) })
    }
}

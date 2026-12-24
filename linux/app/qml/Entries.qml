pragma Singleton
import QtQuick

Item {
    id: root

    property var renewed: ({})

    Connections {
        target: Api
        function onBaseUrlChanged() {
            root.renewed = {}
        }
    }

    /** The latest break or free time of 5 minutes or more. Free time after the last entry counts only until now. */
    function latestGap(log, now) {
        const found = []
        const take = (from, to) => {
            if (Date.parse(to) - Date.parse(from) >= 300000)
                found.push({
                    from: from,
                    to: to
                })
        }
        let at = log[0]?.from
        for (const entry of log) {
            take(at, entry.from)
            if (entry.away)
                take(entry.from, entry.to)
            if (Date.parse(entry.to) > Date.parse(at))
                at = entry.to
        }
        if (now && at)
            take(at, now.toISOString())
        return found.pop() ?? null
    }

    function addEntry(entry, done) {
        Api.send("POST", "/api/clients/entries", entry, (ok, data) => {
            Session.reply(done, ok, data)
            if (!ok)
                return
            Session.toast("Added “" + entry.title + "”", undoEntry(data))
        }, true)
    }

    function undoEntry(answer) {
        return done => Api.send("POST", "/api/clients/entries/undo", answer, done)
    }

    function changeEntry(id, entry, done) {
        Api.send("PUT", "/api/clients/entries/" + id, entry, (ok, data) => {
            Session.reply(done, ok, data)
            if (ok)
                Session.toast("Saved “" + entry.title + "”", undoEntry(data))
        }, true)
    }

    function deleteEntry(item) {
        Api.send("DELETE", "/api/clients/entries/" + item.entryId, undefined, (ok, data) => {
            if (ok)
                Session.toast("Deleted “" + item.detail + "”, " + timesOf(data.entries[0]), undoEntry(data))
        })
    }

    /** The log cuts long rows at the start of the day and between clients. This puts one back together from the days around it. */
    function whole(item, key, done) {
        const logs = []
        const days = [-1, 0, 1].map(shift => Format.addDays(Session.date, shift))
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
            Session.reply(done, ok, data)
            if (ok)
                Session.toast(timesOf(range) + " is excluded  ·  " + Format.duration(data.seconds), done => Api.send("DELETE", exclusionPath(data.id), undefined, done))
        })
    }

    /** Time that is excluded again gets a new id. An earlier undo must still find it. */
    function exclusionPath(id) {
        while (renewed[id])
            id = renewed[id]
        return "/api/clients/exclusions/" + id
    }

    function restoreTime(row) {
        whole(row, "exclusionId", range => Api.send("DELETE", exclusionPath(row.exclusionId), undefined, ok => {
                if (ok)
                    Session.toast(timesOf(range) + " counts again", done => exclude({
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
            Session.reply(done, ok, data)
            if (ok)
                Session.toast("“" + title + "” is recorded as offline work", done => setBreak(range, null, blocks.length ? [block, ...data] : [], done))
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
                Session.toast("Marked as away", done => setBreak(item, item.detail, replaced, done))
        })
    }

    function answer(key) {
        const oldest = Format.addDays(Session.today, -60)
        const known = Object.assign({}, Settings.answered)
        for (const day of Object.keys(known))
            if (day < oldest)
                delete known[day]
        known[Session.date] = [...(known[Session.date] ?? []), key]
        Settings.answered = known
    }

    function takeBack(date, key) {
        Settings.answered = Object.assign({}, Settings.answered, {
            [date]: (Settings.answered[date] ?? []).filter(other => other !== key)
        })
    }
}

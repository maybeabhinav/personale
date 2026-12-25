pragma Singleton
import QtQuick

Item {
    id: root

    property var renewed: ({})
    /** In seconds. Less time away is no gap in the day. */
    readonly property int shortestAway: 300

    Connections {
        target: Api
        function onBaseUrlChanged() {
            root.renewed = {}
        }
    }

    readonly property int longestOffer: 3600000

    /** The latest break between two entries of 5 minutes or more. Without one, today, the free time after the last entry, at most the hour that ends now. The whole gap starts at "since". */
    function latestGap(log, now) {
        const found = []
        const take = (from, to) => {
            if (Date.parse(to) - Date.parse(from) >= shortestAway * 1000)
                found.push({
                    from: from,
                    to: to
                })
        }
        const rows = log.filter(entry => !entry.point)
        const last = rows.reduce((last, entry) => entry.away ? last : Math.max(last, Date.parse(entry.to)), 0)
        let at = rows[0]?.from
        for (const entry of rows.filter(entry => !now || Date.parse(entry.from) < last)) {
            take(at, entry.from)
            if (entry.away)
                take(entry.from, entry.to)
            if (Date.parse(entry.to) > Date.parse(at))
                at = entry.to
        }
        if (found.length || !now || !last || now - last < shortestAway * 1000)
            return found.pop() ?? null
        return {
            from: new Date(Math.max(last, now - longestOffer)).toISOString(),
            to: now.toISOString(),
            since: new Date(last).toISOString()
        }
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

    /** The log cuts long rows at the start of the day and between clients. This is the uncut time. */
    function whole(item) {
        return Object.assign({}, item, {
            from: item.entryFrom ?? item.exclusionFrom,
            to: item.entryTo ?? item.exclusionTo
        })
    }

    function timesOf(range) {
        return Format.timeOf(range.from) + " – " + Format.timeOf(range.to)
    }

    /** The parts of a row in which nobody touched the computer, as long as the owner did not say what they were. */
    function untouchedIn(row) {
        const found = []
        for (const part of (row.noInput ?? []).filter(part => !part.answer)) {
            const [from, to] = [Math.max(Date.parse(part.from), Date.parse(row.from)), Math.min(Date.parse(part.to), Date.parse(row.to))]
            const last = found[found.length - 1]
            if (last?.id === part.id && from - last.to < 60000)
                last.to = to
            else if (from < to)
                found.push({
                    id: part.id,
                    from: from,
                    to: to
                })
        }
        return found.filter(part => part.to - part.from >= 60000)
    }

    function partsText(parts) {
        return parts.map(timesOf).join(", ")
    }

    /** "put" gives the value from before to its callback. One undo puts that back. */
    function giveAnswers(answers, value, put, failed) {
        let before = null
        const undo = done => {
            change.isTakenBack = true
            Given.put([], finish => Given.afterwards(change, () => change.revision < 0 ? finish(true) : put(before, finish)), done, "undo")
        }
        const change = Given.put([], finish => put(value, (ok, data) => {
                before = data
                finish(ok, data)
            }), ok => {
            if (!ok && !change.isTakenBack)
                failed(undo)
        }, "", answers)
        return undo
    }

    /** "there" keeps the time and "break" excludes it. */
    function answerInput(time, answer) {
        const put = (value, done) => Api.send("PUT", "/api/clients/no-input/" + time.id, {
                answer: value
            }, (ok, data) => done(ok, ok ? data.answer : data))
        const undo = giveAnswers({
            ["input" + time.id]: true
        }, answer, put, Session.takenOff)
        Session.toast(timesOf(time) + (answer === "break" ? " was a break  ·  " + Format.duration(time.seconds) + " does not count" : " stays in your recorded time"), undo)
    }

    /** Each pause goes to the client that "ownerOf" names, or stays a break. The pauses of one item have one message and one undo. */
    function answerPauses(pauses, ownerOf) {
        const answers = {}
        const given = pauses[0].bundle?.given ?? {}
        for (const pause of pauses) {
            const owner = ownerOf(pause)
            answers["pause" + pause.id] = {
                client: owner?.client ?? null,
                project: owner?.project || null,
                isBreak: !owner
            }
            given[pause.id] = {
                name: owner ? Session.fullName(owner.client, owner.project) : "",
                seconds: pause.seconds
            }
        }
        const undo = giveAnswers(answers, pauses.map(pause => {
            const answer = answers["pause" + pause.id]
            return answer.isBreak ? {
                id: pause.id,
                answer: "break"
            } : {
                id: pause.id,
                answer: "work",
                client: answer.client,
                project: answer.project
            }
        }), (value, done) => Api.send("PUT", "/api/clients/pauses", value, done), undo => {
            if (pauses[0].bundle)
                pauses.forEach(pause => delete given[pause.id])
            else
                Session.takenOff(undo)
        })
        Session.toast(pausesText(Object.values(given)), pauses[0].bundle ? Rules.undoOf(pauses[0].bundle, undo) : undo)
    }

    /** The counted time first, then what stays as it was. */
    function pausesText(given) {
        const counted = given.filter(pause => pause.name)
        const kept = given.length - counted.length
        const time = counted.reduce((sum, pause) => sum + pause.seconds, 0)
        return [counted.length ? Format.duration(time) + " in " + Format.plural(counted.length, "short pause", "short pauses") + " counts for " + Format.list([...new Set(counted.map(pause => pause.name))]) : "", kept ? Format.plural(kept, "short pause stays a break", "short pauses stay breaks") : ""].filter(part => part).join("  ·  ")
    }

    /** Those with the same client and project before and after them. */
    function pausesOfOne(item) {
        return item.parts.filter(pause => pause.suggestion)
    }

    function countText(pauses) {
        const names = [...new Set(pauses.map(pause => Session.fullName(pause.suggestion.client, pause.suggestion.project)))]
        return "Count " + Format.plural(pauses.length, "pause", "pauses") + "  ·  " + Format.duration(pauses.reduce((sum, pause) => sum + pause.seconds, 0)) + " for " + Format.list(names)
    }

    function sidesOf(pause, nameOf) {
        const [before, after] = [pause.before, pause.after].map(nameOf)
        return before === after ? before + " before and after" : before + " before, " + after + " after"
    }

    /** Visits of one window with less than a minute between them are one row. */
    function joined(entries) {
        const rows = []
        for (const entry of entries) {
            const last = rows[rows.length - 1]
            const isSame = last && !last.away && !entry.away && !last.point && !entry.point && !last.excluded && !entry.excluded && last.client === entry.client && last.project === entry.project && last.app === entry.app && last.breakId === entry.breakId && last.bundleId === entry.bundleId && last.domain === entry.domain && last.assigned === entry.assigned && Session.isBilled(last) === Session.isBilled(entry) && last.folder === entry.folder && last.threadId === entry.threadId && Session.title(last) === Session.title(entry) && Date.parse(entry.from) - Date.parse(last.to) < 60000
            if (isSame)
                rows[rows.length - 1] = Object.assign({}, last, {
                    to: entry.to,
                    seconds: last.seconds + entry.seconds,
                    noInput: [...(last.noInput ?? []), ...(entry.noInput ?? [])]
                })
            else
                rows.push(entry)
        }
        return rows
    }

    /** The rows of a minute or more before and after the longest time of an item, with that time between them. */
    function around(entry, log, count) {
        const main = longestOf(entry)
        const [start, end] = [Date.parse(main.from), Date.parse(main.to)]
        const rows = joined(log.filter(row => !row.point)).filter(row => row.seconds >= 60)
        const middle = Object.assign({}, entry, {
            from: main.from,
            to: main.to,
            seconds: (end - start) / 1000,
            isChosen: true
        })
        return [...rows.filter(row => Date.parse(row.to) <= start).slice(-count), middle, ...rows.filter(row => Date.parse(row.from) >= end).slice(0, count)]
    }

    function longestOf(entry) {
        return entry.times?.length ? [...entry.times].sort((a, b) => Date.parse(b.to) - Date.parse(b.from) - Date.parse(a.to) + Date.parse(a.from))[0] : entry
    }

    /** The clients that are at most 15 minutes away from the longest time of an item. */
    function nearTo(entry, log) {
        if (!entry || entry.visits || entry.pauses || entry.group || entry.excluded || entry.untouched)
            return ""
        const main = longestOf(entry)
        const isNear = (from, to) => Date.parse(to) >= Date.parse(from) && Date.parse(to) - Date.parse(from) <= 900000
        const others = log.filter(other => other.client && !other.away && !other.point)
        const before = [...others].reverse().find(other => isNear(other.to, main.from))
        const after = others.find(other => isNear(main.to, other.from))
        const sides = [...new Set([before, after].filter(other => other).map(other => Session.label(other.client)))]
        return sides.length === 2 ? "between " + sides.join(" and ") : sides.length ? "next to " + sides[0] : ""
    }

    function placeOf(entry, log) {
        const near = nearTo(entry, log)
        if (!entry || entry.visits || entry.pauses || entry.away || entry.point || entry.untouched)
            return Format.sentence(near)
        return [(entry.times?.length > 1 ? "Longest " : "") + timesOf(longestOf(entry)), near].filter(part => part).join(", ")
    }

    function excludedText(row) {
        return ["Excluded " + timesOf(row), Format.duration(row.seconds), row.detail].filter(part => part).join("  ·  ")
    }

    function canExcludeTime(item) {
        return !!item?.from && !item.away && !item.excluded && !item.entryId && !Session.isBilled(item)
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
        const range = whole(row)
        Api.send("DELETE", exclusionPath(row.exclusionId), undefined, ok => {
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
            Session.reply(done, ok, data)
            if (ok)
                Session.toast("“" + title + "” is recorded as offline work", done => setBreak(range, null, blocks.length ? [block, ...data] : [], done))
        })
    }

    function clearBreak(item) {
        const entry = whole(item)
        setBreak(entry, null, [
            {
                from: entry.from,
                to: entry.to
            }
        ], (ok, replaced) => {
            if (ok)
                Session.toast("Marked as away", done => setBreak(entry, entry.detail, replaced, done))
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

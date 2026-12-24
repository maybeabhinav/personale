pragma Singleton
import QtQuick

QtObject {
    readonly property int mostBlocks: 2000

    function keywords(item) {
        const text = Session.title(item)
        const parts = text.split(/\s+[-–—|·•:/]\s+/).map(part => part.trim().replace(/[….]+$/, "")).filter(part => part.length >= 3 && part.length <= 200 && !Session.isAppName(item, part) && !/^\(?\d+\)?( new items?)?$/.test(part))
        const ranked = [...new Set(parts)].sort((a, b) => b.length - a.length).slice(0, 3)
        if (!/^[~\/._-]*$/.test(item.folder ?? "") && !ranked.includes(item.folder))
            ranked.push(item.folder)
        if (item.domain && !ranked.includes(item.domain))
            ranked.push(item.domain)
        if (ranked.length === 0 && (item.app ?? "").length >= 2)
            ranked.push(item.app)
        return ranked
    }

    /** The server groups open time by these values, so one item and its parts have one key. */
    function itemKey(item) {
        return [item.app, item.bundleId, item.domain, item.detail, item.category, item.folder].join("\n")
    }

    function sameRule(rule, other) {
        return rule.keyword.toLowerCase() === other.keyword.toLowerCase() && (rule.app ?? "").toLowerCase() === (other.app ?? "").toLowerCase()
    }

    /** The item shows its new client at once, before the server has read the rule. */
    function saveRule(rule, seconds, done, item) {
        const replaced = Session.clientRules.find(saved => sameRule(saved, rule))
        const moves = item ? movesOf(item, rule.client, rule.project) : []
        const undoRule = done => {
            if (change.revision < 0)
                done(true)
            else if (replaced)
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
        }
        const undo = done => {
            change.isTakenBack = true
            Given.put(moves.map(reversed), finish => Given.afterwards(change, () => undoRule(finish)), done, "undo")
        }
        const change = Given.put(moves, finish => Api.send("POST", "/api/clients/rules", [rule], finish), (ok, answer) => {
            if (!ok && !change.isTakenBack)
                Session.takenOff(undo)
            Session.reply(done, ok, answer)
        }, "rule")
        Session.toast("“" + rule.keyword + "” counts for " + Session.fullName(rule.client, rule.project) + (seconds ? "  ·  " + Format.duration(seconds) + " in 12 months" : ""), undo)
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

    function forgetRules(rules, done) {
        if (rules.length === 0)
            done(true)
        else
            forgetRule(rules[0], (ok, data) => ok ? forgetRules(rules.slice(1), done) : done(false, data))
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
            Session.reply(done, ok, data)
            if (ok)
                Session.toast("Rule saved", done => Api.send("PUT", path, before, done))
        })
    }

    function deleteRule(rule, done) {
        if (!rule)
            return
        Api.send("DELETE", "/api/clients/rules/" + rule.id, undefined, (ok, data) => {
            Session.reply(done, ok, data)
            if (ok)
                Session.toast("Removed “" + rule.keyword + "” from " + Session.label(rule.client), done => Api.send("POST", "/api/clients/rules", [
                        {
                            client: rule.client,
                            project: rule.project,
                            keyword: rule.keyword,
                            app: rule.app
                        }
                    ], done))
        })
    }

    function addClients(names, done) {
        const rules = names.map(name => ({
                    client: name,
                    keyword: name
                }))
        Api.send("POST", "/api/clients/rules", rules, ok => {
            if (!ok)
                return
            done?.()
            Session.toast("Added " + names.join(", "), done => forgetRules(rules, done))
        })
    }

    function preview(rules, replaces, done, failed) {
        const year = Session.lastYear()
        Api.ask("POST", "/api/clients/rules/preview", {
            from: year.from,
            to: Session.today,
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

    function figures(answer) {
        return Format.duration(answer.seconds) + (answer.days ? " on " + Format.plural(answer.days, "day", "days") : "")
    }

    function narrowest(answers) {
        return [...answers].filter(answer => answer.seconds > 0).sort((a, b) => a.seconds - b.seconds)[0]
    }

    /** A folder is one project, so it says more than a title. The words of a rule never take time from another client unasked. */
    function best(item, answers) {
        return answers.find(answer => answer.keyword === item.folder && answer.seconds > 0 && answer.movedSeconds === 0) ?? narrowest(answers)
    }

    function wordsOf(item, keyword) {
        return keyword === item.folder ? "everything in “" + keyword + "”" : "“" + keyword + "”"
    }

    /** The client that Enter gives: the choice that was not saved, or else the suggestion of the server. */
    function offerOf(item) {
        return Given.failureOf(item) ?? (item?.client ? null : item?.suggestion ?? null)
    }

    function suggested(item) {
        const found = offerOf(item)
        return found ? Session.fullName(found.client, found.project) : ""
    }

    function evidence(item) {
        const offer = offerOf(item)
        return !offer ? "" : offer.problem ? "Not saved for " + suggested(item) + ". " + offer.problem : suggested(item) + ", as on " + Format.plural(offer.days, "day", "days") + ": " + offer.why
    }

    function narrowWords(item) {
        return keywords(item).filter(word => word !== item.domain && word !== item.app)
    }

    function wholeApp(item) {
        return item.domain || (item.bundleId === "offline" ? "" : item.app ?? "")
    }

    function covered(items) {
        const [item] = items
        const what = items.length > 1 ? " in " + items.length + " rows" : item.visits ? " in " + Format.plural(item.count, "short visit", "short visits") : " of “" + Session.nameOf(item) + "”"
        return Format.duration(items.reduce((sum, item) => sum + item.seconds, 0)) + what + " " + Session.dayName()
    }

    /** The server takes at most 2000 blocks in one request. */
    function putBlocks(blocks, done, before) {
        const known = before ?? []
        Api.send("PUT", "/api/clients/blocks", blocks.slice(0, mostBlocks), (ok, answer) => {
            const replaced = ok ? [...known, ...answer] : known
            if (ok && blocks.length > mostBlocks)
                putBlocks(blocks.slice(mostBlocks), done, replaced)
            else
                done(ok, ok ? replaced : answer, replaced)
        }, true)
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
            Session.reply(done, ok, replaced)
            if (ok)
                Session.toast(time + (client ? " counts for " + Session.label(client) : " follows the rules again"), done => Api.send("PUT", path, [
                        {
                            from: from,
                            to: to,
                            client: null
                        },
                        ...replaced], done))
        })
    }

    function rangesOf(item) {
        return item.times ?? [
            {
                from: item.from,
                to: item.to
            }
        ]
    }

    /** The short visits of a day are one item with many owners of its time. */
    function movesOf(item, client, project) {
        const owner = {
            client: client,
            project: project || null,
            assigned: true,
            ruleId: null,
            keyword: null,
            suggestion: null
        }
        return (item.entries ?? [item]).map(entry => ({
                    item: entry,
                    times: rangesOf(entry),
                    client: client,
                    project: project || null,
                    owner: owner,
                    before: entry
                }))
    }

    function reversed(move) {
        const before = move.before
        return Object.assign({}, move, {
            client: before.client ?? null,
            project: before.project ?? null,
            before: move,
            owner: {
                client: before.client ?? null,
                project: before.project ?? null,
                assigned: !!before.assigned,
                ruleId: before.ruleId ?? null,
                keyword: before.keyword ?? null,
                suggestion: before.suggestion ?? null
            }
        })
    }

    /** Gives exact time on the day on screen and makes no rule. */
    function assignBlocks(items, client, done, project, left) {
        const message = covered(items) + (client === Session.internalClient ? " is not client work" : " counts for " + Session.fullName(client, project)) + (left ? ". " + Format.plural(left, "billed row was", "billed rows were") + " left out" : "")
        give([].concat(...items.map(item => movesOf(item, client, project))), message, covered(items) + (client === Session.internalClient ? " as not client work" : " for " + Session.fullName(client, project)), done)
    }

    /** Each item goes to its own client. One undo takes all of it back. */
    function takeAll(items) {
        const names = [...new Set(items.map(suggested))].join(", ")
        const what = totalOf(items) + " " + Session.dayName()
        give([].concat(...items.map(item => {
            const offer = offerOf(item)
            return movesOf(item, offer.client, offer.project)
        })), what + " counts for " + names, what + " for " + names)
    }

    function totalOf(items) {
        return Format.duration(items.reduce((sum, item) => sum + item.seconds, 0)) + " in " + Format.plural(items.length, "item", "items")
    }

    function give(moves, message, what, done) {
        const blocks = [].concat(...moves.map(move => move.times.map(time => ({
                            client: move.client,
                            project: move.project,
                            from: time.from,
                            to: time.to
                        }))))
        const ranges = blocks.map(block => ({
                    from: block.from,
                    to: block.to
                }))
        let replaced = []
        const send = finish => putBlocks(blocks, (ok, answer, known) => {
            replaced = known
            if (!ok && blocks.length > mostBlocks)
                putBlocks([...ranges, ...replaced], () => finish(ok, answer))
            else
                finish(ok, answer)
        })
        const undo = done => {
            change.isTakenBack = true
            Given.put(moves.map(reversed), finish => Given.afterwards(change, () => change.revision < 0 ? finish(true) : putBlocks([...ranges, ...replaced], finish)), (ok, answer) => {
                if (!ok)
                    done(false, answer)
            }, "undo")
            done(true)
        }
        const change = Given.put(moves, send, (ok, answer) => {
            if (!ok && !change.isTakenBack) {
                Session.takenOff(undo)
                Session.notSaved(what, answer)
            }
            Session.reply(done, ok, answer)
        })
        Session.toast(message, undo)
    }

    function clearBlocks(ranges, done) {
        putBlocks(ranges.map(range => ({
                    from: range.from,
                    to: range.to
                })), (ok, answer) => done(ok, answer))
    }

    function refuseBilled(item) {
        if (Session.isBilled(item))
            Session.toast(Session.billedText, undefined)
        return Session.isBilled(item)
    }

    /** A row that knows its time gets exact time. Other rows need a rule. */
    function isTimed(item) {
        return !!item.from || !!item.times?.length
    }

    /** A number key names no project, so it leaves a row of its client alone. */
    function isGiven(item, client, project) {
        return item.client === client && (project === undefined || (item.project ?? "") === project)
    }

    function assignClient(item, client, project) {
        if (isGiven(item, client, project))
            return
        if (refuseBilled(item))
            return
        if (isTimed(item))
            assignBlocks([item], client, undefined, project)
        else if (item.client && !item.ruleId && item.lastDate)
            Session.entryOpened(item)
        else
            Session.assignRequested(Object.assign({}, item, {
                newClient: client,
                newProject: project
            }))
    }

    /** Enter on a row: its suggested client for the shown time, or else the choice of a client. */
    function settle(item) {
        const offer = offerOf(item)
        if (offer)
            assignClient(item, offer.client, offer.project ?? "")
        else
            Session.assignRequested(item)
    }

    function assignMany(marks, client, project) {
        const wanted = marks.items.filter(item => !isGiven(item, client, project))
        const items = wanted.filter(item => !Session.isBilled(item))
        const left = wanted.length - items.length
        const done = ok => {
            if (ok)
                marks.clear()
        }
        if (items.length === 0) {
            if (!refuseBilled(wanted[0]))
                marks.clear()
        } else if (isTimed(items[0])) {
            const keys = marks.keys
            assignBlocks(items, client, ok => {
                if (!ok)
                    marks.keys = Object.assign({}, keys, marks.keys)
            }, project, left)
            marks.clear()
        } else
            assignRules(items, client, done, project)
    }

    /** Saves the rule whose figures are on screen. Asks if it takes time from another client. */
    function assignAlways(item, client, shown, project) {
        if (shown?.movedFrom.every(name => name === client))
            saveRule({
                client: client,
                project: project || null,
                keyword: shown.keyword
            }, shown.seconds, undefined, item)
        else
            Session.assignRequested(Object.assign({}, item, {
                newClient: client,
                newProject: project,
                once: false
            }))
    }

    /** Offers one rule for each item with its figures and saves only what the user picks there. */
    function assignRules(items, client, done, project) {
        const found = []
        let waiting = items.length
        let left = 0
        const save = rules => Api.send("POST", "/api/clients/rules", rules.map(rule => ({
                        client: client,
                        project: project || null,
                        keyword: rule.keyword
                    })), ok => {
                done(ok)
                if (ok)
                    Session.toast(Format.plural(rules.length, "rule", "rules") + " added for " + Session.fullName(client, project), done => forgetRules(rules, done))
            })
        const finish = () => {
            if (found.length === 0) {
                Session.toast("Assign these one by one. Their words are too general or belong to another client", undefined)
                return
            }
            Session.choiceRequested("Always match for " + Session.fullName(client, project) + (left ? ". " + left + " need a closer look" : ""), [...(found.length > 1 ? [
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
        items.forEach(item => {
            const choices = narrowWords(item)
            const next = answers => {
                const rule = best(item, answers)
                if (rule && rule.movedSeconds === 0 && !found.some(other => other.keyword.toLowerCase() === rule.keyword.toLowerCase()))
                    found.push(rule)
                else if (!rule || rule.movedSeconds > 0)
                    left += 1
                if (--waiting === 0)
                    finish()
            }
            if (choices.length === 0)
                next([])
            else
                preview(choices.map(word => ({
                            client: client,
                            project: project || null,
                            keyword: word
                        })), null, next, () => next([]))
        })
    }
}

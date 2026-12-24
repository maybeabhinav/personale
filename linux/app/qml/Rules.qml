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

    function saveRule(rule, seconds, done) {
        const replaced = Session.clientRules.find(saved => sameRule(saved, rule))
        Api.send("POST", "/api/clients/rules", [rule], (ok, data) => {
            Session.reply(done, ok, data)
            if (!ok)
                return
            Session.toast("“" + rule.keyword + "” counts for " + Session.fullName(rule.client, rule.project) + (seconds ? "  ·  " + Format.duration(seconds) + " in 12 months" : ""), done => {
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

    function suggested(item) {
        const found = item?.client ? null : item?.suggestion
        return found ? Session.fullName(found.client, found.project) : ""
    }

    function evidence(item) {
        return suggested(item) ? suggested(item) + ", as on " + Format.plural(item.suggestion.days, "day", "days") + ": " + item.suggestion.why : ""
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

    /** Gives exact time on the day on screen and makes no rule. */
    function assignBlocks(items, client, done, project, left) {
        const message = covered(items) + (client === Session.internalClient ? " is not client work" : " counts for " + Session.fullName(client, project)) + (left ? ". " + Format.plural(left, "billed row was", "billed rows were") + " left out" : "")
        give([].concat(...items.map(rangesOf)).map(range => Object.assign({
                client: client,
                project: project || null
            }, range)), message, done)
    }

    /** Each item goes to its own suggested client. One undo takes all of it back. */
    function takeAll(items) {
        const names = [...new Set(items.map(suggested))]
        const blocks = [].concat(...items.map(item => rangesOf(item).map(range => Object.assign({
                    client: item.suggestion.client,
                    project: item.suggestion.project ?? null
                }, range))))
        give(blocks, totalOf(items) + " " + Session.dayName() + " counts for " + names.join(", "))
    }

    function totalOf(items) {
        return Format.duration(items.reduce((sum, item) => sum + item.seconds, 0)) + " in " + Format.plural(items.length, "item", "items")
    }

    function give(blocks, message, done) {
        const ranges = blocks.map(block => ({
                    from: block.from,
                    to: block.to
                }))
        putBlocks(blocks, (ok, answer, replaced) => {
            Session.reply(done, ok, answer)
            if (ok)
                Session.toast(message, done => putBlocks([...ranges, ...replaced], (ok, answer) => done(ok, answer)))
            else if (ranges.length > mostBlocks)
                putBlocks([...ranges, ...replaced], () => {})
        })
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
        if (suggested(item))
            assignClient(item, item.suggestion.client, item.suggestion.project ?? "")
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
        } else if (isTimed(items[0]))
            assignBlocks(items, client, done, project, left)
        else
            assignRules(items, client, done, project)
    }

    /** Saves the rule whose figures are on screen. Asks if it takes time from another client. */
    function assignAlways(item, client, shown, project) {
        if (shown?.movedFrom.every(name => name === client))
            saveRule({
                client: client,
                project: project || null,
                keyword: shown.keyword
            }, shown.seconds)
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

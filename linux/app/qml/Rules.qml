pragma Singleton
import QtQuick

QtObject {
    readonly property int mostBlocks: 2000

    function keywords(item) {
        const text = Session.title(item)
        const parts = text.split(/\s+[-–—|·•:/]\s+/).map(part => part.trim().replace(/[….]+$/, "")).filter(part => part.length >= 3 && part.length <= 200 && !Session.isAppName(item, part) && !/^\(?\d+\)?( new items?)?$/.test(part))
        const place = placeOf(item)?.name.toLowerCase()
        const ranked = [...new Set(parts)].filter(part => part.toLowerCase() !== place).sort((a, b) => b.length - a.length).slice(0, 3)
        if (item.domain && !ranked.includes(item.domain))
            ranked.push(item.domain)
        if (ranked.length === 0 && (item.app ?? "").length >= 2)
            ranked.push(item.app)
        return ranked
    }

    /** The project of a T3 Code thread, or the folder of a window. */
    function placeOf(item) {
        const place = item.place ?? {
            name: item.folder ?? "",
            shared: false
        }
        return /^[~\/._-]*$/.test(place.name) ? null : place
    }

    /** Stands for all work in a project or folder, without a time. */
    function wholePlace(name) {
        return {
            heading: "Everything in “" + name + "”",
            place: {
                name: name,
                shared: false
            },
            isPlace: true,
            once: false
        }
    }

    /** What can name the client besides the words: the whole project or folder first, then the thread. */
    function evidenceOf(item) {
        const place = placeOf(item)
        return [...(place ? [
                    {
                        keyword: place.name,
                        scope: "project"
                    }
                ] : []), ...(item.threadId ? [
                    {
                        keyword: item.threadId,
                        scope: "thread"
                    }
                ] : [])]
    }

    /** The server groups open time by these values, so one item and its parts have one key. */
    function itemKey(item) {
        return [item.app, item.bundleId, item.domain, item.detail, item.category, item.folder, item.threadId].join("\n")
    }

    /** The same work can have another count in its title, or another category. */
    function workOf(item) {
        return [item.app, item.domain, item.folder, Session.title(item)].join("\n")
    }

    /** The times of this work without a client on each day of the week on screen, or null when a day could not be read. */
    function askOpenDays(item, done) {
        const [monday, work, known] = [Format.week(Session.date), workOf(item), Api.revision()]
        const dates = [0, 1, 2, 3, 4, 5, 6].map(day => Format.addDays(monday, day)).filter(date => date <= Session.today)
        const days = []
        let waiting = dates.length
        dates.forEach((date, at) => Api.ask("GET", Session.day("/api/clients/log", date), undefined, (ok, log) => {
                days[at] = !ok ? null : Given.onLog(log, known).filter(row => !row.client && !row.away && !row.excluded && !row.point && workOf(row) === work && (row.threadId ?? "") === (item.threadId ?? "")).map(row => Object.assign({
                        date: date
                    }, row))
                if (--waiting === 0)
                    done(days.includes(null) ? null : [].concat(...days))
            }))
    }

    function daysOf(rows) {
        return [...new Set(rows.map(row => Qt.formatDate(Format.parse(row.date), "ddd")))].join(", ")
    }

    /** The server keeps one rule for the same words and the same app, never client work or not. */
    function sameRule(rule, other) {
        const kindOf = one => isNever(one) || one.scope === "fallback" ? "" : one.scope ?? ""
        return rule.keyword.toLowerCase() === other.keyword.toLowerCase() && (rule.app ?? "").toLowerCase() === (other.app ?? "").toLowerCase() && kindOf(rule) === kindOf(other)
    }

    function bodyOf(rule) {
        return {
            client: rule.client,
            project: rule.project || null,
            keyword: rule.keyword,
            app: rule.app ?? null,
            scope: rule.scope ?? null
        }
    }

    function textOf(rule, item) {
        if (rule.scope === "thread")
            return rule.label ? "the thread “" + rule.label + "”" : "this thread"
        if (isNever(rule))
            return "“" + rule.keyword + " is never client work”"
        if (rule.scope === "fallback")
            return "“" + rule.keyword + "” when no client matches"
        return (rule.scope === "project" ? "everything in " + (item?.threadId ? "project " : "") : "") + "“" + rule.keyword + "”"
    }

    /** The text of an entry that has these words. Empty when only its address or its path has them. */
    function placeOfWords(item, words) {
        const pattern = new RegExp("(^|[^a-z0-9\u00c0-\uffff])" + words.toLowerCase().replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "($|[^a-z0-9\u00c0-\uffff])")
        const found = [[item.detail, " in the title"], [item.folder, " in the folder"], [item.domain, " in the address"], [item.app, " in the app name"]].find(([text]) => pattern.test((text ?? "").toLowerCase()))
        return found?.[1] ?? ""
    }

    function reasonText(reason, item) {
        return ({
                rule: "rule “" + reason?.keyword + "”" + (item && reason?.keyword ? placeOfWords(item, reason.keyword) : ""),
                never: "“" + reason?.keyword + "” is never client work",
                fallback: "“" + reason?.keyword + "”, no client matches",
                project: "project “" + reason?.keyword + "”",
                thread: "same thread",
                block: "assigned by hand",
                personale: "Personale itself"
            })[reason?.kind] ?? ""
    }

    /** The day start decides which days the server looks at, so it is the one of the preview. */
    function pathOf(id) {
        return "/api/clients/rules" + (id ? "/" + id : "") + Format.query({
            dayStartHour: Settings.dayStartHour
        })
    }

    /** The item shows its new client at once, before the server has read the rule. */
    function saveRule(rule, seconds, done, item) {
        const replaced = Session.clientRules.find(saved => sameRule(saved, rule))
        const moves = item ? movesOf(item, rule.client, rule.project) : []
        const undoRule = done => {
            if (change.revision < 0)
                done(true)
            else if (replaced)
                Api.send("POST", pathOf(), [bodyOf(replaced)], done)
            else
                forgetRule(rule, done)
        }
        const undo = done => {
            change.isTakenBack = true
            Given.put(moves.map(reversed), finish => Given.afterwards(change, () => undoRule(finish)), done, "undo")
        }
        const change = Given.put(moves, finish => Api.send("POST", pathOf(), [rule], finish), (ok, answer) => {
            if (!ok && !change.isTakenBack)
                Session.takenOff(undo)
            Session.reply(done, ok, answer)
        }, "rule")
        Session.toast((isNever(rule) ? "“" + rule.keyword + "” is never client work" : Format.sentence(textOf(rule, item)) + " counts for " + Session.fullName(rule.client, rule.project)) + (seconds ? "  ·  " + Format.duration(seconds) + " in 12 months" : ""), undo)
    }

    /** A rule that was deleted and came back has another id, so an undo finds it by its words. */
    function onSaved(rule, done, act) {
        Api.ask("GET", "/api/clients/rules", undefined, (ok, rules) => {
            const saved = ok ? rules.find(other => sameRule(other, rule)) : undefined
            if (saved)
                act(saved.id)
            else
                done(ok)
        })
    }

    function forgetRule(rule, done) {
        onSaved(rule, done, id => Api.send("DELETE", "/api/clients/rules/" + id, undefined, done))
    }

    function forgetRules(rules, done) {
        if (rules.length === 0)
            done(true)
        else
            forgetRule(rules[0], (ok, data) => ok ? forgetRules(rules.slice(1), done) : done(false, data))
    }

    function replaceRule(old, rule, done) {
        Api.send("PUT", pathOf(old.id), rule, (ok, data) => {
            Session.reply(done, ok, data)
            if (ok)
                Session.toast("Rule saved", done => onSaved(rule, done, id => Api.send("PUT", pathOf(id), bodyOf(old), done)))
        })
    }

    /** Null lets the recorded time decide again. */
    function markPlace(name, shared) {
        const put = value => ["PUT", "/api/clients/places",
                {
                    name: name,
                    shared: value
                }
            ]
        Session.write(put(shared), "“" + name + "” is " + (shared ? "shared. It never names a client by itself" : "not shared"), before => put(before.shared))
    }

    /** The rule that gave a row its client. */
    function ruleOf(item) {
        return Session.clientRules.find(rule => rule.id === (item.ruleId ?? item.reason?.ruleId))
    }

    function deleteRule(rule, done) {
        Session.write(["DELETE", "/api/clients/rules/" + rule.id], "Deleted " + textOf(rule) + " from " + Session.label(rule.client), ["POST", pathOf(), [bodyOf(rule)]], done)
    }

    function addClients(names, done) {
        const rules = names.map(name => ({
                    client: name,
                    keyword: name
                }))
        Api.send("POST", pathOf(), rules, ok => {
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
                done(answers.map((answer, at) => Object.assign({}, answer, {
                        scope: rules[at].scope ?? null
                    })))
            else
                failed?.()
        })
    }

    function figures(answer) {
        return Format.duration(answer.seconds) + (answer.days ? " on " + Format.plural(answer.days, "day", "days") : "")
    }

    /** What a rule takes from others, and the time that nobody gets because rules of two clients match. */
    function takes(answer) {
        const moved = answer.movedSeconds > 0 ? Format.duration(answer.movedSeconds) + " from " + answer.movedFrom.map(Session.label).join(", ") : ""
        const tied = answer.tie ? Format.duration(answer.tie.seconds) + " also matches a rule of " + Format.list([...new Set(answer.tie.rules.map(rule => Session.label(rule.client)))]) + " and stays unassigned" : ""
        return [moved, tied].filter(part => part).join(", ")
    }

    function sharedText(shared, item) {
        const clients = (shared.clients ?? []).filter(client => client !== Session.internalClient)
        const why = shared.why === "owner" ? "you said so" : shared.why === "name" ? "many projects have this name" : clients.length > 1 ? Format.list(clients) + " worked here" : clients.length ? "not only " + clients[0] + " worked here" : "several clients use it"
        return "Shared: " + why + ". " + (item?.threadId ? "The thread decides." : "The title or the time decides.")
    }

    /** A project and the words of its name cannot count for two clients. */
    function refusalText(answer) {
        const other = answer?.conflict
        return other ? "“" + other.keyword + "” already counts for " + Session.fullName(other.client, other.project) : ""
    }

    function isFree(answer) {
        return !answer.shared && !answer.conflict
    }

    function narrowest(answers) {
        return [...answers].filter(answer => answer.seconds > 0).sort((a, b) => a.seconds - b.seconds)[0]
    }

    /** A project, a folder or a thread says more than words, but it never takes time from another client unasked. */
    function best(answers) {
        const free = answers.filter(isFree)
        return free.find(answer => answer.scope && answer.seconds > 0 && !takes(answer)) ?? narrowest(free)
    }

    /** The client that Enter gives: the choice that was not saved, or else the suggestion of the server. */
    function offerOf(item) {
        return Given.failureOf(item) ?? (item?.client ? null : item?.suggestion ?? null)
    }

    /** A rule for all time needs evidence of the server, or it is the rule that was not saved. */
    function ruleOfferOf(item) {
        const failure = Given.failureOf(item)
        return failure?.isRule ? failure : item?.client ? null : item?.suggestion ?? null
    }

    function suggested(item) {
        const found = offerOf(item)
        return found ? Session.fullName(found.client, found.project) : ""
    }

    /** The rules of several clients that match. Nobody gets the time until the owner chooses. */
    function conflictOf(item) {
        return item?.client ? [] : item?.choices ?? []
    }

    function conflictText(item) {
        const rules = conflictOf(item)
        return rules.length ? (rules.length === 2 ? "Two" : rules.length) + " rules match" : ""
    }

    function evidence(item) {
        const offer = offerOf(item)
        if (offer?.problem)
            return "Not saved for " + suggested(item) + ". " + offer.problem
        if (conflictOf(item).length)
            return conflictText(item) + ": " + Format.list(conflictOf(item).map(rule => "“" + rule.keyword + "” for " + Session.fullName(rule.client, rule.project)))
        return !offer ? "" : suggested(item) + (offer.days ? ", as on " + Format.plural(offer.days, "day", "days") + ": " : ", ") + offer.why
    }

    function narrowWords(item) {
        return keywords(item).filter(word => word !== item.domain && word !== item.app)
    }

    function narrowChoices(item) {
        return [...evidenceOf(item), ...narrowWords(item).map(word => ({
                        keyword: word,
                        scope: null
                    }))]
    }

    function wholeApp(item) {
        return item.domain || (item.bundleId === "offline" ? "" : item.app ?? "")
    }

    /** A rule for a whole app or website that the server lets win against the words of all clients. */
    function isNever(rule) {
        return rule?.scope === "never"
    }

    function canBeNever(item) {
        return wholeApp(item).length >= 2 && !isNever(ruleOf(item))
    }

    function neverText(item) {
        return Session.appName(item) + " is never client work"
    }

    function askNever(item) {
        Session.assignRequested(Object.assign({}, item, {
            newClient: Session.internalClient,
            newProject: "",
            choice: {
                keyword: wholeApp(item),
                scope: "never"
            },
            once: false
        }))
    }

    function covered(items) {
        const [item] = items
        if (item.date)
            return Format.duration(Format.total(items)) + " of “" + Session.nameOf(item) + "” on " + daysOf(items)
        const what = items.length > 1 ? " in " + items.length + " rows" : item.visits ? " in " + Format.plural(item.count, "short visit", "short visits") : " of “" + Session.nameOf(item) + "”"
        return Format.duration(Format.total(items)) + what + " " + Session.dayName()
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

    /** The parts are the range without the time that other clients keep. */
    function assignBlock(from, to, client, project, done, parts) {
        const time = Qt.formatTime(new Date(from), "HH:mm") + " – " + Qt.formatTime(new Date(to), "HH:mm")
        const blocks = parts ?? [
            {
                from: from,
                to: to,
                client: client,
                project: project
            }
        ]
        const put = value => ["PUT", "/api/clients/blocks", value]
        Session.write(put(blocks), time + (client ? " counts for " + Session.label(client) : " follows the rules again") + (parts ? ". The others keep their time" : ""), replaced => put([...blocks.map(({
                        from,
                        to
                    }) => ({
                            from,
                            to
                        })), ...replaced]), done)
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
            suggestion: null,
            choices: null,
            reason: {
                kind: "block"
            }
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
                suggestion: before.suggestion ?? null,
                choices: before.choices ?? null,
                reason: before.reason ?? null
            }
        })
    }

    /** Gives exact time on the day on screen and makes no rule. The parts of one item have one message and one undo. */
    function assignBlocks(items, client, done, project, left) {
        const [isWork, bundle] = [client !== Session.internalClient, items[0].bundle]
        if (bundle)
            bundle.given[items[0].from] = {
                name: Session.fullName(client, project),
                seconds: items[0].seconds
            }
        const message = partsText(items[0]) || covered(items) + (isWork ? " counts for " + Session.fullName(client, project) : " is not client work") + (left ? ". " + Format.plural(left, "billed row was", "billed rows were") + " left out" : "")
        const change = give([].concat(...items.map(item => movesOf(item, client, project))), message, covered(items) + (isWork ? " for " + Session.fullName(client, project) : " as not client work"), (ok, reason, answer) => {
            done?.(ok, reason, answer)
            if (ok && !bundle)
                askOffer(change, items)
        }, bundle)
    }

    function partsText(item) {
        const parts = Object.values(item.bundle?.given ?? {})
        return parts.length < 2 ? "" : Format.duration(Format.total(parts)) + " in " + parts.length + " parts of “" + Session.nameOf(item) + "” " + Session.dayName() + ": " + Format.list([...new Set(parts.map(part => part.name))])
    }

    function blocksOf(moves) {
        return [].concat(...moves.map(move => move.times.map(time => ({
                        client: move.client,
                        project: move.project,
                        from: time.from,
                        to: time.to
                    }))))
    }

    /** The server knows if the same work went to this client by hand on several days. After fast keys only the last one asks. */
    function askOffer(change, items) {
        const isLast = () => !change.isTakenBack && Given.changes[Given.changes.length - 1] === change
        if (isLast())
            Api.ask("POST", "/api/clients/rules/offer", {
                dayStartHour: Settings.dayStartHour,
                blocks: blocksOf(change.moves)
            }, (ok, offer) => {
                if (ok && offer && isLast())
                    showOffer(change, offer, items.length === 1 && items[0].app ? items[0] : {})
            }, true)
    }

    function showOffer(change, offer, item) {
        const rule = offer.rule
        const isWork = rule.client !== Session.internalClient
        Session.offered(change.undo, {
            text: (offer.days === 3 ? "Third day" : offer.days + " days") + (isWork ? " for " + Session.fullName(rule.client, rule.project) : " as not client work") + ": " + offer.why,
            accept: () => Session.assignRequested(Object.assign({}, item, {
                    from: undefined,
                    to: undefined,
                    times: undefined,
                    keyword: rule.keyword,
                    scope: rule.scope,
                    threadId: rule.scope === "thread" ? rule.keyword : item.threadId,
                    newClient: rule.client,
                    newProject: rule.project,
                    choice: rule,
                    once: false
                })),
            refuse: () => refuseOffer(rule)
        })
    }

    function refuseOffer(rule) {
        const put = refused => ["PUT", "/api/clients/rules/offer/refused",
                {
                    client: rule.client,
                    keyword: rule.keyword,
                    scope: rule.scope,
                    refused: refused
                }
            ]
        Session.write(put(true), "A rule for " + textOf(rule) + " is not offered again", put(false))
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
        return Format.duration(Format.total(items)) + " in " + Format.plural(items.length, "item", "items")
    }

    function give(moves, message, what, done, bundle) {
        const blocks = blocksOf(moves)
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
                dropUndo(undo, bundle, [moves[0].times[0].from])
                Session.notSaved(what, answer)
            }
            Session.reply(done, ok, answer)
        })
        change.undo = bundle ? undoOf(bundle, undo) : undo
        Session.toast(message, change.undo)
        return change
    }

    /** A change that was not saved has no undo. The undo of a part stays as long as another part has an answer. */
    function dropUndo(undo, bundle, keys) {
        for (const key of bundle ? keys : [])
            delete bundle.given[key]
        if (!bundle || Object.keys(bundle.given).length === 0)
            Session.takenOff(bundle?.undo ?? undo)
    }

    /** The undo of a part also takes back the parts before it. */
    function undoOf(bundle, undo) {
        const earlier = bundle.undo
        if (earlier)
            Session.takenOff(earlier)
        bundle.undo = done => {
            bundle.given = {}
            bundle.undo = null
            undo(earlier ? (ok, answer) => ok || done(false, answer) : done)
            earlier?.(done)
        }
        return bundle.undo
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

    /** Time of this client can have another project only if one of its rules names one. */
    function canMoveProjects(client, project, shown) {
        return shown.movedFrom.includes(client) && Session.clientRules.some(rule => rule.client === client && (rule.project ?? "") !== (project || ""))
    }

    /** Saves the rule whose figures are on screen. Asks if it takes time from another client or project. */
    function assignAlways(item, client, shown, project) {
        if (shown?.movedFrom.every(name => name === client) && !shown.tie && !canMoveProjects(client, project, shown))
            saveRule({
                client: client,
                project: project || null,
                keyword: shown.keyword,
                scope: shown.scope
            }, shown.seconds, undefined, isTimed(item) ? item : undefined)
        else
            Session.assignRequested(Object.assign({}, item, {
                newClient: client,
                newProject: project,
                choice: shown,
                once: false
            }))
    }

    /** Offers one rule for each item with its figures and saves only what the user picks there. */
    function assignRules(items, client, done, project) {
        const found = []
        let waiting = items.length
        let left = 0
        const save = rules => Api.send("POST", pathOf(), rules.map(rule => bodyOf(Object.assign({}, rule, {
                    client: client,
                    project: project
                }))), ok => {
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
                            label: Format.sentence(textOf(rule)),
                            detail: figures(rule),
                            glyph: "plus",
                            value: () => save([rule])
                        }))])
        }
        items.forEach(item => {
            const choices = narrowChoices(item)
            const next = answers => {
                const rule = best(answers)
                if (rule && !takes(rule) && !found.some(other => sameRule(other, rule)))
                    found.push(Object.assign({
                        label: Session.title(item)
                    }, rule))
                else if (!rule || takes(rule))
                    left += 1
                if (--waiting === 0)
                    finish()
            }
            if (choices.length === 0)
                next([])
            else
                preview(choices.map(choice => bodyOf(Object.assign({}, choice, {
                        client: client,
                        project: project
                    }))), null, next, () => next([]))
        })
    }
}

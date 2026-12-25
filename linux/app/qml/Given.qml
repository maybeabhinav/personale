pragma Singleton
import QtQuick

/** Time that was given by a key, from the key until the server's answers hold it. */
Item {
    id: root
    /** In the order of the keys. The revision is that of the server's answers that hold the change. */
    property var changes: []
    readonly property var problems: changes.filter(change => change.problem)
    readonly property bool isRuleWaiting: changes.some(change => change.isRule && change.revision === Infinity)

    /** An undo put this item back, so it is the one to look at. */
    signal returned(var item)

    Connections {
        target: Api
        function onBaseUrlChanged() {
            root.changes = []
        }
    }

    /** Shows the moves at once and sends them. A change that fails is not shown any more. The answers are what the owner said about times that are in no list of work. */
    function put(moves, send, done, kind, answers) {
        const change = {
            date: Session.date,
            moves: moves,
            kind: kind,
            answers: answers ?? {},
            isRule: kind === "rule",
            revision: Infinity,
            problem: "",
            isTakenBack: false,
            waiting: []
        }
        forget(moves)
        changes = [...changes.filter((old, at) => old.problem || old.revision === Infinity || at >= changes.length - 200), change]
        if (kind === "undo" && moves.length)
            returned(moves[0].item)
        send((ok, answer) => {
            change.revision = ok ? Api.revision() : -1
            if (!ok && kind !== "undo" && !change.isTakenBack)
                change.problem = answer.message
            changes = changes.filter(other => other !== change || ok || change.problem && moves.length)
            done(ok, answer)
            change.waiting.forEach(run => run())
        })
        return change
    }

    /** An undo waits for the write that it takes back. */
    function afterwards(change, run) {
        if (change.revision === Infinity)
            change.waiting.push(run)
        else
            run()
    }

    /** A new try takes the place of the one that failed. */
    function forget(moves) {
        const starts = moves.map(move => move.times[0]?.from)
        for (const change of problems)
            change.moves = change.moves.filter(move => !starts.includes(move.times[0]?.from))
        changes = changes.filter(change => !change.problem || change.moves.length)
    }

    /** What the owner chose for this item when the server did not save it. */
    function failureOf(item) {
        const from = (item?.times?.[0] ?? item)?.from
        for (const change of from ? [...problems].reverse() : []) {
            const move = change.moves.find(move => move.times[0]?.from === from)
            if (move)
                return {
                    client: move.client,
                    project: move.project,
                    isRule: change.isRule,
                    problem: change.problem
                }
        }
        return null
    }

    function isWaiting(date, revision) {
        return changes.some(change => change.date === date && change.revision > revision)
    }

    /** The last answer that the owner gave here, also when the server holds it already. */
    function answerTo(key) {
        return [...changes].reverse().find(change => change.answers[key] && !change.isTakenBack && change.revision > 0)?.answers[key]
    }

    function isAnswered(key, revision) {
        return changes.some(change => change.answers[key] && !change.isTakenBack && change.revision > revision)
    }

    function movesSince(revision) {
        return [].concat(...changes.filter(change => change.revision > revision).map(change => change.moves))
    }

    /** The part of an entry between two moments. */
    function part(entry, start, end) {
        const [from, to] = [Date.parse(entry.from), Date.parse(entry.to)]
        if (start <= from && end >= to)
            return entry
        const [first, last] = [Math.max(start, from), Math.min(end, to)]
        return Object.assign({}, entry, {
            from: new Date(first).toISOString(),
            to: new Date(last).toISOString(),
            seconds: Math.min(entry.seconds, (last - first) / 1000)
        })
    }

    function firstAfter(log, moment) {
        let [low, high] = [0, log.length]
        while (low < high) {
            const middle = (low + high) >> 1
            if (Date.parse(log[middle].to) > moment)
                high = middle
            else
                low = middle + 1
        }
        return low
    }

    /** The log with the changes that its answer does not hold yet. */
    function onLog(log, revision) {
        const moves = movesSince(revision)
        if (moves.length === 0)
            return log
        const rows = [...log]
        for (const move of moves)
            for (const time of move.times) {
                const [start, end] = [Date.parse(time.from), Date.parse(time.to)]
                for (let at = firstAfter(rows, start); at < rows.length && Date.parse(rows[at].from) < end; ++at) {
                    const row = rows[at]
                    if (row.away || row.excluded || row.point)
                        continue
                    const parts = [part(row, -Infinity, start), Object.assign({}, part(row, start, end), move.owner), part(row, end, Infinity)].filter(part => Date.parse(part.from) < Date.parse(part.to))
                    rows.splice(at, 1, ...parts)
                    at += parts.length - 1
                }
            }
        return rows
    }

    /** The report of one day with the changes that its answer does not hold yet. */
    function onReport(report, date, revision) {
        const moves = [].concat(...changes.filter(change => change.revision > revision).map(change => change.moves.filter(move => (move.item.date ?? change.date) === date)))
        if (!report || moves.length === 0)
            return report
        const clients = report.clients.map(entry => Object.assign({}, entry))
        const unmatched = report.unmatched.map(item => Object.assign({}, item))
        const items = {}
        for (const item of unmatched)
            items[Rules.itemKey(item)] = item
        let open = report.unmatchedSeconds
        const add = (item, client, project, seconds) => {
            if (client) {
                let entry = clients.find(entry => entry.client === client && (entry.project ?? "") === (project ?? ""))
                if (!entry)
                    clients.push(entry = {
                        client: client,
                        project: project ?? null,
                        seconds: 0
                    })
                entry.seconds += seconds
                return
            }
            open += seconds
            const key = Rules.itemKey(item)
            if (!items[key]) {
                items[key] = Object.assign({}, item, {
                    client: null,
                    seconds: 0
                })
                const place = unmatched.findIndex(other => other.seconds < item.seconds)
                unmatched.splice(place < 0 ? unmatched.length : place, 0, items[key])
            }
            items[key].seconds += seconds
        }
        for (const move of moves) {
            const seconds = move.item.exact ?? move.item.seconds
            add(move.item, move.before.client, move.before.project, -seconds)
            add(move.item, move.client, move.project, seconds)
        }
        return Object.assign({}, report, {
            clients: clients.filter(entry => entry.seconds > 0),
            unmatched: unmatched.filter(item => item.seconds > 0),
            unmatchedSeconds: Math.max(0, open)
        })
    }
}

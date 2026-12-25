pragma Singleton
import QtQuick

QtObject {
    function duration(seconds) {
        const minutes = Math.floor(seconds / 60)
        if (seconds > 0 && minutes === 0)
            return "<1m"
        return minutes < 60 ? minutes + "m" : Math.floor(minutes / 60) + "h " + String(minutes % 60).padStart(2, "0") + "m"
    }

    /** In seconds. Shorter items are "short visits" of the day. */
    readonly property int shortestItem: 120

    function total(rows) {
        return rows.reduce((sum, row) => sum + row.seconds, 0)
    }

    /** The rows of a list add up to the time above it. Each is cut to the minute, and the minutes that are left go to the rows that lost most. The time before the cut stays in "exact". The bar widget has the same calculation. */
    function adding(rows, whole) {
        const minutes = rows.map(row => Math.floor(row.seconds / 60))
        const sum = total(rows)
        const left = Math.min(Math.floor((whole ?? sum) / 60), Math.ceil(sum / 60)) - minutes.reduce((sum, count) => sum + count, 0)
        const lost = at => rows[at].seconds % 60
        const cut = rows.map((_, at) => at).filter(lost).sort((a, b) => lost(b) - lost(a) || rows[b].seconds - rows[a].seconds)
        for (const at of cut.slice(0, Math.max(0, left)))
            minutes[at] += 1
        return rows.map((row, at) => Object.assign({}, row, {
                seconds: 60 * minutes[at] || Math.min(1, row.seconds),
                exact: row.exact ?? row.seconds
            }))
    }

    /** A report as all pages show it: the clients, not client work and unassigned time add up to the recorded time, the projects to their client and the items to the unassigned time. Items below 2 minutes share what the others leave. */
    function shown(report) {
        const partsOf = client => report.clients.filter(entry => entry.client === client)
        const names = [...new Set(report.clients.map(entry => entry.client))]
        const owners = adding([...names.map(name => ({
                        seconds: total(partsOf(name))
                    })),
            {
                seconds: report.unmatchedSeconds
            }
        ], report.totalSeconds)
        const open = owners.pop().seconds
        const large = report.unmatched.filter(item => item.seconds >= shortestItem)
        const items = adding([...large,
            {
                seconds: report.unmatchedSeconds - total(large)
            }
        ], open)
        const rest = items.pop().seconds
        return Object.assign({}, report, {
            totalSeconds: 60 * Math.floor(report.totalSeconds / 60) || Math.min(1, report.totalSeconds),
            clients: [].concat(...names.map((name, at) => adding(partsOf(name), owners[at].seconds))),
            unmatchedSeconds: open,
            unmatched: [...items, ...adding(report.unmatched.filter(item => item.seconds < shortestItem), rest)],
            restSeconds: rest
        })
    }

    function clock(seconds) {
        const left = Math.max(0, Math.ceil(seconds))
        const hours = Math.floor(left / 3600)
        const rest = String(Math.floor(left / 60) % 60).padStart(hours ? 2 : 1, "0") + ":" + String(left % 60).padStart(2, "0")
        return hours ? hours + ":" + rest : rest
    }

    function percent(part, whole) {
        return whole > 0 ? Math.round(part * 100 / whole) + "%" : "0%"
    }

    function iso(date) {
        return [date.getFullYear(), date.getMonth() + 1, date.getDate()].map(n => String(n).padStart(2, "0")).join("-")
    }

    function parse(iso) {
        const [year, month, day] = iso.split("-").map(Number)
        return new Date(year, month - 1, day)
    }

    function addDays(iso, days) {
        const date = parse(iso)
        date.setDate(date.getDate() + days)
        return Format.iso(date)
    }

    /** The Monday of the week. */
    function week(iso) {
        return addDays(iso, -((parse(iso).getDay() + 6) % 7))
    }

    /** The first day of the month that is this many months away. */
    function month(iso, shift) {
        const date = parse(iso)
        return Format.iso(new Date(date.getFullYear(), date.getMonth() + shift, 1))
    }

    function timeOf(instant) {
        return Qt.formatTime(new Date(instant), "HH:mm")
    }

    function instantIn(text, original, range) {
        if (text.trim().padStart(5, "0") === timeOf(original))
            return original
        const parts = text.trim().match(/^(\d{1,2}):(\d{2})$/)
        if (!parts || parts[1] > 23 || parts[2] > 59)
            return ""
        const start = new Date(range.from)
        const moment = new Date(start.getFullYear(), start.getMonth(), start.getDate(), Number(parts[1]), Number(parts[2]))
        if (timeOf(moment) === timeOf(start))
            return range.from
        if (moment < start)
            moment.setDate(moment.getDate() + 1)
        return moment <= new Date(range.to) ? moment.toISOString() : ""
    }

    function nearYear(month, day, after) {
        const now = after ? parse(after) : new Date()
        const date = new Date(now.getFullYear(), month, day)
        return now.getFullYear() + (after ? (date < now ? 1 : 0) : date > now ? -1 : 0)
    }

    /** A date without a year is the last one until today, or the first one from a given date on. */
    function readDate(text, after) {
        const full = text.match(/^(\d{4})-(\d{1,2})-(\d{1,2})$/)
        const words = text.toLowerCase().replace(/^([a-z]{3,})[ .]*(\d{1,2})(?=$|[ ,])/, "$2 $1").replace(",", "")
        const short = words.match(/^(\d{1,2})[ .]*([a-z]{3})[a-z]*(?: +(\d{4}))?$/)
        const plain = text.match(/^(\d{1,2})\.(\d{1,2})\.?(\d{4})?$/)
        if (plain)
            return readDate([plain[3] ?? nearYear(plain[2] - 1, plain[1], after), plain[2], plain[1]].join("-"))
        const month = short ? "janfebmaraprmayjunjulaugsepoctnovdec".indexOf(short[2]) / 3 : -1
        const date = full ? new Date(full[1], full[2] - 1, full[3]) : Number.isInteger(month) && month >= 0 ? new Date(short[3] ?? nearYear(month, short[1], after), month, short[1]) : null
        if (!date || isNaN(date) || date.getDate() !== Number(full ? full[3] : short[1]) || full && date.getMonth() !== full[2] - 1)
            return ""
        return Format.iso(date)
    }

    function yearOf(iso) {
        return Number(iso.slice(0, 4)) === new Date().getFullYear() ? "" : " yyyy"
    }
    function dayAndMonth(iso) {
        return Qt.formatDate(parse(iso), "d MMMM" + yearOf(iso))
    }
    function longDate(iso) {
        return Qt.formatDate(parse(iso), "dddd, ") + dayAndMonth(iso)
    }
    function shortDate(iso) {
        return Qt.formatDate(parse(iso), "d MMM" + yearOf(iso))
    }

    function money(value, currency) {
        const text = Math.abs(value).toFixed(2).replace(/\B(?=(\d{3})+(?!\d)\.)/g, ",")
        return (value < 0 ? "−" : "") + (Settings.decimalComma ? text.replace(/[.,]/g, mark => mark === "." ? "," : ".") + " " + currency : currency + " " + text)
    }

    function plain(text) {
        return text.replace(/&/g, "&amp;").replace(/</g, "&lt;")
    }

    function decimal(value) {
        return Settings.decimalComma ? value.toFixed(2).replace(".", ",") : value.toFixed(2)
    }

    function table(rows, isFile) {
        const cell = value => isFile ? "\"" + String(value).replace(/"/g, "\"\"") + "\"" : String(value).replace(/\s+/g, " ")
        return rows.map(row => row.map(cell).join(isFile ? "," : "\t") + "\n").join("")
    }

    /** Reads the separators of the chosen format. The other one counts as decimal only where it cannot mean thousands. */
    function number(text) {
        const typed = text.trim()
        const plain = Settings.decimalComma ? typed.replace(/[.,]/g, mark => mark === "." ? "," : ".") : typed
        if (/^-?[1-9]\d{0,2}(,\d{3})+(\.\d+)?$/.test(plain))
            return Number(plain.replace(/,/g, ""))
        return plain === "" ? null : Number(plain.replace(/^(-?\d+),(\d{1,2})$/, "$1.$2"))
    }

    function typed(value) {
        return String(value ?? "").replace(".", Settings.decimalComma ? "," : ".")
    }

    /** Seconds of a length such as 45m, 1h or 1h30. A number without a unit is not a length. */
    function readDuration(text) {
        const parts = text.trim().toLowerCase().match(/^(?:(\d{1,2}) ?h)? ?(?:(\d{1,3}) ?(m|min)?)?$/)
        return !parts || !parts[1] && !parts[3] ? 0 : Number(parts[1] ?? 0) * 3600 + Number(parts[2] ?? 0) * 60
    }

    function plural(count, one, many) {
        return count + " " + (count === 1 ? one : many)
    }

    function sentence(text) {
        return text.charAt(0).toUpperCase() + text.slice(1)
    }

    function hasWords(text, wanted) {
        return wanted.toLowerCase().split(/\s+/).every(word => text.toLowerCase().includes(word))
    }

    function list(names) {
        return names.length < 2 ? names.join("") : names.slice(0, -1).join(", ") + " and " + names[names.length - 1]
    }

    function query(values) {
        return "?" + Object.keys(values).map(key => key + "=" + encodeURIComponent(values[key])).join("&")
    }
}

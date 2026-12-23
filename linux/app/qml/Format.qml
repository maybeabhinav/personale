pragma Singleton
import QtQuick

QtObject {
    function duration(seconds) {
        const minutes = Math.floor(seconds / 60)
        if (seconds > 0 && minutes === 0) return "<1m"
        return minutes < 60 ? minutes + "m" : Math.floor(minutes / 60) + "h " + String(minutes % 60).padStart(2, "0") + "m"
    }

    function clock(seconds) {
        const left = Math.max(0, Math.ceil(seconds))
        const hours = Math.floor(left / 3600)
        const rest = String(Math.floor(left / 60) % 60).padStart(hours ? 2 : 1, "0") + ":" + String(left % 60).padStart(2, "0")
        return hours ? hours + ":" + rest : rest
    }

    function percent(part, whole) { return whole > 0 ? Math.round(part * 100 / whole) + "%" : "0%" }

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

    function longDate(iso) { return Qt.formatDate(parse(iso), "dddd, d MMMM") }
    function shortDate(iso) { return Qt.formatDate(parse(iso), "d MMM") }

    function hours(time) {
        const parts = time.split(":").map(Number)
        return parts[0] + parts[1] / 60 + (parts[2] ?? 0) / 3600
    }

    function plural(count, one, many) { return count + " " + (count === 1 ? one : many) }

    function query(values) {
        return "?" + Object.keys(values).map(key => key + "=" + encodeURIComponent(values[key])).join("&")
    }
}

import QtQuick

QtObject {
    id: root
    required property var rows
    required property var keyOf
    property bool enabled: true
    property var keys: ({})
    readonly property var items: enabled ? [].concat(...rows.filter(row => keys[keyOf(row)] && !row.away && !row.excluded).map(row => row.group ? row.entries : [row])) : []
    readonly property real seconds: items.reduce((sum, item) => sum + item.seconds, 0)

    function has(row) {
        return enabled && !!keys[keyOf(row)]
    }
    function set(row, on) {
        if (enabled && row && !row.away && !row.excluded)
            keys = Object.assign({}, keys, {
                [keyOf(row)]: on
            })
    }
    function toggle(row) {
        set(row, !has(row))
    }
    function clear() {
        keys = {}
    }
}

import QtQuick

QtObject {
    id: root
    required property var rows
    required property var keyOf
    property bool enabled: true
    property var keys: ({})
    readonly property var items: enabled ? rows.filter(row => keys[keyOf(row)] && !row.away && !row.group) : []
    readonly property real seconds: items.reduce((sum, item) => sum + item.seconds, 0)

    function has(row) {
        return enabled && !!keys[keyOf(row)]
    }
    function set(row, on) {
        if (enabled && row && !row.away && !row.group)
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

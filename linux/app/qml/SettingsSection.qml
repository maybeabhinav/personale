import QtQuick

Card {
    id: section
    property alias filter: rows.filter
    property string current
    readonly property alias isFound: rows.isFound
    default property alias settings: rows.data
    visible: filter ? rows.isFound : title === current
    SettingRows {
        id: rows
        title: section.title
    }
}

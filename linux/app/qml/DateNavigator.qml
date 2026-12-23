import QtQuick

Row {
    id: root
    required property var app
    property int step: 1
    spacing: 4
    AppButton {
        visible: root.app.date !== root.app.today
        text: "Today"
        quiet: true
        hint: "T"
        onClicked: root.app.date = root.app.today
    }
    AppButton { glyph: "chevron-left"; quiet: true; hint: "Earlier  ←"; onClicked: root.app.moveDate(-root.step) }
    AppButton {
        glyph: "chevron-right"
        quiet: true
        hint: "Later  →"
        enabled: root.app.date < root.app.today
        onClicked: root.app.moveDate(root.step)
    }
}

import QtQuick

Row {
    id: root
    required property bool isNow
    property bool isHome: isNow
    property string nowLabel: "Today"
    signal stepped(int direction)
    spacing: 4
    AppButton {
        visible: !root.isHome
        text: root.nowLabel
        quiet: true
        hint: "T"
        onClicked: root.stepped(0)
    }
    AppButton {
        glyph: "chevron-left"
        quiet: true
        hint: "Earlier  ←"
        onClicked: root.stepped(-1)
    }
    AppButton {
        glyph: "chevron-right"
        quiet: true
        hint: "Later  →"
        enabled: !root.isNow
        onClicked: root.stepped(1)
    }
}

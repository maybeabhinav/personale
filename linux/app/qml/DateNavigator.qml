import QtQuick

Row {
    id: root
    required property bool isNow
    property bool isHome: isNow
    property string nowLabel: "Today"
    signal stepped(int direction)
    spacing: Theme.tight
    AppButton {
        visible: !root.isHome
        text: root.nowLabel
        variant: "quiet"
        hintKeys: "T"
        onClicked: root.stepped(0)
    }
    AppButton {
        glyph: "chevron-left"
        variant: "quiet"
        hint: "Earlier"
        hintKeys: "←"
        onClicked: root.stepped(-1)
    }
    AppButton {
        glyph: "chevron-right"
        variant: "quiet"
        hint: "Later"
        hintKeys: "→"
        enabled: !root.isNow
        onClicked: root.stepped(1)
    }
}

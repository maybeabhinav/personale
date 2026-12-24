import QtQuick

GiveBar {
    id: root
    required property Marks marks
    visible: marks.items.length > 0
    text: marks.items.length + " selected  ·  " + Format.duration(marks.seconds)
    onGiven: client => Rules.assignMany(marks, client)
    onChosen: Session.clientRequested(marks.items[0])

    AppButton {
        compact: true
        variant: "quiet"
        keys: "Esc"
        text: "Clear"
        onClicked: root.marks.clear()
    }
}

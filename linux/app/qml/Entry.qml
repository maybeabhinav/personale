import QtQuick
import QtQuick.Layouts

/** One field with its label above it. */
FormField {
    id: root
    property alias text: field.text
    property alias placeholder: field.placeholderText
    property alias maximumLength: field.maximumLength
    readonly property alias input: field
    property string name: label
    signal edited
    signal accepted
    Field {
        id: field
        Layout.fillWidth: true
        Accessible.name: root.name
        onTextEdited: root.edited()
        onAccepted: root.accepted()
    }
}

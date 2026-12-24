import QtQuick
import QtQuick.Layouts

/** Gives time to a client with one click. Each button names the key that does the same. */
Flow {
    id: root
    property string text
    property string hint
    property string except
    property bool isOpen: true
    /** Its suggested client is the first button. */
    property var item: null
    readonly property string suggested: isOpen ? Rules.suggested(item) : ""
    signal given(string client)
    signal chosen
    Layout.fillWidth: true
    Layout.minimumHeight: Theme.compactHeight
    spacing: 6

    Label {
        visible: text !== ""
        width: Math.min(implicitWidth, root.width)
        height: Theme.compactHeight
        rightPadding: 6
        verticalAlignment: Text.AlignVCenter
        text: root.text
        color: Theme.muted
        font.pixelSize: Theme.small
    }
    AppButton {
        visible: root.suggested !== ""
        compact: true
        keys: "Enter"
        text: root.suggested
        hint: Rules.evidence(root.item)
        onClicked: Rules.settle(root.item)
    }
    Repeater {
        model: root.isOpen ? Session.quickClients.slice(0, root.width > 420 ? 6 : 3) : []
        AppButton {
            required property string modelData
            required property int index
            visible: modelData !== root.except && modelData !== root.suggested
            compact: true
            keys: String(index + 1)
            text: modelData
            hint: root.hint
            onClicked: root.given(modelData)
        }
    }
    AppButton {
        visible: root.isOpen && root.except !== Session.internalClient
        compact: true
        keys: "0"
        text: Session.label(Session.internalClient)
        hint: root.hint
        onClicked: root.given(Session.internalClient)
    }
    AppButton {
        visible: root.isOpen
        compact: true
        keys: "C"
        text: "Other…"
        onClicked: root.chosen()
    }
}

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
    /** Rules of several clients match. Each choice has its number. */
    readonly property var choices: isOpen ? Rules.conflictOf(item) : []
    readonly property string suggested: isOpen ? Rules.suggested(item) : ""
    /** Two clients and "Other…". The other keys work as before. */
    property bool isNarrow: false
    /** The number of a client is its key. */
    readonly property var clients: !isOpen ? [] : Session.quickClients.map((name, at) => ({
                name: name,
                key: String(at + 1)
            })).filter(client => client.name !== except && client.name !== suggested && Number(client.key) > choices.length).slice(0, isNarrow ? 2 : width > 420 ? 6 : 3)
    signal given(string client)
    signal chosen
    Layout.fillWidth: true
    Layout.minimumHeight: Theme.smallHeight
    spacing: Theme.snug

    Label {
        visible: text !== ""
        width: Math.min(implicitWidth, root.width)
        height: Theme.smallHeight
        rightPadding: Theme.snug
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
        model: root.choices
        AppButton {
            required property var modelData
            required property int index
            compact: true
            keys: String(index + 1)
            text: Session.fullName(modelData.client, modelData.project) + "  “" + modelData.keyword + "”"
            hint: Rules.evidence(root.item)
            onClicked: Rules.assignClient(root.item, modelData.client, modelData.project ?? "")
        }
    }
    Repeater {
        model: root.clients
        AppButton {
            required property var modelData
            compact: true
            keys: modelData.key
            text: modelData.name
            hint: root.hint
            onClicked: root.given(modelData.name)
        }
    }
    AppButton {
        visible: root.isOpen && !root.isNarrow && root.except !== Session.internalClient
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

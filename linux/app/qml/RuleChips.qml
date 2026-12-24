import QtQuick

/** The rules of one client. A click opens the rule. */
Flow {
    id: root
    required property string client
    required property var rules
    property bool canAdd: false
    spacing: Theme.snug
    Label {
        visible: root.rules.length === 0
        height: Theme.smallHeight
        verticalAlignment: Text.AlignVCenter
        text: Session.hasRulesAnswer ? "Only time assigned by hand" : "–"
        color: Theme.muted
    }
    Repeater {
        model: root.rules
        AppButton {
            required property var modelData
            compact: true
            hint: "Edit this rule"
            width: Math.min(implicitWidth, root.width)
            text: (modelData.scope ? Format.sentence(Rules.textOf(modelData)) : modelData.keyword) + (modelData.project ? " → " + modelData.project : "") + (modelData.app ? " in " + Session.appName({
                    app: modelData.app,
                    bundleId: modelData.app
                }) : "")
            onClicked: Session.ruleOpened(modelData)
        }
    }
    AppButton {
        visible: root.canAdd
        text: "Add rule"
        glyph: "plus"
        variant: "quiet"
        compact: true
        onClicked: Session.assignRequested({
            app: "",
            detail: "",
            newClient: root.client
        })
    }
}

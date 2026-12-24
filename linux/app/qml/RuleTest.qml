import QtQuick
import QtQuick.Layouts

/** Says which rule wins for a typed text and why. */
Card {
    id: root
    /** The last answer stays until the next one is there. */
    property var result: null
    readonly property var others: result?.choices.length ? result.choices : result?.others ?? []

    Query {
        id: test
        live: false
        snapshot: false
        onDataChanged: if (ready || !path)
            root.result = data ?? null
    }
    Timer {
        id: later
        interval: 250
        onTriggered: test.path = field.text.trim() ? "/api/clients/rules/test" + Format.query({
            text: field.text.trim()
        }) : ""
    }

    FormField {
        label: "Test a title, folder or address"
        note: root.result ? "Read as " + (root.result.as === "address" ? "an address" : "a " + root.result.as) : ""
        Field {
            id: field
            Layout.fillWidth: true
            maximumLength: 1000
            placeholderText: "~/code/acme-shop"
            Accessible.name: "Test a title, folder or address"
            onTextChanged: later.restart()
        }
    }
    Problem {
        text: test.error
    }
    RowLayout {
        visible: !!root.result
        Layout.fillWidth: true
        spacing: Theme.gap
        Swatch {
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: Theme.tight
            hollow: !root.result?.client
            tint: root.result?.client ? Session.clientColor(root.result.client) : Theme.strongBorder
            isSplit: Session.sharesColor(root.result?.client ?? "")
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.tight
            Label {
                Layout.fillWidth: true
                text: Session.fullName(root.result?.client, root.result?.project) || "Unassigned"
                font.weight: Theme.strong
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: (root.result?.why ?? "") + (root.others.length ? " " + (root.result?.choices.length ? "They are " : "Also matches: ") + Format.list(root.others.map(rule => "“" + rule.keyword + "” for " + Session.fullName(rule.client, rule.project))) + "." : "")
                color: Theme.muted
            }
        }
        AppButton {
            readonly property var rule: Rules.ruleOf(root.result ?? {})
            Layout.alignment: Qt.AlignTop
            visible: !!rule
            text: "Edit rule"
            compact: true
            onClicked: Session.ruleOpened(rule)
        }
    }
}

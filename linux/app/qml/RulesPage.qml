import QtQuick
import QtQuick.Layouts

/** All client rules, and the projects and folders that can name a client. */
Page {
    id: root
    maximumWidth: Theme.narrowPage
    isBlank: !Session.hasRulesAnswer
    readonly property string problem: Session.rulesProblem
    readonly property var groups: {
        const words = filter.text.trim()
        const map = {}
        for (const client of Session.clients)
            if (Format.hasWords(client, words))
                map[client] = []
        for (const rule of Session.clientRules)
            if (Format.hasWords([Session.label(rule.client), rule.keyword, rule.label, rule.project, rule.app].join(" "), words))
                map[rule.client] = [...(map[rule.client] ?? []), rule]
        return Object.entries(map).map(([client, rules]) => ({
                    client,
                    rules
                })).sort((a, b) => (a.client === Session.internalClient) - (b.client === Session.internalClient) || a.client.localeCompare(b.client))
    }

    function back() {
        if (filter.text)
            filter.text = ""
        else
            Session.show("clients")
    }
    function focusFilter() {
        filter.forceActiveFocus()
    }
    function addRule() {
        Session.assignRequested({
            app: "",
            detail: ""
        })
    }

    header: PageHeader {
        title: "Rules"
        detail: Session.clientRules.length || ""
        origin: "Clients"
        onReturned: Session.show("clients")
        Field {
            id: filter
            glyph: "search"
            placeholderText: "Filter rules"
            Accessible.name: "Filter rules"
        }
        AppButton {
            text: "Add rule"
            glyph: "plus"
            variant: "primary"
            onClicked: root.addRule()
        }
    }

    Card {
        Layout.fillWidth: true
        Repeater {
            model: root.groups
            GridLayout {
                id: group
                required property var modelData
                readonly property bool isClient: modelData.client !== Session.internalClient
                Layout.fillWidth: true
                columns: root.width > 560 ? 2 : 1
                columnSpacing: Theme.gap
                rowSpacing: Theme.tight
                RowLayout {
                    Layout.alignment: Qt.AlignTop
                    Layout.fillWidth: group.columns === 1
                    Layout.preferredWidth: 200
                    Layout.maximumWidth: group.columns === 1 ? Infinity : 200
                    spacing: Theme.tight
                    Swatch {
                        tint: Session.clientColor(group.modelData.client)
                        isSplit: Session.sharesColor(group.modelData.client)
                    }
                    AppButton {
                        Layout.maximumWidth: parent.width - Theme.dot - Theme.tight
                        text: Session.label(group.modelData.client)
                        compact: true
                        variant: "quiet"
                        enabled: group.isClient
                        opacity: 1
                        hint: "Edit " + group.modelData.client
                        onClicked: Session.profileRequested(group.modelData.client)
                    }
                    Item {
                        Layout.fillWidth: true
                    }
                }
                RuleChips {
                    Layout.fillWidth: true
                    Layout.leftMargin: group.columns === 1 ? Theme.gap : 0
                    client: group.modelData.client
                    rules: group.modelData.rules
                }
            }
        }
        EmptyState {
            visible: Session.hasNoRules || root.groups.length === 0
            title: filter.text ? "No match" : "No rules yet"
            detail: filter.text ? "" : "A rule says: when a title or address contains these words, the time belongs to this client."
            action: filter.text ? "Clear filter" : ""
            onTriggered: filter.text = ""
        }
    }
    Places {
        visible: !filter.text && names.length > 0
        Layout.fillWidth: true
    }
}

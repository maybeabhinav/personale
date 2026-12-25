import QtQuick
import QtQuick.Layouts

/** What each rule did, which one wins for a text, and the projects and folders that can name a client. */
Page {
    id: root
    maximumWidth: Theme.narrowPage
    isBlank: !rules.ready
    readonly property string problem: rules.error
    readonly property var shown: (rules.data ?? []).filter(rule => Format.hasWords([Session.label(rule.client), rule.keyword, rule.label, rule.project, rule.app].join(" "), filter.text.trim()))

    function back() {
        if (filter.text)
            filter.text = ""
        else
            Session.show("clients")
    }
    function focusFilter() {
        filter.forceActiveFocus()
    }

    function tieText(tie) {
        return Format.duration(tie.seconds) + " stays unassigned, " + Format.list(tie.rules.map(rule => Rules.textOf(rule) + " for " + Session.fullName(rule.client, rule.project))) + (tie.rules.length > 1 ? " match too" : " matches too")
    }

    Query {
        id: rules
        live: false
        path: "/api/clients/rules/use" + Format.query({
            today: Session.today,
            dayStartHour: Settings.dayStartHour
        })
    }

    header: PageHeader {
        title: "Rules"
        detail: rules.data?.length || ""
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
            onClicked: Session.assignRequested({})
        }
    }

    RuleTest {
        visible: Session.clientRules.length > 0
    }
    Card {
        title: "What each rule did"
        hint: "Last 30 days"
        spacing: 0
        Repeater {
            model: Rows {
                keys: ["id"]
                items: root.shown
            }
            RowButton {
                id: row
                required property var modelData
                implicitHeight: Math.max(Theme.tallRowHeight, implicitContentHeight + Theme.snug)
                Accessible.name: [words.text, Session.label(modelData.client), modelData.stale ? "No match in 90 days" : "", Format.duration(modelData.seconds)].join(", ")
                onClicked: Session.ruleOpened(modelData)
                contentItem: RowLayout {
                    spacing: Theme.gap
                    Swatch {
                        tint: Session.clientColor(row.modelData.client)
                        isSplit: Session.sharesColor(row.modelData.client)
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Label {
                            id: words
                            Layout.fillWidth: true
                            text: row.modelData.scope ? Format.sentence(Rules.textOf(row.modelData)) : row.modelData.keyword
                        }
                        Note {
                            Layout.fillWidth: true
                            textFormat: Text.StyledText
                            text: [Session.fullName(row.modelData.client, row.modelData.project), row.modelData.app && !row.modelData.scope ? "only in " + Session.appName({
                                    app: row.modelData.app,
                                    bundleId: row.modelData.app
                                }) : "", row.modelData.lastMatch ? "last match " + Format.shortDate(row.modelData.lastMatch) : ""].filter(part => part).map(Format.plain).join("&nbsp;&nbsp;·&nbsp; ") + (row.modelData.stale ? "&nbsp;&nbsp;·&nbsp; <font color='" + Theme.warning + "'>No match in 90 days</font>" : "")
                        }
                        Paragraph {
                            visible: !!row.modelData.tie
                            text: row.modelData.tie ? root.tieText(row.modelData.tie) : ""
                            color: Theme.warning
                            font.pixelSize: Theme.small
                        }
                    }
                    Figure {
                        text: Format.duration(row.modelData.seconds)
                    }
                }
            }
        }
        EmptyState {
            visible: root.shown.length === 0
            title: filter.text ? "No match" : "No rules yet"
            detail: filter.text ? "" : "A rule says: when a title or address contains these words, the time belongs to this client."
            action: filter.text ? "Clear filter" : ""
            onTriggered: filter.text = ""
        }
    }
    Places {
        visible: !filter.text && names.length > 0
    }
}

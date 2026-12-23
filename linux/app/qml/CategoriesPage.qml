import QtQuick
import QtQuick.Layouts

Page {
    id: root
    maximumWidth: 860
    readonly property var apps: query.data ?? []
    readonly property bool isBlank: !query.ready
    readonly property string problem: query.error
    readonly property var options: Session.categoryNames.map(name => ({ label: name, value: name }))
    readonly property var groups: {
        const words = filter.text.trim().toLowerCase()
        const found = apps.filter(app => Session.appName(app).toLowerCase().includes(words))
        return [{ title: "Needs a category", apps: found.filter(app => app.category === "Other") }, { title: "Sorted", apps: found.filter(app => app.category !== "Other").slice(0, 60) }].filter(group => group.apps.length)
    }
    readonly property var suggested: apps.filter(app => app.category === "Other" && guess(app))

    function guess(app) {
        const category = app.domain ? "" : Desktop.app(app.bundleId ?? "", app.app).category
        return Session.categoryNames.includes(category) ? category : ""
    }

    function back() { filter.text = "" }
    function focusFilter() { filter.forceActiveFocus() }

    function acceptAll() {
        const assignments = suggested.map(app => Object.assign({ category: guess(app) }, Session.target(app)))
        Session.assignCategories(assignments, "Set " + Format.plural(assignments.length, "category", "categories"),
            suggested.map(app => Object.assign({ category: "Other" }, Session.target(app))))
    }

    Query { id: query; path: Session.range("/api/clients/apps", Session.lastMonth().from, Session.today) }

    PageHeader {
        title: "Categories"
        detail: "Apps and websites, last 30 days"
        AppButton { glyph: "chevron-left"; text: "Settings"; quiet: true; onClicked: Session.show("settings") }
    }

    Card {
        visible: root.suggested.length > 0
        Layout.fillWidth: true
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: root.suggested.slice(0, 4).map(app => Session.appName(app) + " → " + root.guess(app)).join(",  ") + (root.suggested.length > 4 ? "  and " + (root.suggested.length - 4) + " more" : "")
                color: Theme.soft
            }
            AppButton { text: "Accept " + Format.plural(root.suggested.length, "suggestion", "suggestions"); primary: true; onClicked: root.acceptAll() }
        }
    }

    Card {
        Layout.fillWidth: true
        title: "Apps & websites"
        spacing: 2
        actions: Field { id: filter; glyph: "search"; placeholderText: "Filter"; implicitWidth: Math.min(200, root.width * 0.35); implicitHeight: 28; Accessible.name: "Filter" }
        Repeater {
            model: root.groups
            ColumnLayout {
                id: group
                required property var modelData
                Layout.fillWidth: true
                Layout.bottomMargin: 10
                spacing: 2
                Label {
                    text: group.modelData.title + "  ·  " + group.modelData.apps.length
                    color: Theme.soft
                    font.weight: Font.Medium
                }
                Repeater {
                    model: group.modelData.apps
                    RowLayout {
                        id: row
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 40
                        spacing: 12
                        AppIcon {
                            icon: row.modelData.domain ? "" : Desktop.app(row.modelData.bundleId ?? "", row.modelData.app).icon
                            label: Session.appName(row.modelData)
                            tint: Theme.category(row.modelData.category)
                        }
                        Label { Layout.fillWidth: true; text: Session.appName(row.modelData) }
                        Label { text: Format.duration(row.modelData.seconds); color: Theme.muted }
                        Picker {
                            swatches: true
                            implicitWidth: root.width > 560 ? 180 : 130
                            model: root.options
                            currentIndex: Session.categoryNames.indexOf(row.modelData.category)
                            Accessible.name: "Category of " + Session.appName(row.modelData)
                            onActivated: Session.assignCategory(row.modelData, currentValue)
                        }
                    }
                }
            }
        }
        EmptyState { visible: query.ready && root.groups.length === 0; title: filter.text ? "No match" : "No apps yet" }
    }

    Card {
        Layout.fillWidth: true
        title: "Counts as focus work"
        GridLayout {
            Layout.fillWidth: true
            columns: root.width > 640 ? 3 : 2
            columnSpacing: 32
            rowSpacing: 10
            uniformCellWidths: true
            Repeater {
                model: Session.categoryNames
                RowLayout {
                    id: kind
                    required property string modelData
                    Layout.fillWidth: true
                    spacing: 8
                    Rectangle { width: 8; height: 8; radius: 4; color: Theme.category(kind.modelData) }
                    Label { Layout.fillWidth: true; text: kind.modelData }
                    Toggle {
                        checked: Session.focusCategories.includes(kind.modelData)
                        Accessible.name: kind.modelData + " counts as focus work"
                        onToggled: Session.setFocus(kind.modelData, checked)
                    }
                }
            }
        }
    }
}

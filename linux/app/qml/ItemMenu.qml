import QtQuick
import QtQuick.Templates as T

T.Popup {
    id: root
    property var item: ({})
    property bool byKey: false
    /** The rows that can be selected together. */
    property Marks marks: null
    readonly property string where: Session.appName(item)
    readonly property bool canExclude: Apps.canExclude(item)
    readonly property bool isExcluded: !!item.excluded
    readonly property bool isBilled: Session.isBilled(item)
    readonly property var rule: Rules.ruleOf(item)
    readonly property string ruleText: rule ? (rule.scope ? "for " : "") + Rules.textOf(rule) : ""
    padding: Theme.snug
    width: 300
    height: column.implicitHeight + 2 * padding
    margins: Theme.snug
    focus: true
    background: Surface {}

    onOpened: if (byKey)
        step(1)

    function show(item, position, isByKey) {
        byKey = !!isByKey
        root.item = item
        x = position.x
        y = position.y
        open()
    }

    function step(direction) {
        const rows = [...column.children].filter(row => row.visible && row.click)
        const at = rows.indexOf(column.focused)
        rows[(at + direction + rows.length + (at < 0 && direction < 0 ? 1 : 0)) % rows.length].forceActiveFocus(Qt.TabFocusReason)
    }

    function run(action) {
        close()
        action()
    }

    contentItem: Column {
        id: column
        Keys.onDownPressed: root.step(1)
        Keys.onUpPressed: root.step(-1)
        readonly property T.AbstractButton focused: Window.activeFocusItem as T.AbstractButton
        Keys.onReturnPressed: focused?.click()
        Keys.onEnterPressed: focused?.click()
        Label {
            leftPadding: Theme.snug
            height: Theme.smallHeight
            width: parent.width
            verticalAlignment: Text.AlignVCenter
            text: root.isExcluded ? Entries.excludedText(root.item) : Session.nameOf(root.item)
            color: Theme.muted
            font.pixelSize: Theme.small
        }
        Repeater {
            model: root.item.app && !root.isBilled ? Session.quickClients.filter(name => name !== root.item.client).slice(0, 4) : []
            MenuRow {
                required property string modelData
                swatch: Session.clientColor(modelData)
                isSplit: Session.sharesColor(modelData)
                text: modelData
                onClicked: root.run(() => Rules.assignClient(root.item, modelData))
            }
        }
        MenuRow {
            visible: !!root.item.app && !root.isBilled && root.item.client !== Session.internalClient
            swatch: Session.clientColor(Session.internalClient)
            text: Session.label(Session.internalClient)
            onClicked: root.run(() => Rules.assignClient(root.item, Session.internalClient))
        }
        MenuRow {
            visible: !!root.item.app && !root.isBilled
            glyph: "briefcase"
            text: "Assign to client…"
            onClicked: root.run(() => Session.assignRequested(root.item))
        }
        MenuRow {
            visible: !!root.item.assigned && !root.isBilled
            glyph: "x"
            text: "Follow the rules again"
            onClicked: root.run(() => Rules.assignBlock(root.item.from, root.item.to, null, null))
        }
        MenuRow {
            visible: !!root.item.lastDate
            glyph: "activity"
            text: "Show in Activity"
            onClicked: root.run(() => Session.entryOpened(root.item))
        }
        MenuRow {
            visible: !!root.rule
            glyph: "pencil"
            text: "Edit rule " + root.ruleText
            onClicked: root.run(() => Session.ruleOpened(root.rule))
        }
        MenuRow {
            visible: !!root.rule
            glyph: "trash-2"
            isDanger: true
            text: "Delete rule " + root.ruleText
            onClicked: root.run(() => Rules.deleteRule(root.rule))
        }
        MenuRow {
            visible: root.isExcluded
            glyph: "undo"
            text: "Restore"
            onClicked: root.run(() => Entries.restoreTime(root.item))
        }
        MenuRow {
            visible: Entries.canExcludeTime(root.item)
            glyph: "circle-minus"
            text: "Exclude this time…"
            onClicked: root.run(() => Session.exclusionRequested(root.item))
        }
        MenuRow {
            visible: root.isBilled
            glyph: "circle-check"
            text: "Billed. Reopen it in Billing to change it"
            onClicked: root.run(() => Session.billingRequested(Format.month(root.item.lastDate ?? Session.date, 0)))
        }
        MenuRow {
            visible: !!root.item.entryId && !root.isBilled
            glyph: "pencil"
            text: "Edit…"
            onClicked: root.run(() => Session.breakRequested(root.item))
        }
        MenuRow {
            visible: !!root.item.entryId && !root.isBilled
            glyph: "trash-2"
            isDanger: true
            text: "Delete"
            onClicked: root.run(() => Entries.deleteEntry(root.item))
        }
        MenuRow {
            visible: !!root.item.fromBreak && !root.isBilled
            glyph: "x"
            text: "Mark as away"
            onClicked: root.run(() => Entries.clearBreak(root.item))
        }
        MenuRow {
            visible: !root.isExcluded
            glyph: "tag"
            text: "Change category…"
            onClicked: root.run(() => Session.categoryRequested(root.item))
        }
        MenuRow {
            visible: (root.marks?.enabled ?? false) && !root.isExcluded
            glyph: "check"
            text: root.marks?.has(root.item) ? "Take out of the selection" : "Select with other rows"
            onClicked: root.run(() => root.marks.toggle(root.item))
        }
        Line {
            visible: !root.item.breakId && !root.isExcluded
            width: parent.width
            color: Theme.chosen
        }
        MenuRow {
            visible: !root.item.breakId && !root.isExcluded
            glyph: "eye-off"
            text: Apps.isUntitled(root.item) ? "Record titles of " + root.where + " again" : "Hide titles of " + root.where
            onClicked: root.run(() => Apps.recordTitles(root.item, Apps.isUntitled(root.item)))
        }
        MenuRow {
            visible: root.canExclude
            glyph: "monitor-off"
            text: Apps.isIgnored(root.item) ? "Record " + root.where + " again" : "Do not record " + root.where
            onClicked: root.run(() => Apps.ignoreApp(root.item, !Apps.isIgnored(root.item)))
        }
    }
}

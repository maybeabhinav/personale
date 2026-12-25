import QtQuick
import QtQuick.Templates as T

T.Popup {
    id: root
    property var item: ({})
    property bool byKey: false
    /** The rows that can be selected together. */
    property Marks marks: null
    /** Made when it opens, so a refresh does not move the focus. */
    property var rows: []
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
        rows = rowsOf(item)
        x = position.x
        y = position.y
        open()
    }

    function step(direction) {
        const rows = [...column.children].filter(row => row.visible && row.click)
        const at = rows.indexOf(column.focused)
        rows[(at + direction + rows.length + (at < 0 && direction < 0 ? 1 : 0)) % rows.length].forceActiveFocus(Qt.TabFocusReason)
    }

    function rowsOf(item) {
        const rows = []
        const add = (isOffered, glyph, text, run) => isOffered && rows.push({
                glyph: glyph,
                text: text,
                run: run
            })
        const addClient = (client, text, run) => rows.push({
                glyph: "",
                client: client,
                text: text ?? Session.label(client),
                run: run ?? (() => Rules.assignClient(item, client))
            })
        const isRecorded = !item.excluded
        const isBilled = Session.isBilled(item)
        const isOpen = !!item.app && !isBilled
        const where = Session.appName(item)
        const rule = Rules.ruleOf(item)
        const ruleText = rule ? (rule.scope ? "for " : "") + Rules.textOf(rule) : ""
        const isUntitled = Apps.isUntitled(item)
        const isIgnored = Apps.isIgnored(item)
        if (isOpen)
            [...Session.quickClients.filter(name => name !== item.client).slice(0, 4), ...(item.client === Session.internalClient ? [] : [Session.internalClient])].forEach(client => addClient(client))
        if (isOpen && Rules.canBeNever(item))
            addClient(Session.internalClient, Rules.neverText(item) + "…", () => Rules.askNever(item))
        add(isOpen, "briefcase", "Assign to client…", () => Session.assignRequested(item))
        add(!!item.assigned && !isBilled, "x", "Follow the rules again", () => Rules.assignBlock(item.from, item.to, null, null))
        add(!!item.lastDate, "activity", "Show in Activity", () => Session.entryOpened(item))
        add(!!rule, "pencil", "Edit rule " + ruleText, () => Session.ruleOpened(rule))
        add(!!rule, "trash-2", "Delete rule " + ruleText, () => Rules.deleteRule(rule))
        add(!isRecorded, "undo", "Restore", () => Entries.restoreTime(item))
        add(Entries.canExcludeTime(item), "circle-minus", "Exclude this time…", () => Session.exclusionRequested(item))
        add(isBilled, "circle-check", "Billed. Reopen it in Billing to change it", () => Session.billingRequested(Format.month(item.lastDate ?? Session.date, 0)))
        add(!!item.entryId && !isBilled, "pencil", "Edit…", () => Session.breakRequested(item))
        add(!!item.entryId && !isBilled, "trash-2", "Delete", () => Entries.deleteEntry(item))
        add(!!item.fromBreak && !isBilled, "x", "Mark as away", () => Entries.clearBreak(item))
        add(isRecorded, "tag", "Change category…", () => Session.categoryRequested(item))
        add(isRecorded && !!marks?.enabled, "check", marks?.has(item) ? "Take out of the selection" : "Select with other rows", () => marks.toggle(item))
        add(isRecorded && !item.breakId, "eye-off", (isUntitled ? "Record titles of " + where + " again" : "Hide titles of " + where), () => Apps.recordTitles(item, isUntitled))
        add(Apps.canExclude(item), "monitor-off", isIgnored ? "Record " + where + " again" : "Do not record " + where, () => Apps.ignoreApp(item, !isIgnored))
        return rows
    }

    contentItem: Column {
        id: column
        Keys.onDownPressed: root.step(1)
        Keys.onUpPressed: root.step(-1)
        readonly property T.AbstractButton focused: Window.activeFocusItem as T.AbstractButton
        Keys.onReturnPressed: focused?.click()
        Keys.onEnterPressed: focused?.click()
        Note {
            leftPadding: Theme.snug
            height: Theme.smallHeight
            width: parent.width
            verticalAlignment: Text.AlignVCenter
            text: root.item.excluded ? Entries.excludedText(root.item) : Session.nameOf(root.item)
        }
        Repeater {
            model: root.rows
            MenuRow {
                required property var modelData
                glyph: modelData.glyph
                swatch: modelData.client ? Session.clientColor(modelData.client) : undefined
                isSplit: Session.sharesColor(modelData.client ?? "")
                isDanger: glyph === "trash-2"
                text: modelData.text
                onClicked: {
                    root.close()
                    modelData.run()
                }
                Line {
                    visible: parent.glyph === "eye-off"
                    width: parent.width
                    color: Theme.chosen
                }
            }
        }
    }
}

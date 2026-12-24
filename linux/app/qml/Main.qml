import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

T.ApplicationWindow {
    id: win
    property string page: "today"
    property bool leaving: false
    property bool quitting: false
    readonly property var pages: ["today", "activity", "clients", "focus", "insights", "settings", "categories", "review"]
    readonly property bool typing: activeFocusItem instanceof TextInput || activeFocusItem instanceof TextEdit || chooser.visible || assignDialog.visible || breakDialog.visible || timesheet.visible || profile.visible || shortcuts.visible || menu.visible
    readonly property T.Control control: activeFocusItem as T.Control
    readonly property var focused: control?.visualFocus ? control : null
    readonly property var view: loader.item
    readonly property var list: view?.list
    readonly property var item: list?.current ?? null

    width: 1180
    height: 820
    minimumWidth: 420
    minimumHeight: 420
    visible: true
    title: "Personale"
    color: Theme.background

    function open(name) {
        const start = Date.parse(name.startsWith("break:") ? name.slice(6) : "")
        if (start)
            openBreak(new Date(start))
        else if (pages.includes(name))
            Session.show(name)
        show()
        requestActivate()
    }

    function openBreak(start) {
        const date = Format.iso(new Date(start.getTime() - Settings.dayStartHour * 3600000))
        Session.date = date
        Session.show("activity")
        Api.ask("GET", Session.day("/api/clients/log"), undefined, (ok, entries) => {
            const entry = ok ? entries.find(entry => entry.away && Math.abs(Date.parse(entry.from) - start) < 60000) : undefined
            if (entry)
                breakDialog.show(entry)
        })
    }

    function focusPage() {
        if (view && !typing)
            view.forceActiveFocus()
    }

    function firstControl(item) {
        for (const child of item.children) {
            if (!child.visible || !child.enabled)
                continue
            const found = child.activeFocusOnTab ? child : firstControl(child)
            if (found)
                return found
        }
        return null
    }

    function onRow(action) {
        const row = list?.currentRow
        const top = row && view.holds?.(row) && view.contentY !== undefined ? row.mapToItem(view, 0, 0).y : 0
        if (top < 0 || row && top + row.height > view.height)
            view.reveal(row)
        else
            action()
    }

    function assign(client) {
        if (list.marks?.items.length)
            Session.assignMany(list.marks, client)
        else
            onRow(() => Session.assignClient(item, client))
    }

    function markRow(step) {
        const marks = list.marks
        const row = () => list.markable ?? item
        if (step === 0) {
            marks.toggle(row())
            return
        }
        marks.set(row(), true)
        list.step(step)
        marks.set(row(), true)
    }

    function moveRow(step) {
        win.focusPage()
        list.step(step)
    }

    function openMenu() {
        const row = list.currentRow
        menu.show(item, row ? row.mapToItem(contentItem, 40, row.height) : Qt.point((width - menu.width) / 2, height / 4), true)
    }

    function openClient(client) {
        Session.show("clients")
        view.openClient(client)
    }

    function refresh() {
        Session.tick()
        Settings.reload()
        Desktop.refresh()
        Api.refresh()
    }

    function chooseClient(item) {
        if (!item)
            return
        const marked = list?.marks?.items.length ?? 0
        chooser.choose({
            placeholder: marked ? "Assign " + marked + " rows to…" : "Assign “" + (Session.title(item) || Session.appName(item)) + "” to…",
            createLabel: "New client “%1”",
            options: [...Session.activeClients.map(name => ({
                            label: name,
                            value: name,
                            color: Session.clientColor(name),
                            detail: !marked && name === item.client ? "Now" : ""
                        })),
                {
                    label: Session.label(Session.internalClient),
                    value: Session.internalClient,
                    color: Session.clientColor(Session.internalClient)
                }
            ],
            handler: client => marked ? win.assign(client) : Session.assignClient(item, client)
        })
    }

    function chooseCategory(item) {
        if (!item)
            return
        chooser.choose({
            placeholder: "Category of all time in " + Session.appName(item),
            options: Session.categoryNames.map(name => ({
                        label: name,
                        value: name,
                        color: Theme.category(name),
                        detail: name === item.category ? "Now" : ""
                    })),
            handler: category => Session.assignCategory(item, category)
        })
    }

    function openDate(date) {
        Session.date = date > Session.today ? Session.today : date
        if (Session.page !== "activity")
            Session.show("today")
    }

    function openPalette() {
        const go = (label, page, detail, glyph) => ({
                    label: label,
                    detail: detail,
                    glyph: glyph,
                    value: () => Session.show(page)
                })
        const onRow = item ? [
            {
                label: "Assign “" + (Session.title(item) || Session.appName(item)) + "” to a client",
                detail: "C",
                glyph: "briefcase",
                value: () => chooseClient(item)
            },
            {
                label: "Change category of " + Session.appName(item),
                detail: "G",
                glyph: "tag",
                value: () => chooseCategory(item)
            }
        ] : []
        const tracking = !Desktop.installed || !Api.online ? [] : [Desktop.trackerRunning ? {
                label: "Pause tracking",
                glyph: "pause",
                value: () => Session.pauseRequested()
            } : {
                label: "Resume tracking",
                glyph: "play",
                value: () => Desktop.startTracker()
            }]
        chooser.choose({
            placeholder: "Search clients, pages, dates and actions",
            dateLabel: "Go to %1",
            options: [...onRow, go("Today", "today", "Ctrl 1", "house"), go("Activity", "activity", "Ctrl 2", "activity"), go("Clients", "clients", "Ctrl 3", "briefcase"), go("Focus", "focus", "Ctrl 4", "timer"), go("Insights", "insights", "Ctrl 5", "sparkles"), go("Settings", "settings", "Ctrl ,", "settings"), go("Categories", "categories", "", "tag"), go("Keyboard shortcuts", "shortcuts", "?", "keyboard"),
                {
                    label: FocusTimer.active ? "End focus" : "Start focus, " + Settings.focusMinutes + " min",
                    detail: "Ctrl Enter",
                    glyph: FocusTimer.active ? "square" : "play",
                    value: () => FocusTimer.toggle()
                },
                ...tracking, ...Session.sortedClients.map(name => ({
                            label: name,
                            detail: "Client",
                            color: Session.clientColor(name),
                            value: () => win.openClient(name)
                        })),
                {
                    label: "Add time",
                    detail: "N",
                    glyph: "plus",
                    value: () => breakDialog.add()
                },
                go("Review day", "review", "R", "check"),
                {
                    label: "Undo the last change",
                    detail: "Ctrl Z",
                    glyph: "undo",
                    value: () => toast.undoLast()
                },
                {
                    label: "Add client rule",
                    glyph: "plus",
                    value: () => assignDialog.show({
                            app: "",
                            detail: ""
                        })
                },
                ...Array.from({
                    length: 14
                }, (_, back) => Format.addDays(Session.today, -1 - back)).map((date, back) => ({
                            label: Format.longDate(date),
                            detail: back === 0 ? "Yesterday" : date,
                            glyph: "calendar",
                            value: () => win.openDate(date)
                        }))],
            search: (text, done) => Session.search(text, items => done(items.map(item => ({
                                label: Session.title(item) || Session.appName(item),
                                detail: (item.client ? Session.label(item.client) + "  ·  " : "") + Format.duration(item.seconds) + "  ·  " + Format.shortDate(item.lastDate),
                                color: item.client ? Session.clientColor(item.client) : Theme.strongBorder,
                                value: () => Session.entryOpened(item)
                            })))),
            handler: action => typeof action === "string" ? win.openDate(action) : action()
        })
    }

    Component.onCompleted: {
        Api.baseUrl = Qt.binding(() => Settings.serverUrl)
        const wanted = page
        Session.page = pages.includes(page) ? page : "today"
        page = Session.page
        if (wanted.startsWith("break:"))
            open(wanted)
        Qt.callLater(() => win.focusPage())
    }
    onActiveChanged: if (active)
        refresh()
    onActiveFocusItemChanged: {
        const isText = activeFocusItem instanceof TextInput || activeFocusItem instanceof TextEdit
        if (isText && view?.holds?.(activeFocusItem))
            view.reveal(activeFocusItem)
        else if (activeFocusItem === contentItem || activeFocusItem === loader)
            Qt.callLater(focusPage)
    }
    onFocusedChanged: if (focused && view?.holds?.(focused))
        view.reveal(focused)
    onClosing: close => {
        if (quitting)
            return
        close.accepted = false
        sidebar.forceActiveFocus()
        if (!FocusTimer.active) {
            leave()
            return
        }
        hide()
        Desktop.notify("Focus continues", "Personale closes when the session ends.")
    }

    function quit() {
        quitting = true
        Qt.quit()
    }

    function leave() {
        sidebar.forceActiveFocus()
        leaving = true
        if (Api.writes === 0)
            quit()
        else
            hide()
    }
    Timer {
        interval: 3000
        running: win.leaving
        onTriggered: win.quit()
    }

    Connections {
        target: Session
        function onPageChanged() {
            if (Session.page !== "shortcuts") {
                sidebar.forceActiveFocus()
                win.page = Session.page
                Qt.callLater(() => win.focusPage())
                return
            }
            Session.page = win.page
            shortcuts.open()
        }
        function onToast(message, undo) {
            toast.show(message, undo)
        }
        function onAssignRequested(item) {
            assignDialog.show(item)
        }
        function onBreakRequested(entry) {
            breakDialog.show(entry)
        }
        function onClientRequested(item) {
            win.chooseClient(item)
        }
        function onCategoryRequested(item) {
            win.chooseCategory(item)
        }
        function onMenuRequested(item) {
            menu.show(item, win.focused ? win.focused.mapToItem(win.contentItem, 40, 30) : pointer.point.position, !!win.focused)
        }
        function onEntryOpened(item) {
            Session.date = item.lastDate
            Session.show("activity")
            win.view.search(Session.title(item) || item.app)
        }
        function onPauseRequested() {
            chooser.choose({
                placeholder: "Pause tracking for how long?",
                options: [["Until I resume it", 0], ["15 minutes", 15], ["1 hour", 60], ["3 hours", 180]].map(([label, minutes]) => ({
                            label: label,
                            detail: minutes ? "Resumes at " + Qt.formatTime(new Date(Date.now() + minutes * 60000), "HH:mm") : "",
                            glyph: "pause",
                            value: () => Desktop.stopTracker(minutes)
                        })),
                handler: action => action()
            })
        }
        function onServerEditRequested() {
            Session.show("settings")
            win.view.editServer()
        }
        function onPrivacyRequested(options, named) {
            chooser.choose({
                placeholder: "Which app or website is private?",
                options: options,
                createLabel: "Make “%1” private",
                handler: action => typeof action === "string" ? named(action) : action()
            })
        }
        function onChoiceRequested(placeholder, options) {
            chooser.choose({
                placeholder: placeholder,
                options: options,
                handler: action => action()
            })
        }
        function onRuleOpened(rule) {
            assignDialog.edit(rule)
        }
        function onProfileRequested(client) {
            profile.show(client)
        }
        function onTimesheetRequested(client, project, from, to, period) {
            timesheet.show(client, project, from, to, period)
        }
        function onRangeAdded(from, to) {
            breakDialog.addAt(from, to)
        }
        function onTimeRequested() {
            breakDialog.add()
        }
        function onActivityRequested(start) {
            Session.show("activity")
            win.view.selected = start
        }
        function onMomentRequested(date, time) {
            Session.date = date
            Session.show("activity")
            win.view.goTo(time)
        }
    }
    Connections {
        target: Api
        function onFailed(message) {
            toast.show(message, undefined, true)
        }
        function onWritesChanged() {
            if (win.leaving && Api.writes === 0)
                win.quit()
        }
    }
    Connections {
        target: Desktop
        function onFailed(message) {
            toast.show(message, undefined, true)
        }
    }
    Connections {
        target: Settings
        function onSaveFailed(message) {
            toast.show(message, undefined, true)
        }
    }
    Connections {
        target: FocusTimer
        function onFinished() {
            if (!win.visible)
                win.leave()
        }
    }

    Timer {
        interval: win.active ? 20000 : 60000
        repeat: true
        running: win.visible
        onTriggered: {
            Session.tick()
            Settings.reload()
            Api.refreshLive()
        }
    }

    Shortcut {
        sequence: "Ctrl+K"
        onActivated: win.openPalette()
    }
    Repeater {
        model: ["today", "activity", "clients", "focus", "insights"]
        Item {
            required property string modelData
            required property int index
            Shortcut {
                sequence: "Ctrl+" + (index + 1)
                onActivated: Session.show(modelData)
            }
        }
    }
    Repeater {
        model: 9
        Item {
            required property int index
            Shortcut {
                sequence: String(index + 1)
                enabled: !win.typing && (!!win.item || !!win.list?.marks?.items.length) && index < Session.quickClients.length
                onActivated: win.assign(Session.quickClients[index])
            }
        }
    }
    Shortcut {
        sequence: "0"
        enabled: !win.typing && (!!win.item || !!win.list?.marks?.items.length || !!win.view?.finish)
        onActivated: win.item || win.list?.marks?.items.length ? win.assign(Session.internalClient) : win.view.finish()
    }
    Shortcut {
        sequence: "X"
        enabled: !win.typing && !!win.list?.marks && !!(win.list.markable ?? win.item)
        onActivated: win.markRow(0)
    }
    Shortcut {
        sequences: ["Shift+J", "Shift+Down"]
        enabled: !win.typing && !!win.list?.marks && !!(win.list.markable ?? win.item)
        onActivated: win.markRow(1)
    }
    Shortcut {
        sequences: ["Shift+K", "Shift+Up"]
        enabled: !win.typing && !!win.list?.marks && !!(win.list.markable ?? win.item)
        onActivated: win.markRow(-1)
    }
    Shortcut {
        sequence: "Ctrl+,"
        onActivated: Session.show("settings")
    }
    Shortcut {
        sequence: "Ctrl+Q"
        onActivated: win.leave()
    }
    Shortcut {
        sequence: "Ctrl+W"
        onActivated: win.close()
    }
    Shortcut {
        sequence: "Ctrl+Z"
        enabled: !win.typing
        onActivated: toast.undoLast()
    }
    Shortcut {
        sequence: "Ctrl+Return"
        enabled: Api.online && ![assignDialog, breakDialog, timesheet, profile, chooser, shortcuts, menu].some(popup => popup.visible)
        onActivated: win.page === "focus" && !FocusTimer.active ? win.view.start() : FocusTimer.toggle()
    }
    Shortcut {
        sequences: ["?", "Ctrl+?", "F1"]
        enabled: !win.typing
        onActivated: shortcuts.open()
    }
    Shortcut {
        sequences: ["Left", "["]
        enabled: !win.typing && !!win.view?.step
        onActivated: win.view.step(-1)
    }
    Shortcut {
        sequences: ["Right", "]"]
        enabled: !win.typing && !!win.view?.step
        onActivated: win.view.step(1)
    }
    Shortcut {
        sequence: "Return"
        enabled: !win.typing && !win.focused && !!win.list?.currentGroup
        onActivated: win.view.openGroup(win.list.currentGroup)
    }
    Shortcut {
        sequence: "N"
        enabled: !win.typing && Api.online
        onActivated: breakDialog.add()
    }
    Shortcut {
        sequence: "R"
        enabled: !win.typing && ["today", "activity"].includes(win.page)
        onActivated: Session.show("review")
    }
    Shortcut {
        sequence: "S"
        enabled: !win.typing && !!win.view?.skip
        onActivated: win.view.skip()
    }
    Shortcut {
        sequence: "T"
        enabled: !win.typing && !!win.view?.step
        onActivated: win.view.step(0)
    }
    Shortcut {
        sequences: ["J", "Down"]
        enabled: !win.typing && !!win.list
        onActivated: win.moveRow(1)
    }
    Shortcut {
        sequences: ["K", "Up"]
        enabled: !win.typing && !!win.list
        onActivated: win.moveRow(-1)
    }
    Shortcut {
        sequence: "Return"
        enabled: !!win.focused && !win.focused.popup?.visible
        onActivated: win.focused.act ? win.focused.act() : win.focused.click()
    }
    Shortcut {
        sequence: "Return"
        enabled: !win.typing && !win.focused && !!win.list?.currentBreak
        onActivated: breakDialog.show(win.list.currentBreak)
    }
    Shortcut {
        sequence: "Return"
        enabled: !win.typing && !win.focused && !!win.item
        onActivated: win.view.suggested ? win.view.pick(win.view.suggested) : win.view.onlyToday ? win.chooseClient(win.item) : win.onRow(() => assignDialog.show(win.item))
    }
    Shortcut {
        sequence: "C"
        enabled: !win.typing && (!!win.item || !!win.list?.marks?.items.length)
        onActivated: win.item ? win.onRow(() => win.chooseClient(win.item)) : win.chooseClient(win.list.marks.items[0])
    }
    Shortcut {
        sequence: "G"
        enabled: !win.typing && !!win.item
        onActivated: win.onRow(() => win.chooseCategory(win.item))
    }
    Shortcut {
        sequences: ["M", "Menu", "Shift+F10"]
        enabled: !win.typing && !!win.item
        onActivated: win.openMenu()
    }
    Shortcut {
        sequences: ["/", "Ctrl+F"]
        enabled: !win.typing && !!win.view?.focusFilter
        onActivated: win.view.focusFilter()
    }
    Shortcut {
        sequence: "PgDown"
        enabled: !win.typing && !!win.view?.scroll
        onActivated: win.view.scroll(1)
    }
    Shortcut {
        sequence: "PgUp"
        enabled: !win.typing && !!win.view?.scroll
        onActivated: win.view.scroll(-1)
    }
    Shortcut {
        sequence: "Escape"
        enabled: !win.typing && !!win.view?.back
        onActivated: win.list?.marks?.items.length && !win.view.onlyToday ? win.list.marks.clear() : win.view.back()
    }

    Item {
        anchors.fill: parent
        HoverHandler {
            id: pointer
        }

        Sidebar {
            id: sidebar
            height: parent.height
            compact: win.width < 1000
            onSearch: win.openPalette()
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: sidebar.width
            spacing: 0
            Banner {
                Layout.fillWidth: true
                problem: win.view && !win.view.isBlank ? win.view.problem ?? "" : ""
            }
            Loader {
                id: loader
                Keys.onTabPressed: event => {
                    const control = win.activeFocusItem === win.view ? win.firstControl(win.view) : null
                    event.accepted = !!control
                    if (control)
                        control.forceActiveFocus(Qt.TabFocusReason)
                }
                Layout.fillWidth: true
                Layout.fillHeight: true
                focus: true
                visible: !unreachable.visible
                opacity: Api.online || win.page === "settings" ? 1 : 0.55
                source: win.page.charAt(0).toUpperCase() + win.page.slice(1) + "Page.qml"
            }
            EmptyState {
                id: unreachable
                visible: !!win.view?.isBlank && (!Api.online || !!win.view.problem)
                title: Api.online ? "The server could not load this page" : "Your time cannot be shown yet"
                detail: Api.online ? win.view?.problem ?? "" : "This page loads by itself when the server answers."
                action: Api.online ? "Try again" : ""
                onTriggered: Api.refresh()
            }
            StatusBar {
                Layout.fillWidth: true
            }
        }
        Toast {
            id: toast
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.horizontalCenterOffset: sidebar.width / 2
            space: parent.width - sidebar.width - 40
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 66
        }
    }

    Chooser {
        id: chooser
    }
    AssignDialog {
        id: assignDialog
    }
    BreakDialog {
        id: breakDialog
    }
    TimesheetDialog {
        id: timesheet
    }
    ProfileDialog {
        id: profile
    }
    ShortcutsDialog {
        id: shortcuts
    }
    ItemMenu {
        id: menu
        parent: win.contentItem
    }
}

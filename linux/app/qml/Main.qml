import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

T.ApplicationWindow {
    id: win
    property string page: "today"
    property bool leaving: false
    property real refreshedAt: Date.now()
    readonly property var pages: ["today", "activity", "clients", "billing", "focus", "insights", "settings", "categories", "review"]
    readonly property bool typing: activeFocusItem instanceof TextInput || activeFocusItem instanceof TextEdit || hasPopup
    readonly property bool hasPopup: [chooser, assignDialog, breakDialog, excludeDialog, timesheet, profile, shortcuts, menu].some(popup => popup.visible)
    property bool quitting: false
    readonly property T.Control control: activeFocusItem as T.Control
    readonly property var focused: control?.visualFocus ? control : null
    readonly property Loader stage: stages.count ? stages.itemAt(pages.indexOf(page)) : null
    readonly property var view: stage?.item ?? null
    readonly property var list: view?.list
    readonly property var item: list?.current ?? null

    width: 1180
    height: 820
    minimumWidth: 420
    minimumHeight: 420
    visible: true
    title: "Personale"
    color: Theme.background

    /** The history can hold steps of invoices, and the page of Billing goes with the switch. */
    readonly property bool hasBilling: Settings.billing
    onHasBillingChanged: {
        toast.forget()
        if (page === "billing" && !hasBilling)
            Session.show("clients")
    }

    /** A page, or "break:" with the start of a break, or "review:" with a day. */
    function open(name) {
        const start = Date.parse(name.startsWith("break:") ? name.slice(6) : "")
        const isReview = /^review(:|$)/.test(name)
        if (isReview) {
            const day = Format.readDate(name.slice(7))
            Session.tick()
            Session.date = day && day < Session.today ? day : Session.today
        }
        if (start)
            openBreak(new Date(start))
        else if (isReview || pages.includes(name))
            Session.show(isReview ? "review" : name)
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
                breakDialog.get().show(entry)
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
        if (row && !view.shows(row))
            view.reveal(row)
        else
            action()
    }

    function assign(client, project) {
        if (list.marks?.items.length)
            Rules.assignMany(list.marks, client, project)
        else
            onRow(() => give(item, client, project))
    }

    /** For a row that matches the rules of several clients, the first numbers are these clients. */
    function press(number) {
        const choice = list.marks?.items.length ? undefined : Rules.conflictOf(item)[number]
        if (choice)
            assign(choice.client, choice.project ?? "")
        else
            assign(Session.quickClients[number])
    }

    function give(item, client, project) {
        if (view.pick)
            view.pick(client, item, project)
        else
            Rules.assignClient(item, client, project)
    }

    function assignAlways() {
        if (view.toggleScope)
            view.toggleScope()
        else
            onRow(() => openAssign(Object.assign({}, item, {
                    once: false
                })))
    }

    function openAssign(item) {
        if (!Rules.refuseBilled(item))
            assignDialog.get().show(item)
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
        menu.get().show(item ?? list.currentExcluded, row ? row.mapToItem(contentItem, 40, row.height) : Qt.point((width - menu.get().width) / 2, height / 4), true)
    }

    function openClient(client) {
        Session.show("clients")
        view.openClient(client)
    }

    function refresh() {
        refreshedAt = Date.now()
        Session.tick()
        Settings.reload()
        Desktop.refresh()
        Api.refresh()
    }

    function clientOptions(now) {
        return Session.choices.map(choice => ({
                    label: Session.fullName(choice.client, choice.project),
                    value: choice,
                    color: Session.clientColor(choice.client),
                    detail: now?.client === choice.client && (now.project ?? "") === choice.project ? "Now" : ""
                }))
    }

    function toggleWork() {
        if (Work.running)
            Work.stop()
        else if (Session.choices.length)
            chooser.get().choose({
                placeholder: "Which client do you work for now?",
                options: clientOptions(),
                handler: choice => Work.start(choice.client, choice.project)
            })
    }

    function reviewOpenDays() {
        Api.ask("GET", Session.recentDaysPath(), undefined, (ok, days) => {
            if (!ok)
                return
            const open = Session.openDays(days)
            const next = open.find(day => day.date < Session.today) ?? open[0]
            if (!next) {
                toast.show("All time of the last 14 days has a client")
                return
            }
            Session.date = next.date
            Session.show("review")
        })
    }

    function chooseClient(item) {
        if (!item)
            return
        const marked = list?.marks?.items.length ?? 0
        if (!marked && Rules.refuseBilled(item))
            return
        const what = Rules.isTimed(item) && !view?.always ? Rules.covered([item]) : "“" + Session.nameOf(item) + "”"
        chooser.get().choose({
            placeholder: marked ? "Assign " + marked + " rows to…" : "Assign " + what + " to…",
            createLabel: "New client “%1”",
            options: [...clientOptions(marked ? null : item),
                {
                    label: Session.label(Session.internalClient),
                    value: {
                        client: Session.internalClient,
                        project: ""
                    },
                    color: Session.clientColor(Session.internalClient)
                }
            ],
            handler: choice => {
                const [client, project] = typeof choice === "string" ? [choice, ""] : [choice.client, choice.project]
                if (marked)
                    win.assign(client, project)
                else
                    win.give(item, client, project)
            }
        })
    }

    function chooseCategory(item) {
        if (!item)
            return
        chooser.get().choose({
            placeholder: "Category of all time in " + Session.appName(item),
            options: Session.categoryNames.map(name => ({
                        label: name,
                        value: name,
                        color: Theme.category(name),
                        detail: name === item.category ? "Now" : ""
                    })),
            handler: category => Apps.assignCategory(item, category)
        })
    }

    function openDate(date) {
        Session.date = date > Session.today ? Session.today : date
        if (Session.page !== "activity")
            Session.show("today")
    }

    function openPalette() {
        const go = (label, page, keys, glyph) => ({
                    label: label,
                    keys: keys,
                    glyph: glyph,
                    value: () => Session.show(page)
                })
        const onRow = item ? [
            {
                label: "Assign “" + Session.nameOf(item) + "” to a client",
                keys: "C",
                glyph: "briefcase",
                value: () => chooseClient(item)
            },
            {
                label: "Change category of " + Session.appName(item),
                keys: "G",
                glyph: "tag",
                value: () => chooseCategory(item)
            }
        ] : []
        const recorded = Tracking.isRecording && Tracking.shown ? [
            {
                label: "Change what is recorded now: " + Session.appName(Tracking.shown),
                detail: [Tracking.clientName, Tracking.why].filter(part => part).join(", "),
                glyph: "pencil",
                value: () => Tracking.change()
            }
        ] : []
        const tracking = !Desktop.installed || !Api.online ? [] : [Desktop.trackerRunning ? {
                label: "Pause tracking",
                glyph: "pause",
                value: () => Session.pauseRequested()
            } : {
                label: Tracking.remedy || "Resume tracking",
                glyph: "play",
                value: () => Desktop.startTracker()
            }]
        const months = [["last month", -1], ["this month", 0]].map(([name, shift]) => Object.assign({
                name: name
            }, Session.monthSpan(Format.month(Session.today, shift))))
        const timesheets = [].concat(...Session.sortedClients.filter(name => Session.activeClients.includes(name)).map(client => months.map(month => ({
                        label: (Settings.billing ? "Timesheet: " : "Hours: ") + client + ", " + month.name,
                        detail: month.period,
                        glyph: "calendar",
                        value: () => Session.timesheetRequested(client, undefined, month.from, month.to, month.period, false)
                    }))))
        const work = [...(Work.running ? [
                    {
                        label: "Stop working for " + Work.name,
                        keys: "Ctrl Shift Enter",
                        glyph: "square",
                        value: () => Work.stop()
                    }
                ] : []), ...Session.sortedClients.filter(name => Session.activeClients.includes(name) && name !== Work.name).map(name => ({
                        label: "Work for " + name,
                        detail: Work.running ? "Ends the work for " + Work.name : "Until you stop",
                        color: Session.clientColor(name),
                        value: () => Work.start(name, "")
                    }))]
        chooser.get().choose({
            placeholder: "Search clients, pages, dates and actions",
            dateLabel: "Go to %1",
            options: [...onRow, go("Today", "today", "Ctrl 1", "house"), go("Activity", "activity", "Ctrl 2", "activity"), go("Clients", "clients", "Ctrl 3", "briefcase"), go("Focus", "focus", "Ctrl 4", "timer"), go("Insights", "insights", "Ctrl 5", "sparkles"), go("Settings", "settings", "Ctrl ,", "settings"), go("Categories", "categories", "", "tag"), go("Keyboard shortcuts", "shortcuts", "?", "keyboard"),
                {
                    label: FocusTimer.active ? "End the focus session" : "Start a focus session, " + Settings.focusMinutes + " min",
                    keys: "Ctrl Enter",
                    glyph: FocusTimer.active ? "square" : "play",
                    value: () => FocusTimer.toggle()
                },
                ...recorded, ...tracking,
                {
                    label: "Add time",
                    keys: "N",
                    glyph: "plus",
                    value: () => breakDialog.get().add()
                },
                go("Review day", "review", "R", "check"),
                {
                    label: "Review earlier days",
                    glyph: "check",
                    value: () => win.reviewOpenDays()
                },
                ...(Session.hasNoRules ? [] : [
                        {
                            label: "Timeline: show " + (Settings.byClient ? "categories" : "clients"),
                            glyph: "activity",
                            value: () => Settings.byClient = !Settings.byClient
                        }
                    ]),
                {
                    label: "Undo the last change",
                    keys: "Ctrl Z",
                    glyph: "undo",
                    value: () => toast.undoLast()
                },
                ...Session.sortedClients.map(name => ({
                            label: name,
                            detail: "Client",
                            color: Session.clientColor(name),
                            value: () => win.openClient(name)
                        })), ...work, ...timesheets, ...(Settings.billing ? [
                        {
                            label: "Close " + Qt.formatDate(Format.parse(months[0].from), "MMMM"),
                            detail: "Billing",
                            glyph: "circle-check",
                            value: () => Session.billingRequested(months[0].from)
                        }
                    ] : []),
                {
                    label: "Add client",
                    glyph: "plus",
                    value: () => Session.profileRequested("")
                },
                {
                    label: "Add client rule",
                    glyph: "plus",
                    value: () => assignDialog.get().show({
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
        Session.show(pages.includes(page) ? page : "today")
        page = Session.page
        if (/^(break|review):/.test(wanted))
            open(wanted)
        Qt.callLater(() => win.focusPage())
    }
    onActiveChanged: {
        if (active)
            Desktop.withdraw()
        if (active && Date.now() - refreshedAt > 1000)
            refresh()
    }
    onActiveFocusItemChanged: {
        const isText = activeFocusItem instanceof TextInput || activeFocusItem instanceof TextEdit
        if (isText && view?.holds?.(activeFocusItem))
            view.reveal(activeFocusItem)
        else if (activeFocusItem === contentItem || activeFocusItem === stage || activeFocusItem?.visible === false)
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
        Api.ask("GET", "/api/pomodoro/active", undefined, (ok, session) => {
            if (!ok || visible)
                return
            if (!session)
                leave()
            else if (!Settings.focusHintSeen)
                explainHiding()
        }, true)
    }

    /** Once per installation. If that cannot be saved, it is not said. */
    function explainHiding() {
        Settings.focusHintSeen = true
        if (Settings.focusHintSeen)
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
    /** Each write that ends gives the next one the same time. */
    Timer {
        id: patience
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
            shortcuts.get().open()
        }
        function onToast(message, undo) {
            toast.show(message, undo)
        }
        function onProblemFound(message) {
            toast.show(message, undefined, true)
        }
        function onTakenOff(undo) {
            toast.drop(undo)
        }
        function onAssignRequested(item) {
            win.openAssign(item)
        }
        function onBreakRequested(entry) {
            if (entry.entryId)
                breakDialog.get().show(Object.assign(Entries.whole(entry), {
                    clients: win.view.clientsOf(entry.entryId)
                }))
            else
                breakDialog.get().show(entry)
        }
        function onPointRequested(point) {
            breakDialog.get().addPoint(point)
        }
        function onExclusionRequested(range) {
            excludeDialog.get().show(range)
        }
        function onWorkRequested() {
            win.toggleWork()
        }
        function onClientRequested(item) {
            win.chooseClient(item)
        }
        function onCategoryRequested(item) {
            win.chooseCategory(item)
        }
        function onMenuRequested(item) {
            menu.get().show(item, win.focused ? win.focused.mapToItem(win.contentItem, 40, 30) : pointer.point.position, !!win.focused)
        }
        function onEntryOpened(item) {
            Session.date = item.lastDate
            Session.show("activity")
            win.view.search(Session.title(item) || item.app)
        }
        function onPauseRequested() {
            chooser.get().choose({
                heading: "Pause tracking for how long?",
                options: [["Until I resume it", 0], ["15 minutes", 15], ["1 hour", 60], ["3 hours", 180]].map(([label, minutes]) => ({
                            label: label,
                            detail: minutes ? "Resumes at " + Qt.formatTime(new Date(Date.now() + minutes * 60000), "HH:mm") : "",
                            glyph: "pause",
                            value: () => Desktop.stopTracker(minutes)
                        })),
                handler: action => action()
            })
        }
        function onPrivacyRequested(options, named) {
            chooser.get().choose({
                placeholder: "Which app or website is private?",
                options: options,
                createLabel: "Make “%1” private",
                handler: action => typeof action === "string" ? named(action) : action()
            })
        }
        function onChoiceRequested(heading, options) {
            chooser.get().choose({
                heading: heading,
                options: options,
                handler: action => action()
            })
        }
        function onDateRequested(question, label, options, handler) {
            chooser.get().choose({
                placeholder: question,
                dateLabel: label,
                options: options,
                handler: handler
            })
        }
        function onRuleOpened(rule) {
            assignDialog.get().edit(rule)
        }
        function onProfileRequested(client) {
            profile.get().show(client)
        }
        function onTimesheetRequested(client, project, from, to, period, asInvoice) {
            timesheet.get().show(client, project, from, to, period, asInvoice)
        }
        function onBillingRequested(month) {
            Session.show("billing")
            win.view.month = month === Format.month(Session.today, -1) ? "" : month
        }
        function onMonthRequested(month) {
            Session.show("clients")
            win.view.openMonth(month)
        }
        function onRangeAdded(from, to) {
            breakDialog.get().addAt(from, to)
        }
        function onTimeRequested() {
            breakDialog.get().add()
        }
        function onActivityRequested(start) {
            Session.show("activity")
            win.view.openSession(start)
        }
        function onMomentRequested(date, time) {
            Session.date = date
            Session.show("activity")
            win.view.showAll()
            win.view.goTo(time)
        }
        function onStretchRequested(date, from, to) {
            Session.date = date
            Session.show("activity")
            win.view.showAll()
            win.view.goToStretch(from, to)
        }
    }
    Connections {
        target: Api
        function onFailed(path, isWrite, answer) {
            toast.show(Session.failureText(path, isWrite, answer), undefined, true)
        }
        function onBaseUrlChanged() {
            toast.forget()
        }
        function onWritesChanged() {
            if (win.leaving && Api.writes === 0)
                win.quit()
            else if (win.leaving)
                patience.restart()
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
    Binding {
        target: Api
        property: "isWatched"
        value: win.visible
    }
    Binding {
        target: FocusTimer
        property: "isWatched"
        value: win.visible
    }
    Binding {
        target: FocusTimer
        property: "hasFocus"
        value: win.active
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
        running: win.visible || FocusTimer.active
        onTriggered: {
            Session.tick()
            Settings.reload()
            Api.poll()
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
                enabled: !win.typing && (!!win.item || !!win.list?.marks?.items.length) && index < Math.max(Session.quickClients.length, Rules.conflictOf(win.item).length)
                onActivated: win.press(index)
            }
        }
    }
    Shortcut {
        sequence: "0"
        enabled: !win.typing && (!!win.item || !!win.list?.marks?.items.length || !!win.view?.finish)
        onActivated: win.item || win.list?.marks?.items.length ? win.assign(Session.internalClient) : win.onRow(() => win.view.finish())
    }
    Shortcut {
        sequence: "X"
        enabled: !win.typing && !!win.list?.marks && !!(win.list.markable ?? win.item)
        onActivated: win.onRow(() => win.markRow(0))
    }
    Shortcut {
        sequences: ["Shift+J", "Shift+Down"]
        enabled: !win.typing && !!win.list?.marks && !!(win.list.markable ?? win.item)
        onActivated: win.onRow(() => win.markRow(1))
    }
    Shortcut {
        sequences: ["Shift+K", "Shift+Up"]
        enabled: !win.typing && !!win.list?.marks && !!(win.list.markable ?? win.item)
        onActivated: win.onRow(() => win.markRow(-1))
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
        enabled: Api.online && !hasPopup
        onActivated: win.page === "focus" && !FocusTimer.active ? win.view.start() : FocusTimer.toggle()
    }
    Shortcut {
        sequence: "Ctrl+Shift+Return"
        enabled: Api.online && !win.typing
        onActivated: win.toggleWork()
    }
    Shortcut {
        sequences: ["?", "Ctrl+?", "F1"]
        enabled: !win.typing
        onActivated: shortcuts.get().open()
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
        onActivated: breakDialog.get().add()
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
        onActivated: win.onRow(() => breakDialog.get().show(win.list.currentBreak))
    }
    Shortcut {
        sequence: "Return"
        enabled: !win.typing && !win.focused && !!win.list?.currentPoint && Api.online
        onActivated: win.onRow(() => Session.pointRequested(win.list.currentPoint))
    }
    Shortcut {
        sequence: "Return"
        enabled: !win.typing && !win.focused && !!win.list?.currentExcluded && Api.online
        onActivated: win.onRow(() => Entries.restoreTime(win.list.currentExcluded))
    }
    Shortcut {
        sequences: ["+", "="]
        enabled: !win.typing && !!win.view?.zoom
        onActivated: win.view.zoom(2)
    }
    Shortcut {
        sequence: "-"
        enabled: !win.typing && !!win.view?.zoom
        onActivated: win.view.zoom(0.5)
    }
    Shortcut {
        sequence: "W"
        enabled: !win.typing && !!win.view?.zoom
        onActivated: win.view.zoom(0)
    }
    Shortcut {
        sequence: "Return"
        enabled: !win.typing && !win.focused && !!win.item
        onActivated: win.onRow(() => win.view.accept ? win.view.accept() : win.list.marks?.items.length ? win.openAssign(win.item) : Rules.settle(win.item))
    }
    Shortcut {
        sequence: "Shift+Return"
        enabled: !win.typing && !!win.view?.acceptAll
        onActivated: win.view.acceptAll()
    }
    Shortcut {
        sequence: "A"
        enabled: !win.typing && !!win.item
        onActivated: win.assignAlways()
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
        enabled: !win.typing && (!!win.item || !!win.list?.openMenu || !!win.list?.currentExcluded)
        onActivated: win.list.openMenu ? win.list.openMenu() : win.onRow(win.openMenu)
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
        onActivated: win.list?.marks?.items.length ? win.list.marks.clear() : win.view.back()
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
                id: banner
                Layout.fillWidth: true
                isBlank: win.view?.isBlank ?? false
                problem: win.view && !win.view.isBlank ? win.view.problem ?? "" : ""
            }
            Item {
                id: area
                Layout.fillWidth: true
                Layout.fillHeight: true
                Repeater {
                    id: stages
                    model: win.pages
                    Loader {
                        id: stage
                        required property string modelData
                        readonly property bool isCurrent: win.page === modelData
                        visible: isCurrent
                        property bool isVisited: false
                        active: isVisited && (modelData !== "billing" || Settings.billing)
                        focus: isCurrent
                        anchors.fill: isCurrent ? parent : undefined
                        source: modelData.charAt(0).toUpperCase() + modelData.slice(1) + "Page.qml"
                        onIsCurrentChanged: if (isCurrent)
                            isVisited = true
                        Component.onCompleted: isVisited = isCurrent
                        Keys.onTabPressed: event => {
                            const control = win.activeFocusItem === win.view ? win.firstControl(win.view) : null
                            event.accepted = !!control
                            if (control)
                                control.forceActiveFocus(Qt.TabFocusReason)
                        }
                    }
                }
                Placeholder {
                    isWaiting: !!win.view?.isBlank && !unreachable.visible
                    x: Math.round((parent.width - width) / 2)
                    y: 100
                    width: Math.min(parent.width - 2 * Theme.loose, Theme.narrowPage)
                    rows: 6
                }
                EmptyState {
                    id: unreachable
                    glyph: "triangle-alert"
                    anchors.fill: parent
                    anchors.topMargin: Theme.wide
                    visible: !!win.view?.isBlank && (!Api.online || !!win.view.problem)
                    title: Api.online ? "The server could not load this page" : "Your time cannot be shown yet"
                    detail: Api.online ? (win.view?.problem ?? "") + (/[.!?]$/.test(win.view?.problem ?? "") ? "" : ".") + " Your recorded time is safe. Try again, or restart the server if this stays." : "The server does not answer. Your recorded time is safe. This page loads by itself when the server is back."
                    action: Api.online ? "Try again" : ""
                    onTriggered: Api.refresh()
                }
            }
            StatusBar {
                id: statusBar
                Layout.fillWidth: true
            }
        }
    }

    Lazy {
        id: chooser
        host: win.contentItem
        Chooser {}
    }
    Lazy {
        id: assignDialog
        host: win.contentItem
        AssignDialog {}
    }
    Lazy {
        id: breakDialog
        host: win.contentItem
        BreakDialog {}
    }
    Lazy {
        id: excludeDialog
        host: win.contentItem
        ExcludeDialog {}
    }
    Lazy {
        id: timesheet
        host: win.contentItem
        TimesheetDialog {}
    }
    Lazy {
        id: profile
        host: win.contentItem
        ProfileDialog {}
    }
    Lazy {
        id: shortcuts
        host: win.contentItem
        ShortcutsDialog {}
    }
    Lazy {
        id: menu
        host: win.contentItem
        ItemMenu {}
    }
    Toast {
        id: toast
        sidebar: win.width - area.width
        isRaised: isError && win.hasPopup
    }
    Tip {
        id: tip
    }
}

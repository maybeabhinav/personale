import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

T.ApplicationWindow {
    id: win
    property string page: "today"
    property bool leaving: false
    property real refreshedAt: Date.now()
    readonly property var pages: ["today", "activity", "clients", "rules", "billing", "focus", "insights", "settings", "categories", "review"]
    readonly property bool typing: activeFocusItem instanceof TextInput || activeFocusItem instanceof TextEdit || hasPopup
    readonly property bool hasPopup: [chooser, assignDialog, breakDialog, excludeDialog, timesheet, profile, shortcuts, menu].some(popup => popup.visible)
    property bool quitting: false
    readonly property T.Control control: activeFocusItem as T.Control
    readonly property var focused: control?.visualFocus ? control : null
    readonly property Loader stage: stages.count ? stages.itemAt(pages.indexOf(page)) : null
    readonly property var view: stage?.item ?? null
    readonly property var list: view?.list
    readonly property var item: list?.current ?? null
    /** A row, or several, that can get a client. */
    readonly property bool hasChoice: !!view?.bar?.item || !!view?.bar?.isMany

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
        Session.date = Session.dayOf(start)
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

    /** Several chosen rows need no look at one of them. */
    function onBar(action) {
        if (view.bar.isMany)
            action()
        else
            onRow(action)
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
        Desktop.countRefused()
        Api.refresh()
    }

    function clientOptions(now) {
        return Session.choices.map(choice => ({
                    label: Session.fullName(choice.client, choice.project),
                    value: choice,
                    color: Session.clientColor(choice.client),
                    isSplit: Session.sharesColor(choice.client),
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
        const ask = (path, then) => Api.ask("GET", Session.recentPath(path), undefined, (ok, rows) => ok && then(rows))
        ask("/api/clients/days", days => ask("/api/clients/no-input", untouched => {
                const open = Session.openDays(days, untouched)
                const next = open.find(day => day.date < Session.today) ?? open[0]
                if (!next) {
                    toast.show("All time of the last 14 days is assigned")
                    return
                }
                Session.date = next.date
                Session.show("review")
            }))
    }

    function chooseClient(item) {
        if (!item)
            return
        const marked = list?.marks?.items.length ?? 0
        if (!marked && Rules.refuseBilled(item))
            return
        const bar = view?.bar
        const what = Rules.isTimed(item) && !bar?.always ? Rules.covered([item]) : "“" + Session.nameOf(item) + "”"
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
                if (bar)
                    bar.give(client, project, item)
                else
                    Rules.assignClient(item, client, project)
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
        const inGroup = (group, options) => options.map(option => Object.assign({
                    group: group
                }, option))
        const go = (label, page, keys, glyph, also) => ({
                    label: label,
                    keys: keys,
                    glyph: glyph,
                    also: also ?? "",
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
                label: "Change what is tracked now: " + Session.appName(Tracking.shown),
                detail: [Tracking.clientName, Tracking.why].filter(part => part).join(", "),
                glyph: "pencil",
                value: () => Tracking.change()
            }
        ] : []
        const tracking = !Desktop.installed || !Api.online ? [] : [Desktop.trackerRunning ? {
                label: "Pause tracking",
                also: "stop",
                glyph: "pause",
                value: () => Session.pauseRequested()
            } : {
                label: Tracking.kind === "paused" ? "Resume tracking" : Tracking.remedy,
                glyph: "play",
                value: () => Desktop.startTracker()
            }]
        const months = [["last month", -1], ["this month", 0]].map(([name, shift]) => Object.assign({
                name: name
            }, Session.monthSpan(Format.month(Session.today, shift))))
        const timesheets = [].concat(...Session.sortedClients.filter(name => Session.activeClients.includes(name)).map(client => months.map(month => ({
                        label: (Settings.billing ? "Timesheet: " : "Hours: ") + client + ", " + month.name,
                        detail: month.period,
                        also: "export timesheet csv copy report",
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
                        isSplit: Session.sharesColor(name),
                        value: () => Work.start(name, "")
                    }))]
        chooser.get().choose({
            placeholder: "Search clients, pages, dates and actions",
            dateLabel: "Go to %1",
            options: [...inGroup("Selected row", onRow), ...inGroup("Pages", [go("Today", "today", "Ctrl 1", "house"), go("Activity", "activity", "Ctrl 2", "activity"), go("Clients", "clients", "Ctrl 3", "briefcase", "customers"), go("Focus", "focus", "Ctrl 4", "timer", "pomodoro"), go("Insights", "insights", "Ctrl 5", "sparkles", "statistics report"), go("Settings", "settings", "Ctrl ,", "settings", "preferences options"), go("Rules", "rules", "", "briefcase", "keywords always"), go("Categories", "categories", "", "tag")]), ...inGroup("Actions", [go("Export" + (Settings.billing ? "" : " hours"), "clients", "", "calendar", "csv copy report"), go("Review day", "review", "R", "check", "unassigned"),
                    {
                        label: FocusTimer.active ? "End the focus session" : "Start a focus session, " + Settings.focusMinutes + " min",
                        keys: "Ctrl Enter",
                        glyph: FocusTimer.active ? "square" : "play",
                        value: () => FocusTimer.toggle()
                    },
                    ...recorded, ...tracking,
                    {
                        label: "Add time",
                        also: "manual entry call meeting",
                        keys: "N",
                        glyph: "plus",
                        value: () => breakDialog.get().add()
                    },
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
                    go("Keyboard shortcuts", "shortcuts", "?", "keyboard")]), ...inGroup("Settings", [["Tracking", "idle away breaks remind t3 code remote"], ["Privacy", "do not record hide titles ignore exclude private incognito windows"], ["Rules", "clients keywords projects folders"], ["Day", "day starts target goal"], ["System", "backup extension browser login autostart colors theme dark light server address"], ["Billing", "money rates invoices tax rounding currency"]].map(([name, words]) => ({
                            label: "Settings: " + name,
                            also: words,
                            glyph: "settings",
                            value: () => {
                                Session.show("settings")
                                view.back()
                                view.section = name
                            }
                        }))), ...inGroup("Clients", Session.sortedClients.map(name => ({
                            label: name,
                            detail: "Client",
                            color: Session.clientColor(name),
                            isSplit: Session.sharesColor(name),
                            value: () => win.openClient(name)
                        }))), ...inGroup("Work for a client", work), ...inGroup(Settings.billing ? "Timesheets" : "Hours of a client", [...timesheets, ...(Settings.billing ? [
                            {
                                label: "Close " + Qt.formatDate(Format.parse(months[0].from), "MMMM"),
                                detail: "Billing",
                                glyph: "circle-check",
                                value: () => Session.billingRequested(months[0].from)
                            }
                        ] : [])]), ...inGroup("Days", Array.from({
                    length: 14
                }, (_, back) => Format.addDays(Session.today, -1 - back)).map((date, back) => ({
                            label: Format.longDate(date),
                            detail: back === 0 ? "Yesterday" : date,
                            glyph: "calendar",
                            value: () => win.openDate(date)
                        })))],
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
    readonly property bool isAnswered: Session.isAnswered
    onIsAnsweredChanged: if (isAnswered)
        Apps.tellIgnored()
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
                win.view?.forceActiveFocus()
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
        function onOffered(undo, offer) {
            toast.suggest(undo, offer)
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
        function onPausesRequested() {
            Session.show("review")
            win.view.openPauses()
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
        function onFocusCategoriesRequested() {
            Session.show("categories")
            win.view.part = "focus"
        }
        function onPrivacyRequested(question, label, options, named) {
            chooser.get().choose({
                placeholder: question,
                options: options,
                createLabel: label,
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
        function onMomentRequested(date, instant) {
            Session.date = date
            Session.show("activity")
            win.view.showAll()
            win.view.goTo(instant)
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
        target: win
        enabled: !Session.isDrawn
        function onFrameSwapped() {
            Session.isDrawn = true
            Desktop.countRefused()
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
            if (win.visible)
                Desktop.countRefused()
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
                enabled: !win.typing && (win.hasChoice ? index < Math.max(Session.quickClients.length, win.view.bar.choices.length) : win.page === "clients" && index < Session.quickClients.length)
                onActivated: win.hasChoice ? win.onBar(() => win.view.bar.press(index)) : win.view.openClient(Session.quickClients[index])
            }
        }
    }
    Shortcut {
        sequence: "0"
        enabled: !win.typing && (win.hasChoice || !!win.view?.bar?.canFinish)
        onActivated: win.onBar(() => win.view.bar.finish())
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
        enabled: Api.online && FocusTimer.isKnown && !hasPopup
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
        enabled: !win.typing && !win.focused && !win.view?.bar?.isShown && !!win.list?.currentGroup
        onActivated: win.view.openGroup(win.list.currentGroup)
    }
    Shortcut {
        sequence: "N"
        enabled: !win.typing && Api.online
        onActivated: breakDialog.get().add()
    }
    Shortcut {
        sequence: "R"
        enabled: !win.typing && !Session.hasNoRules && ["today", "activity"].includes(win.page)
        onActivated: win.view.review ? win.view.review() : Session.show("review")
    }
    Shortcut {
        sequence: "S"
        enabled: !win.typing && !!win.view?.skip
        onActivated: win.view.skip()
    }
    Shortcut {
        sequence: "P"
        enabled: !win.typing && !!win.view?.hasParts
        onActivated: win.view.toggleParts()
    }
    Shortcut {
        sequence: "Ctrl+A"
        enabled: !win.typing && !!toast.offer
        onActivated: toast.answer(toast.offer.accept)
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
        enabled: !win.typing && !!win.view?.toggleWhole
        onActivated: win.view.toggleWhole()
    }
    Shortcut {
        sequence: "Return"
        enabled: !win.typing && !win.focused && !!win.view?.bar?.isShown
        onActivated: win.onBar(() => win.view.bar.accept())
    }
    Shortcut {
        sequence: "Shift+Return"
        enabled: !win.typing && !!win.view?.acceptAll
        onActivated: win.view.acceptAll()
    }
    Shortcut {
        sequence: "A"
        enabled: !win.typing && !!win.view?.bar?.item
        onActivated: win.onRow(() => win.view.bar.toggleScope())
    }
    Shortcut {
        sequence: "C"
        enabled: !win.typing && win.hasChoice
        onActivated: win.onBar(() => win.view.bar.choose())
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
        enabled: !win.typing && (!!win.view?.focusFilter || win.page === "clients")
        onActivated: {
            if (win.page === "clients")
                Session.show("rules")
            win.view.focusFilter()
        }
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
        onActivated: win.view.bar?.isMany ? win.list.marks.clear() : win.view.bar?.always && !win.view.bar.isReview ? win.view.bar.always = false : win.view.back()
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
            TrackingBar {
                id: trackingBar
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
                    readonly property int margin: win.view?.margin ?? Theme.loose
                    x: Theme.pageLeft(parent.width)
                    y: parent.width < 560 ? 128 : 100
                    width: Math.min(parent.width - 2 * margin, win.view?.maximumWidth ?? Theme.widePage)
                    rows: 6
                }
                EmptyState {
                    id: unreachable
                    glyph: "triangle-alert"
                    anchors.fill: parent
                    anchors.margins: Theme.loose
                    visible: !!win.view?.isBlank && (!Api.online || !!win.view.problem)
                    title: Api.online ? "The server could not load this page" : "Your time cannot be shown yet"
                    detail: Api.online ? (win.view?.problem ?? "") + (/[.!?]$/.test(win.view?.problem ?? "") ? "" : ".") + " Your recorded time is safe. Try again, or restart the server if this stays." : "The server does not answer. Your recorded time is safe. This page loads by itself when the server is back."
                    action: Api.online ? "Try again" : ""
                    onTriggered: Api.refresh()
                }
            }
        }
    }

    Lazy {
        id: chooser
        host: win.contentItem
        source: "Chooser.qml"
    }
    Lazy {
        id: assignDialog
        host: win.contentItem
        source: "AssignDialog.qml"
    }
    Lazy {
        id: breakDialog
        host: win.contentItem
        source: "BreakDialog.qml"
    }
    Lazy {
        id: excludeDialog
        host: win.contentItem
        source: "ExcludeDialog.qml"
    }
    Lazy {
        id: timesheet
        host: win.contentItem
        source: "TimesheetDialog.qml"
    }
    Lazy {
        id: profile
        host: win.contentItem
        source: "ProfileDialog.qml"
    }
    Lazy {
        id: shortcuts
        host: win.contentItem
        source: "ShortcutsDialog.qml"
    }
    Lazy {
        id: menu
        host: win.contentItem
        source: "ItemMenu.qml"
        values: ({
                marks: Qt.binding(() => win.list?.marks ?? null)
            })
    }
    Toast {
        id: toast
        sidebar: win.width - area.width
        dock: win.view?.dockHeight ?? 0
        isRaised: isError && win.hasPopup
    }
    Tip {
        id: tip
    }
}

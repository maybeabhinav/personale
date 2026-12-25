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
    readonly property bool canMark: !!list?.marks && !!(list.markable ?? item)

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

    /** On an empty Today it is the latest open day. */
    function review() {
        if (view.review)
            view.review()
        else
            Session.show("review")
    }

    function filter() {
        if (page === "clients")
            Session.show("rules")
        view.focusFilter()
    }

    function goBack() {
        const bar = view.bar
        if (bar?.isMany)
            list.marks.clear()
        else if (bar?.always && !bar.isReview)
            bar.always = false
        else
            view.back()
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
        if (Api.isLive)
            Api.poll()
        else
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
        const options = []
        let group = "Selected row"
        const add = (label, glyph, value, keys, also, detail) => options.push({
                group: group,
                label: label,
                glyph: glyph,
                value: value,
                keys: keys,
                also: also,
                detail: detail
            })
        const addPage = (label, page, glyph, keys, also) => add(label, glyph, () => Session.show(page), keys, also)
        const addClient = (label, detail, name, value) => options.push({
                group: group,
                label: label,
                detail: detail,
                color: Session.clientColor(name),
                isSplit: Session.sharesColor(name),
                value: value
            })
        const active = Session.sortedClients.filter(name => Session.activeClients.includes(name))
        const months = [["last month", -1], ["this month", 0]].map(([name, shift]) => Object.assign({
                name: name
            }, Session.monthSpan(Format.month(Session.today, shift))))

        if (item) {
            add("Assign “" + Session.nameOf(item) + "” to a client", "briefcase", () => chooseClient(item), "C")
            add("Change category of " + Session.appName(item), "tag", () => chooseCategory(item), "G")
        }

        group = "Pages"
        addPage("Today", "today", "house", "Ctrl 1")
        addPage("Activity", "activity", "activity", "Ctrl 2")
        addPage("Clients", "clients", "briefcase", "Ctrl 3", "customers")
        addPage("Focus", "focus", "timer", "Ctrl 4", "pomodoro")
        addPage("Insights", "insights", "sparkles", "Ctrl 5", "statistics report")
        addPage("Settings", "settings", "settings", "Ctrl ,", "preferences options")
        addPage("Rules", "rules", "briefcase", "", "keywords always")
        addPage("Categories", "categories", "tag")

        group = "Actions"
        addPage("Export" + (Settings.billing ? "" : " hours"), "clients", "calendar", "", "csv copy report")
        add("Review day", "check", () => review(), "R", "unassigned")
        add(FocusTimer.active ? "End the focus session" : "Start a focus session, " + Settings.focusMinutes + " min", FocusTimer.active ? "square" : "play", () => FocusTimer.toggle(), "Ctrl Enter")
        if (Tracking.isRecording && Tracking.shown)
            add("Change what is tracked now: " + Session.appName(Tracking.shown), "pencil", () => Tracking.change(), "", "", [Tracking.clientName, Tracking.why].filter(part => part).join(", "))
        if (Desktop.trackerRunning)
            add("Pause tracking", "pause", () => Tracking.choosePause(), "", "stop")
        else if (Desktop.installed)
            add(Tracking.kind === "stopped" ? Tracking.remedy : "Resume tracking", "play", () => Desktop.startTracker())
        add("Add time", "plus", () => breakDialog.get().add(), "N", "manual entry call meeting")
        add("Review earlier days", "check", () => reviewOpenDays())
        if (!Session.hasNoRules)
            add("Timeline: show " + (Settings.byClient ? "categories" : "clients"), "activity", () => Settings.byClient = !Settings.byClient)
        add("Undo the last change", "undo", () => toast.undoLast(), "Ctrl Z")
        add("Add client", "plus", () => Session.profileRequested(""))
        add("Add client rule", "plus", () => openAssign({}))
        addPage("Keyboard shortcuts", "shortcuts", "keyboard", "?")

        group = "Settings"
        for (const [name, words] of [["Tracking", "idle away breaks remind t3 code remote"], ["Privacy", "do not record hide titles ignore exclude private incognito windows"], ["Rules", "clients keywords projects folders"], ["Day", "day starts target goal"], ["System", "backup extension browser login autostart colors theme dark light server address"], ["Billing", "money rates invoices tax rounding currency"]])
            add("Settings: " + name, "settings", () => {
                Session.show("settings")
                view.openSection(name)
            }, "", words)

        group = "Clients"
        for (const name of Session.sortedClients)
            addClient(name, "Client", name, () => openClient(name))

        group = "Work for a client"
        if (Work.running)
            add("Stop working for " + Work.name, "square", () => Work.stop(), "Ctrl Shift Enter")
        for (const name of active.filter(name => name !== Work.name))
            addClient("Work for " + name, Work.running ? "Ends the work for " + Work.name : "Until you stop", name, () => Work.start(name, ""))

        group = Settings.billing ? "Timesheets" : "Hours of a client"
        for (const client of active)
            for (const month of months)
                add((Settings.billing ? "Timesheet: " : "Hours: ") + client + ", " + month.name, "calendar", () => Session.timesheetRequested(client, undefined, month.from, month.to, month.period, false), "", "export timesheet csv copy report", month.period)
        if (Settings.billing)
            add("Close " + Qt.formatDate(Format.parse(months[0].from), "MMMM"), "circle-check", () => Session.billingRequested(months[0].from), "", "", "Billing")

        group = "Days"
        for (let back = 1; back <= 14; ++back) {
            const date = Format.addDays(Session.today, -back)
            add(Format.longDate(date), "calendar", () => openDate(date), "", "", back === 1 ? "Yesterday" : date)
        }

        chooser.get().choose({
            placeholder: "Search clients, pages, dates and actions",
            dateLabel: "Go to %1",
            options: options,
            search: (text, done) => Session.search(text, items => done(items.map(item => ({
                                label: Session.title(item) || Session.appName(item),
                                detail: (item.client ? Session.label(item.client) + "  ·  " : "") + Format.duration(item.seconds) + "  ·  " + Format.shortDate(item.lastDate),
                                color: item.client ? Session.clientColor(item.client) : Theme.strongBorder,
                                value: () => Session.entryOpened(item)
                            })))),
            handler: action => typeof action === "string" ? openDate(action) : action()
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
            else if (entry.point)
                breakDialog.get().addPoint(entry)
            else
                breakDialog.get().show(entry)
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
        function onFocusCategoriesRequested() {
            Session.show("categories")
            win.view.part = "focus"
        }
        function onChoiceRequested(heading, options) {
            chooser.get().choose({
                heading: heading,
                options: options
            })
        }
        function onSearchRequested(choice) {
            chooser.get().choose(choice)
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

    readonly property var commands: ({
            "Ctrl+K": () => win.openPalette(),
            "Ctrl+1": () => Session.show("today"),
            "Ctrl+2": () => Session.show("activity"),
            "Ctrl+3": () => Session.show("clients"),
            "Ctrl+4": () => Session.show("focus"),
            "Ctrl+5": () => Session.show("insights"),
            "Ctrl+,": () => Session.show("settings"),
            "Ctrl+Q": () => win.leave(),
            "Ctrl+W": () => win.close()
        })
    /** When each key counts, and what it does. None of them counts in a field or below a dialog. */
    readonly property var keys: ({
            "0": [() => win.hasChoice || !!win.view?.bar?.canFinish, () => win.onBar(() => win.view.bar.finish())],
            "X": [() => win.canMark, () => win.onRow(() => win.markRow(0))],
            "Shift+J Shift+Down": [() => win.canMark, () => win.onRow(() => win.markRow(1))],
            "Shift+K Shift+Up": [() => win.canMark, () => win.onRow(() => win.markRow(-1))],
            "J Down": [() => !!win.list, () => win.moveRow(1)],
            "K Up": [() => !!win.list, () => win.moveRow(-1)],
            "Left [": [() => !!win.view?.step, () => win.view.step(-1)],
            "Right ]": [() => !!win.view?.step, () => win.view.step(1)],
            "T": [() => !!win.view?.step, () => win.view.step(0)],
            "+ =": [() => !!win.view?.zoom, () => win.view.zoom(2)],
            "-": [() => !!win.view?.zoom, () => win.view.zoom(0.5)],
            "W": [() => !!win.view?.toggleWhole, () => win.view.toggleWhole()],
            "PgDown": [() => !!win.view?.scroll, () => win.view.scroll(1)],
            "PgUp": [() => !!win.view?.scroll, () => win.view.scroll(-1)],
            "A": [() => !!win.view?.bar?.item, () => win.onRow(() => win.view.bar.toggleScope())],
            "C": [() => win.hasChoice, () => win.onBar(() => win.view.bar.choose())],
            "G": [() => !!win.item, () => win.onRow(() => win.chooseCategory(win.item))],
            "M Menu Shift+F10": [() => !!win.item || !!win.list?.openMenu || !!win.list?.currentExcluded, () => win.list.openMenu ? win.list.openMenu() : win.onRow(win.openMenu)],
            "N": [() => Api.online, () => breakDialog.get().add()],
            "R": [() => !Session.hasNoRules && ["today", "activity"].includes(win.page), () => win.review()],
            "S": [() => !!win.view?.skip, () => win.view.skip()],
            "P": [() => !!win.view?.hasParts, () => win.view.toggleParts()],
            "Shift+Return": [() => !!win.view?.acceptAll, () => win.view.acceptAll()],
            "Ctrl+Shift+Return": [() => Api.online, () => win.toggleWork()],
            "Ctrl+A": [() => !!toast.offer, () => toast.answer(toast.offer.accept)],
            "Ctrl+Z": [() => true, () => toast.undoLast()],
            "/ Ctrl+F": [() => !!win.view?.focusFilter || win.page === "clients", () => win.filter()],
            "? Ctrl+? F1": [() => true, () => shortcuts.get().open()],
            "Escape": [() => !!win.view?.back, () => win.goBack()]
        })
    Repeater {
        model: Object.keys(win.commands)
        Item {
            required property string modelData
            Shortcut {
                sequence: modelData
                onActivated: win.commands[modelData]()
            }
        }
    }
    Repeater {
        model: Object.keys(win.keys)
        Item {
            id: key
            required property string modelData
            readonly property var action: win.keys[modelData]
            Shortcut {
                sequences: key.modelData.split(" ")
                enabled: !win.typing && key.action[0]()
                onActivated: key.action[1]()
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
        sequence: "Ctrl+Return"
        enabled: Api.online && FocusTimer.isKnown && !win.hasPopup
        onActivated: win.page === "focus" && !FocusTimer.active ? win.view.start() : FocusTimer.toggle()
    }
    Shortcut {
        sequence: "Return"
        enabled: !!win.focused && !win.focused.popup?.visible
        onActivated: win.focused.act ? win.focused.act() : win.focused.click()
    }
    Shortcut {
        sequence: "Return"
        enabled: !win.typing && !win.focused && !!win.view?.bar?.isShown
        onActivated: win.onBar(() => win.view.bar.accept())
    }
    Shortcut {
        sequence: "Return"
        enabled: !win.typing && !win.focused && !win.view?.bar?.isShown && !!win.list?.currentGroup
        onActivated: win.view.openGroup(win.list.currentGroup)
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

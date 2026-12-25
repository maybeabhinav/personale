import QtQuick
import QtQuick.Layouts

Page {
    id: root
    maximumWidth: Theme.narrowPage
    readonly property var sections: ["Tracking", "Privacy", "Rules", "Day", "System", "Billing"]
    property string section: sections[0]
    readonly property string words: filter.text.trim()
    readonly property bool wide: width >= 800
    readonly property var apps: recent.data ?? []

    property bool backingUp: false

    function back() {
        filter.text = ""
    }
    function openSection(name) {
        filter.text = ""
        section = name
    }
    /** From the section that has the focus. */
    function moveSection(step) {
        const next = Math.max(0, Math.min(sections.length - 1, sections.indexOf(section) + step))
        openSection(sections[next])
        links.itemAt(next).forceActiveFocus(Qt.TabFocusReason)
    }
    function focusFilter() {
        filter.forceActiveFocus()
    }

    function knownApp(name) {
        return root.apps.find(app => [app.app, app.bundleId, app.domain, Session.appName(app)].some(part => (part ?? "").toLowerCase() === name.toLowerCase()))
    }

    /** An app that is not in the list can be typed. */
    function chooseApp(question, label, glyph, isOffered, hide, hideNamed) {
        Session.searchRequested({
            placeholder: question,
            createLabel: label,
            options: root.apps.filter(isOffered).map(app => ({
                        label: Session.appName(app),
                        glyph: glyph,
                        value: app
                    })),
            handler: app => typeof app === "string" ? hideNamed(app) : hide(app)
        })
    }

    function ignoreNamed(name) {
        const known = knownApp(name)
        if (known?.domain)
            Session.problemFound(known.domain + " is a website. Its time is always recorded, but you can hide its titles.")
        else
            Apps.ignoreApp(known ?? {
                app: name,
                bundleId: name
            }, true)
    }

    function hideTitlesOf(name) {
        const id = name.toLowerCase()
        Apps.recordTitles(knownApp(name) ?? (/^[^\s]+\.[a-z]{2,}$/.test(id) ? {
                app: id,
                domain: id
            } : {
                app: name,
                bundleId: name
            }), false)
    }

    Query {
        id: backup
        snapshot: false
        live: false
        path: "/api/backup"
    }
    Query {
        id: browsers
        snapshot: false
        path: "/api/events/browsers"
    }
    Query {
        id: recent
        live: false
        path: Session.range("/api/clients/apps", Session.lastMonth().from, Session.today)
    }

    component Section: SettingsSection {
        filter: root.words
        current: root.section
    }

    component ChoiceRow: SettingRow {
        id: choice
        property var choices: []
        property var nameOf: minutes => minutes ? minutes + " min" : "Never"
        required property var value
        signal picked(var value)
        Picker {
            implicitWidth: Theme.sized(172)
            model: choice.choices.map(value => ({
                        label: choice.nameOf(value),
                        value: value
                    }))
            currentIndex: choice.choices.indexOf(choice.value)
            displayText: choice.nameOf(choice.value)
            Accessible.name: choice.label
            onActivated: choice.picked(currentValue)
        }
    }

    component SwitchRow: SettingRow {
        id: row
        required property bool isOn
        signal switched(bool isOn)
        Toggle {
            checked: row.isOn
            Accessible.name: row.label
            onToggled: row.switched(checked)
        }
    }

    component PrivateList: ColumnLayout {
        id: list
        property var items: []
        property string glyph
        signal released(var item)
        Layout.fillWidth: true
        spacing: 0
        Repeater {
            model: list.items
            RowLayout {
                id: entry
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.rowHeight
                spacing: Theme.gap
                Icon {
                    name: list.glyph
                }
                Label {
                    Layout.fillWidth: true
                    text: Session.appName(entry.modelData)
                }
                QuietButton {
                    text: "Record again"
                    onClicked: list.released(entry.modelData)
                }
            }
        }
    }

    header: PageHeader {
        title: "Settings"
        Field {
            id: filter
            glyph: "search"
            placeholderText: "Filter settings"
            Accessible.name: "Filter settings"
            Keys.onEscapePressed: text = ""
        }
    }

    GridLayout {
        Layout.fillWidth: true
        columns: root.wide ? 2 : 1
        columnSpacing: Theme.loose
        rowSpacing: Theme.gap

        Flow {
            Layout.alignment: Qt.AlignTop
            Layout.fillWidth: !root.wide
            Layout.preferredWidth: 172
            Repeater {
                id: links
                model: root.sections
                RowButton {
                    id: link
                    required property string modelData
                    width: root.wide ? 172 : contentItem.implicitWidth + 2 * Theme.snug
                    checked: !root.words && root.section === modelData
                    text: modelData
                    focusPolicy: activeFocus || root.section === modelData ? Qt.TabFocus : Qt.NoFocus
                    Keys.onShortcutOverride: event => event.accepted = [Qt.Key_Up, Qt.Key_Down, Qt.Key_Left, Qt.Key_Right].includes(event.key)
                    Keys.onUpPressed: root.moveSection(-1)
                    Keys.onLeftPressed: root.moveSection(-1)
                    Keys.onDownPressed: root.moveSection(1)
                    Keys.onRightPressed: root.moveSection(1)
                    onClicked: root.openSection(modelData)
                    contentItem: Label {
                        text: link.text
                        color: link.checked || link.hovered ? Theme.text : Theme.soft
                        font.weight: Theme.strong
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }

        ColumnLayout {
            id: form
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            spacing: Theme.gap

            Section {
                title: "Tracking"
                SettingRows {
                    ChoiceRow {
                        label: "Stop counting after"
                        help: "Time without keyboard or mouse input."
                        also: "idle away"
                        choices: [1, 2, 3, 5, 10, 15]
                        value: Settings.idleMinutes
                        onPicked: value => Settings.idleMinutes = value
                    }
                    ChoiceRow {
                        label: "Ask about breaks"
                        help: "A notification when you return, so a call or a meeting is not lost."
                        choices: [0, 15, 30, 60]
                        nameOf: minutes => minutes ? minutes + " min or more" : "Never"
                        value: Settings.askAfterMinutes
                        onPicked: value => Settings.askAfterMinutes = value
                    }
                    ChoiceRow {
                        label: "Remind me to review the day"
                        help: "One notification a day, only if 15 minutes or more are unassigned."
                        choices: [0, 15, 16, 17, 18, 19, 20, 21]
                        nameOf: hour => hour ? "At " + hour + ":00" : "Never"
                        value: Settings.remindAtHour
                        onPicked: value => Settings.remindAtHour = value
                    }
                    SwitchRow {
                        isOffered: Desktop.hasT3Code
                        label: "Count T3 Code from other devices"
                        help: "Counts the prompts you send while you are away from this computer."
                        also: "remote"
                        isOn: Settings.remoteWork
                        onSwitched: isOn => Settings.remoteWork = isOn
                    }
                    ChoiceRow {
                        isOffered: Desktop.hasT3Code && Settings.remoteWork
                        label: "Join T3 Code activity within"
                        help: "Prompts that are closer together count as one stretch of time."
                        also: "remote gap"
                        choices: [5, 10, 15, 30]
                        value: Settings.remoteGapMinutes
                        onPicked: value => Settings.remoteGapMinutes = value
                    }
                }
            }

            Section {
                title: "Privacy"
                SettingRows {
                    SettingRow {
                        id: ignoring
                        label: "Do not record"
                        help: "Apps that leave no trace from now on. Time that is already recorded stays."
                        also: "exclude ignore " + Settings.ignoredApps.join(" ")
                        AppButton {
                            text: "Add"
                            hint: "Choose an app"
                            glyph: "plus"
                            onClicked: root.chooseApp("Which app is not recorded from now on?", "Do not record the app “%1”", "monitor-off", app => Apps.canExclude(app) && !Apps.isIgnored(app), app => Apps.ignoreApp(app, true), root.ignoreNamed)
                        }
                    }
                    PrivateList {
                        visible: ignoring.isFound && items.length > 0
                        glyph: "monitor-off"
                        items: Settings.ignoredApps.map(id => ({
                                    app: id,
                                    bundleId: id
                                }))
                        onReleased: item => Apps.ignoreApp(item, false)
                    }
                    SettingRow {
                        id: hiding
                        label: "Hide titles"
                        help: "The time counts from now on, but not the name of the window or page. You can also right-click any app or website."
                        also: "private " + Session.untitled.map(rule => rule.appName).join(" ")
                        AppButton {
                            text: "Add"
                            hint: "Choose an app or website"
                            glyph: "plus"
                            enabled: recent.ready
                            onClicked: root.chooseApp("Whose titles are hidden from now on?", "Hide titles of “%1”", "eye-off", app => !Apps.isUntitled(app), app => Apps.recordTitles(app, false), root.hideTitlesOf)
                        }
                    }
                    PrivateList {
                        visible: hiding.isFound && items.length > 0
                        glyph: "eye-off"
                        items: Session.untitled.map(rule => rule.source === "browser" ? {
                                app: rule.appName,
                                domain: rule.appName
                            } : {
                                app: rule.appName,
                                bundleId: rule.appName
                            })
                        onReleased: item => Apps.recordTitles(item, true)
                    }
                    ChoiceRow {
                        label: "Private windows"
                        help: "Browser windows in private mode, from now on. The tracker cannot recognize all of them."
                        also: "incognito"
                        choices: ["count", "skip"]
                        nameOf: value => value === "skip" ? "Do not record" : "Count without title"
                        value: Settings.privateWindows
                        onPicked: value => Settings.privateWindows = value
                    }
                }
            }

            Section {
                title: "Rules"
                SettingRows {
                    SettingRow {
                        label: "Client rules"
                        help: "Which words, projects and folders count for which client."
                        AppButton {
                            text: "Open rules"
                            onClicked: Session.show("rules")
                        }
                    }
                    SettingRow {
                        label: "Categories"
                        help: "What kind of work each app or website is, and which kinds count as focus."
                        AppButton {
                            text: "Open categories"
                            onClicked: Session.show("categories")
                        }
                    }
                }
            }

            Section {
                title: "Day"
                SettingRows {
                    ChoiceRow {
                        label: "Day starts at"
                        help: "Work after midnight counts for the day before, until this time."
                        choices: Array.from({
                            length: 24
                        }, (_, hour) => hour)
                        nameOf: hour => String(hour).padStart(2, "0") + ":00"
                        value: Settings.dayStartHour
                        onPicked: value => Settings.dayStartHour = value
                    }
                    ChoiceRow {
                        label: "Daily target"
                        help: "Recorded time you aim for. Breaks do not count."
                        also: "goal hours"
                        choices: Array.from({
                            length: 17
                        }, (_, hours) => hours)
                        nameOf: hours => hours ? hours + "h" : "Off"
                        value: Settings.targetHours
                        onPicked: value => Settings.targetHours = value
                    }
                }
            }

            Section {
                title: "System"
                SettingRows {
                    id: system
                    /** Nothing typed goes back to the server of this computer. */
                    function useServer() {
                        const wanted = address.text.trim()
                        address.isWrong = wanted !== "" && !/^(https?:\/\/)?([\w.-]+|\[[\da-f:.]+\])(:\d{1,5})?(\/\S*)?$/i.test(wanted)
                        if (address.isWrong) {
                            address.forceActiveFocus()
                            return
                        }
                        Settings.serverUrl = wanted
                        server.editing = false
                    }
                    SettingRow {
                        label: "Backup"
                        help: !backup.data ? (backup.error ? "This could not be checked. " + backup.error : "Checking…") : (backup.data.lastAt ? "Last " + Qt.formatDateTime(new Date(backup.data.lastAt), "d MMM, HH:mm") : "No backup yet") + (backup.data.count ? ", " + Format.plural(backup.data.count, "copy", "copies") : "") + (backup.data.daily ? ", daily" : "")
                        also: "data copy"
                        AppButton {
                            visible: (backup.data?.files ?? backup.data?.count ?? 0) > 0
                            text: "Open folder"
                            hint: backup.data?.folder ?? ""
                            variant: "quiet"
                            onClicked: Desktop.openUrl("file://" + backup.data.folder)
                        }
                        AppButton {
                            text: root.backingUp ? "Backing up…" : "Back up now"
                            enabled: Api.online && !root.backingUp
                            onClicked: {
                                root.backingUp = true
                                Api.ask("POST", "/api/backup", undefined, (ok, status) => {
                                    root.backingUp = false
                                    if (!ok)
                                        return
                                    Api.changed()
                                    Session.toast("Backed up to " + status.folder, undefined)
                                })
                            }
                        }
                    }
                    SettingRow {
                        id: extension
                        readonly property bool isMissing: browsers.ready && browsers.data.length === 0
                        readonly property var step: browsers.ready && Session.clock ? Apps.extensionStep() : null
                        label: isMissing ? "Browser extension not connected" : "Browser extension"
                        help: isMissing ? step?.help ?? "" : browsers.ready ? (Tracking.extensionText ? Tracking.extensionText + "\n" : "") + browsers.data.map(browser => browser.browser + ", last page " + Qt.formatDateTime(new Date(browser.lastAt), "d MMM, HH:mm")).join("  ·  ") : browsers.error ? "This could not be checked. " + browsers.error : "Checking…"
                        also: "chrome brave firefox websites"
                        Repeater {
                            model: (extension.step?.actions ?? []).filter(action => extension.isMissing || action.isFolder || Tracking.extensionText)
                            AppButton {
                                required property var modelData
                                text: modelData.text
                                onClicked: modelData.run()
                            }
                        }
                    }
                    SwitchRow {
                        isOffered: Desktop.installed
                        enabled: !Desktop.busy
                        label: "Start at login"
                        help: "Starts the tracker and the server."
                        also: "autostart"
                        isOn: Desktop.autostart
                        onSwitched: isOn => Desktop.autostart = isOn
                    }
                    SettingRow {
                        label: "Colors"
                        help: Settings.appearance === "desktop" && !Theme.follows ? "This desktop has no theme to follow, so the app is dark." : ""
                        also: "theme appearance dark light desktop"
                        Segmented {
                            options: [["dark", "Dark"], ["light", "Light"], ["desktop", "Follow desktop"]].filter(([value]) => value !== "desktop" || Object.keys(Desktop.colors).length > 0 || Settings.appearance === "desktop")
                            value: Settings.appearance
                            onPicked: value => Settings.appearance = value
                        }
                    }
                    SettingRow {
                        id: server
                        property bool editing: false
                        label: "Server"
                        help: editing ? "Your activity is read from this address. The server has no login, so use only a machine you trust. The tracker keeps its own address." : Api.baseUrl
                        also: "address connection"
                        Label {
                            visible: !server.editing
                            readonly property bool isWell: Api.online && Tracking.kind !== "error"
                            text: !Api.answered ? "Checking…" : isWell ? "Connected" : Api.online ? "Server error" : "Not reachable"
                            color: !Api.answered ? Theme.muted : isWell ? Theme.success : Theme.destructive
                        }
                        AppButton {
                            visible: !server.editing
                            text: "Change"
                            onClicked: {
                                address.text = Api.baseUrl
                                server.editing = true
                                address.forceActiveFocus()
                                Qt.callLater(root.reveal, address)
                            }
                        }
                    }
                    RowLayout {
                        visible: server.isFound && server.editing
                        Layout.fillWidth: true
                        spacing: Theme.snug
                        Field {
                            id: address
                            Layout.fillWidth: true
                            placeholderText: Settings.localUrl
                            Accessible.name: "Server address"
                            onAccepted: system.useServer()
                            Keys.onEscapePressed: event => {
                                event.accepted = true
                                server.editing = false
                            }
                        }
                        AppButton {
                            text: "Cancel"
                            variant: "quiet"
                            onClicked: server.editing = false
                        }
                        AppButton {
                            text: "Use"
                            variant: "primary"
                            onClicked: system.useServer()
                        }
                    }
                    Problem {
                        visible: server.isFound && server.editing && address.isWrong
                        text: "This is not an address. Use one like http://localhost:8696."
                    }
                    SettingRow {
                        label: "Keyboard shortcuts"
                        help: "All keys of the app."
                        AppButton {
                            text: "Show"
                            keys: "?"
                            onClicked: Session.show("shortcuts")
                        }
                    }
                }
            }

            Section {
                title: "Billing"
                SettingRows {
                    SwitchRow {
                        label: "Use Billing"
                        help: "Rates, invoices and billed periods. Off by default."
                        isOn: Settings.billing
                        onSwitched: isOn => Settings.billing = isOn
                    }
                    Loader {
                        readonly property bool isFound: (item as SettingRows)?.isFound ?? false
                        active: Settings.billing
                        visible: isFound
                        Layout.fillWidth: true
                        sourceComponent: BillingSettings {
                            title: "Billing"
                            filter: root.words
                        }
                    }
                }
            }

            EmptyState {
                visible: ![...form.children].some(child => child.isFound)
                title: "No setting has these words"
                action: "Clear filter"
                onTriggered: filter.text = ""
            }
        }
    }
}

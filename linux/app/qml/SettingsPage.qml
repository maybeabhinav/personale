import QtQuick
import QtQuick.Layouts

Page {
    id: root
    maximumWidth: Theme.narrowPage
    readonly property var hidden: Session.untitled
    readonly property var apps: recent.data ?? []

    property bool backingUp: false

    function editServer() {
        address.text = Api.baseUrl
        server.editing = true
        address.forceActiveFocus()
        Qt.callLater(root.reveal, address)
    }

    function makePrivate(name) {
        const id = name.toLowerCase()
        const known = root.apps.find(app => [app.app, app.bundleId, app.domain, Session.appName(app)].some(part => (part ?? "").toLowerCase() === id))
        if (known ? known.domain : /^[^\s]+\.[a-z]{2,}$/.test(id))
            Apps.recordTitles(known ?? {
                app: id,
                domain: id
            }, false)
        else
            Apps.ignoreApp(known ?? {
                app: name,
                bundleId: name
            }, true)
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
        live: false
        path: "/api/events/browsers"
    }
    Query {
        id: recent
        live: false
        path: Session.range("/api/clients/apps", Session.lastMonth().from, Session.today)
    }

    header: PageHeader {
        title: "Settings"
        AppButton {
            text: "Keyboard shortcuts"
            keys: "?"
            variant: "quiet"
            onClicked: Session.show("shortcuts")
        }
    }

    component Group: Card {
        Layout.fillWidth: true
        spacing: Theme.gap
    }

    Group {
        title: "Tracking"
        SettingRow {
            label: "Stop counting after"
            help: "Time without keyboard or mouse input."
            Picker {
                readonly property var choices: [1, 2, 3, 5, 10, 15]
                implicitWidth: 100
                model: choices.map(minutes => ({
                            label: minutes + " min",
                            value: minutes
                        }))
                currentIndex: choices.indexOf(Settings.idleMinutes)
                displayText: Settings.idleMinutes + " min"
                Accessible.name: "Stop counting after"
                onActivated: Settings.idleMinutes = currentValue
            }
        }
        SettingRow {
            visible: Desktop.hasT3Code
            label: "Count T3 Code from other devices"
            help: "Counts the prompts you send while you are away from this computer."
            Toggle {
                checked: Settings.remoteWork
                Accessible.name: "Count T3 Code from other devices"
                onToggled: Settings.remoteWork = checked
            }
        }
        SettingRow {
            visible: Desktop.installed
            label: "Start at login"
            help: "Starts the tracker and the server."
            Toggle {
                checked: Desktop.autostart
                enabled: !Desktop.busy
                Accessible.name: "Start at login"
                onToggled: Desktop.autostart = checked
            }
        }
        SettingRow {
            id: extension
            readonly property bool isMissing: browsers.ready && browsers.data.length === 0
            readonly property var step: isMissing && Session.clock ? Apps.extensionStep() : null
            label: isMissing ? "Browser extension not connected" : "Browser extension"
            help: step ? step.help : browsers.ready ? browsers.data.map(browser => browser.browser + ", last page " + Qt.formatDateTime(new Date(browser.lastAt), "d MMM, HH:mm")).join("  ·  ") : browsers.error ? "This could not be checked. " + browsers.error : ""
            AppButton {
                visible: !!extension.step
                text: extension.step?.action ?? ""
                onClicked: extension.step.run()
            }
        }
        SettingRow {
            label: "Categories"
            help: "What kind of work each app or website is, and which kinds count as focus."
            AppButton {
                text: "Open"
                onClicked: Session.show("categories")
            }
        }
        SettingRow {
            label: "Private apps and websites"
            help: "Not recorded, or without titles, from now on. You can also right-click any app or website."
            AppButton {
                text: "Add"
                glyph: "plus"
                enabled: recent.ready
                onClicked: Session.privacyRequested([...root.apps.filter(app => Apps.canExclude(app) && !Apps.isIgnored(app)).map(app => ({
                                label: "Do not record " + Session.appName(app),
                                glyph: "monitor-off",
                                value: () => Apps.ignoreApp(app, true)
                            })), ...root.apps.filter(app => !Apps.isUntitled(app)).map(app => ({
                                label: "Hide titles of " + Session.appName(app),
                                glyph: "eye-off",
                                value: () => Apps.recordTitles(app, false)
                            }))], root.makePrivate)
            }
        }
        ColumnLayout {
            visible: Settings.ignoredApps.length + root.hidden.length > 0
            Layout.fillWidth: true
            spacing: 0
            Repeater {
                model: [...Settings.ignoredApps.map(id => ({
                                item: {
                                    app: id,
                                    bundleId: id
                                },
                                effect: "Not recorded",
                                ignored: true
                            })), ...root.hidden.map(rule => ({
                                item: rule.source === "browser" ? {
                                    app: rule.appName,
                                    domain: rule.appName
                                } : {
                                    app: rule.appName,
                                    bundleId: rule.appName
                                },
                                effect: "No titles",
                                ignored: false
                            }))]
                RowLayout {
                    id: entry
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.rowHeight
                    spacing: Theme.gap
                    Icon {
                        name: entry.modelData.ignored ? "monitor-off" : "eye-off"
                    }
                    Label {
                        Layout.fillWidth: true
                        text: Session.appName(entry.modelData.item)
                    }
                    Label {
                        text: entry.modelData.effect
                        color: Theme.muted
                    }
                    AppButton {
                        glyph: "x"
                        variant: "quiet"
                        hint: "Record again"
                        onClicked: entry.modelData.ignored ? Apps.ignoreApp(entry.modelData.item, false) : Apps.recordTitles(entry.modelData.item, true)
                    }
                }
            }
        }
    }

    Group {
        title: "Review and reminders"
        SettingRow {
            label: "Ask about breaks"
            help: "A notification when you return, so a call or a meeting is not lost."
            Picker {
                readonly property var choices: [0, 15, 30, 60]
                readonly property var name: minutes => minutes ? minutes + " min or more" : "Never"
                implicitWidth: 150
                model: choices.map(minutes => ({
                            label: name(minutes),
                            value: minutes
                        }))
                currentIndex: choices.indexOf(Settings.askAfterMinutes)
                displayText: name(Settings.askAfterMinutes)
                Accessible.name: "Ask about breaks"
                onActivated: Settings.askAfterMinutes = currentValue
            }
        }
        SettingRow {
            label: "Remind me to review the day"
            help: "One notification a day, only if 15 minutes or more have no client."
            Picker {
                readonly property var choices: [0, 15, 16, 17, 18, 19, 20, 21]
                readonly property var name: hour => hour ? "At " + hour + ":00" : "Never"
                implicitWidth: 150
                model: choices.map(hour => ({
                            label: name(hour),
                            value: hour
                        }))
                currentIndex: choices.indexOf(Settings.remindAtHour)
                displayText: name(Settings.remindAtHour)
                Accessible.name: "Remind me to review the day"
                onActivated: Settings.remindAtHour = currentValue
            }
        }
        SettingRow {
            label: "Daily target"
            help: "Tracked time you aim for. Breaks do not count."
            Stepper {
                visible: Settings.targetHours > 0
                value: Settings.targetHours
                from: 1
                to: 16
                format: value => value + "h"
                onMoved: value => Settings.targetHours = value
            }
            Toggle {
                checked: Settings.targetHours > 0
                Accessible.name: "Daily target"
                onToggled: Settings.targetHours = checked ? 6 : 0
            }
        }
    }

    Group {
        title: "Appearance"
        SettingRow {
            label: "Colors"
            help: Settings.appearance === "desktop" && !Theme.follows ? "This desktop has no theme to follow, so the app is dark." : ""
            Segmented {
                options: [["dark", "Dark"], ["light", "Light"], ["desktop", "Follow desktop"]].filter(([value]) => value !== "desktop" || Object.keys(Desktop.colors).length > 0 || Settings.appearance === "desktop").map(([value, label]) => ({
                            value,
                            label
                        }))
                value: Settings.appearance
                onPicked: value => Settings.appearance = value
            }
        }
    }

    Group {
        title: "Data and backup"
        SettingRow {
            label: "Backup"
            help: !backup.data ? (backup.error ? "This could not be checked. " + backup.error : "") : (backup.data.lastAt ? "Last " + Qt.formatDateTime(new Date(backup.data.lastAt), "d MMM, HH:mm") : "No backup yet") + (backup.data.count ? ", " + Format.plural(backup.data.count, "copy", "copies") : "") + (backup.data.daily ? ", daily" : "")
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
    }

    Group {
        SettingRow {
            label: "Billing"
            help: "Rates, invoices and billed periods. Off by default."
            Toggle {
                checked: Settings.billing
                Accessible.name: "Billing"
                onToggled: Settings.billing = checked
            }
        }
        Loader {
            active: Settings.billing
            visible: active
            Layout.fillWidth: true
            sourceComponent: BillingSettings {}
        }
    }

    AppButton {
        id: advanced
        checkable: true
        variant: "quiet"
        glyph: checked ? "chevron-down" : "chevron-right"
        text: "Advanced"
        hint: "The start of the day and the server"
    }
    Group {
        visible: advanced.checked || server.editing
        SettingRow {
            label: "Day starts at"
            help: "Work after midnight counts for the day before, until this time."
            Picker {
                implicitWidth: 100
                model: Array.from({
                    length: 24
                }, (_, hour) => ({
                            label: String(hour).padStart(2, "0") + ":00",
                            value: hour
                        }))
                currentIndex: Settings.dayStartHour
                Accessible.name: "Day starts at"
                onActivated: Settings.dayStartHour = currentValue
            }
        }
        SettingRow {
            id: server
            property bool editing: false
            label: "Server"
            help: editing ? "Your activity is read from this address. The server has no login, so use only a machine you trust. The tracker keeps its own address." : Api.baseUrl
            Label {
                visible: !server.editing
                text: !Api.answered ? "Checking…" : Api.online ? "Connected" : "Not reachable"
                color: !Api.answered ? Theme.muted : Api.online ? Theme.success : Theme.destructive
            }
            AppButton {
                visible: !server.editing
                text: "Change"
                onClicked: root.editServer()
            }
            Field {
                id: address
                visible: server.editing
                implicitWidth: Math.min(240, root.width - 200)
                Accessible.name: "Server address"
                onAccepted: useAddress.clicked()
                Keys.onEscapePressed: server.editing = false
            }
            AppButton {
                visible: server.editing
                text: "Cancel"
                variant: "quiet"
                onClicked: server.editing = false
            }
            AppButton {
                id: useAddress
                visible: server.editing
                text: "Use"
                variant: "primary"
                onClicked: {
                    Settings.serverUrl = address.text
                    server.editing = false
                }
            }
        }
    }
}

import QtQuick
import QtQuick.Layouts

Page {
    id: root
    maximumWidth: 720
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

    PageHeader {
        title: "Settings"
    }

    Card {
        Layout.fillWidth: true
        title: "Day"
        spacing: 16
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

    Card {
        Layout.fillWidth: true
        title: "Tracking"
        spacing: 16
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
            visible: Desktop.hasT3Code && Settings.remoteWork
            label: "Join T3 Code activity within"
            help: "Longer gaps do not count."
            Picker {
                readonly property var choices: [5, 10, 15, 30]
                implicitWidth: 100
                model: choices.map(minutes => ({
                            label: minutes + " min",
                            value: minutes
                        }))
                currentIndex: choices.indexOf(Settings.remoteGapMinutes)
                displayText: Settings.remoteGapMinutes + " min"
                Accessible.name: "Join T3 Code activity within"
                onActivated: Settings.remoteGapMinutes = currentValue
            }
        }
    }

    Card {
        Layout.fillWidth: true
        title: "Private apps & websites"
        actions: AppButton {
            text: "Add"
            glyph: "plus"
            implicitHeight: 28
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
        spacing: 4
        Label {
            Layout.fillWidth: true
            Layout.bottomMargin: 6
            wrapMode: Text.WordWrap
            color: Theme.muted
            text: "You can also right-click an app or website on any page. This applies from now on. Recorded time does not change."
        }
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
                Layout.preferredHeight: 34
                spacing: 10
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
                    quiet: true
                    hint: "Record again"
                    onClicked: entry.modelData.ignored ? Apps.ignoreApp(entry.modelData.item, false) : Apps.recordTitles(entry.modelData.item, true)
                }
            }
        }
        Label {
            visible: Settings.ignoredApps.length + root.hidden.length === 0
            text: "None"
            color: Theme.soft
        }
    }

    Card {
        Layout.fillWidth: true
        title: "Rules"
        spacing: 16
        SettingRow {
            label: "Clients"
            help: "Decide which time belongs to which client."
            Label {
                visible: Session.rulesReady
                text: Format.plural(Session.clientRules.length, "rule", "rules")
                color: Theme.muted
            }
            AppButton {
                text: "Open"
                onClicked: Session.show("clients")
            }
        }
        SettingRow {
            label: "Categories"
            help: "Decide what kind of work each app or website is."
            AppButton {
                text: "Open"
                onClicked: Session.show("categories")
            }
        }
    }

    Card {
        Layout.fillWidth: true
        title: "Invoices"
        spacing: 16
        SettingRow {
            label: "Currency"
            help: "For clients without a currency of their own. Old invoices keep theirs."
            Field {
                implicitWidth: 70
                text: Settings.currency
                Accessible.name: "Currency"
                onEditingFinished: if (text.trim())
                    Settings.currency = text
            }
        }
        SettingRow {
            label: "Amounts"
            Picker {
                implicitWidth: 150
                model: [
                    {
                        label: "€ 1,234.50".replace("€", Settings.currency),
                        value: false
                    },
                    {
                        label: "1.234,50 €".replace("€", Settings.currency),
                        value: true
                    }
                ]
                currentIndex: Settings.decimalComma ? 1 : 0
                Accessible.name: "Amounts"
                onActivated: Settings.decimalComma = currentValue
            }
        }
        SettingRow {
            label: "Days to pay"
            help: "Printed as the due date, for clients without their own. 0 leaves it out."
            Stepper {
                value: Settings.dueDays
                from: 0
                to: 120
                step: 7
                onMoved: value => Settings.dueDays = value
            }
        }
        SettingRow {
            label: "Tax"
            help: "Percent added on invoices, for clients without their own. 0 leaves it out."
            Field {
                implicitWidth: 70
                text: Format.typed(Settings.taxPercent)
                Accessible.name: "Tax percent"
                onEditingFinished: {
                    const value = Format.number(text) ?? 0
                    if (value >= 0 && value < 100)
                        Settings.taxPercent = value
                    else
                        text = Format.typed(Settings.taxPercent)
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            Label {
                text: "Your business"
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: "Name, address, tax number and bank details. It is printed at the top of a PDF and stays on this computer."
                color: Theme.muted
                font.pixelSize: 12
            }
            NotesField {
                Layout.fillWidth: true
                text: Settings.business
                Accessible.name: "Your business"
                onActiveFocusChanged: if (!activeFocus)
                    Settings.business = text
            }
        }
    }

    Card {
        Layout.fillWidth: true
        title: "System"
        spacing: 16
        SettingRow {
            label: "Backup"
            help: !backup.data ? "" : (backup.data.lastAt ? "Last " + Qt.formatDateTime(new Date(backup.data.lastAt), "d MMM, HH:mm") : "No backup yet") + (backup.data.count ? ", " + Format.plural(backup.data.count, "copy", "copies") : "") + (backup.data.daily ? ", daily" : "") + ", in " + backup.data.folder
            AppButton {
                visible: (backup.data?.files ?? backup.data?.count ?? 0) > 0
                text: "Open folder"
                quiet: true
                onClicked: Desktop.openUrl("file://" + backup.data.folder)
            }
            AppButton {
                text: root.backingUp ? "Backing up…" : "Back up now"
                enabled: Api.online && !root.backingUp
                onClicked: {
                    root.backingUp = true
                    Api.send("POST", "/api/backup", undefined, (ok, status) => {
                        root.backingUp = false
                        if (ok)
                            Session.toast("Backed up to " + status.folder, undefined)
                    })
                }
            }
        }
        SettingRow {
            label: "Browser extension"
            help: (browsers.data ?? []).length ? browsers.data.map(browser => browser.browser + ", last page " + Qt.formatDateTime(new Date(browser.lastAt), "d MMM, HH:mm")).join("  ·  ") : "Not connected. It tells websites apart by address."
            AppButton {
                text: "How to"
                onClicked: Desktop.openUrl("https://github.com/maybeabhinav/personale#browser-extension")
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
            visible: Object.keys(Desktop.colors).length > 0
            label: "Use desktop colors"
            help: "Background, text and accent follow the Omarchy theme."
            Toggle {
                checked: Settings.desktopColors
                Accessible.name: "Use desktop colors"
                onToggled: Settings.desktopColors = checked
            }
        }
        SettingRow {
            id: server
            property bool editing: false
            label: "Server"
            help: editing ? "Your activity is read from this address. The server has no login, so use only a machine you trust. The tracker keeps its own address." : Api.baseUrl
            Label {
                visible: !server.editing
                text: Api.online ? "Connected" : "Not reachable"
                color: Api.online ? Theme.success : Theme.destructive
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
                quiet: true
                onClicked: server.editing = false
            }
            AppButton {
                id: useAddress
                visible: server.editing
                text: "Use"
                primary: true
                onClicked: {
                    Settings.serverUrl = address.text
                    server.editing = false
                }
            }
        }
        SettingRow {
            label: "Keyboard shortcuts"
            AppButton {
                text: "Show"
                hint: "?"
                onClicked: Session.show("shortcuts")
            }
        }
    }
}

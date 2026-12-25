import QtQuick
import QtQuick.Layouts

/** What is tracked now, for whom and why, with the one action for it. Also what is wrong, because lost time comes first. */
Rectangle {
    id: root
    /** What this page could not refresh. */
    property string problem
    property bool isBlank: false
    readonly property bool wide: width > 760
    readonly property string age: {
        if (!Api.snapshotTime || isBlank)
            return ""
        const time = new Date(Api.snapshotTime)
        const isToday = time.toDateString() === new Date().toDateString()
        return "Showing your time as of " + Qt.formatDateTime(time, isToday ? "HH:mm" : "d MMM, HH:mm") + ". "
    }
    /** Only one is shown. */
    readonly property var notice: {
        if (Tracking.problem)
            return {
                text: (Api.online ? "" : age) + Tracking.problem,
                action: Tracking.remedy
            }
        if (Settings.problem)
            return {
                text: "The settings file has an error, so changes are not saved. " + Settings.path + ": " + Settings.problem,
                action: "Open file",
                run: () => Desktop.openUrl("file://" + Settings.path)
            }
        if (Desktop.refusedEvents > 0 && Desktop.refusedAt > (Settings.refusedSeen.at ?? 0))
            return {
                text: Format.plural(Desktop.refusedEvents, "event", "events") + " could not be stored. The server refused " + (Desktop.refusedEvents === 1 ? "it" : "them") + ", so some time can be missing.",
                action: "Dismiss",
                run: () => Settings.refusedSeen = {
                        at: Desktop.refusedAt,
                        count: Desktop.refusedEvents
                    }
            }
        if (problem)
            return {
                text: "This page could not refresh and shows older numbers. " + problem,
                action: "Try again",
                run: () => Api.refresh()
            }
        return age ? {
            text: age + "The server has not answered yet.",
            action: ""
        } : null
    }
    readonly property color tint: Tracking.clientName && Tracking.isRecording ? (Tracking.client ? Theme.success : Theme.warning) : ["recording", "away", "starting", "waiting"].includes(Tracking.kind) ? Theme.muted : Theme.warning

    implicitHeight: Math.max(Theme.controlHeight, words.implicitHeight) + 2 * Theme.gap
    color: Theme.background
    Line {
        anchors.bottom: parent.bottom
        width: parent.width
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.pageLeft(root.width)
        anchors.rightMargin: anchors.leftMargin
        spacing: Theme.snug
        Icon {
            visible: root.notice !== null
            name: "triangle-alert"
            color: Theme.warning
        }
        Swatch {
            visible: root.notice === null
            tint: root.tint
        }
        ColumnLayout {
            id: words
            Layout.fillWidth: true
            spacing: 0
            Label {
                Layout.fillWidth: true
                visible: text !== ""
                text: Tracking.name + (Tracking.isRecording && Tracking.clientName ? " · " + Tracking.clientName : "")
                color: root.tint
                font.weight: Theme.strong
            }
            Paragraph {
                font.pixelSize: Theme.small
                visible: !!root.notice
                maximumLineCount: 4
                text: root.notice?.text ?? ""
                color: Theme.soft
            }
            Parts {
                id: detail
                Layout.fillWidth: true
                visible: !root.notice && line !== ""
                line: (Tracking.isRecording ? [Tracking.shownName, Tracking.why || (Tracking.client || !Tracking.shown ? "" : "No matching rule")].filter(part => part).join("  ·  ") : Tracking.kind === "paused" ? "New time is not recorded" : "")
            }
            HoverHandler {
                id: hover
            }
            Hint {
                visible: hover.hovered && text !== ""
                text: [root.notice?.text, ...(Tracking.isRecording ? [Session.nameOf(Tracking.shown ?? {}), [Tracking.clientName, Tracking.why].filter(part => part).join(", ")] : [])].filter(part => part).join("\n")
            }
        }
        AppButton {
            visible: !!root.notice?.run
            text: root.notice?.action ?? ""
            onClicked: root.notice.run()
        }
        AppButton {
            visible: Tracking.isRecording && !!Tracking.shown && !root.notice?.run
            readonly property bool isTight: root.width < 560 && FocusTimer.active
            glyph: isTight ? "pencil" : ""
            text: isTight ? "" : "Change"
            variant: "quiet"
            hint: "Say who gets the time of this window"
            onClicked: Tracking.change()
        }
        AppButton {
            visible: Tracking.remedy !== ""
            glyph: Tracking.kind === "paused" ? "play" : ""
            text: Tracking.remedy
            variant: Tracking.problem ? "primary" : ""
            enabled: !Desktop.busy
            onClicked: Tracking.repair()
        }
        AppButton {
            visible: Desktop.installed && Desktop.trackerRunning && Tracking.kind !== "silent"
            glyph: "pause"
            text: root.wide ? "Pause" : ""
            hint: "Pause tracking"
            enabled: !Desktop.busy
            onClicked: Tracking.choosePause()
        }
        Label {
            visible: !!Work.running && root.wide
            Layout.leftMargin: Theme.snug
            Layout.maximumWidth: 200
            text: Work.running ? Work.name + " since " + Format.timeOf(Work.running.startedAt) : ""
            color: Theme.soft
        }
        AppButton {
            visible: Api.online && (!!Work.running || Session.choices.length > 0 && !Tracking.problem)
            glyph: Work.running && root.wide ? "square" : "briefcase"
            checked: !!Work.running && !root.wide
            text: !root.wide ? "" : Work.running ? "Stop" : "Work for…"
            variant: "quiet"
            hint: Work.running ? "Stop working for " + Work.name + ", since " + Format.timeOf(Work.running.startedAt) : "Unassigned time goes to one client until you stop"
            hintKeys: "Ctrl Shift Enter"
            enabled: !Work.busy
            onClicked: Session.workRequested()
        }
        Ring {
            visible: FocusTimer.active && root.wide
            Layout.leftMargin: Theme.snug
            Layout.preferredWidth: Theme.largeIcon
            Layout.preferredHeight: Theme.largeIcon
            thickness: Theme.ring
            value: FocusTimer.progress
        }
        Label {
            visible: FocusTimer.active
            Layout.preferredWidth: Theme.sized(40)
            horizontalAlignment: Text.AlignRight
            text: Format.clock(FocusTimer.remaining)
            color: Theme.accent
            font.weight: Theme.strong
        }
        Label {
            visible: FocusTimer.active && root.width > 960 && !Work.running && text !== ""
            Layout.maximumWidth: 160
            text: [FocusTimer.running?.client, FocusTimer.running?.goal].filter(part => part).join("  ·  ")
            color: Theme.muted
        }
        AppButton {
            visible: Api.online && Session.page !== "focus" && (FocusTimer.active || !Tracking.problem)
            glyph: FocusTimer.active ? "square" : "timer"
            variant: "quiet"
            text: !root.wide ? "" : FocusTimer.active ? "End focus" : "Focus " + Settings.focusMinutes + " min"
            hint: FocusTimer.active ? "End the focus session" : "Start a focus session of " + Settings.focusMinutes + " minutes"
            hintKeys: "Ctrl Enter"
            enabled: FocusTimer.isKnown
            onClicked: FocusTimer.toggle()
        }
    }
}

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Logic.js" as Logic

BarWidget {
  id: root
  moduleName: "abhinav.personale"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string baseUrl: String(setting("url", "http://localhost:8696")).replace(/\/+$/, "")
  readonly property int dayStartHour: hourOr(sharedSettings.dayStartHour, hourOr(setting("dayStartHour", 4), 4))
  property var sharedSettings: ({})
  readonly property int maxRows: 7
  property bool popupOpen: false
  /** Undefined until the first answer. */
  property var online: undefined
  property string range: "today"
  /** Undefined until the first report. */
  property var todaySeconds: undefined
  property var current: undefined
  property real todayOpen: 0
  readonly property string trackerUnit: "personale-tracker.service"
  readonly property string resumeUnit: "personale-resume"
  /** A pattern, because systemctl fails for the name of a timer that is not there. */
  readonly property string resumeTimers: resumeUnit + "*.timer"
  property var tracker: null
  property var trackingState: null
  property var listened: ({ quietSince: 0, heardAt: 0 })
  property bool isSilent: false
  readonly property int remoteGapMinutes: Number.isInteger(sharedSettings.remoteGapMinutes) ? sharedSettings.remoteGapMinutes : 10
  readonly property string kind: Logic.stateOf(tracker, online, isSilent, current, trackingState)
  readonly property string until: tracker?.resumesAt > 0 ? timeOf(tracker.resumesAt) : ""
  readonly property string stateText: Logic.stateName(kind, until, translate)
  readonly property bool isBroken: ["stopped", "silent", "error"].includes(kind)
  readonly property bool isHalted: kind === "stopped" || kind === "paused"
  property string choosing: ""
  property var steps: []
  property bool failed: false
  readonly property bool busy: command.running || workRequest.running
  readonly property var work: Logic.readWork(current)
  property var lastWork: null
  /** The client of a stop that gave no time. */
  property string emptyStop: ""
  property var names: null
  property var profiles: null
  readonly property var clientChoices: Logic.clientChoices(report?.clients ?? [], names, profiles)
  readonly property int focusMinutes: Math.max(5, Math.min(180, Number.isInteger(sharedSettings.focusMinutes) ? sharedSettings.focusMinutes : 25))
  property var focusSession: null
  property real now: Date.now()
  readonly property bool focusing: Logic.secondsLeft(focusSession, now) > 0
  readonly property bool focusEnded: focusSession !== null && !focusing
  readonly property string glyph: isBroken ? "󰀦" : kind === "paused" ? "󰏤" : "󰔟"
  readonly property string barText: Logic.barText({ kind: kind, until: until, focus: focusSession, now: now, work: work, todaySeconds: todaySeconds }, translate)
  readonly property string clientNow: Logic.clientNow(current, focusSession)
  readonly property string clientText: clientNow === "Internal" ? strings.t("notClient") : clientNow ? oneLine(clientNow) : strings.t("noClient")
  readonly property string stateDetail: isHalted ? strings.t("notRecorded")
    : kind === "silent" && !Logic.hasReported(trackingState) ? strings.t("silentEver")
    : kind === "silent" ? strings.t("silentFor").arg(duration(trackingState?.trackerSilentSeconds ?? 0))
    : kind === "recording" ? [strings.t("recordingApp").arg(oneLine(current.domain || current.app)), Logic.reasonText(current, translate)].filter(part => part).join("  ·  ") : ""
  /** The answer for the chosen range, or null until it is there. */
  property var report: null
  property bool isReportBroken: false

  readonly property var rows: {
    if (!report) return []
    const work = report.clients.filter(c => c.client !== "Internal")
    const rest = report.clients.filter(c => c.client === "Internal").reduce((sum, c) => sum + c.seconds, 0)
    const list = work.slice(0, maxRows).map(c => ({
      name: c.project ? strings.t("project").arg(c.client).arg(c.project) : c.client, seconds: c.seconds, known: true }))
    if (rest > 0) list.push({ name: strings.t("notClient"), seconds: rest, known: false })
    if (report.unmatchedSeconds > 0) list.push({ name: strings.t("noClient"), seconds: report.unmatchedSeconds, known: false })
    return list
  }
  readonly property real longest: rows.reduce((most, row) => Math.max(most, row.seconds), 1)

  onDayStartHourChanged: refresh()
  onFocusEndedChanged: if (focusEnded) refreshTimer.restart()

  function hourOr(value, fallback) { return Number.isInteger(value) && value >= 0 && value <= 23 ? value : fallback }

  function close() { popupOpen = false }

  function translate(key) { return strings.t(key) }

  function oneLine(text) { return Logic.oneLine(text, 120) }

  function duration(seconds) { return Logic.duration(seconds, translate) }

  function timeOf(instant) { return new Date(instant).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), "HH:mm") }

  function dayTimeOf(instant) { return new Date(instant).toLocaleString(Qt.locale(Commons.I18n.formatLocale), "d MMM HH:mm") }

  function firstDay(name) {
    const day = new Date(Date.now() - dayStartHour * 3600000)
    if (name === "week") day.setDate(day.getDate() - (day.getDay() + 6) % 7)
    if (name === "month") day.setDate(1)
    return [day.getFullYear(), day.getMonth() + 1, day.getDate()].map(part => String(part).padStart(2, "0")).join("-")
  }

  function reportUrl(name) {
    return "/api/clients/report?from=" + firstDay(name) + "&to=" + firstDay("today")
      + "&dayStartHour=" + dayStartHour + "&unmatchedLimit=3"
  }

  function refresh() {
    load(todayRequest, "today")
    if (popupOpen && range !== "today") load(rangeRequest, range)
    if (popupOpen) ask(lastWorkRequest, "/api/clients/work/last")
    askWithStatus(currentRequest, "/api/clients/current")
    ask(stateRequest, "/api/tracking/state")
    ask(focusRequest, "/api/pomodoro/active")
    run(trackerRequest, ["systemctl", "--user", "show", trackerUnit, resumeUnit + ".timer",
      "-p", "Id,LoadState,ActiveState,TimersCalendar"])
  }

  function load(request, name) { askWithStatus(request, reportUrl(name)) }

  /** The status is the last line. A request that a new one replaced has none, and says nothing about the server. */
  function askWithStatus(request, path) { ask(request, path, ["-w", "\n%{http_code}"]) }

  function ask(request, path, options) {
    run(request, ["curl", "-s"].concat(options ?? ["-f"], ["-m", "20", "--max-filesize", "1000000", "--proto", "=http,https", "--", baseUrl + path]))
  }

  function run(request, command) {
    request.running = false
    request.command = command
    request.running = true
  }

  function act(commands) {
    if (busy) return
    choosing = ""
    failed = false
    steps = commands
    nextStep()
  }

  function nextStep() {
    const next = steps[0]
    steps = steps.slice(1)
    run(command, next)
  }

  function write(method, path, body, output) {
    return ["curl", "-sf", "-m", "180", "--max-filesize", "1000000", "-o", output, "--proto", "=http,https", "-X", method,
      "-H", "Content-Type: application/json", "--data", body, "--", baseUrl + path]
  }

  function post(path, body) { act([write("POST", path, body, "/dev/null")]) }

  function changeWork(method, body) {
    if (busy) return
    choosing = ""
    failed = false
    emptyStop = ""
    run(workRequest, write(method, "/api/clients/work", body, "-"))
  }

  function startWork(client) {
    changeWork("POST", JSON.stringify({ client: client, project: null, dayStartHour: dayStartHour }))
  }

  function undoWork() { post("/api/clients/work/" + lastWork.id + "/undo", "") }

  function pause(minutes) {
    const stop = ["systemctl", "--user", "stop", resumeTimers, trackerUnit]
    act(minutes > 0 ? [stop, Logic.resumeCommand(resumeUnit, trackerUnit, Date.now() + minutes * 60000)] : [stop])
  }

  function resume() {
    act([["systemctl", "--user", "start", trackerUnit], ["systemctl", "--user", "stop", resumeTimers]])
  }

  function restart() { act([["systemctl", "--user", "restart", trackerUnit]]) }

  function toggleFocus() {
    if (focusing) post("/api/pomodoro/" + focusSession.id + "/end?discard=false", "")
    else post("/api/pomodoro/start", JSON.stringify({ goal: "", targetSeconds: focusMinutes * 60, client: null }))
  }

  function choose(what) { choosing = choosing === what ? "" : what }

  function openApp(page) {
    popupOpen = false
    Quickshell.execDetached(["personale-app"].concat(page))
  }

  onPopupOpenChanged: {
    choosing = ""
    failed = false
    emptyStop = ""
    if (!popupOpen) return
    refresh()
    ask(namesRequest, "/api/clients/names")
    ask(profilesRequest, "/api/clients/profiles")
  }
  onRangeChanged: {
    report = null
    isReportBroken = false
    refresh()
  }

  FileView {
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/personale/settings.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { root.sharedSettings = JSON.parse(text()) ?? {} } catch (error) { root.sharedSettings = {} }
    }
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Component.onCompleted: refresh()

  Timer {
    id: refreshTimer
    interval: root.popupOpen ? 15000 : 60000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  Process {
    id: todayRequest
    stdout: StdioCollector {
      onStreamFinished: {
        const answer = Logic.readAnswer(text)
        if (!answer) return
        const data = Logic.readReport(answer.body)
        root.online = answer.status > 0
        if (!root.online) root.current = undefined
        if (root.range === "today") root.isReportBroken = root.online && !data
        if (data) root.todaySeconds = data.totalSeconds
        if (data) root.todayOpen = data.unmatchedSeconds
        if (data && root.range === "today") root.report = data
      }
    }
  }

  Process {
    id: rangeRequest
    stdout: StdioCollector {
      onStreamFinished: {
        const answer = Logic.readAnswer(text)
        if (!answer || root.range === "today") return
        const data = Logic.readReport(answer.body)
        root.isReportBroken = !data
        if (data) root.report = data
      }
    }
  }

  Process {
    id: currentRequest
    stdout: StdioCollector {
      onStreamFinished: {
        const answer = Logic.readAnswer(text)
        if (answer) root.current = Logic.readJson(answer.body) ?? (answer.status > 0 ? null : undefined)
      }
    }
  }

  Process {
    id: stateRequest
    stdout: StdioCollector {
      onStreamFinished: {
        root.trackingState = Logic.readJson(text)
        const isQuiet = !root.isHalted && Logic.isQuiet(root.trackingState, root.current, root.remoteGapMinutes)
        root.listened = Logic.listen(root.listened, isQuiet, Date.now())
        root.isSilent = Logic.isSilent(root.listened, Date.now())
      }
    }
  }

  Process {
    id: lastWorkRequest
    stdout: StdioCollector { onStreamFinished: root.lastWork = Logic.readLastWork(text) }
  }

  Process {
    id: focusRequest
    stdout: StdioCollector {
      onStreamFinished: {
        root.now = Date.now()
        root.focusSession = Logic.readFocus(text)
      }
    }
  }

  Process {
    id: trackerRequest
    stdout: StdioCollector {
      onStreamFinished: root.tracker = Logic.readTracker(text, root.trackerUnit, root.resumeUnit + ".timer", Date.now()) ?? root.tracker
    }
  }

  Process {
    id: namesRequest
    stdout: StdioCollector { onStreamFinished: root.names = Logic.readJson(text) }
  }

  Process {
    id: profilesRequest
    stdout: StdioCollector { onStreamFinished: root.profiles = Logic.readJson(text) }
  }

  Process {
    id: workRequest
    stdout: StdioCollector {
      onStreamFinished: {
        const answer = Logic.readJson(text)
        root.failed = answer === null
        const ended = Logic.readEndedWork(answer)
        root.emptyStop = ended && ended.given.length === 0 ? ended.client : ""
        root.refresh()
      }
    }
  }

  Process {
    id: command
    onExited: code => {
      root.failed = code !== 0
      if (!root.failed && root.steps.length > 0) return root.nextStep()
      if (!root.failed) root.emptyStop = ""
      root.refresh()
    }
  }

  Timer {
    interval: 1000
    running: root.focusing
    repeat: true
    onTriggered: root.now = Date.now()
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barText && !root.vertical ? root.glyph + " " + root.barText : root.glyph
    dimmed: root.kind === "unreachable"
    active: root.isBroken
    tooltipText: [root.stateText, root.kind === "recording" ? root.clientText : "", root.kind === "recording" ? [root.oneLine(root.current.domain || root.current.app), Logic.reasonKind(root.current, root.translate)].filter(part => part).join("  ·  ") : root.stateDetail].filter(line => line).join("\n")
    onPressed: root.popupOpen = !root.popupOpen
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  component ActionRow: Item {
    id: line
    property string title: ""
    property string detail: ""
    property string action: ""
    property bool busy: false
    signal acted
    width: parent.width
    height: Math.max(words.implicitHeight, act.visible ? act.implicitHeight : 0)

    Column {
      id: words
      anchors {
        left: parent.left
        right: act.visible ? act.left : parent.right
        rightMargin: Style.space(10)
        verticalCenter: parent.verticalCenter
      }
      Label { width: parent.width; text: line.title; font.bold: true }
      Label {
        visible: text !== ""
        width: parent.width
        text: line.detail
        font.pixelSize: Style.font.bodySmall
        opacity: 0.6
      }
    }
    Button {
      id: act
      visible: line.action !== ""
      anchors { right: parent.right; verticalCenter: parent.verticalCenter }
      text: line.action
      bordered: true
      enabled: !line.busy
      foreground: Commons.Color.popups.text
      fontSize: Style.font.bodySmall
      onClicked: line.acted()
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(320))
    contentHeight: popup.fittedContentHeight(card.implicitHeight)

    Column {
      id: card
      width: parent.width
      spacing: Style.space(14)

      Item {
        width: parent.width
        height: total.implicitHeight

        Label {
          id: total
          text: root.report ? root.duration(root.report.totalSeconds) : "–"
          font.pixelSize: Style.font.displayLarge
          font.bold: true
        }
        Label {
          anchors { left: total.right; leftMargin: Style.space(8); baseline: total.baseline }
          text: strings.t("tracked")
          opacity: 0.6
        }
        Button {
          anchors { right: parent.right; verticalCenter: parent.verticalCenter }
          text: strings.t("open")
          bordered: true
          foreground: Commons.Color.popups.text
          onClicked: root.openApp([])
        }
      }

      ButtonGroup {
        options: ["today", "week", "month"].map(name => ({ value: name, label: strings.t(name) }))
        value: root.range
        foreground: Commons.Color.popups.text
        background: Commons.Color.popups.background
        fontSize: Style.font.bodySmall
        spacing: Style.space(6)
        onChanged: value => root.range = value
      }

      ActionRow {
        visible: !["unreachable", "starting"].includes(root.kind)
        title: root.kind === "recording" ? root.clientText : root.stateText
        detail: root.stateDetail
        action: !root.tracker?.installed ? "" : root.kind === "paused" ? strings.t("resume") : root.kind === "stopped" ? strings.t("startTracker") : root.kind === "silent" ? strings.t("restartTracker") : root.choosing === "pause" ? strings.t("cancel") : strings.t("pause")
        busy: root.busy
        onActed: root.isHalted ? root.resume() : root.kind === "silent" ? root.restart() : root.choose("pause")
      }

      Flow {
        visible: root.choosing === "pause" && !!root.online && !root.isHalted && !root.isBroken
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: [0, 15, 60, 180]

          Button {
            required property int modelData
            text: strings.t("pause" + modelData)
            bordered: true
            foreground: Commons.Color.popups.text
            fontSize: Style.font.bodySmall
            onClicked: root.pause(modelData)
          }
        }
      }

      ActionRow {
        visible: !!root.online && (root.work !== null || root.clientChoices.length > 0)
        title: root.work ? strings.t("workingFor").arg(root.oneLine(root.work.client)) : strings.t("workFor")
        detail: root.work ? strings.t("since").arg(root.timeOf(root.work.startedAt)) : root.choosing === "work" ? strings.t("workHint") : ""
        action: root.work ? strings.t("stop") : root.choosing === "work" ? strings.t("cancel") : strings.t("choose")
        busy: root.busy
        onActed: root.work ? root.changeWork("DELETE", "") : root.choose("work")
      }

      Flow {
        visible: root.choosing === "work" && !!root.online && !root.work
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: root.clientChoices

          Button {
            required property string modelData
            width: Math.min(implicitWidth, parent.width)
            text: root.oneLine(modelData)
            bordered: true
            foreground: Commons.Color.popups.text
            fontSize: Style.font.bodySmall
            onClicked: root.startWork(modelData)
          }
        }
      }

      ActionRow {
        visible: !!root.online && (root.emptyStop !== "" || root.lastWork !== null)
        title: root.emptyStop ? strings.t("nothingCounts").arg(root.oneLine(root.emptyStop))
          : root.lastWork ? strings.t("counts").arg(root.duration(root.lastWork.seconds)).arg(root.oneLine(root.lastWork.client)) : ""
        detail: !root.emptyStop && root.lastWork ? strings.t("since").arg(root.dayTimeOf(root.lastWork.startedAt)) : ""
        action: root.emptyStop ? "" : strings.t("undo")
        busy: root.busy
        onActed: root.undoWork()
      }

      ActionRow {
        visible: !!root.online
        title: strings.t("focus")
        detail: Logic.focusText(root.focusSession, root.now, root.translate)
        action: root.focusing ? strings.t("endFocus") : strings.t("startFocus").arg(root.focusMinutes)
        busy: root.busy
        onActed: root.toggleFocus()
      }

      ActionRow {
        visible: !!root.online && root.todayOpen > 0
        title: strings.t("openToday")
        detail: root.duration(root.todayOpen)
        action: strings.t("review")
        onActed: root.openApp(["review"])
      }

      Label {
        visible: root.failed
        width: parent.width
        wrapMode: Text.WordWrap
        text: strings.t("failed")
      }

      Label {
        visible: root.online === false || root.isReportBroken || root.rows.length === 0
        width: parent.width
        wrapMode: Text.WordWrap
        opacity: 0.7
        text: root.online === false ? strings.t("unreachable") + "\n" + strings.t("offlineHint")
          : root.isReportBroken ? strings.t("loadFailed") : root.report ? strings.t("empty") : strings.t("checking")
      }

      Column {
        visible: root.rows.length > 0
        width: parent.width
        spacing: Style.space(10)

        Repeater {
          model: root.rows

          Column {
            id: row
            required property var modelData
            width: parent.width
            spacing: Style.space(5)

            Item {
              width: parent.width
              height: name.implicitHeight

              Label {
                id: name
                anchors { left: parent.left; right: time.left; rightMargin: Style.space(10) }
                text: root.oneLine(row.modelData.name)
                opacity: row.modelData.known ? 1 : 0.6
              }
              Label {
                id: time
                anchors { right: percent.left; rightMargin: Style.space(10) }
                text: root.duration(row.modelData.seconds)
                font.bold: row.modelData.known
                opacity: name.opacity
              }
              Label {
                id: percent
                anchors.right: parent.right
                width: Style.space(34)
                horizontalAlignment: Text.AlignRight
                text: strings.t("percent").arg(Commons.I18n.formatNumber(Math.round(100 * row.modelData.seconds / Math.max(1, root.report?.totalSeconds ?? 0)), 0))
                opacity: 0.6
              }
            }

            Rectangle {
              width: parent.width
              height: Style.space(4)
              radius: height / 2
              color: Util.alpha(Commons.Color.popups.text, 0.1)

              Rectangle {
                height: parent.height
                radius: height / 2
                width: Math.max(height, parent.width * row.modelData.seconds / root.longest)
                color: row.modelData.known ? Commons.Color.accent : Util.alpha(Commons.Color.popups.text, 0.35)
                Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
              }
            }
          }
        }
      }

      PanelSeparator { visible: largest.visible; foreground: Commons.Color.popups.text }

      Column {
        id: largest
        visible: root.report?.unmatched.length > 0
        width: parent.width
        spacing: Style.space(6)

        PanelSectionHeader { text: strings.t("largest"); foreground: Commons.Color.popups.text }

        Repeater {
          model: root.report?.unmatched ?? []

          Item {
            id: item
            required property var modelData
            width: parent.width
            height: what.implicitHeight

            TapHandler {
              onTapped: root.openApp(["review"])
            }
            HoverHandler { cursorShape: Qt.PointingHandCursor }

            Label {
              id: what
              anchors { left: parent.left; right: spent.left; rightMargin: Style.space(10) }
              text: root.oneLine(item.modelData.detail || item.modelData.app)
              font.pixelSize: Style.font.bodySmall
              opacity: 0.8
            }
            Label {
              id: spent
              anchors.right: parent.right
              text: root.duration(item.modelData.seconds)
              font.pixelSize: Style.font.bodySmall
              opacity: 0.6
            }
          }
        }
      }
    }
  }
}

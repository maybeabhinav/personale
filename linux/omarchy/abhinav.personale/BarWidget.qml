import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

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
  property bool online: false
  property string range: "today"
  property real todaySeconds: 0
  property var current: null
  property real todayOpen: 0
  readonly property string trackerUnit: "personale-tracker.service"
  readonly property string resumeUnit: "personale-resume"
  /** A pattern, because systemctl fails for the name of a timer that is not there. */
  readonly property string resumeTimers: resumeUnit + "*.timer"
  property bool installed: false
  property bool paused: false
  property real resumesAt: 0
  property bool choosingPause: false
  property var steps: []
  property bool failed: false
  readonly property int focusMinutes: Math.max(5, Math.min(180, Number.isInteger(sharedSettings.focusMinutes) ? sharedSettings.focusMinutes : 25))
  property int focusId: 0
  property real focusEndsAt: 0
  property real now: Date.now()
  readonly property real focusLeft: Math.max(0, Math.ceil((focusEndsAt - now) / 1000))
  readonly property string glyph: paused ? "󰏤" : "󰔟"
  readonly property string barText: paused ? strings.t("paused") : focusLeft > 0 ? clock(focusLeft) : duration(todaySeconds)
  readonly property string pauseDetail: resumesAt > 0 ? strings.t("resumesAt").arg(timeOf(resumesAt)) : strings.t("notRecorded")
  readonly property string currentClient: !current ? "" : !current.app ? strings.t("away")
    : current.client === "Internal" ? strings.t("notClient") : oneLine(current.client || strings.t("noClient"))
  property var report: ({ totalSeconds: 0, clients: [], unmatchedSeconds: 0, unmatched: [] })

  readonly property var rows: {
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

  function hourOr(value, fallback) { return Number.isInteger(value) && value >= 0 && value <= 23 ? value : fallback }

  function close() { popupOpen = false }

  function oneLine(text) { return String(text).replace(/\s+/g, " ").slice(0, 120) }

  function duration(seconds) {
    const minutes = Math.floor(seconds / 60)
    const rest = String(minutes % 60)
    return minutes >= 60 ? strings.t("hours").arg(Math.floor(minutes / 60)).arg(rest.padStart(2, "0"))
                         : strings.t("minutes").arg(rest)
  }

  function clock(seconds) {
    const hours = Math.floor(seconds / 3600)
    const minutes = Math.floor(seconds / 60) % 60
    return (hours > 0 ? hours + ":" + String(minutes).padStart(2, "0") : minutes) + ":" + String(seconds % 60).padStart(2, "0")
  }

  function timeOf(instant) { return new Date(instant).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), "HH:mm") }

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
    if (popupOpen) ask(currentRequest, "/api/clients/current")
    ask(focusRequest, "/api/pomodoro?date=" + firstDay("today") + "&dayStartHour=" + dayStartHour)
    run(trackerRequest, ["systemctl", "--user", "show", trackerUnit, resumeUnit + ".timer", "--timestamp=unix",
      "-p", "Id,LoadState,ActiveState,ActiveEnterTimestamp,TimersMonotonic"])
  }

  function load(request, name) { ask(request, reportUrl(name)) }

  function ask(request, path) {
    run(request, ["curl", "-sf", "-m", "20", "--max-filesize", "1000000", "--proto", "=http,https", "--", baseUrl + path])
  }

  function run(request, command) {
    request.running = false
    request.command = command
    request.running = true
  }

  function act(commands) {
    if (command.running) return
    choosingPause = false
    failed = false
    steps = commands
    nextStep()
  }

  function nextStep() {
    const next = steps[0]
    steps = steps.slice(1)
    run(command, next)
  }

  function post(path, body) {
    act([["curl", "-sf", "-m", "180", "-o", "/dev/null", "--proto", "=http,https", "-H", "Content-Type: application/json",
      "--data", body, "--", baseUrl + path]])
  }

  function pause(minutes) {
    const stop = ["systemctl", "--user", "stop", resumeTimers, trackerUnit]
    const resume = ["systemd-run", "--user", "--collect", "--unit=" + resumeUnit, "--on-active=" + minutes + "min", "systemctl", "--user", "start", trackerUnit]
    act(minutes > 0 ? [stop, resume] : [stop])
  }

  function resume() {
    act([["systemctl", "--user", "start", trackerUnit], ["systemctl", "--user", "stop", resumeTimers]])
  }

  function toggleFocus() {
    if (focusId > 0) post("/api/pomodoro/" + focusId + "/end?discard=false", "")
    else post("/api/pomodoro/start", JSON.stringify({ goal: "", targetSeconds: focusMinutes * 60, client: null }))
  }

  function openApp(page) {
    popupOpen = false
    Quickshell.execDetached(["personale-app"].concat(page))
  }

  function readUnits(text) {
    return text.trim().split("\n\n").map(block => block.split("\n").reduce((unit, line) => {
      const at = line.indexOf("=")
      unit[line.slice(0, at)] = line.slice(at + 1)
      return unit
    }, {}))
  }

  function resumeTime(timer) {
    const started = /^@(\d+)/.exec(timer.ActiveEnterTimestamp)
    const delay = /OnActiveUSec=(?:(\d+)h ?)?(?:(\d+)min)? ;/.exec(timer.TimersMonotonic)
    return started && delay ? (Number(started[1]) + Number(delay[1] ?? 0) * 3600 + Number(delay[2] ?? 0) * 60) * 1000 : 0
  }

  function readTracker(text) {
    const units = readUnits(text)
    const tracker = units.find(unit => unit.Id === trackerUnit)
    if (!tracker) return
    const timer = units.find(unit => unit.Id === resumeUnit + ".timer" && unit.ActiveState === "active")
    installed = tracker.LoadState === "loaded"
    paused = installed && tracker.ActiveState !== "active"
    resumesAt = paused && timer ? resumeTime(timer) : 0
  }

  function json(text) {
    try { return JSON.parse(text) } catch (error) { return null }
  }

  function parse(text) {
    try {
      const data = JSON.parse(text)
      const valid = Array.isArray(data.clients) && Array.isArray(data.unmatched)
        && typeof data.totalSeconds === "number" && typeof data.unmatchedSeconds === "number"
      if (valid) data.unmatched = data.unmatched.slice(0, 3)
      return valid ? data : null
    } catch (error) {
      return null
    }
  }

  onPopupOpenChanged: {
    choosingPause = false
    failed = false
    if (popupOpen) refresh()
  }
  onRangeChanged: refresh()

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

  Timer {
    interval: root.popupOpen ? 15000 : 60000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Process {
    id: todayRequest
    stdout: StdioCollector {
      onStreamFinished: {
        const data = root.parse(text)
        root.online = data !== null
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
        const data = root.parse(text)
        if (data && root.range !== "today") root.report = data
      }
    }
  }

  Process {
    id: currentRequest
    stdout: StdioCollector { onStreamFinished: root.current = root.json(text) }
  }

  Process {
    id: focusRequest
    stdout: StdioCollector {
      onStreamFinished: {
        const sessions = root.json(text)
        const running = Array.isArray(sessions) ? sessions.find(session => session.status === "running") : null
        root.now = Date.now()
        root.focusId = Number.isInteger(running?.id) ? running.id : 0
        root.focusEndsAt = running ? Date.parse(running.startedAt) + running.targetSeconds * 1000 : 0
      }
    }
  }

  Process {
    id: trackerRequest
    stdout: StdioCollector { onStreamFinished: root.readTracker(text) }
  }

  Process {
    id: command
    onExited: code => {
      root.failed = code !== 0
      if (!root.failed && root.steps.length > 0) root.nextStep()
      else root.refresh()
    }
  }

  Timer {
    interval: 1000
    running: root.focusLeft > 0
    repeat: true
    onTriggered: root.now = Date.now()
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: (root.online || root.paused) && !root.vertical ? root.glyph + " " + root.barText : root.glyph
    dimmed: !root.online && !root.paused
    tooltipText: root.paused ? strings.t("trackingPaused") + "\n" + root.pauseDetail : root.online ? strings.t("tooltip") : strings.t("offline")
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
          text: root.duration(root.report.totalSeconds)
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
        visible: root.online || root.paused
        title: root.paused ? strings.t("trackingPaused") : root.currentClient
        detail: root.paused ? root.pauseDetail : root.current?.app ? root.oneLine(root.current.domain || root.current.app) : ""
        action: !root.installed ? "" : root.paused ? strings.t("resume") : root.choosingPause ? strings.t("cancel") : strings.t("pause")
        busy: command.running
        onActed: root.paused ? root.resume() : root.choosingPause = !root.choosingPause
      }

      Flow {
        visible: root.choosingPause && root.online && !root.paused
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
        visible: root.online
        title: strings.t("focus")
        detail: root.focusId > 0 ? strings.t("focusLeft").arg(root.clock(root.focusLeft)) : ""
        action: root.focusId > 0 ? strings.t("endFocus") : strings.t("startFocus").arg(root.focusMinutes)
        busy: command.running
        onActed: root.toggleFocus()
      }

      ActionRow {
        visible: root.online && root.todayOpen > 0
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
        visible: !root.online || root.rows.length === 0
        width: parent.width
        wrapMode: Text.WordWrap
        opacity: 0.7
        text: root.online ? strings.t("empty") : strings.t("offline") + "\n" + strings.t("offlineHint")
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
                text: strings.t("percent").arg(Commons.I18n.formatNumber(Math.round(100 * row.modelData.seconds / Math.max(1, root.report.totalSeconds)), 0))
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
        visible: root.report.unmatched.length > 0
        width: parent.width
        spacing: Style.space(6)

        PanelSectionHeader { text: strings.t("largest"); foreground: Commons.Color.popups.text }

        Repeater {
          model: root.report.unmatched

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

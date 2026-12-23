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
  property real focusEndsAt: 0
  property real now: Date.now()
  readonly property real focusLeft: Math.max(0, Math.ceil((focusEndsAt - now) / 1000))
  readonly property string barText: focusLeft > 0 ? (focusLeft >= 3600 ? Math.floor(focusLeft / 3600) + ":" + String(Math.floor(focusLeft / 60) % 60).padStart(2, "0") : Math.floor(focusLeft / 60)) + ":" + String(focusLeft % 60).padStart(2, "0") : duration(todaySeconds)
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
  }

  function load(request, name) { ask(request, reportUrl(name)) }

  function ask(request, path) {
    request.running = false
    request.command = ["curl", "-sf", "-m", "20", "--max-filesize", "1000000", "--proto", "=http,https", "--", baseUrl + path]
    request.running = true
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

  onPopupOpenChanged: if (popupOpen) refresh()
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
        root.focusEndsAt = running ? Date.parse(running.startedAt) + running.targetSeconds * 1000 : 0
      }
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
    text: root.online && !root.vertical ? "󰔟 " + root.barText : "󰔟"
    dimmed: !root.online
    tooltipText: root.online ? strings.t("tooltip") : strings.t("offline")
    onPressed: root.popupOpen = !root.popupOpen
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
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
          onClicked: {
            root.popupOpen = false
            Quickshell.execDetached(["personale-app"])
          }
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

      Label {
        visible: root.online && !!root.current?.app
        width: parent.width
        opacity: 0.8
        text: strings.t("now").arg(root.oneLine(root.current?.domain || root.current?.app || ""))
          .arg(root.current?.client === "Internal" ? strings.t("notClient") : root.oneLine(root.current?.client || strings.t("noClient")))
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
              onTapped: {
                root.popupOpen = false
                Quickshell.execDetached(["personale-app", "review"])
              }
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

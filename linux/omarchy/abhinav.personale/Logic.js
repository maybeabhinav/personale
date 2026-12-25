.pragma library

const MAX_CLIENTS = 12
const LONGEST_ANSWER = 1000000
/** In seconds. The app calls shorter items short visits. */
const SHORTEST_ITEM = 120
/** The tracker reports every 10 minutes. */
const LONGEST_SILENCE = 720
/** After a pause or a sleep the last report is old. The tracker gets this time to send the next one. */
const PATIENCE_MS = 15000
/** Two looks that are this far apart had a sleep between them. */
const LONGEST_GAP_MS = 90000
/** A timer that is this late did not start the tracker. */
const GRACE_MS = 30000

/** The day begins at an hour of the clock on the wall, also when it has 23 or 25 hours. */
function dayAt(now, startHour) {
  const start = new Date(now.getFullYear(), now.getMonth(), now.getDate(), startHour)
  return new Date(now.getFullYear(), now.getMonth(), now.getDate() - (now < start ? 1 : 0))
}

function readJson(text) {
  try { return JSON.parse(text) } catch (error) { return null }
}

function isTooLong(length) {
  return Number(length) > LONGEST_ANSWER
}

/** Empty if the request did not succeed. */
function bodyOf(status, text) {
  return status === 200 && !isTooLong(text.length) ? text : ""
}

function readReport(text) {
  const data = readJson(text)
  const valid = Array.isArray(data?.clients) && Array.isArray(data.unmatched)
    && typeof data.totalSeconds === "number" && typeof data.unmatchedSeconds === "number"
  return valid ? shown(data) : null
}

function total(rows) {
  return rows.reduce((sum, row) => sum + row.seconds, 0)
}

/** The rows add up to the time above them. This and "shown" are the calculation of Format.qml of the app, so a time is the same in both. */
function adding(rows, whole) {
  const minutes = rows.map(row => Math.floor(row.seconds / 60))
  const sum = total(rows)
  const left = Math.min(Math.floor((whole ?? sum) / 60), Math.ceil(sum / 60)) - minutes.reduce((sum, count) => sum + count, 0)
  const lost = at => rows[at].seconds % 60
  const cut = rows.map((_, at) => at).filter(lost).sort((a, b) => lost(b) - lost(a) || rows[b].seconds - rows[a].seconds)
  for (const at of cut.slice(0, Math.max(0, left))) minutes[at] += 1
  return rows.map((row, at) => Object.assign({}, row, { seconds: 60 * minutes[at] || Math.min(1, row.seconds), exact: row.exact ?? row.seconds }))
}

function shown(report) {
  const partsOf = client => report.clients.filter(entry => entry.client === client)
  const names = [...new Set(report.clients.map(entry => entry.client))]
  const owners = adding([...names.map(name => ({ seconds: total(partsOf(name)) })), { seconds: report.unmatchedSeconds }], report.totalSeconds)
  const open = owners.pop().seconds
  const large = report.unmatched.filter(item => item.seconds >= SHORTEST_ITEM)
  const items = adding([...large, { seconds: report.unmatchedSeconds - total(large) }], open)
  const rest = items.pop().seconds
  return Object.assign({}, report, {
    totalSeconds: 60 * Math.floor(report.totalSeconds / 60) || Math.min(1, report.totalSeconds),
    clients: [].concat(...names.map((name, at) => adding(partsOf(name), owners[at].seconds))),
    unmatchedSeconds: open,
    unmatched: [...items, ...adding(report.unmatched.filter(item => item.seconds < SHORTEST_ITEM), rest)],
    restSeconds: rest
  })
}

function readFocus(text) {
  const session = readJson(text)
  const endsAt = Date.parse(session?.startedAt) + session?.targetSeconds * 1000
  return Number.isInteger(session?.id) && Number.isFinite(endsAt) ? { id: session.id, endsAt: endsAt, client: session.client ?? "" } : null
}

function secondsLeft(focus, now) {
  return focus ? Math.max(0, Math.ceil((focus.endsAt - now) / 1000)) : 0
}

function readWork(current) {
  const work = current?.work
  return work?.client && Number.isFinite(Date.parse(work.startedAt)) ? work : null
}

/** A stop answers what it gave. A start does so when it ended other work. */
function readEndedWork(answer) {
  const ended = answer?.ended ?? answer
  return Array.isArray(ended?.given) && Number.isInteger(ended.id) ? ended : null
}

/** The work that ended last, as long as it has time to take back. */
function readLastWork(text) {
  const last = readEndedWork(readJson(text))
  return last?.given.length > 0 ? last : null
}

/** The active clients, those with time in the report first. */
function clientChoices(clients, names, profiles) {
  if (!Array.isArray(names) || !Array.isArray(profiles)) return []
  const hidden = new Set(profiles.filter(profile => profile.archived).map(profile => profile.client)).add("Internal")
  const recent = clients.map(entry => entry.client).filter(client => names.includes(client))
  return [...new Set(recent.concat(names))].filter(client => !hidden.has(client)).slice(0, MAX_CLIENTS)
}

function duration(seconds, t) {
  const minutes = Math.floor(seconds / 60)
  const rest = seconds > 0 && minutes === 0 ? "<1" : String(minutes % 60)
  return minutes >= 60 ? t("hours").arg(Math.floor(minutes / 60)).arg(rest.padStart(2, "0")) : t("minutes").arg(rest)
}

function clock(seconds) {
  const hours = Math.floor(seconds / 3600)
  const minutes = Math.floor(seconds / 60) % 60
  return (hours > 0 ? hours + ":" + String(minutes).padStart(2, "0") : minutes) + ":" + String(seconds % 60).padStart(2, "0")
}

function oneLine(text, length) {
  return String(text).replace(/\s+/g, " ").slice(0, length)
}

function focusText(focus, now, t) {
  const left = secondsLeft(focus, now)
  return !focus ? "" : left > 0 ? t("focusLeft").arg(clock(left)) : t("focusEnded")
}

/** Null seconds mean that the tracker has never sent anything. */
function hasReported(state) {
  return state?.trackerSilentSeconds !== null
}

/** For work on another device the tracker also waits for the next action. */
function isQuiet(state, current, remoteGapMinutes) {
  const longest = LONGEST_SILENCE + (current?.bundleId === "t3code-remote" ? 60 * remoteGapMinutes : 0)
  return !hasReported(state) || state?.trackerSilentSeconds > longest
}

/** Since when the tracker is quiet while this computer is awake. */
function listen(before, isQuiet, now) {
  const isNew = !before.quietSince || now - before.heardAt > LONGEST_GAP_MS
  return { quietSince: !isQuiet ? 0 : isNew ? now : before.quietSince, heardAt: now }
}

function isSilent(listened, now) {
  return listened.quietSince > 0 && now - listened.quietSince >= PATIENCE_MS
}

/** Whether time is recorded now, in the order of Tracking.qml of the app. Undefined is a request without an answer yet, null a failed one. */
function stateOf(tracker, online, isSilent, current, state) {
  if (tracker?.stopped) return "stopped"
  if (online === false) return "unreachable"
  if (tracker?.paused) return "paused"
  if (tracker?.installed && isSilent) return "silent"
  if (current === null) return "error"
  if (!tracker || online === undefined || current === undefined) return "starting"
  return current.app ? "recording" : hasReported(state) ? "away" : "waiting"
}

function stateName(kind, until, t) {
  return kind === "starting" ? "" : kind === "paused" && until ? t("pausedUntil").arg(until) : t(kind)
}

/** The same words as the tracking bar of the app. */
function stateTitle(kind, until, client, t) {
  return kind === "recording" ? t("trackingFor").arg(client) : stateName(kind, until, t)
}

/** Who gets the time that is recorded now, or "" for nobody. */
function clientNow(current, focus) {
  const kind = current?.reason?.kind
  return (kind === "work" ? current.work?.client : kind === "focus" ? focus?.client : current?.client) ?? ""
}

/** The kind of reason without the words of a rule or the name of a project, for the bar that others can see. */
function reasonKind(current, t) {
  return ["rule", "never", "project"].includes(current?.reason?.kind) ? t("byAnyRule") : reasonText(current, t)
}

function reasonText(current, t) {
  const reason = current?.reason
  if (["rule", "never"].includes(reason?.kind)) return t("byRule").arg(oneLine(reason.keyword, 40))
  if (reason?.kind === "project") return t("byProject").arg(oneLine(reason.keyword, 40))
  if (reason?.kind === "thread") return t("byThread")
  if (reason?.kind === "work") return t("byWork").arg(oneLine(current.work?.client ?? "", 40))
  if (reason?.kind === "personale") return t("byPersonale")
  return reason?.kind === "block" ? t("byHand") : reason?.kind === "focus" ? t("byFocus") : ""
}

/** Each event has one line. */
function eventsIn(text) {
  return text.split("\n").length - 1
}

/** The events that could not be stored, until the owner dismisses them in the app. */
function refusedEvents(count, seen) {
  return count > (seen?.count ?? 0) ? count : 0
}

function barText(view, t) {
  if (["paused", "stopped", "silent", "error"].includes(view.kind)) return stateName(view.kind, view.until, t)
  if (["unreachable", "starting"].includes(view.kind)) return ""
  if (view.focus) return secondsLeft(view.focus, view.now) > 0 ? clock(secondsLeft(view.focus, view.now)) : t("focusEnded")
  return view.work ? oneLine(view.work.client, 24) : view.todaySeconds === undefined ? "" : duration(view.todaySeconds, t)
}

function readUnits(text) {
  return text.trim().split("\n\n").map(block => block.split("\n").reduce((unit, line) => {
    const at = line.indexOf("=")
    unit[line.slice(0, at)] = line.slice(at + 1)
    return unit
  }, {}))
}

function resumeTime(timer) {
  const end = /OnCalendar=(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2}) UTC/.exec(timer.TimersCalendar)
  return end ? Date.parse(end[1] + "T" + end[2] + "Z") : 0
}

/** Starts the tracker at a time of the clock, so a sleep does not move it. */
function resumeCommand(unit, trackerUnit, endsAt) {
  const time = new Date(endsAt).toISOString().slice(0, 19).replace("T", " ") + " UTC"
  return ["systemd-run", "--user", "--collect", "--unit=" + unit, "--on-calendar=" + time, "--timer-property=AccuracySec=1s",
    "systemctl", "--user", "start", trackerUnit]
}

function readTracker(text, trackerUnit, resumeTimer, now) {
  const units = readUnits(text)
  const tracker = units.find(unit => unit.Id === trackerUnit)
  if (!tracker) return null
  const timer = units.find(unit => unit.Id === resumeTimer && unit.ActiveState === "active")
  const installed = tracker.LoadState === "loaded"
  const resumesAt = timer && tracker.ActiveState === "inactive" ? resumeTime(timer) : 0
  const isOverdue = resumesAt > 0 && now - resumesAt > GRACE_MS
  const stopped = installed && (isOverdue || ["failed", "activating"].includes(tracker.ActiveState))
  const paused = installed && !stopped && tracker.ActiveState !== "active"
  return { installed: installed, paused: paused, stopped: stopped, resumesAt: paused ? resumesAt : 0 }
}

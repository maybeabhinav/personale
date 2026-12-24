.pragma library

const MAX_CLIENTS = 12
/** The tracker reports every 10 minutes. */
const LONGEST_SILENCE = 720
/** After a pause or a sleep the last report is old. The tracker gets this time to send the next one. */
const PATIENCE_MS = 15000

function readJson(text) {
  try { return JSON.parse(text) } catch (error) { return null }
}

function readReport(text) {
  const data = readJson(text)
  const valid = Array.isArray(data?.clients) && Array.isArray(data.unmatched)
    && typeof data.totalSeconds === "number" && typeof data.unmatchedSeconds === "number"
  if (valid) data.unmatched = data.unmatched.slice(0, 3)
  return valid ? data : null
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
  const rest = String(minutes % 60)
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

/** For work on another device the tracker also waits for the next action. */
function isQuiet(state, current, remoteGapMinutes) {
  const longest = LONGEST_SILENCE + (current?.bundleId === "t3code-remote" ? 60 * remoteGapMinutes : 0)
  return state?.trackerSilentSeconds > longest
}

function isSilent(quietSince, now) {
  return quietSince > 0 && now - quietSince >= PATIENCE_MS
}

/** Whether time is recorded now, in the same kinds as the app. */
function stateOf(tracker, online, isSilent, current) {
  if (tracker.stopped) return "stopped"
  if (tracker.paused) return "paused"
  if (!online) return "unreachable"
  if (tracker.installed && isSilent) return "silent"
  return current?.app ? "recording" : "away"
}

function stateName(kind, until, t) {
  return kind === "paused" && until ? t("pausedUntil").arg(until) : t(kind)
}

/** Who gets the time that is recorded now, or "" for nobody. */
function clientNow(current, focus) {
  const kind = current?.reason?.kind
  return (kind === "work" ? current.work?.client : kind === "focus" ? focus?.client : current?.client) ?? ""
}

function reasonText(current, t) {
  const reason = current?.reason
  if (reason?.kind === "rule") return t("byRule").arg(oneLine(reason.keyword, 40))
  if (reason?.kind === "work") return t("byWork").arg(oneLine(current.work?.client ?? "", 40))
  return reason?.kind === "block" ? t("byHand") : reason?.kind === "focus" ? t("byFocus") : ""
}

function barText(view, t) {
  if (["paused", "stopped", "silent"].includes(view.kind)) return stateName(view.kind, view.until, t)
  if (view.kind === "unreachable") return ""
  if (view.focus) return secondsLeft(view.focus, view.now) > 0 ? clock(secondsLeft(view.focus, view.now)) : t("focusEnded")
  return view.work ? oneLine(view.work.client, 24) : duration(view.todaySeconds, t)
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

function readTracker(text, trackerUnit, resumeTimer) {
  const units = readUnits(text)
  const tracker = units.find(unit => unit.Id === trackerUnit)
  if (!tracker) return null
  const timer = units.find(unit => unit.Id === resumeTimer && unit.ActiveState === "active")
  const installed = tracker.LoadState === "loaded"
  const stopped = installed && ["failed", "activating"].includes(tracker.ActiveState)
  const paused = installed && !stopped && tracker.ActiveState !== "active"
  return { installed: installed, paused: paused, stopped: stopped, resumesAt: paused && timer ? resumeTime(timer) : 0 }
}

import QtQuick
import QtTest
import "../omarchy/abhinav.personale/Logic.js" as Logic

TestCase {
  name: "Widget"

  readonly property var words: ({ hours: "%1h %2m", minutes: "%1m", paused: "Paused", pausedUntil: "Paused until %1", stopped: "Tracker stopped", silent: "Tracker silent", away: "Away", trackingFor: "Tracking · %1", error: "Server error",
    byAnyRule: "by a rule", byRule: "rule “%1”", byProject: "project “%1”", byThread: "same thread", byHand: "assigned by hand", byWork: "working for %1", byFocus: "focus session", byPersonale: "Personale itself", focusEnded: "Focus ended", focusLeft: "%1 left" })
  readonly property string runningSession: '{"id":7,"status":"running","startedAt":"2026-12-24T03:50:00.123Z","targetSeconds":1500}'

  function t(key) { return words[key] }

  function bar(changes) {
    return Logic.barText(Object.assign({ kind: "recording", until: "", focus: null, now: 0, work: null, todaySeconds: 7500 }, changes), t)
  }

  function test_a_session_across_the_day_start_counts_down_and_ends() {
    const focus = Logic.readFocus(runningSession)
    compare(focus.id, 7)
    compare(bar({ focus: focus, now: Date.parse("2026-12-24T04:05:00.123Z") }), "10:00")
    compare(Logic.focusText(focus, focus.endsAt - 1, t), "0:01 left")
    compare(bar({ focus: focus, now: focus.endsAt }), "Focus ended")
    compare(Logic.focusText(focus, focus.endsAt + 86400000, t), "Focus ended")
  }

  function test_a_session_the_server_ended_leaves_the_bar() {
    compare(Logic.readFocus("null"), null)
    compare(bar({ focus: Logic.readFocus("null") }), "2h 05m")
    compare(Logic.focusText(null, 0, t), "")
  }

  function test_the_rows_add_up_to_the_recorded_time() {
    const report = Logic.readReport('{"totalSeconds":8620,"clients":[{"client":"Acme","seconds":4310},{"client":"Globex","seconds":2150}],"unmatchedSeconds":2160,"unmatched":[{"detail":"notes","seconds":2099},{"detail":"clip","seconds":61}]}')
    compare(Logic.duration(report.totalSeconds, t), "2h 23m")
    compare(report.clients.map(row => row.seconds / 60).concat(report.unmatchedSeconds / 60), [72, 35, 36])
    compare(report.unmatched.map(row => row.seconds / 60), [35, 1])
    compare([Logic.duration(59, t), Logic.duration(0, t)], ["<1m", "0m"])
  }

  function test_a_server_that_is_down_leaves_no_state() {
    for (const text of ["", "<html>", "{}", "[]", '{"id":7,"startedAt":"x","targetSeconds":1}']) {
      compare(Logic.readFocus(text), null)
      compare(Logic.readReport(text), null)
      compare(Logic.readWork(Logic.readJson(text)), null)
      compare(Logic.readEndedWork(Logic.readJson(text)), null)
    }
    compare(bar({ kind: "unreachable" }), "")
  }

  function test_only_a_full_answer_has_a_body() {
    compare(Logic.bodyOf(200, "{}"), "{}")
    compare([Logic.bodyOf(0, ""), Logic.bodyOf(500, '{"message":"Internal error"}'), Logic.bodyOf(200, "x".repeat(1000001))], ["", "", ""])
    compare([Logic.isTooLong("1000001"), Logic.isTooLong("20"), Logic.isTooLong(null)], [true, false, false])
  }

  function test_paused_wins_over_focus_and_work() {
    const focus = Logic.readFocus(runningSession)
    compare(bar({ kind: "paused", focus: focus, now: focus.endsAt - 1000, work: { client: "Acme" } }), "Paused")
    compare(bar({ kind: "paused", until: "14:30" }), "Paused until 14:30")
    compare(bar({ kind: "stopped", focus: focus, now: 0 }), "Tracker stopped")
    compare(bar({ kind: "silent", work: { client: "Acme" } }), "Tracker silent")
    compare(bar({ kind: "error" }), "Server error")
    compare(bar({ todaySeconds: undefined }), "")
    compare(bar({ kind: "starting" }) + Logic.stateName("starting", "", t), "")
  }

  function test_the_state_of_the_recording() {
    const running = { installed: true, paused: false, stopped: false }
    const window = { app: "Firefox" }
    compare(Logic.stateOf(running, true, false, window), "recording")
    compare(Logic.stateOf(running, true, false, { app: null }), "away")
    compare(Logic.stateOf(running, true, false, { app: null }, { trackerSilentSeconds: null }), "waiting")
    compare(Logic.stateOf(running, true, false, null), "error")
    compare([Logic.stateOf(null, true, false, window), Logic.stateOf(running, undefined, false, window), Logic.stateOf(running, true, false, undefined)], ["starting", "starting", "starting"])
    compare(Logic.stateOf(running, true, true, window), "silent")
    compare(Logic.stateOf(running, false, true, window), "unreachable")
    compare(Logic.stateOf({ installed: false }, true, true, window), "recording")
    compare(Logic.stateOf({ installed: true, paused: true }, false, true, window), "unreachable")
    compare(Logic.stateOf({ installed: true, paused: true }, true, true, null), "paused")
    compare(Logic.stateOf({ installed: true, stopped: true }, false, true, window), "stopped")
  }

  function test_the_title_has_the_words_of_the_app() {
    compare(Logic.stateTitle("recording", "", "Unassigned", t), "Tracking · Unassigned")
    compare(Logic.stateTitle("paused", "14:30", "Globex", t), "Paused until 14:30")
    compare(Logic.stateTitle("away", "", "Globex", t), "Away")
  }

  function test_a_silent_tracker() {
    compare(Logic.isQuiet({ trackerSilentSeconds: 721 }, null, 10), true)
    compare(Logic.isQuiet({ trackerSilentSeconds: 700 }, null, 10), false)
    compare(Logic.isQuiet({ trackerSilentSeconds: 1300 }, { bundleId: "t3code-remote" }, 10), false)
    compare(Logic.isQuiet({ trackerSilentSeconds: 1400 }, { bundleId: "t3code-remote" }, 10), true)
    compare(Logic.isQuiet({ trackerSilentSeconds: null }, null, 10), true)
    compare(Logic.isQuiet(null, null, 10), false)
    const first = Logic.listen({ quietSince: 0, heardAt: 0 }, true, 1000)
    compare([Logic.isSilent(first, 2000), Logic.isSilent(first, 16000)], [false, true])
    compare(Logic.listen(first, true, 61000).quietSince, 1000)
    compare(Logic.isSilent(Logic.listen(first, true, 7201000), 7201000), false)
    compare(Logic.listen(first, false, 61000).quietSince, 0)
  }

  function test_who_gets_the_time_and_why_data() {
    return [
      { tag: "rule", current: { client: "Globex", reason: { kind: "rule", keyword: "globex", ruleId: 1 } }, client: "Globex", why: "rule “globex”" },
      { tag: "project", current: { client: "Acme", reason: { kind: "project", keyword: "website", ruleId: 2 } }, client: "Acme", why: "project “website”" },
      { tag: "thread", current: { client: "Acme", reason: { kind: "thread" } }, client: "Acme", why: "same thread" },
      { tag: "block", current: { client: "Globex", reason: { kind: "block" } }, client: "Globex", why: "assigned by hand" },
      { tag: "work", current: { client: null, reason: { kind: "work" }, work: { client: "Acme" } }, client: "Acme", why: "working for Acme" },
      { tag: "focus", current: { client: null, reason: { kind: "focus" } }, client: "Umbrella", why: "focus session" },
      { tag: "Personale", current: { client: "Internal", reason: { kind: "personale" } }, client: "Internal", why: "Personale itself" },
      { tag: "nobody", current: { client: null, reason: null }, client: "", why: "" }
    ]
  }

  function test_who_gets_the_time_and_why(data) {
    compare(Logic.clientNow(data.current, { client: "Umbrella" }), data.client)
    compare(Logic.reasonText(data.current, t), data.why)
    compare(Logic.reasonKind(data.current, t), ["rule", "project"].includes(data.tag) ? "by a rule" : data.why)
  }

  function test_refused_events_are_counted_until_they_are_dismissed() {
    const text = '["/api/events","secret"]\n'.repeat(3)
    compare([Logic.eventsIn(""), Logic.eventsIn(text)], [0, 3])
    compare([Logic.refusedEvents(0, undefined), Logic.refusedEvents(3, undefined), Logic.refusedEvents(3, { count: 3 }), Logic.refusedEvents(4, { count: 3 })], [0, 3, 0, 4])
  }

  function test_work_for_a_client() {
    const work = Logic.readWork({ app: "Firefox", detail: "Secret title", work: { client: "Acme", project: null, startedAt: "2026-12-24T10:12:00Z" } })
    compare(bar({ work: work }), "Acme")
    const focus = Logic.readFocus(runningSession)
    compare(bar({ work: work, focus: focus, now: focus.endsAt - 1000 }), "0:01")
    const ended = { id: 4, client: "Acme", seconds: 2520, given: [{ from: "a", to: "b" }] }
    compare(Logic.readEndedWork(ended), ended)
    compare(Logic.readEndedWork({ client: "Globex", ended: ended }), ended)
    compare(Logic.readEndedWork({ client: "Globex" }), null)
  }

  function test_ended_work_is_offered_as_long_as_it_has_time() {
    compare(Logic.readLastWork('{"id":4,"client":"Acme","seconds":60,"given":[{"from":"a","to":"b"}],"bySelf":true}').id, 4)
    for (const text of ["", "null", '{"id":4,"client":"Acme","seconds":0,"given":[]}', '{"client":"Acme","given":[{"from":"a","to":"b"}]}'])
      compare(Logic.readLastWork(text), null)
  }

  function test_choices_are_active_clients_and_recent_ones_come_first() {
    const report = [{ client: "Internal" }, { client: "Globex", project: "A" }, { client: "Globex", project: "B" }, { client: "Old" }]
    const names = ["Acme", "Globex", "Internal", "Old"]
    compare(Logic.clientChoices(report, names, [{ client: "Old", archived: true }, { client: "Acme", archived: false }]), ["Globex", "Acme"])
    compare(Logic.clientChoices(report, names, null), [])
  }

  function test_the_day_begins_at_the_hour_of_the_wall_clock() {
    const day = instant => Qt.formatDate(Logic.dayAt(new Date(instant), 4), "yyyy-MM-dd")
    compare(["2026-03-29T01:59:59Z", "2026-03-29T02:00:00Z", "2026-10-25T02:30:00Z", "2026-10-25T03:00:00Z"].map(day), ["2026-03-28", "2026-03-29", "2026-10-24", "2026-10-25"])
  }

  function test_the_tracker_answer() {
    const end = Date.parse("2026-12-24T12:00:00Z")
    const read = (tracker, timer, now) => Logic.readTracker("Id=t.service\nLoadState=loaded\nActiveState=" + tracker + "\n\nId=r.timer\nActiveState="
      + timer + "\nTimersCalendar={ OnCalendar=2026-12-24 12:00:00 UTC ; next_elapse=Thu 2026-12-24 17:30:00 IST }\n", "t.service", "r.timer", now ?? end - 1000)
    compare(read("inactive", "active"), { installed: true, paused: true, stopped: false, resumesAt: end })
    compare(read("inactive", "active", end + 60000), { installed: true, paused: false, stopped: true, resumesAt: 0 })
    compare(read("inactive", "inactive").resumesAt, 0)
    compare(read("active", "active"), { installed: true, paused: false, stopped: false, resumesAt: 0 })
    for (const state of ["failed", "activating"]) compare(read(state, "inactive"), { installed: true, paused: false, stopped: true, resumesAt: 0 })
    compare(Logic.readTracker("", "t.service", "r.timer", end), null)
  }

  function test_a_timed_pause_ends_at_a_time_of_the_clock() {
    const command = Logic.resumeCommand("r", "t.service", Date.parse("2026-12-24T12:00:00.750Z"))
    compare(command, ["systemd-run", "--user", "--collect", "--unit=r", "--on-calendar=2026-12-24 12:00:00 UTC", "--timer-property=AccuracySec=1s", "systemctl", "--user", "start", "t.service"])
  }
}

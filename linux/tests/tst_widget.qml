import QtQuick
import QtTest
import "../omarchy/abhinav.personale/Logic.js" as Logic

TestCase {
  name: "Widget"

  readonly property var words: ({ hours: "%1h %2m", minutes: "%1m", paused: "Paused", focusEnded: "Focus ended", focusLeft: "%1 left" })
  readonly property string runningSession: '{"id":7,"status":"running","startedAt":"2026-12-24T03:50:00.123Z","targetSeconds":1500}'

  function t(key) { return words[key] }

  function bar(changes) {
    return Logic.barText(Object.assign({ paused: false, online: true, focus: null, now: 0, work: null, todaySeconds: 7500 }, changes), t)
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

  function test_a_server_that_is_down_leaves_no_state() {
    for (const text of ["", "<html>", "{}", "[]", '{"id":7,"startedAt":"x","targetSeconds":1}']) {
      compare(Logic.readFocus(text), null)
      compare(Logic.readReport(text), null)
      compare(Logic.readWork(Logic.readJson(text)), null)
      compare(Logic.readEndedWork(Logic.readJson(text)), null)
    }
    compare(bar({ online: false }), "")
  }

  function test_paused_wins_over_focus_and_work() {
    const focus = Logic.readFocus(runningSession)
    compare(bar({ paused: true, online: false, focus: focus, now: focus.endsAt - 1000, work: { client: "Acme" } }), "Paused")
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

  function test_the_tracker_answer() {
    const read = (tracker, timer) => Logic.readTracker("Id=t.service\nLoadState=loaded\nActiveState=" + tracker + "\n\nId=r.timer\nActiveState="
      + timer + "\nActiveEnterTimestamp=@1000\nTimersMonotonic={ OnActiveUSec=1h 30min ; next_elapse=3h 2min 1.5s }\n", "t.service", "r.timer")
    compare(read("inactive", "active"), { installed: true, paused: true, resumesAt: 6400000 })
    compare(read("inactive", "inactive").resumesAt, 0)
    compare(read("active", "active"), { installed: true, paused: false, resumesAt: 0 })
    compare(Logic.readTracker("", "t.service", "r.timer"), null)
  }

  function test_resume_time_data() {
    return [{ tag: "3h", seconds: 10800 }, { tag: "15min", seconds: 900 }, { tag: "1h 5min", seconds: 3900 }]
  }

  function test_resume_time(data) {
    compare(Logic.resumeTime({ ActiveEnterTimestamp: "@1000", TimersMonotonic: "{ OnActiveUSec=" + data.tag + " ; next_elapse=1s }" }), (1000 + data.seconds) * 1000)
  }
}

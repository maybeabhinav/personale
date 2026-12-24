import QtQuick
import "Logic.js" as Logic

/** One request at a time without a process. A new one replaces the last, which then says nothing. */
Timer {
  id: request
  property string baseUrl
  property var http: null
  readonly property bool isBusy: http !== null
  /** The status is 0 without an answer. The body is empty if the request did not succeed. */
  signal answered(int status, string body)

  interval: 20000

  function send(method, path, body) {
    cancel()
    if (!/^https?:\/\//i.test(baseUrl)) return answered(0, "")
    const sent = new XMLHttpRequest()
    http = sent
    start()
    sent.onreadystatechange = () => {
      if (request.http !== sent) return
      const isTooLong = sent.readyState === XMLHttpRequest.HEADERS_RECEIVED && Logic.isTooLong(sent.getResponseHeader("Content-Length"))
      if (isTooLong) Qt.callLater(() => sent.abort())
      if (isTooLong) request.end(sent.status, "")
      else if (sent.readyState === XMLHttpRequest.DONE) request.end(sent.status, Logic.bodyOf(sent.status, sent.responseText))
    }
    sent.open(method, baseUrl + path)
    if (method !== "GET") sent.setRequestHeader("Content-Type", "application/json")
    sent.send(body ?? "")
  }

  /** Qt crashes when a request is aborted from its own handler, so only a timer or a new request does that. */
  function cancel() {
    const old = http
    http = null
    old?.abort()
  }

  function end(status, body) {
    stop()
    http = null
    answered(status, body)
  }

  onTriggered: {
    cancel()
    end(0, "")
  }
}

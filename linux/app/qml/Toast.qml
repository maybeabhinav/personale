import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

/** An error is above an open dialog. Everything else stays below it. */
T.Popup {
    id: toast
    property string message
    property bool isError: false
    property var undo
    property var history: []
    property var steps: []
    property int shown: 0
    readonly property bool undoing: steps.length > 0
    property real sidebar: 0
    /** The height of the bar with the actions of a row, which stays free. */
    property real dock: 0
    property bool isRaised: false
    readonly property real start: isRaised ? 0 : sidebar
    parent: T.Overlay.overlay
    z: isRaised ? 2 : -1
    x: Math.round((parent.width + start - width) / 2)
    y: isRaised ? Theme.gap : parent.height - dock - height - Theme.tight
    width: Math.min(row.implicitWidth + 2 * Theme.gap, parent.width - start - Theme.wide)
    height: row.implicitHeight + 2 * Theme.snug
    leftPadding: Theme.gap
    rightPadding: Theme.gap
    closePolicy: T.Popup.NoAutoClose
    background: Surface {
        border.color: toast.isError ? Theme.destructive : Theme.strongBorder
    }
    enter: Transition {
        NumberAnimation {
            property: "opacity"
            from: 0
            to: 1
            duration: Theme.motion
            easing.type: Theme.easing
        }
    }

    function show(text, undoAction, error) {
        message = text
        undo = undoAction
        if (undoAction)
            history = [...history,
                {
                    at: ++shown,
                    message: text,
                    action: undoAction
                }
            ].slice(-30)
        isError = error ?? false
        open()
        timer.restart()
    }

    /** Each press takes its own step. Steps that need the server run one after the other. */
    function undoLast() {
        if (history.length === 0) {
            show("Nothing to undo", undefined)
            return
        }
        steps = [...steps, history[history.length - 1]]
        history = history.slice(0, -1)
        if (steps.length === 1)
            runStep()
    }

    /** An undo of an assignment says yes at once, and no later if the server refuses it. */
    function runStep() {
        const step = steps[0]
        step.action((ok, answer, raw) => {
            const data = raw ?? answer
            const isRefused = data?.status >= 400 && data.status < 500
            if (!ok && !isRefused)
                history = [...history, step].sort((a, b) => a.at - b.at)
            show(ok ? "Undone: " + step.message : "Not undone. " + (data?.message ? Session.reasonOf(data.message, data) : step.message) + (ok || isRefused ? "" : " Press Ctrl+Z to try again."), undefined, !ok)
            if (steps[0] !== step)
                return
            steps = steps.slice(1)
            if (steps.length)
                runStep()
        })
    }

    function drop(undoAction) {
        history = history.filter(entry => entry.action !== undoAction)
        if (undo === undoAction)
            hide()
    }

    function forget() {
        history = []
        hide()
    }

    function hide() {
        close()
        undo = undefined
    }

    Timer {
        id: timer
        interval: toast.isError ? 10000 : 6000
        onTriggered: toast.hide()
    }
    contentItem: Loader {
        id: row
        active: toast.visible || Session.hasStarted
        sourceComponent: RowLayout {
            spacing: Theme.gap
            HoverHandler {
                onHoveredChanged: hovered ? timer.stop() : timer.restart()
            }
            Icon {
                visible: toast.isError
                name: "triangle-alert"
                color: Theme.destructive
            }
            Label {
                Layout.fillWidth: true
                Layout.maximumWidth: Math.ceil(implicitWidth)
                wrapMode: Text.WordWrap
                maximumLineCount: 4
                text: toast.message
            }
            AppButton {
                visible: toast.undo !== undefined
                text: "Undo"
                variant: "quiet"
                hintKeys: "Ctrl Z"
                compact: true
                onClicked: toast.undoLast()
            }
            AppButton {
                glyph: "x"
                variant: "quiet"
                hint: "Close"
                focusPolicy: Qt.NoFocus
                compact: true
                onClicked: toast.hide()
            }
        }
    }
}

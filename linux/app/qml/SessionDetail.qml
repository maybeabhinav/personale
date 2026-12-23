import QtQuick
import QtQuick.Layouts

Card {
    id: root
    property var session
    property var review
    property bool writing: false
    signal closed()

    property string loadedKey
    property string loadedStart
    property string loadedDate
    property bool dirty: false
    property var stored: ({})

    onReviewChanged: {
        const isSameSession = review?.startTime === loadedStart && (review?.date ?? Session.date) === loadedDate
        if (dirty && !isSameSession) save()
        if (dirty && isSameSession) loadedKey = review.blockKey
        else load()
    }

    function editTitle() { titleField.forceActiveFocus(); titleField.cursorPosition = titleField.length }

    function load() {
        dirty = false
        loadedKey = review?.blockKey ?? ""
        loadedDate = review?.date ?? Session.date
        loadedStart = review?.startTime ?? ""
        stored = { title: review?.title ?? "", description: review?.description ?? "" }
        titleField.text = review?.title || review?.aiTitle || ""
        notes.text = review?.description || review?.aiDescription || ""
    }

    function path(action) { return "/api/reviews/" + loadedKey + action + Format.query({ date: loadedDate, dayStartHour: Settings.dayStartHour }) }

    function save() {
        if (!loadedKey || !dirty) return
        dirty = false
        const review = { title: titleField.text, description: notes.text }
        Session.saveReview(path(""), review, stored, () => dirty = true)
        stored = review
    }

    spacing: 16

    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        Rectangle { width: 10; height: 10; radius: 5; color: Theme.category(root.session?.name ?? "") }
        Label { Layout.fillWidth: true; text: root.session?.name ?? ""; font.pixelSize: 15; font.weight: Font.DemiBold }
        AppButton { text: "Set client"; hint: "Gives this whole session to one client"; onClicked: Session.assignRequested({ heading: root.session.name + ", " + root.session.startTime + " – " + root.session.endTime, app: "", detail: "", from: root.session.startedAt, to: root.session.endedAt, once: true }) }
        AppButton { glyph: "x"; quiet: true; hint: "Close  Esc"; onClicked: root.closed() }
    }
    Label {
        text: root.session ? root.session.startTime + " – " + root.session.endTime + "  ·  " + Format.duration(root.session.durationSeconds) : ""
        color: Theme.muted
        Layout.topMargin: -12
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 6
        Label { text: "Title"; color: Theme.soft }
        Field { id: titleField; leavesOnEscape: true; Layout.fillWidth: true; Accessible.name: "Title"; placeholderText: "What did you do?"; onTextEdited: root.dirty = true; onEditingFinished: root.save() }
        Label { Layout.topMargin: 6; text: "Notes"; color: Theme.soft }
        Field { id: notes; leavesOnEscape: true; Layout.fillWidth: true; Accessible.name: "Notes"; onTextEdited: root.dirty = true; onEditingFinished: root.save() }
        AppButton {
            Layout.topMargin: 6
            text: root.writing ? "Writing…" : "Write with AI"
            hint: "Sends app names and window titles to Anthropic"
            enabled: !root.writing && Api.online
            onClicked: {
                root.writing = true
                Api.send("POST", root.path("/generate"), undefined, () => root.writing = false)
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0
        SectionTitle { text: "Apps"; Layout.bottomMargin: 6 }
        Repeater {
            model: (root.session?.apps ?? []).slice(0, 8)
            ItemRow {
                required property var modelData
                item: ({ app: modelData.appName, bundleId: modelData.bundleId, category: modelData.category, seconds: modelData.totalSeconds })
                share: modelData.percent / 100
                onPicked: Session.menuRequested(item)
                onActivated: Session.menuRequested(item)
            }
        }
    }
    ColumnLayout {
        visible: (root.session?.topDomains ?? []).length > 0
        Layout.fillWidth: true
        spacing: 0
        SectionTitle { text: "Websites"; Layout.bottomMargin: 6 }
        Repeater {
            model: root.session?.topDomains ?? []
            RowLayout {
                id: site
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                Label { Layout.fillWidth: true; Layout.leftMargin: 8; text: site.modelData.domain }
                Label { Layout.rightMargin: 8; text: Format.duration(site.modelData.seconds); color: Theme.muted }
            }
        }
    }
}

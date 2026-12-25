import QtQuick
import QtQuick.Layouts

Card {
    id: root
    property var session
    property var review
    property var shares: null
    readonly property bool writing: Session.writingSession !== ""
    signal closed

    property string loadedKey
    property string loadedStart
    property string loadedDate
    property bool dirty: false
    property var stored: ({})

    onReviewChanged: {
        const isSameSession = review?.startTime === loadedStart && (review?.date ?? Session.date) === loadedDate
        if (dirty && !isSameSession)
            save()
        if (dirty && isSameSession)
            loadedKey = review.blockKey
        else
            load()
    }

    function editTitle() {
        titleField.forceActiveFocus()
        titleField.cursorPosition = titleField.length
    }

    function load() {
        dirty = false
        loadedKey = review?.blockKey ?? ""
        loadedDate = review?.date ?? Session.date
        loadedStart = review?.startTime ?? ""
        stored = {
            title: review?.title ?? "",
            description: review?.description ?? ""
        }
        titleField.text = review?.title || review?.aiTitle || ""
        notes.text = review?.description || review?.aiDescription || ""
    }

    function path(action) {
        return "/api/reviews/" + loadedKey + action + Format.query({
            date: loadedDate,
            dayStartHour: Settings.dayStartHour
        })
    }

    function save() {
        if (!loadedKey || !dirty)
            return
        dirty = false
        const review = {
            title: titleField.text,
            description: notes.text
        }
        const [key, before] = [loadedKey, stored]
        const put = value => ["PUT", path(""), value]
        Session.write(put(review), "Session saved", put(before), (ok, message, answer) => {
            if (ok || loadedKey !== key)
                return
            stored = before
            if (answer?.status === 409)
                load()
            else
                dirty = true
        })
        stored = review
    }

    spacing: Theme.pad

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.gap
        Swatch {
            visible: !root.shares
            tint: Theme.category(root.session?.name ?? "")
        }
        Label {
            Layout.fillWidth: true
            text: root.session ? Session.headingOf(root.session, [root.review].filter(review => review)) || root.session.name : ""
            font.pixelSize: Theme.heading
            font.weight: Theme.strong
        }
        AppButton {
            text: "Assign"
            hint: "Assigns this whole session to one client"
            onClicked: Session.assignRequested({
                heading: root.session.name + ", " + root.session.startTime + " – " + root.session.endTime,
                from: root.session.startedAt,
                to: root.session.endedAt,
                once: true
            })
        }
        AppButton {
            glyph: "x"
            variant: "quiet"
            hint: "Close"
            hintKeys: "Esc"
            onClicked: root.closed()
        }
    }
    Label {
        text: root.session ? root.session.startTime + " – " + root.session.endTime + "  ·  " + Format.duration(root.session.durationSeconds) : ""
        color: Theme.muted
        Layout.topMargin: -Theme.gap
    }
    Legend {
        entries: root.shares ?? []
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: Theme.gap
        FormField {
            label: "Title"
            Field {
                id: titleField
                enabled: root.loadedKey !== ""
                leavesOnEscape: true
                Layout.fillWidth: true
                Accessible.name: "Title"
                placeholderText: root.session ? Session.headingOf(root.session, []) || "What did you do?" : ""
                onTextEdited: root.dirty = true
                onEditingFinished: root.save()
            }
        }
        FormField {
            label: "Notes"
            NotesField {
                id: notes
                enabled: root.loadedKey !== ""
                Layout.fillWidth: true
                Accessible.name: "Notes"
                onEdited: root.dirty = true
                onEditingFinished: root.save()
            }
        }
        AppButton {
            busy: root.writing
            text: root.writing ? "Writing…" : "Write with AI"
            hint: "Sends app names and window titles to Anthropic"
            enabled: !root.writing && Api.online && root.loadedKey !== ""
            onClicked: Session.writeSession(root.loadedKey, root.path("/generate"))
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0
        SectionTitle {
            text: "Apps"
            Layout.bottomMargin: Theme.snug
        }
        Repeater {
            model: (root.session?.apps ?? []).slice(0, 8)
            ItemRow {
                required property var modelData
                item: ({
                        app: modelData.appName,
                        bundleId: modelData.bundleId,
                        category: modelData.category,
                        seconds: modelData.totalSeconds
                    })
                share: modelData.percent / 100
                tint: root.shares ? Theme.muted : Theme.category(modelData.category)
                onPicked: Session.menuRequested(item)
                onActivated: Session.menuRequested(item)
            }
        }
    }
    ColumnLayout {
        visible: (root.session?.topDomains ?? []).length > 0
        Layout.fillWidth: true
        spacing: 0
        SectionTitle {
            text: "Websites"
            Layout.bottomMargin: Theme.snug
        }
        Repeater {
            model: root.session?.topDomains ?? []
            ItemRow {
                required property var modelData
                item: ({
                        app: modelData.domain,
                        domain: modelData.domain,
                        category: modelData.category,
                        seconds: modelData.seconds
                    })
                tint: root.shares ? Theme.muted : Theme.category(modelData.category)
                onPicked: Session.menuRequested(item)
                onActivated: Session.menuRequested(item)
            }
        }
    }
}

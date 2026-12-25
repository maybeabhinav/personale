#include "app_test.h"

/** The state of the recording, and what the app proposes for time that is unassigned. */
class TrackingTests : public AppTest {
    Q_OBJECT

    const QJsonObject m_acme{{"client", "Acme"}, {"project", "Site"}, {"why", "repo acme-shop"}, {"days", 6}, {"seconds", 15400}};
    const QJsonObject m_globex{{"client", "Globex"}, {"project", QJsonValue()}, {"why", "website globex.com"}, {"days", 1}, {"seconds", 1800}};

    static QJsonObject row(const char *from, const char *to, const char *folder, const QJsonObject &suggestion, int seconds) {
        QJsonObject row{{"time", QString(from) + ":00"}, {"from", QString("2026-01-05T%1:00Z").arg(from)}, {"to", QString("2026-01-05T%1:00Z").arg(to)}, {"assigned", false}, {"away", false},
            {"app", "kitty"}, {"bundleId", "kitty"}, {"domain", QJsonValue()}, {"detail", "zsh"}, {"category", "Code"}, {"client", QJsonValue()}, {"folder", folder}, {"seconds", seconds}};
        if (!suggestion.isEmpty())
            row["suggestion"] = suggestion;
        return row;
    }

    /** Two folders with one window title. */
    void addFolders() {
        m_server.addedTime = {row("10:00", "10:20", "acme-shop", m_acme, 1200), row("10:20", "10:30", "globex-api", m_globex, 600), row("11:00", "11:20", "acme-shop", m_acme, 1200)};
        for (const QJsonObject &item : {row("", "", "acme-shop", m_acme, 2400), row("", "", "globex-api", m_globex, 600)}) {
            QJsonObject open = item;
            for (const char *key : {"time", "from", "to", "assigned", "away", "client"})
                open.remove(QLatin1String(key));
            m_server.newItem += QJsonDocument(open).toJson(QJsonDocument::Compact) + ",";
        }
        evaluate("Api.changed()");
    }

    void open(const char *page) {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page));
        QTRY_VERIFY(evaluate("!!view && !view.isBlank").toBool());
        settle();
    }

    QStringList barTexts() {
        return evaluate("(() => { const found = []; const walk = item => { if (!item.visible) return; if (typeof item.text === 'string' && item.text && !item.truncated && item.width > 0) found.push(item.text); for (const child of item.children) walk(child) }; walk(trackingBar); return found })()").toStringList();
    }

private slots:
    void theTrackingBarSaysWhatIsRecordedForWhomAndWhy_data() {
        QTest::addColumn<QJsonObject>("current");
        QTest::addColumn<QJsonObject>("work");
        QTest::addColumn<QString>("client");
        QTest::addColumn<QString>("why");
        const auto kind = [](const char *name) { return QJsonObject{{"kind", name}}; };
        const QJsonObject open{{"client", QJsonValue()}, {"ruleId", QJsonValue()}, {"keyword", QJsonValue()}};
        const auto with = [&](const QJsonValue &reason) { QJsonObject current = open; current["reason"] = reason; return current; };
        const QJsonObject acme{{"client", "Acme"}, {"project", QJsonValue()}, {"startedAt", "2026-01-05T08:00:00Z"}};
        QTest::newRow("rule") << QJsonObject() << QJsonObject() << "Globex" << QString::fromUtf8("rule “globex”");
        QTest::newRow("rule while work runs for another") << QJsonObject() << acme << "Globex" << QString::fromUtf8("rule “globex”");
        QTest::newRow("by hand") << QJsonObject{{"reason", kind("block")}} << QJsonObject() << "Globex" << "assigned by hand";
        QTest::newRow("thread") << QJsonObject{{"reason", QJsonObject{{"kind", "thread"}, {"keyword", "globex"}, {"ruleId", 1}}}} << QJsonObject() << "Globex" << "same thread";
        QTest::newRow("project") << QJsonObject{{"reason", QJsonObject{{"kind", "project"}, {"keyword", "website"}, {"ruleId", 5}}}} << QJsonObject() << "Globex" << QString::fromUtf8("project “website”");
        QJsonObject conflict = with(QJsonValue());
        conflict["choices"] = QJsonArray{QJsonObject{{"client", "Acme"}, {"keyword", "acme"}}, QJsonObject{{"client", "Globex"}, {"keyword", "globex"}}};
        QTest::newRow("two rules") << conflict << QJsonObject() << "Unassigned" << "Two rules match";
        QTest::newRow("work") << with(kind("work")) << acme << "Acme" << "working for Acme";
        QTest::newRow("focus") << with(kind("focus")) << QJsonObject() << "Globex" << "focus session";
        QTest::newRow("nobody") << with(QJsonValue()) << QJsonObject() << "Unassigned" << "";
    }

    void theTrackingBarSaysWhatIsRecordedForWhomAndWhy() {
        QFETCH(QJsonObject, current);
        QFETCH(QJsonObject, work);
        QFETCH(QString, client);
        QFETCH(QString, why);
        m_server.current = current;
        m_server.work = work;
        if (why == "focus session")
            m_server.focusStartedAt = QDateTime::currentDateTimeUtc();
        open("today");
        serverChanged();
        QTRY_COMPARE(evaluate("Tracking.why").toString(), why);
        QTRY_COMPARE(evaluate("Tracking.clientName").toString(), client);
        const QStringList shown = barTexts();
        QCOMPARE(shown.mid(0, 2), (QStringList{QString::fromUtf8("Tracking · ") + client, QString::fromUtf8("Foot  ·  ") + (why.isEmpty() ? "No matching rule" : why)}));
        QCOMPARE(shown.filter(QRegularExpression("^Acme since")).size(), work.isEmpty() ? 0 : 1);
        m_server.current = {};
        m_server.work = {};
        m_server.focusStartedAt = {};
        serverChanged();
        QTRY_VERIFY(evaluate("!Work.isRunning && !FocusTimer.active && Tracking.client === 'Globex'").toBool());
    }

    void theWindowThatIsRecordedCanBeCorrected() {
        m_server.current = {{"app", "firefox"}, {"bundleId", "firefox"}, {"detail", QString::fromUtf8("Q3 plan - Studio Northwind - 3 new items — Firefox")}};
        serverChanged();
        QTRY_COMPARE(evaluate("Tracking.current.app").toString(), "firefox");
        press(Qt::Key_K, Qt::ControlModifier);
        choose("change what is tracked");
        QTRY_VERIFY(evaluate("assignDialog.get().opened && assignDialog.get().once").toBool());
        QCOMPARE(evaluate("assignDialog.get().item.from").toString(), "2026-01-05T07:50:00Z");
        QVERIFY(!m_server.reads.filter("/api/clients/log?date=" + evaluate("Session.today").toString()).isEmpty());
        QCOMPARE(evaluate("assignDialog.get().ruleNow.keyword").toString(), "globex");
        evaluate("assignDialog.get().edit(assignDialog.get().ruleNow)");
        QTRY_VERIFY(evaluate("assignDialog.get().editing?.id === 1 && Object.keys(assignDialog.get().preview).length === 1").toBool());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        QVERIFY(m_server.writes.isEmpty());
    }

    void aSilentTrackerIsShownUntilItReportsAgain() {
        setTracker("active");
        QTRY_VERIFY(evaluate("Desktop.trackerRunning").toBool());
        m_server.silentSeconds = 840;
        serverChanged();
        QTRY_VERIFY(evaluate("Tracking.isQuiet").toBool());
        evaluate("Api.refreshLive()");
        settle();
        QCOMPARE(evaluate("Tracking.kind").toString(), "recording");
        evaluate("Tracking.patience = 0; Api.refreshLive()");
        m_server.silentSeconds = 841;
        evaluate("Api.refreshLive()");
        settle();
        evaluate("Api.refreshLive()");
        QTRY_COMPARE(evaluate("trackingBar.notice?.text").toString(), "The tracker has sent nothing for 14m. New time may be missing.");
        QCOMPARE(barTexts().first(), "Tracker silent");
        QFile::remove(m_config.filePath("commands"));
        evaluate("Tracking.repair()");
        QTRY_COMPARE(takeCommands(), QStringList("systemctl --user restart personale-tracker.service"));

        m_server.current = {{"bundleId", "t3code-remote"}};
        evaluate("Api.refreshLive()");
        QTRY_COMPARE(evaluate("Tracking.kind").toString(), "recording");
        m_server.current = {};
        evaluate("Api.refreshLive()");
        QTRY_COMPARE(evaluate("Tracking.kind").toString(), "silent");
        m_server.silentSeconds = 3;
        evaluate("Api.refreshLive()");
        QTRY_VERIFY(evaluate("trackingBar.notice === null && Tracking.kind === 'recording'").toBool());
        evaluate("Tracking.patience = 15000");
        QTRY_VERIFY(!evaluate("Desktop.busy").toBool());
    }

    void eachStateOfTheTrackerHasItsWords() {
        const auto state = [this] { return evaluate("[Tracking.name, trackingBar.notice?.text ?? '', Tracking.remedy].join(' | ')").toString(); };
        setTracker("inactive");
        QTRY_COMPARE(state(), "Paused | Tracking is paused. New time is not recorded. | Resume");
        const auto pauseUntil = [this](const QDateTime &end) {
            setTracker("inactive", "LoadState=loaded\nActiveState=active\nTimersCalendar={ OnCalendar=" + end.toUTC().toString("yyyy-MM-dd HH:mm:ss").toUtf8() + " UTC ; next_elapse=n/a }");
        };
        const QDateTime now = QDateTime::currentDateTime();
        pauseUntil(now.addSecs(4500));
        QTRY_COMPARE(state(), "Paused until " + now.addSecs(4500).toString("HH:mm") + " |  | Resume");
        settle();
        QCOMPARE(barTexts().mid(0, 3), (QStringList{"Paused until " + now.addSecs(4500).toString("HH:mm"), "New time is not recorded", "Resume"}));
        pauseUntil(now.addSecs(-600));
        QTRY_COMPARE(state(), "Tracker stopped | The tracker stopped. New time is not recorded. | Start tracker");
        setTracker("failed");
        QTRY_COMPARE(state(), "Tracker stopped | The tracker stopped. New time is not recorded. | Start tracker");
        setTracker("active");
        QTRY_COMPARE(state(), "Tracking |  | ");
        m_server.current = {{"app", QJsonValue()}, {"client", QJsonValue()}, {"reason", QJsonValue()}};
        serverChanged();
        QTRY_COMPARE(state(), "Away |  | ");
        m_server.current = {};
        evaluate("Settings.serverUrl = 'http://127.0.0.1:1'");
        QTRY_COMPARE(state().replace(QRegularExpression("Showing[^.]+\\. "), ""), "Server not reachable | Cannot reach http://127.0.0.1:1. New time is kept until it returns. | Try again");
        evaluate("Settings.serverUrl = ''");
        QTRY_COMPARE(state(), "Tracking |  | ");
    }

    void aTrackerThatNeverReportedIsNotAway() {
        setTracker("active");
        m_server.current = {{"app", QJsonValue()}, {"client", QJsonValue()}, {"reason", QJsonValue()}};
        m_server.silentSeconds = QJsonValue();
        serverChanged();
        QTRY_COMPARE(evaluate("Tracking.name").toString(), "Nothing received yet");
        evaluate("Tracking.patience = 0; Session.tick()");
        QTRY_COMPARE(evaluate("trackingBar.notice?.text").toString(), "The tracker has sent nothing yet. New time may be missing.");
        evaluate("Tracking.patience = 15000");
        m_server.silentSeconds = 3;
        m_server.current = {};
        serverChanged();
        QTRY_COMPARE(evaluate("Tracking.kind").toString(), "recording");
    }

    void aSleepStartsTheWaitForAReportAgain() {
        setTracker("active");
        m_server.silentSeconds = 840;
        serverChanged();
        QTRY_VERIFY(evaluate("Tracking.isQuiet").toBool());
        evaluate("Tracking.quietSince = Date.now() - 7200000; Tracking.heardAt = Date.now() - 7200000; Session.tick()");
        QCOMPARE(evaluate("Tracking.kind").toString(), "recording");
        evaluate("Tracking.quietSince = Date.now() - 60000; Tracking.listen()");
        QCOMPARE(evaluate("Tracking.kind").toString(), "silent");
        m_server.silentSeconds = 3;
        serverChanged();
        QTRY_COMPARE(evaluate("Tracking.kind").toString(), "recording");
    }

    /** The file is private to the owner, so no text of it is ever shown. */
    void refusedEventsAreCountedUntilTheOwnerDismissesThem() {
        const QString folder = m_config.filePath(".local/state/personale");
        QVERIFY(QDir().mkpath(folder));
        QFile file(folder + "/unsent.jsonl.refused");
        const auto refuse = [&](int events, int minute) {
            QVERIFY(file.open(QIODevice::WriteOnly | QIODevice::Append) && file.write(QByteArray("[\"/api/events\",\"secret\"]\n").repeated(events)) > 0);
            file.flush();
            QVERIFY(file.setFileTime(QDateTime(QDate(2026, 1, 5), QTime(9, minute)), QFileDevice::FileModificationTime));
            file.close();
            evaluate("Desktop.countRefused()");
        };
        const auto notice = [this] { return evaluate("trackingBar.notice?.text ?? ''").toString(); };
        QCOMPARE(notice(), "");
        refuse(1, 0);
        QCOMPARE(notice(), "1 event could not be stored yet, so some time can be missing.");
        refuse(2, 1);
        QCOMPARE(notice(), "3 events could not be stored yet, so some time can be missing.");
        click("Dismiss", "trackingBar");
        QCOMPARE(notice(), "");
        QCOMPARE(QJsonDocument::fromJson(savedSettings())["refusedSeen"]["count"].toInt(), 3);
        evaluate("Desktop.countRefused(); Settings.reload()");
        QCOMPARE(notice(), "");
        refuse(1, 2);
        QVERIFY(notice().startsWith("4 events"));

        QFile retry(folder + "/unsent.jsonl.retry");
        QFile other(folder + "/unsent.jsonl");
        QVERIFY(other.open(QIODevice::WriteOnly) && other.write("waiting\n") > 0);
        other.close();
        QVERIFY(file.open(QIODevice::ReadOnly));
        const QByteArray before = file.readAll();
        file.close();
        click("Try again", "trackingBar");
        QCOMPARE(QDir(folder).entryList(QDir::Files), (QStringList{"unsent.jsonl", "unsent.jsonl.refused", "unsent.jsonl.retry"}));
        QCOMPARE(retry.size(), 0);
        QVERIFY(file.open(QIODevice::ReadOnly) && file.readAll() == before);
        file.close();
        QCOMPARE(other.size(), 8);
        QCOMPARE(notice(), "The tracker tries again to store 4 events.");
        QVERIFY(retry.remove() && file.remove());
        evaluate("Desktop.countRefused()");
        QCOMPARE(notice(), "");
        refuse(1, 3);
        QCOMPARE(notice(), "1 event could not be stored yet, so some time can be missing.");
        QVERIFY(other.remove() && file.remove());
        evaluate("Desktop.countRefused()");
        QCOMPARE(notice(), "");
    }

    void anOldExtensionIsNamedUntilItIsReloaded() {
        const QString text = "Reload the extension in Brave or Chrome";
        const auto isInBar = [&] { return evaluate("(() => { const has = item => item.visible && (item.text === '" + text + "' || [...item.children].some(has)); return has(trackingBar) })()").toBool(); };
        const auto browser = [](bool isOld) { return QJsonArray{QJsonObject{{"browser", "chrome"}, {"lastAt", "2026-01-05T09:00:00Z"}, {"old", isOld}}}; };
        m_server.browsers = browser(true);
        QVERIFY(!isInBar());
        serverChanged();
        QVERIFY(isInBar() && evaluate("trackingBar.notice === null").toBool());
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "settings"));
        evaluate("view.section = 'System'");
        settle();
        QCOMPARE(shownTexts().filter(text).size(), 1);
        evaluate("Session.show('today')");
        m_server.browsers = browser(false);
        evaluate("Api.refreshLive()");
        settle();
        QVERIFY(!isInBar());
        m_server.reads.clear();
        evaluate("Api.refreshLive()");
        settle();
        QVERIFY(!m_server.reads.contains("/api/events/browsers"));
    }

    void personaleItselfIsNotClientWork() {
        const QJsonObject reason{{"kind", "personale"}};
        m_server.current = {{"app", "Personale"}, {"bundleId", "personale"}, {"client", "Internal"}, {"reason", reason}};
        QJsonObject own = row("10:00", "10:20", "", {}, 1200);
        own["app"] = "Personale";
        own["bundleId"] = "personale";
        own["client"] = "Internal";
        own["reason"] = reason;
        m_server.addedTime = {own};
        m_server.isEmpty = true;
        serverChanged();
        QTRY_COMPARE(barTexts().mid(0, 2), (QStringList{QString::fromUtf8("Tracking · Not client work"), QString::fromUtf8("Personale  ·  Personale itself")}));
        m_server.isEmpty = false;
        openLog();
        evaluate("Api.changed()");
        QTRY_VERIFY(!shownTexts().filter(QString::fromUtf8("Not client work  ·  Personale itself")).isEmpty());
    }

    void theWindowBeforePersonaleStaysTheSubject() {
        m_server.addedTime = {row("10:00", "10:20", "acme-shop", m_acme, 1200)};
        m_server.current = {{"app", "Personale"}, {"bundleId", "personale"}, {"client", QJsonValue()}, {"reason", QJsonValue()}};
        serverChanged();
        QTRY_COMPARE(evaluate("Tracking.shownName").toString(), QString::fromUtf8("Before: Kitty · acme-shop"));
        evaluate("Tracking.change()");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        QCOMPARE(evaluate("assignDialog.get().item.from").toString(), "2026-01-05T10:00:00Z");
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        m_server.addedTime = {};
        m_server.current = {};
        serverChanged();
        QTRY_COMPARE(evaluate("Tracking.shownName").toString(), "Foot");
    }

    void theReasonOfTheWindowBeforePersonaleIsShown() {
        QJsonObject before = row("10:00", "10:20", "acme-shop", {}, 1200);
        before["client"] = "Acme";
        before["reason"] = QJsonObject{{"kind", "project"}, {"keyword", "acme-shop"}, {"ruleId", 5}};
        m_server.addedTime = {before};
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "focus"));
        settle();
        m_server.heldPath = evaluate("Tracking.logPath()").toString();
        m_server.current = {{"app", "Personale"}, {"bundleId", "personale"}, {"client", QJsonValue()}, {"reason", QJsonValue()}};
        evaluate("Api.changed()");
        QTRY_VERIFY(evaluate("Tracking.isSelf").toBool());
        settle();
        QCOMPARE(barTexts().first(), "Tracking");
        QVERIFY(barTexts().filter("Unassigned").isEmpty());
        m_server.release();
        m_server.heldPath.clear();
        QTRY_COMPARE(barTexts().mid(0, 2), (QStringList{QString::fromUtf8("Tracking · Acme"), QString::fromUtf8("Before: Kitty · acme-shop  ·  project “acme-shop”")}));
        before["client"] = QJsonValue();
        before.remove("reason");
        m_server.addedTime = {before};
        evaluate("Api.changed()");
        QTRY_VERIFY(barTexts().filter("No matching rule").size() == 1 && barTexts().first().endsWith("Unassigned"));
        m_server.work = {{"client", "Globex"}, {"project", QJsonValue()}, {"startedAt", "2026-01-05T10:10:00Z"}};
        evaluate("Api.changed()");
        QTRY_VERIFY(barTexts().first().endsWith("Globex") && !barTexts().filter("working for Globex").isEmpty());
    }

    void aFocusSessionIsTheReasonWhilePersonaleIsInFront() {
        m_server.addedTime = {row("10:00", "10:20", "acme-shop", {}, 1200)};
        m_server.current = {{"app", "Personale"}, {"bundleId", "personale"}, {"client", QJsonValue()}, {"reason", QJsonValue()}};
        m_server.focusStartedAt = QDateTime(QDate(2026, 1, 5), QTime(10, 5), QTimeZone::UTC);
        m_server.focusEndedAt = m_server.focusStartedAt.addSecs(1500);
        m_server.work = {{"client", "Acme"}, {"project", QJsonValue()}, {"startedAt", "2026-01-05T10:01:00Z"}};
        serverChanged();
        QTRY_COMPARE(evaluate("[Tracking.clientName, Tracking.why].join()").toString(), "Globex,focus session");
    }

    void theTrackerCanBePausedWhileTheServerIsDown() {
        setTracker("active");
        QTRY_VERIFY(evaluate("Desktop.trackerRunning").toBool());
        const auto buttons = [this] { return evaluate("(() => { const found = []; const walk = item => { if (!item.visible) return; if (item.click && item.text) found.push(item.text); for (const child of item.children) walk(child) }; walk(trackingBar); return found })()").toStringList(); };
        QVERIFY(buttons().contains("Pause"));
        evaluate("Settings.serverUrl = 'http://127.0.0.1:9'");
        QTRY_COMPARE(evaluate("Tracking.kind").toString(), "unreachable");
        QCOMPARE(buttons(), (QStringList{"Try again", "Pause"}));
        evaluate("openPalette()");
        QVERIFY(menuLabels().contains("Pause tracking"));
        closeMenu();
        evaluate("Settings.serverUrl = ''");
        QTRY_VERIFY(evaluate("Api.online").toBool());
    }

    void aSuggestionIsTakenForTheDayOnly() {
        open("today");
        addFolders();
        QTRY_COMPARE(evaluate("list.rows.length").toInt(), 4);
        settle();
        QVERIFY(shownTexts().contains(QString::fromUtf8("zsh · acme-shop")));
        QVERIFY(shownTexts().contains(QString::fromUtf8("zsh · globex-api")));
        QVERIFY(shownTexts().contains(QString::fromUtf8("Kitty  ·  Acme · Site, as on 6 days: repo acme-shop")));
        evaluate("list.select(list.rows.findIndex(row => row.folder === 'acme-shop')); view.reveal(list.currentRow)");
        settle();
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/blocks");
        const QJsonArray blocks = QJsonDocument::fromJson(m_server.writes[0].body).array();
        QCOMPARE(blocks.size(), 2);
        QCOMPARE(blocks[0]["client"].toString() + "/" + blocks[0]["project"].toString(), "Acme/Site");
        QCOMPARE(blocks[0]["from"].toString() + blocks[1]["to"].toString(), "2026-01-05T10:00:00Z2026-01-05T11:20:00Z");
        QVERIFY(!evaluate("assignDialog.visible").toBool());
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        verifyCleared(2);
        press(Qt::Key_A);
        QTRY_COMPARE(evaluate("view.bar.rule ? view.bar.rule.keyword + ' ' + Rules.figures(view.bar.rule) : ''").toString(), "acme-shop 50m on 31 days");
        QCOMPARE(m_server.writes.size(), 2);
        press(Qt::Key_Escape);
        QVERIFY(!evaluate("view.bar.always").toBool());
    }

    void allSuggestionsOfADayAreOneStepWithOneUndo() {
        addFolders();
        openReview();
        QTRY_COMPARE(evaluate("view.suggestions.length").toInt(), 2);
        openReview();
        settle();
        QVERIFY(shownTexts().contains(QString::fromUtf8("Accept 2 suggestions  ·  50m")));
        QVERIFY(shownTexts().contains(QString::fromUtf8("Acme · Site")));
        m_window->resize(800, 430);
        settle();
        press(Qt::Key_Return, Qt::ShiftModifier);
        settle();
        QVERIFY(m_server.writes.isEmpty() && evaluate("view.contentY > 0").toBool());
        m_window->resize(1280, 860);
        settle();
        press(Qt::Key_Return, Qt::ShiftModifier);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QStringList given;
        for (const QJsonValue &block : QJsonDocument::fromJson(m_server.writes[0].body).array())
            given << block["client"].toString() + block["project"].toString() + block["from"].toString().mid(11, 5);
        QCOMPARE(given, (QStringList{"AcmeSite10:00", "AcmeSite11:00", "Globex10:20"}));
        QTRY_COMPARE(evaluate("toast.message").toString(), QString::fromUtf8("50m in 2 items today counts for Acme · Site, Globex"));
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        verifyCleared(3);
        press(Qt::Key_S);
        QCOMPARE(evaluate("view.suggestions.length").toInt(), 1);
        press(Qt::Key_Return, Qt::ShiftModifier);
        settle();
        QCOMPARE(m_server.writes.size(), 2);
    }

    void aFolderBecomesARuleAfterItsFiguresAreShown() {
        addFolders();
        openReview();
        QTRY_COMPARE(evaluate("view.suggestions.length").toInt(), 2);
        openReview();
        QCOMPARE(evaluate("item.folder").toString(), "acme-shop");
        QTRY_COMPARE(evaluate("view.bar.rule?.keyword ?? ''").toString(), "acme-shop");
        press(Qt::Key_A);
        settle();
        QVERIFY(shownTexts().contains(QString::fromUtf8("Always, everything in “acme-shop”")) && shownTexts().contains("50m on 31 days"));
        QVERIFY(m_server.writes.isEmpty());
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/rules?dayStartHour=4");
        const QJsonValue rule = QJsonDocument::fromJson(m_server.writes[0].body)[0];
        QCOMPARE(rule["client"].toString() + "/" + rule["project"].toString() + "/" + rule["keyword"].toString(), "Acme/Site/acme-shop");
    }

    void aFolderNameIsNotRepeatedAndABareOneIsNoWord() {
        QCOMPARE(evaluate("Session.nameOf({ app: 'kitty', detail: '~/code/acme-shop', folder: 'acme-shop' })").toString(), "~/code/acme-shop");
        QCOMPARE(evaluate("Session.nameOf({ app: 'kitty', detail: '', folder: 'acme-shop' })").toString(), "acme-shop");
        QCOMPARE(evaluate("Rules.keywords({ app: 'kitty', detail: 'zsh', folder: '~' }).join()").toString(), "zsh");
    }

    void activityKeepsTwoFoldersApartAndShowsTheSuggestion() {
        openLog();
        addFolders();
        QTRY_COMPARE(evaluate("view.log.filter(row => row.app === 'kitty').map(row => row.folder).join()").toString(), "acme-shop,globex-api,acme-shop");
        settle();
        QVERIFY(!shownTexts().filter(QString::fromUtf8("Kitty  ·  Acme · Site?")).isEmpty());
        selectInLog("row.folder === 'acme-shop'");
        QCOMPARE(evaluate("view.occurrencesOf(item).length").toInt(), 2);
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonArray blocks = QJsonDocument::fromJson(m_server.writes[0].body).array();
        QCOMPARE(blocks.size(), 1);
        QCOMPARE(blocks[0]["client"].toString() + blocks[0]["from"].toString(), "Acme2026-01-05T11:00:00Z");
    }

    void aRefusedUndoOfAnEntrySaysWhyAndLeavesTheOthers() {
        evaluate("toast.history = []; Session.toast('First', done => done(true)); Entries.saveEntry(undefined, { title: 'call' })");
        QTRY_COMPARE(evaluate("toast.history.length").toInt(), 2);
        m_server.refusedPath = "/api/clients/entries/undo";
        m_server.refusal = "The time is taken now";
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(evaluate("toast.message").toString(), "Not undone. The time is taken now");
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(evaluate("toast.message").toString(), "Undone: First");
    }
};

std::unique_ptr<QObject> trackingTests() { return std::make_unique<TrackingTests>(); }

#include "tracking_tests.moc"

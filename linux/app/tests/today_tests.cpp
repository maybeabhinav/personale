#include "app_test.h"

class TodayTests : public AppTest {
    Q_OBJECT

private slots:
    void aNumberKeyAssignsTheSelectedRowAndCtrlZTakesItBack() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 0 && Session.quickClients.length > 0").toBool());
        settle();
        press(Qt::Key_1);
        QVERIFY(m_server.writes.isEmpty() && evaluate("item === null").toBool());
        press(Qt::Key_J);
        press(Qt::Key_1);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/blocks");
        const QJsonArray blocks = QJsonDocument::fromJson(m_server.writes[0].body).array();
        QCOMPARE(blocks.size(), 2);
        QCOMPARE(blocks[0]["client"].toString(), "Globex");
        QCOMPARE(blocks[0]["from"].toString(), "2026-01-05T07:00:00Z");
        QCOMPARE(blocks[0]["to"].toString(), "2026-01-05T07:40:00Z");
        QCOMPARE(blocks[1]["from"].toString(), "2026-01-05T07:50:00Z");
        QCOMPARE(blocks[1]["to"].toString(), "2026-01-05T08:00:00Z");
        QTRY_COMPARE(evaluate("toast.message").toString(), QString::fromUtf8("50m of “Q3 plan - Studio Northwind - 3 new items” today counts for Globex"));
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        const QJsonArray undone = QJsonDocument::fromJson(m_server.writes[1].body).array();
        QCOMPARE(undone[0]["from"].toString(), "2026-01-05T07:00:00Z");
        QVERIFY(undone[0]["client"].isUndefined());
    }

    void aRunningFocusSessionShowsItsTimeAndEnds() {
        m_server.focusStartedAt = QDateTime::currentDateTimeUtc();
        serverChanged();
        QTRY_VERIFY(evaluate("FocusTimer.active").toBool());
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "focus"));
        QTRY_VERIFY(evaluate("FocusTimer.remaining").toReal() < 1500);
        QVERIFY(evaluate("FocusTimer.remaining").toReal() > 1490);
        press(Qt::Key_Return, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/pomodoro/7/end?discard=false");
        m_server.focusStartedAt = {};
        serverChanged();
        QTRY_VERIFY(!evaluate("FocusTimer.active").toBool());
    }

    void aSessionOfYesterdayIsShownAndEndsOnTheServerWithOneResult() {
        const QDateTime start = QDateTime::currentDateTimeUtc().addDays(-1);
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "focus"));
        m_server.focusStartedAt = start;
        m_server.focusId = 8;
        m_server.given = FakeServer::ranges(250);
        serverChanged();
        QTRY_VERIFY(evaluate("FocusTimer.active").toBool());
        QTRY_VERIFY(shownTexts().contains("End focus"));
        const int history = evaluate("toast.history.length").toInt();
        m_server.focusSessions = {m_server.focusSession("completed")};
        m_server.focusStartedAt = {};
        m_server.reads.clear();
        settle();
        evaluate("Api.refreshLive()");
        QTRY_COMPARE(evaluate("toast.message").toString(), "41m of the focus session counts for Globex");
        QVERIFY(!evaluate("FocusTimer.active").toBool());
        QVERIFY(m_server.reads.contains("/api/pomodoro?dayStartHour=4&date=" + evaluate(QString("Session.dayOf('%1')").arg(start.toString(Qt::ISODate))).toString()));
        QVERIFY(m_server.writes.isEmpty());
        evaluate("FocusTimer.showMissed(Session.today); Api.refreshLive()");
        settle();
        QCOMPARE(evaluate("toast.history.length").toInt(), history + 1);
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/pomodoro/8/end?discard=true");
        press(Qt::Key_Return, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(m_server.writes[1].path, "/api/pomodoro/start");
    }

    void aSessionThatEndedWithoutTheAppIsOfferedOnce() {
        m_server.focusStartedAt = QDateTime::currentDateTimeUtc();
        m_server.given = FakeServer::ranges(6);
        m_server.focusId = 9;
        const QJsonObject missed = m_server.focusSession("completed");
        m_server.focusStartedAt = {};
        m_server.focusSessions = {missed};
        const int history = evaluate("toast.history.length").toInt();
        evaluate("FocusTimer.isWatched = false; FocusTimer.showMissed(Session.today)");
        settle();
        QCOMPARE(evaluate("toast.history.length").toInt(), history);
        evaluate("FocusTimer.isWatched = true; FocusTimer.showMissed(Session.today)");
        QTRY_COMPARE(evaluate("toast.history.length").toInt(), history + 1);
        evaluate("FocusTimer.showMissed(Session.today)");
        settle();
        QCOMPARE(evaluate("toast.history.length").toInt(), history + 1);
        QVERIFY(m_server.writes.isEmpty());

        const auto day = [this](int days) { return evaluate(QString("Format.addDays(Session.today, %1)").arg(days)).toString(); };
        m_server.reads.clear();
        evaluate(QString("FocusTimer.isWatched = false; Settings.focusCheckedOn = '%1'; FocusTimer.isWatched = true").arg(day(-3)));
        QTRY_COMPARE(evaluate("Settings.focusCheckedOn").toString(), day(0));
        QCOMPARE(m_server.reads.filter("/api/pomodoro?").size(), 1);
        QVERIFY(m_server.reads.filter("/api/pomodoro?")[0].contains("from=" + day(-4) + "&date=" + day(0)));
    }

    void workForAClientStartsStopsAndIsUndone() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("Session.choices.length > 2 && !view.isBlank").toBool());
        m_server.given = FakeServer::ranges(18);
        press(Qt::Key_Return, Qt::ControlModifier | Qt::ShiftModifier);
        choose("globex shop");
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].method + m_server.writes[0].path, "POST/api/clients/work");
        QCOMPARE(bodyOf(m_server.writes[0]), (QJsonObject{{"client", "Globex"}, {"project", "Shop"}, {"dayStartHour", 4}}));
        QTRY_VERIFY(!shownTexts().filter(QRegularExpression(QString::fromUtf8("^Working for Globex · Shop since \\d\\d:\\d\\d: unassigned time goes to it when you stop$"))).isEmpty());
        press(Qt::Key_Return, Qt::ControlModifier | Qt::ShiftModifier);
        QTRY_COMPARE(evaluate("toast.message").toString(), QString::fromUtf8("3m counts for Globex · Shop"));
        QCOMPARE(m_server.writes.last().method, "DELETE");
        QTRY_VERIFY(!evaluate("!!Work.running").toBool());
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 3);
        QCOMPARE(m_server.writes.last().path, "/api/clients/work/1/undo");
        QTRY_VERIFY(!evaluate("toast.undoing").toBool());
    }

    void workThatEndedWithoutTheAppIsOfferedOnce() {
        const int history = evaluate("toast.history.length").toInt();
        m_server.work = {{"client", "Globex"}, {"project", QJsonValue()}, {"startedAt", "2026-01-05T08:00:00Z"}};
        serverChanged();
        QTRY_VERIFY(evaluate("Work.isRunning").toBool());
        m_server.work = {};
        m_server.lastWork = {{"id", 40}, {"client", "Globex"}, {"project", QJsonValue()}, {"startedAt", "2026-01-05T08:00:00Z"}, {"seconds", 7200}, {"given", FakeServer::ranges(2)}, {"bySelf", true}};
        serverChanged();
        QTRY_COMPARE(evaluate("toast.message").toString(), "2h 00m of the work on 5 Jan counts for Globex");
        evaluate("Work.showLast()");
        settle();
        QCOMPARE(evaluate("toast.history.length").toInt(), history + 1);
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/work/40/undo");
    }

    void theWorkKeyIsLeftAloneWhileTyping() {
        m_server.work = {{"client", "Globex"}, {"project", QJsonValue()}, {"startedAt", "2026-01-05T08:00:00Z"}};
        serverChanged();
        QTRY_VERIFY(evaluate("Work.isRunning").toBool());
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        press(Qt::Key_Slash);
        QTRY_VERIFY(m_window->property("typing").toBool());
        press(Qt::Key_Return, Qt::ControlModifier | Qt::ShiftModifier);
        settle();
        QVERIFY(m_server.writes.isEmpty());
        press(Qt::Key_Escape);
        m_server.work = {};
        m_server.lastWork = {};
        serverChanged();
        QTRY_VERIFY(!evaluate("Work.isRunning").toBool());
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
    }

    void workForAnotherClientEndsTheFirst() {
        m_server.given = FakeServer::ranges(18);
        evaluate("Work.start('Globex', '')");
        QTRY_COMPARE(evaluate("Work.name").toString(), "Globex");
        QTRY_VERIFY(!evaluate("Work.busy").toBool());
        const int history = evaluate("toast.history.length").toInt();
        press(Qt::Key_K, Qt::ControlModifier);
        QTRY_VERIFY(menuLabels().contains("Stop working for Globex"));
        QVERIFY(!menuLabels().contains("Work for Globex"));
        evaluate("chooser.get().close(); Work.start('Acme', '')");
        QTRY_COMPARE(evaluate("Work.name").toString(), "Acme");
        QTRY_COMPARE(evaluate("toast.message").toString(), "Working for Acme. 3m counts for Globex");
        QCOMPARE(evaluate("toast.history.length").toInt(), history + 1);
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 5);
        QCOMPARE(m_server.writes[2].method, "DELETE");
        QCOMPARE(m_server.writes[3].path, "/api/clients/work/3/undo");
        QCOMPARE(m_server.writes[4].path, "/api/clients/work/2/resume");
        QTRY_COMPARE(evaluate("Work.name").toString(), "Globex");
        QTRY_VERIFY(!evaluate("toast.undoing").toBool());
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(evaluate("toast.message").toString(), "Not undone. This work has ended already");
        QCOMPARE(m_server.writes.size(), 5);
        m_server.given = {};
        m_server.work = {};
        m_server.lastWork = {};
        serverChanged();
        QTRY_VERIFY(!evaluate("Work.isRunning").toBool());
    }

    void theWeekShowsItsDaysAndOpensOne() {
        m_server.openDays = {QJsonObject{{"date", "2026-01-06"}, {"client", QJsonValue()}, {"project", QJsonValue()}, {"seconds", 9060}},
            QJsonObject{{"date", "2026-01-06"}, {"client", "Globex"}, {"project", QJsonValue()}, {"seconds", 7200}}, QJsonObject{{"date", "2026-01-06"}, {"client", "Globex"}, {"project", "Shop"}, {"seconds", 600}},
            QJsonObject{{"date", "2026-01-06"}, {"client", "Internal"}, {"project", QJsonValue()}, {"seconds", 5000}}};
        m_window->resize(1280, 1000);
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        m_server.reads.clear();
        evaluate("Session.date = '2026-01-07'");
        const QString strip = "(() => { const find = item => { if (item.days !== undefined && item.most !== undefined) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(view) })()";
        QTRY_VERIFY(shownTexts().contains("2h 31m unassigned"));
        QVERIFY(shownTexts().contains("2h 10m"));
        QCOMPARE(m_server.reads.filter("/api/clients/days?from=2026-01"), QStringList("/api/clients/days?from=2026-01-05&to=2026-01-11&dayStartHour=4"));
        evaluate("(() => { const find = item => { if (item.Accessible?.name?.startsWith('Tuesday')) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; find(" + strip + ").forceActiveFocus(Qt.TabFocusReason) })()");
        press(Qt::Key_Return);
        QCOMPARE(evaluate("Session.date").toString(), "2026-01-06");
        m_window->resize(470, 700);
        QTRY_VERIFY(!evaluate(strip + ".visible").toBool());
    }

    void theReviewGoesToTheNextOpenDay() {
        const QDate today = QDate::fromString(evaluate("Session.today").toString(), Qt::ISODate);
        const auto openDay = [&](int back, int seconds) {
            return QJsonObject{{"date", today.addDays(-back).toString(Qt::ISODate)}, {"client", QJsonValue()}, {"project", QJsonValue()}, {"seconds", seconds}};
        };
        m_server.openDays = {openDay(9, 3600), openDay(2, 9060), openDay(1, 30)};
        evaluate("Session.date = Session.today; reviewOpenDays()");
        QTRY_COMPARE(evaluate("Session.today > Session.date && page === 'review' && Session.date").toString(), today.addDays(-2).toString(Qt::ISODate));
        const auto skipAll = [this] {
            QTRY_VERIFY(evaluate("view.queue.length > 0").toBool());
            while (!evaluate("view.isDone").toBool())
                press(Qt::Key_S);
            QTRY_COMPARE(evaluate("list.currentGroup").toString(), "next");
        };
        skipAll();
        QTRY_VERIFY(shownTexts().contains(evaluate("view.nextText").toString()));
        QCOMPARE(evaluate("view.nextText").toString(), "Next day to review: " + QLocale().toString(today.addDays(-9), "ddd d MMM") + ", 1h 00m");
        QTRY_VERIFY(shownTexts().contains(QString::fromUtf8("Globex · Shop")));
        press(Qt::Key_J);
        QTRY_VERIFY(m_window->property("typing").toBool());
        press(Qt::Key_Return);
        press(Qt::Key_Return);
        QTRY_VERIFY(!m_window->property("typing").toBool());
        press(Qt::Key_Return);
        QCOMPARE(evaluate("Session.date").toString(), today.addDays(-9).toString(Qt::ISODate));
        QTRY_VERIFY(evaluate("view.queue.length > 0").toBool());
        while (!evaluate("view.isDone").toBool())
            press(Qt::Key_S);
        QTRY_COMPARE(evaluate("list.currentGroup").toString(), "delivered");
    }

    void aReminderOpensTheReviewOfItsDay() {
        const auto open = [this](const char *name) {
            QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, name));
            return evaluate("page + ' ' + (Session.date === Session.today ? 'today' : Session.date)").toString();
        };
        QCOMPARE(open("review:2026-01-05"), "review 2026-01-05");
        QCOMPARE(open("review"), "review today");
        QCOMPARE(open("review:2026-02-31"), "review today");
        QCOMPARE(open("review:"), "review today");
    }

    void theSelectionFollowsItsItemWhenNewTimeArrives() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_COMPARE(evaluate("list?.rows?.length ?? 0").toInt(), 2);
        evaluate("list.select(0)");
        press(Qt::Key_J);
        QCOMPARE(evaluate("item.detail").toString(), "notes");
        m_server.newItem = R"({"app":"zed","bundleId":"zed","domain":null,"detail":"cart.ts","seconds":9000},)";
        serverChanged();
        QTRY_COMPARE(evaluate("list.rows.length").toInt(), 3);
        QCOMPARE(evaluate("item.detail").toString(), "notes");
        m_server.newItem.clear();
        serverChanged();
        QTRY_COMPARE(evaluate("list.rows.length").toInt(), 2);
    }

    void aRowKeepsItsFocusWhenNumbersChange() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_COMPARE(evaluate("list?.rows?.length ?? 0").toInt(), 2);
        settle();
        evaluate("list.select(0); list.currentRow.forceActiveFocus(Qt.TabFocusReason)");
        QTRY_VERIFY(evaluate("!!focused?.item").toBool());
        const QString before = evaluate("focused.item.detail").toString();
        m_server.newItem = R"({"app":"zed","bundleId":"zed","domain":null,"detail":"cart.ts","category":"Code","seconds":9000},)";
        serverChanged();
        QTRY_COMPARE(evaluate("list.rows.length").toInt(), 3);
        QCOMPARE(evaluate("focused?.item?.detail").toString(), before);
        m_server.newItem.clear();
        serverChanged();
        QTRY_COMPARE(evaluate("list.rows.length").toInt(), 2);
    }

    void theDayReviewGoesThroughEachItem() {
        openReview();
        QCOMPARE(evaluate("view.queue.length").toInt(), 3);
        QVERIFY(evaluate("item.detail").toString().startsWith("Q3 plan"));
        press(Qt::Key_A);
        press(Qt::Key_S);
        QCOMPARE(evaluate("item.detail").toString(), "notes");
        QVERIFY(!evaluate("view.bar.always").toBool());
        press(Qt::Key_K);
        QVERIFY(evaluate("item.detail").toString().startsWith("Q3 plan"));
        press(Qt::Key_S);
        press(Qt::Key_S);
        QVERIFY(evaluate("item === null && !!view.bar.entry?.away").toBool());
        press(Qt::Key_S);
        QTRY_VERIFY(evaluate("view.isDone && view.unsettled === 3").toBool());
        settle();
        QCOMPARE(shownTexts().filter("Finished").size(), 0);
        QVERIFY(shownTexts().contains("1h 00m unassigned"));
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "review"));
        QVERIFY(evaluate("view.isDone").toBool());
        evaluate("Session.stepDate(-1, 1)");
        QTRY_COMPARE(evaluate("view.queue.length").toInt(), 3);
        evaluate("Session.date = Session.today");
        QTRY_COMPARE(evaluate("view.queue.length").toInt(), 3);
    }

    void theReviewSaysFinishedOnlyWhenNothingIsOpen() {
        m_server.isAssigned = true;
        serverChanged();
        openReview();
        QTRY_VERIFY(evaluate("!!view.bar.entry?.away").toBool());
        press(Qt::Key_0);
        QTRY_VERIFY(shownTexts().contains("Finished"));
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_VERIFY(!evaluate("view.isDone").toBool());
        m_server.isAssigned = false;
        serverChanged();
        QTRY_COMPARE(evaluate("view.queue.length").toInt(), 3);
    }

    void shortVisitsComeBeforeTheBreaksInTodayAndInTheReview() {
        m_server.hasShortVisits = true;
        serverChanged();
        const QStringList shown = shownTexts();
        const qsizetype visits = shown.indexOf(QString::fromUtf8("2 short visits  ·  1m")), away = shown.indexOf(QRegularExpression("Away .*"));
        QVERIFY2(visits > 0 && visits < away, qPrintable(shown.join('|')));
        openReview();
        QCOMPARE(evaluate("view.queue.map(entry => entry.visits ? 'visits' : entry.away ? 'away' : 'item').join()").toString(), "item,item,visits,away");
    }

    /** The rows of the bar widget come from the same calculation, so a time is the same in both. */
    void theRowsOfAListAddUpToTheTimeAboveThem() {
        QFile file(QFINDTESTDATA("../../omarchy/abhinav.personale/Logic.js"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        QJSEngine widget;
        QVERIFY(!widget.evaluate(QString::fromUtf8(file.readAll()).remove(".pragma library")).isError());
        const auto minutes = [this](const QJsonValue &row) {
            const QString text = evaluate(QString("Format.duration(%1)").arg(row["seconds"].toInt())).toString();
            const auto parts = QRegularExpression("^(?:(\\d+)h )?(\\d+)m$").match(text);
            return parts.captured(1).toInt() * 60 + parts.captured(2).toInt();
        };
        const auto sum = [&](const QJsonArray &rows) { return std::accumulate(rows.begin(), rows.end(), 0, [&](int sum, const QJsonValue &row) { return sum + minutes(row); }); };
        QRandomGenerator random(13);
        for (int round = 0; round < 300; ++round) {
            QJsonArray clients, unmatched;
            int total = 0, open = 0;
            for (int count = random.bounded(5); count > 0; --count) {
                const int seconds = random.bounded(1, random.bounded(2) ? 100 : 20000);
                clients << QJsonObject{{"client", QString("Client %1").arg(random.bounded(3))}, {"project", count}, {"seconds", seconds}};
                total += seconds;
            }
            for (int count = random.bounded(9); count > 0; --count) {
                const int seconds = random.bounded(1, random.bounded(2) ? 119 : 9000);
                unmatched << QJsonObject{{"detail", count}, {"seconds", seconds}};
                open += seconds;
            }
            total += open;
            const QByteArray report = QJsonDocument(QJsonObject{{"totalSeconds", total}, {"clients", clients}, {"unmatchedSeconds", open}, {"unmatched", unmatched}}).toJson();
            const QByteArray text = evaluate(QString("JSON.stringify(Format.shown(%1))").arg(QString::fromUtf8(report))).toByteArray();
            const QJsonObject shown = QJsonDocument::fromJson(text).object();
            QCOMPARE(minutes(QJsonObject{{"seconds", shown["totalSeconds"]}}), total / 60);
            const int openMinutes = minutes(QJsonObject{{"seconds", shown["unmatchedSeconds"]}});
            QVERIFY2(sum(shown["clients"].toArray()) + openMinutes == total / 60, report);
            QVERIFY2(sum(shown["unmatched"].toArray()) == openMinutes, report);
            for (const char *list : {"clients", "unmatched"})
                for (const QJsonValue &row : shown[list].toArray())
                    QVERIFY2(row["seconds"].toInt() > 0 && std::abs(row["seconds"].toInt() - row["exact"].toInt()) < 60 + (row["exact"].toInt() < 60), text);
            const QJsonObject other = QJsonDocument::fromJson(widget.evaluate(QString("JSON.stringify(shown(%1))").arg(QString::fromUtf8(report))).toString().toUtf8()).object();
            QCOMPARE(other, shown);
        }
    }

    void todayAndTheReviewCountTheSameOpenWork() {
        m_server.hasShortVisits = true;
        serverChanged();
        openReview();
        QTRY_COMPARE(evaluate("view.queue.length").toInt(), 4);
        QVERIFY(shownTexts().contains(QString::fromUtf8("4 to go  ·  1h 01m unassigned")));
        for (int i = 0; i < 2; ++i)
            press(Qt::Key_S);
        m_window->resize(1280, 430);
        settle();
        evaluate("view.contentY = 600");
        press(Qt::Key_0);
        settle();
        QVERIFY(m_server.writes.isEmpty());
        m_window->resize(1280, 860);
        settle();
        QCOMPARE(evaluate("[view.entry.visits, view.entry.count, view.entry.seconds].join()").toString(), "true,2,60");
        press(Qt::Key_0);
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonArray blocks = QJsonDocument::fromJson(m_server.writes[0].body).array();
        QCOMPARE(blocks.size(), 2);
        QCOMPARE(blocks[0]["client"].toString(), "Internal");
        QCOMPARE(blocks[1]["from"].toString(), "2026-01-05T08:10:00Z");
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(shownTexts().contains(QString::fromUtf8("Review 1h 01m  ·  4 items")));
        QVERIFY(shownTexts().contains(QString::fromUtf8("2 short visits  ·  1m")));
        m_server.hasShortVisits = false;
        serverChanged();
        QTRY_VERIFY(shownTexts().contains(QString::fromUtf8("Review 1h 00m  ·  3 items")));
    }

    void firstClientsShowTheTimeTheyMatchBeforeTheyAreSaved() {
        evaluate("Settings.billing = true");
        const QJsonArray rules = std::exchange(m_server.rules, {});
        m_server.names = {QJsonObject{{"name", "umbrella"}, {"why", "folder ~/clients/umbrella"}, {"days", 2}, {"seconds", 7200}}};
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        serverChanged();
        QTRY_VERIFY(evaluate("Session.hasNoRules && Session.clientsReady").toBool());
        QTRY_VERIFY(evaluate("(() => { const find = item => { if (item.visible && item.placeholderText === 'Acme, Globex') return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const field = find(view); field?.forceActiveFocus(); return !!field })()").toBool());
        QTRY_VERIFY(shownTexts().contains("umbrella"));
        QVERIFY(shownTexts().indexOf("Who do you work for?") < shownTexts().indexOf("Recording runs"));
        for (const char letter : QByteArray("acme"))
            QTest::keyClick(m_window, letter);
        press(Qt::Key_Return);
        QVERIFY(m_server.writes.isEmpty());
        QTRY_VERIFY(shownTexts().contains(QString::fromUtf8("“acme” 50m on 31 days in the last 12 months")));
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QTRY_VERIFY(!evaluate("Session.hasNoRules").toBool());
        settle();
        QCOMPARE(evaluate("activeFocusItem.Accessible.name").toString(), "Hourly rate of acme");
        fillIn("view", "Your business", "Jane Doe");
        fillIn("view", "Hourly rate of acme", "95");
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(m_server.writes[1].path, "/api/clients/profiles");
        QCOMPARE(bodyOf(m_server.writes[1])["client"].toString() + ' ' + QString::number(bodyOf(m_server.writes[1])["rate"].toDouble()), "acme 95");
        QCOMPARE(evaluate("Settings.business").toString(), "Jane Doe");
        QTRY_VERIFY(shownTexts().contains("You work for acme") && shownTexts().contains("Browser extension, optional"));
        m_server.browsers = {QJsonObject{{"browser", "brave"}, {"lastAt", "2026-01-05T09:00:00Z"}}};
        m_server.push();
        QTRY_VERIFY(shownTexts().contains("Browser extension connected"));
        QVERIFY(evaluate("Settings.setupStarted && !Settings.setupDone").toBool());
        evaluate("Settings.askAfterMinutes = 15");
        QTRY_VERIFY(evaluate("Settings.setupDone").toBool() && !shownTexts().contains("Get started"));
    }

    void theSetupOffersTheLargestFoldersWithTheirEffect() {
        const auto place = [](const char *name, const char *state, int open) {
            return QJsonObject{{"name", name}, {"state", state}, {"client", QJsonValue()}, {"project", QJsonValue()}, {"ruleId", QJsonValue()}, {"seconds", 9000}, {"openSeconds", open}, {"clients", QJsonArray()}};
        };
        m_server.places = {place("small", "open", 600), place("known", "mapped", 0), place("website", "open", 5400), place("dotfiles", "shared", 9000)};
        evaluate("Settings.setupStarted = true");
        serverChanged();
        QTRY_VERIFY(shownTexts().contains("website"));
        settle();
        const QStringList shown = shownTexts();
        QVERIFY(shown.indexOf("website") < shown.indexOf("small") && !shown.contains("dotfiles") && !shown.contains("known"));
        QCOMPARE(shown.count("50m on 31 days in 12 months"), 2);
        click("Globex", "(() => { const find = item => { if (item.effect && item.modelData?.name === 'website') return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(view) })()");
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/rules?dayStartHour=4");
        const QJsonValue rule = QJsonDocument::fromJson(m_server.writes[0].body)[0];
        QCOMPARE(rule["client"].toString() + ' ' + rule["keyword"].toString() + ' ' + rule["scope"].toString(), "Globex website project");
        m_server.places[2] = QJsonObject{{"name", "website"}, {"state", "mapped"}, {"client", "Globex"}, {"project", QJsonValue()}, {"seconds", 9000}, {"openSeconds", 0}, {"clients", QJsonArray()}};
        serverChanged();
        QTRY_VERIFY(shownTexts().contains("Counts for Globex") && shownTexts().contains("website"));
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(m_server.writes[1].method, "DELETE");
        QVERIFY(!evaluate("Settings.setupDone").toBool());
    }

    /** The first item has two parts. Both are given and corrected, and one undo takes all of it back. */
    void thePartsOfAnItemGetTheirOwnClientsWithOneUndo() {
        evaluate("Settings.clientOrder = ['Globex', 'Acme']");
        m_server.rules << QJsonObject{{"id", 12}, {"client", "Acme"}, {"keyword", "acme"}};
        serverChanged();
        openReview();
        QTRY_COMPARE(evaluate("Session.quickClients.length").toInt(), 2);
        const QString first = evaluate("view.entryKey").toString();
        m_server.offersAsked.clear();
        press(Qt::Key_P);
        QCOMPARE(evaluate("view.parts.length").toInt(), 2);
        settle();
        QVERIFY(!shownTexts().filter("(40m) to").isEmpty());
        press(Qt::Key_A);
        QVERIFY(!evaluate("view.bar.always").toBool());
        const auto given = [this](int write) {
            const QJsonValue block = QJsonDocument::fromJson(m_server.writes[write].body)[0];
            return block["from"].toString().mid(11, 5) + " " + block["client"].toString();
        };
        m_server.isSlow = true;
        press(Qt::Key_1);
        QCOMPARE(evaluate("view.partIndex + ' ' + view.parts[0].client").toString(), "1 Globex");
        press(Qt::Key_K);
        press(Qt::Key_2);
        press(Qt::Key_0);
        QTRY_VERIFY(evaluate("view.opened === null").toBool());
        QVERIFY(evaluate("view.entryKey").toString() != first);
        QCOMPARE(evaluate("toast.message").toString(), QString::fromUtf8("50m in 2 parts of “Q3 plan - Studio Northwind - 3 new items” today: Acme and Not client work"));
        m_server.release();
        QTRY_COMPARE(m_server.writes.size(), 3);
        QCOMPARE(QStringList({given(0), given(1), given(2)}), QStringList({"07:00 Globex", "07:00 Acme", "07:50 Internal"}));
        settle();
        QCOMPARE(m_server.offersAsked.size(), 0);
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 6);
        QVERIFY(m_server.writes.last().body.contains("07:00") && !m_server.writes.last().body.contains("Acme"));
        QCOMPARE(evaluate("view.entryKey").toString(), first);
        QCOMPARE(evaluate("view.entry.times.length").toInt(), 2);
        QTRY_VERIFY(evaluate("!view.bar.isPart && !!view.bar.rule").toBool());
        press(Qt::Key_P);
        press(Qt::Key_Escape);
        QTRY_VERIFY(evaluate("page === 'review' && !!view.bar.rule").toBool());
    }

    void whatWasDeliveredGoesToTheLineOfItsDay() {
        openReview();
        for (int i = 0; i < 3; ++i)
            press(Qt::Key_S);
        QTRY_COMPARE(evaluate("list.currentGroup").toString(), "delivered");
        QVERIFY(shownTexts().filter("secret title").isEmpty());
        press(Qt::Key_Return);
        QTRY_VERIFY(m_window->property("typing").toBool());
        for (const char letter : QByteArray("cart"))
            QTest::keyClick(m_window, letter);
        m_server.newItem = R"({"app":"zed","bundleId":"zed","domain":null,"detail":"cart.ts","seconds":9000},)";
        serverChanged();
        QTRY_VERIFY(!evaluate("view.isDone").toBool());
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/timesheet/note");
        const QJsonObject note = QJsonDocument::fromJson(m_server.writes[0].body).object();
        QCOMPARE(note["client"].toString(), "Globex");
        QCOMPARE(note["project"].toString(), "Shop");
        QCOMPARE(note["note"].toString(), "cart");
        QCOMPARE(note["date"].toString(), evaluate("Session.date").toString());
        press(Qt::Key_Return);
        QTRY_VERIFY(!m_window->property("typing").toBool());
        QTRY_COMPARE(evaluate("toast.message").toString(), "Description saved");
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[1].body)["note"].toString(), "");
    }

    void aSavedDescriptionIsClearedAndNeverSavedUnchanged() {
        m_server.dayNote = "Shipped checkout";
        evaluate("Api.changed()");
        openReview();
        while (!evaluate("view.isDone").toBool())
            press(Qt::Key_S);
        QTRY_VERIFY(evaluate("list.currentGroup === 'delivered'").toBool());
        QTRY_VERIFY(shownTexts().contains("Shipped checkout"));
        press(Qt::Key_Return);
        QTRY_COMPARE(evaluate("activeFocusItem.text").toString(), "Shipped checkout");
        press(Qt::Key_Return);
        press(Qt::Key_Return);
        QTRY_VERIFY(!m_window->property("typing").toBool());
        settle();
        QVERIFY(m_server.writes.isEmpty());
        press(Qt::Key_Return);
        QTRY_VERIFY(m_window->property("typing").toBool());
        press(Qt::Key_A, Qt::ControlModifier);
        press(Qt::Key_Backspace);
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[0].body)["note"].toString("missing"), "");
    }

    void aFinishedSetupAsksForNoBrowsers() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("Session.clientsReady && !Session.hasNoRules && !view.isBlank").toBool());
        settle();
        m_server.reads.clear();
        evaluate("Api.refresh(); Api.refreshLive()");
        QTRY_VERIFY(m_server.reads.size() > 2);
        settle();
        QVERIFY(!m_server.reads.contains("/api/events/browsers"));
    }

    void todayShowsAnOverdueInvoiceAndAsksOnce() {
        evaluate("Settings.billing = true");
        const auto overdue = [this] { return shownTexts().filter("overdue"); };
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(!evaluate("view.isBlank").toBool());
        settle();
        QCOMPARE(overdue(), QStringList());
        m_server.invoiceSums = {QJsonObject{{"currency", "€"}, {"open", 1200}, {"overdue", 300}, {"openCount", 2}, {"overdueCount", 1}}};
        m_server.reads.clear();
        evaluate("Api.refresh()");
        QTRY_VERIFY(overdue().contains("1 invoice overdue  ·  € 300.00"));
        evaluate("Api.refreshLive()");
        settle();
        QCOMPARE(m_server.reads.filter("/api/invoices").size(), 1);
        m_server.invoiceSums = {};
        evaluate("Api.refresh()");
        QTRY_COMPARE(overdue(), QStringList());
    }

    void aKeyFirstShowsARowOutsideTheWindow() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 0").toBool());
        m_window->resize(700, 430);
        settle();
        evaluate("list.select(0)");
        settle();
        evaluate("view.contentY = 0");
        press(Qt::Key_1);
        settle();
        QVERIFY(m_server.writes.isEmpty());
        QVERIFY(evaluate("view.contentY > 0").toBool());
        press(Qt::Key_1);
        QTRY_COMPARE(m_server.writes.size(), 1);
        m_window->resize(1280, 860);
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
    }

    void startFocusIsVisibleInASmallWindow() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "focus"));
        m_window->resize(800, 640);
        settle();
        QVERIFY(evaluate("(() => { const find = item => { if (item.visible && item.text === 'Start focus' && item.iconSpace !== undefined) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const button = find(view); return button.mapToItem(view, 0, button.height).y <= view.height })()").toBool());
    }

    void aReviewOpenedWithOldDataStartsWithTheFirstItemOfTheServer() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "review"));
        const auto reopen = [this](const char *then) {
            m_server.newItem.clear();
            evaluate("Session.date = '2026-01-05'; Api.changed()");
            QTRY_VERIFY(evaluate("!!view.entry && view.isConfirmed && view.entry.detail !== 'cart.ts'").toBool());
            const int count = evaluate("view.queue.length").toInt();
            evaluate("Session.date = '2026-01-04'");
            QTRY_VERIFY(evaluate("view.isConfirmed").toBool());
            m_server.newItem = R"({"app":"zed","bundleId":"zed","domain":null,"detail":"cart.ts","category":"Code","seconds":9000},)";
            evaluate("Api.changed()");
            settle();
            evaluate(QString("Session.date = '2026-01-05'; view.keepShown(); %1").arg(then));
            QVERIFY(!evaluate("view.isConfirmed").toBool());
            QTRY_COMPARE(evaluate("view.queue.length + view.passed.length").toInt(), count + 1);
            settle();
        };
        reopen("");
        QCOMPARE(evaluate("view.entry.detail").toString(), "cart.ts");
        reopen("view.skip()");
        QCOMPARE(evaluate("view.entry.detail").toString(), "notes");
    }

    void theReviewNeverSavesARuleWithOldFigures() {
        openReview();
        QTRY_COMPARE(evaluate("view.bar.rule?.movedFrom.length ?? -1").toInt(), 0);
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        m_server.takenWord = "Q3 plan";
        evaluate("Api.changed()");
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "review"));
        press(Qt::Key_A);
        press(Qt::Key_1);
        QTRY_VERIFY(evaluate("assignDialog.visible").toBool());
        QVERIFY(m_server.writes.isEmpty());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        QTRY_COMPARE(evaluate("view.bar.rule?.movedFrom.length ?? -1").toInt(), 1);
        m_server.takenWord = "notes";
        evaluate("Api.send('PUT', '/api/categories/assignments', [])");
        QTRY_COMPARE(evaluate("view.bar.rule?.movedFrom.length ?? -1").toInt(), 0);
    }

    void aBreakIsTakenBackOnItsOwnDay() {
        openReview();
        press(Qt::Key_S);
        press(Qt::Key_S);
        press(Qt::Key_0);
        QCOMPARE(evaluate("Settings.answered[Session.today].length").toInt(), 1);
        press(Qt::Key_Left);
        press(Qt::Key_Z, Qt::ControlModifier);
        QCOMPARE(evaluate("Settings.answered[Session.today].length").toInt(), 0);
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "review"));
        QVERIFY(evaluate("Session.date === Session.today").toBool());
    }

    void aTextIsSavedForItsDayWhenTheDayChanges() {
        openReview();
        for (int i = 0; i < 3; ++i)
            press(Qt::Key_S);
        QTRY_COMPARE(evaluate("list.currentGroup").toString(), "delivered");
        press(Qt::Key_Return);
        QTRY_VERIFY(m_window->property("typing").toBool());
        type("cart");
        const QString day = evaluate("Session.date").toString();
        evaluate("Session.stepDate(-1, 1)");
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonObject note = QJsonDocument::fromJson(m_server.writes[0].body).object();
        QCOMPARE(note["note"].toString(), "cart");
        QCOMPARE(note["date"].toString(), day);
        settle();
        QCOMPARE(m_server.writes.size(), 1);
    }

    void aTimeOnTheTimelineChoosesItsItem() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 1").toBool());
        evaluate("view.pick('2026-01-05T07:45:00Z')");
        QCOMPARE(evaluate("page + ' ' + item?.detail").toString(), "today notes");
        press(Qt::Key_Escape);
        evaluate("view.pick('2026-01-05T09:05:00Z')");
        QCOMPARE(evaluate("page").toString(), "activity");
    }

    /** Of an item with several parts only the longest has the outline. */
    void theLongestPartHasTheOutline() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 1").toBool());
        press(Qt::Key_J);
        const QString bar = "(function find(item) { for (const child of item.children) { if (child.laneOf && child.pieces) return child; const found = find(child); if (found) return found } return null })(view)";
        QCOMPARE(evaluate(bar + ".marked.length").toInt(), 2);
        QCOMPARE(evaluate("(bar => bar.instantOf(bar.outlined.start).toISOString() + ' ' + bar.lengthOf(bar.outlined.start, bar.outlined.end))(" + bar + ")").toString(), "2026-01-05T07:00:00.000Z 40m");
    }

    /** Before the first work of a day, Today offers the latest day with something to review. */
    void anEmptyMorningOffersTheLatestOpenDay() {
        const QDate today = QDate::fromString(evaluate("Session.today").toString(), Qt::ISODate);
        const auto openDay = [&](int back, int seconds) {
            return QJsonObject{{"date", today.addDays(-back).toString(Qt::ISODate)}, {"client", QJsonValue()}, {"project", QJsonValue()}, {"seconds", seconds}};
        };
        m_server.isEmpty = true;
        m_server.openDays = {openDay(0, 600), openDay(9, 3600), openDay(2, 2520), openDay(1, 30)};
        m_server.current = {{"app", QJsonValue()}, {"client", QJsonValue()}, {"reason", QJsonValue()}};
        m_server.reads.clear();
        evaluate("Api.changed()");
        QTRY_VERIFY(shownTexts().contains("Recording starts with your first input."));
        settle();
        const QString button = "Review " + QLocale().toString(today.addDays(-2), "dddd") + QString::fromUtf8("  ·  42m");
        QTRY_VERIFY(shownTexts().contains(button));
        QVERIFY(shownTexts().contains("This week"));
        QCOMPARE(m_server.reads.filter("/api/clients/no-input").size(), 1);
        m_server.current = {};
        serverChanged();
        QTRY_VERIFY(!shownTexts().filter("Keep working").isEmpty());
        press(Qt::Key_R);
        QCOMPARE(evaluate("page + ' ' + Session.date").toString(), "review " + today.addDays(-2).toString(Qt::ISODate));
    }

    void withoutRulesThereIsNothingToReview() {
        m_server.rules = {};
        serverChanged();
        QTRY_VERIFY(evaluate("Session.hasNoRules").toBool());
        press(Qt::Key_R);
        QCOMPARE(evaluate("page").toString(), "today");
    }

    void theReviewShowsTheLogAroundAnItem() {
        const QString rows = "[[0, 5], [5, 5.5], [6, 10], [10, 20], [20, 22], [22, 30], [30, 40], [40, 50]].map(([from, to], at) => ({ app: 'a' + at, detail: '', client: null, seconds: (to - from) * 60, from: new Date(from * 60000).toISOString(), to: new Date(to * 60000).toISOString() }))";
        QCOMPARE(evaluate(QString("(log => Entries.around({ detail: 'it', times: [log[4], log[3]] }, log, 3).map(row => row.app ?? row.detail).join())(%1)").arg(rows)).toString(), "a0,a2,it,a4,a5,a6");
    }

    void itemsThatDifferOnlyInTheirProgramKeepTheirOwnTime() {
        m_server.newItem = R"({"app":"foot","bundleId":"foot-2","domain":null,"detail":"notes","category":"Code","seconds":500},)";
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        serverChanged();
        QTRY_COMPARE(evaluate("list?.rows?.length ?? 0").toInt(), 3);
        QCOMPARE(evaluate("['foot', 'foot-2'].map(id => list.rows.find(row => row.bundleId === id).times.length).join()").toString(), "1,0");
        m_server.newItem.clear();
        serverChanged();
        QTRY_COMPARE(evaluate("list.rows.length").toInt(), 2);
    }
};

std::unique_ptr<QObject> todayTests() { return std::make_unique<TodayTests>(); }

#include "today_tests.moc"

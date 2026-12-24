#include "app_test.h"

class TodayTests : public AppTest {
    Q_OBJECT

private slots:
    void aNumberKeyAssignsTheSelectedRowAndCtrlZTakesItBack() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("!!item?.detail && Session.quickClients.length > 0").toBool());
        QTest::qWait(150);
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
        QTest::qWait(1200);
        QVERIFY(evaluate("FocusTimer.remaining").toReal() > 1490);
        press(Qt::Key_Return, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/pomodoro/7/end?discard=false");
        m_server.focusStartedAt = {};
        serverChanged();
        QTRY_VERIFY(!evaluate("FocusTimer.active").toBool());
    }

    void theSelectionFollowsItsItemWhenNewTimeArrives() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_COMPARE(evaluate("list?.rows?.length ?? 0").toInt(), 2);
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
        QTest::qWait(50);
        evaluate("list.currentRow.forceActiveFocus(Qt.TabFocusReason)");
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
        QVERIFY(!evaluate("view.always").toBool());
        press(Qt::Key_K);
        QVERIFY(evaluate("item.detail").toString().startsWith("Q3 plan"));
        press(Qt::Key_S);
        press(Qt::Key_S);
        QVERIFY(evaluate("item === null && !!list.currentBreak").toBool());
        press(Qt::Key_S);
        QVERIFY(evaluate("view.isDone && view.unsettled === 3").toBool());
        QTest::qWait(60);
        QCOMPARE(shownTexts().filter("Finished").size(), 0);
        QVERIFY(shownTexts().contains("1h 00m still open"));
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
        QTRY_VERIFY(evaluate("!!view.list.currentBreak").toBool());
        press(Qt::Key_0);
        QTRY_VERIFY(shownTexts().contains("Finished"));
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_VERIFY(!evaluate("view.isDone").toBool());
        m_server.isAssigned = false;
        serverChanged();
        QTRY_COMPARE(evaluate("view.queue.length").toInt(), 3);
    }

    void todayAndTheReviewCountTheSameOpenWork() {
        m_server.hasShortVisits = true;
        serverChanged();
        openReview();
        QTRY_COMPARE(evaluate("view.queue.length").toInt(), 4);
        QVERIFY(shownTexts().contains(QString::fromUtf8("4 to go  ·  1h 01m without a client")));
        for (int i = 0; i < 3; ++i)
            press(Qt::Key_S);
        QCOMPARE(evaluate("[view.entry.visits, view.entry.count, view.entry.seconds].join()").toString(), "true,2,90");
        press(Qt::Key_0);
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonArray blocks = QJsonDocument::fromJson(m_server.writes[0].body).array();
        QCOMPARE(blocks.size(), 2);
        QCOMPARE(blocks[0]["client"].toString(), "Internal");
        QCOMPARE(blocks[1]["from"].toString(), "2026-01-05T08:10:00Z");
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(shownTexts().contains(QString::fromUtf8("R  Review 1h 01m  ·  4 items")));
        QVERIFY(shownTexts().contains(QString::fromUtf8("2 short visits  ·  1m")));
        m_server.hasShortVisits = false;
        serverChanged();
        QTRY_VERIFY(shownTexts().contains(QString::fromUtf8("R  Review 1h 00m  ·  3 items")));
    }

    void firstClientsShowTheTimeTheyMatchBeforeTheyAreSaved() {
        const QJsonArray rules = std::exchange(m_server.rules, {});
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        serverChanged();
        QTRY_VERIFY(evaluate("Session.hasNoRules && Session.clientsReady").toBool());
        QTRY_VERIFY(evaluate("(() => { const find = item => { if (item.visible && item.placeholderText === 'Acme, Globex') return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const field = find(view); field?.forceActiveFocus(); return !!field })()").toBool());
        for (const char letter : QByteArray("acme"))
            QTest::keyClick(m_window, letter);
        press(Qt::Key_Return);
        QVERIFY(m_server.writes.isEmpty());
        QTRY_VERIFY(shownTexts().contains(QString::fromUtf8("“acme” 50m on 31 days in the last 12 months")));
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QTRY_VERIFY(!evaluate("Session.hasNoRules").toBool());
        QTest::qWait(60);
        QCOMPARE(evaluate("activeFocusItem.Accessible.name").toString(), "Hourly rate of acme");
        fillIn("view", "Your business", "Jane Doe");
        fillIn("view", "Hourly rate of acme", "95");
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(m_server.writes[1].path, "/api/clients/profiles");
        QCOMPARE(bodyOf(m_server.writes[1])["client"].toString() + ' ' + QString::number(bodyOf(m_server.writes[1])["rate"].toDouble()), "acme 95");
        QCOMPARE(evaluate("Settings.business").toString(), "Jane Doe");
        QTRY_VERIFY(!shownTexts().contains("GET STARTED") && !shownTexts().contains("Get started"));
        evaluate("Settings.business = ''");
        m_server.rules = rules;
        serverChanged();
        evaluate("Settings.clientOrder = []");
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
        QTRY_VERIFY(!m_window->property("typing").toBool());
        QTRY_COMPARE(evaluate("toast.message").toString(), "Description saved");
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[1].body)["note"].toString(), "");
        m_server.newItem.clear();
        serverChanged();
        evaluate("view.passed = []");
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
        QTRY_VERIFY(!m_window->property("typing").toBool());
        QTest::qWait(60);
        QVERIFY(m_server.writes.isEmpty());
        press(Qt::Key_Return);
        QTRY_VERIFY(m_window->property("typing").toBool());
        press(Qt::Key_A, Qt::ControlModifier);
        press(Qt::Key_Backspace);
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[0].body)["note"].toString("missing"), "");
        m_server.dayNote.clear();
        evaluate("Api.changed(); view.passed = []");
    }

    void aSuggestionNeedsAClientNearby() {
        const auto row = [](const char *app, const char *from, const char *to, const QJsonValue &client) {
            return QJsonObject{{"time", "10:00:00"}, {"from", QString("2026-01-05T%1:00Z").arg(from)}, {"to", QString("2026-01-05T%1:00Z").arg(to)}, {"away", false}, {"app", app}, {"bundleId", app},
                {"domain", QJsonValue()}, {"detail", app}, {"category", "Code"}, {"client", client}, {"seconds", 9000}};
        };
        const auto show = [&](const char *from) {
            m_server.addedTime = {row("foot", "10:00", "10:10", "Globex"), row("zed", from, "11:55", QJsonValue()), row("foot", "12:00", "12:10", "Globex")};
            serverChanged();
            openReview();
        };
        m_server.newItem = R"({"app":"zed","bundleId":"zed","domain":null,"detail":"zed","category":"Code","seconds":9000},)";
        show("10:15");
        QTRY_COMPARE(evaluate("view.suggested").toString(), "Globex");
        QTest::qWait(60);
        QVERIFY(!shownTexts().filter("Enter or 1  Globex").isEmpty());
        QVERIFY(!shownTexts().contains("1  Globex"));
        show("10:40");
        QTRY_COMPARE(evaluate("view.suggested").toString(), "");
        QTRY_VERIFY(shownTexts().contains("1  Globex"));
        m_server.newItem.clear();
        m_server.addedTime = {};
        serverChanged();
    }

    void aFinishedSetupAsksForNoBrowsers() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("Session.clientsReady && !Session.hasNoRules && !view.isBlank").toBool());
        QTest::qWait(60);
        m_server.reads.clear();
        evaluate("Api.refresh(); Api.refreshLive()");
        QTRY_VERIFY(m_server.reads.size() > 2);
        QTest::qWait(60);
        QVERIFY(!m_server.reads.contains("/api/events/browsers"));
    }

    void todayShowsAnOverdueInvoiceAndAsksOnce() {
        const auto overdue = [this] { return shownTexts().filter("overdue"); };
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(!evaluate("view.isBlank").toBool());
        QTest::qWait(60);
        QCOMPARE(overdue(), QStringList());
        m_server.invoiceSums = {QJsonObject{{"currency", "€"}, {"open", 1200}, {"overdue", 300}, {"openCount", 2}, {"overdueCount", 1}}};
        m_server.reads.clear();
        evaluate("Api.refresh()");
        QTRY_VERIFY(overdue().contains("1 invoice overdue  ·  € 300.00"));
        evaluate("Api.refreshLive()");
        QTest::qWait(60);
        QCOMPARE(m_server.reads.filter("/api/invoices").size(), 1);
        m_server.invoiceSums = {};
        evaluate("Api.refresh()");
        QTRY_COMPARE(overdue(), QStringList());
    }

    void aKeyFirstShowsARowOutsideTheWindow() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 0").toBool());
        m_window->resize(700, 430);
        QTest::qWait(150);
        evaluate("view.contentY = 0");
        press(Qt::Key_1);
        QTest::qWait(100);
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
        QTest::qWait(120);
        QVERIFY(evaluate("(() => { const find = item => { if (item.visible && item.text === 'Start focus' && item.iconSpace !== undefined) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const button = find(view); return button.mapToItem(view, 0, button.height).y <= view.height })()").toBool());
        m_window->resize(1280, 860);
    }

    void theReviewNeverSavesARuleWithOldFigures() {
        openReview();
        QTRY_COMPARE(evaluate("view.rule?.movedFrom.length ?? -1").toInt(), 0);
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
        QTRY_COMPARE(evaluate("view.rule?.movedFrom.length ?? -1").toInt(), 1);
        m_server.takenWord = "notes";
        evaluate("Api.send('PUT', '/api/categories/assignments', [])");
        QTRY_COMPARE(evaluate("view.rule?.movedFrom.length ?? -1").toInt(), 0);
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
        QTest::qWait(100);
        QCOMPARE(m_server.writes.size(), 1);
        evaluate("Session.date = Session.today; view.passed = []");
        m_server.notes = {};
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

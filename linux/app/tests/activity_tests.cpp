#include "app_test.h"

class ActivityTests : public AppTest {
    Q_OBJECT

private slots:
    void aTitleBeingTypedSurvivesARefreshOfTheRunningSession() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("view.sessions?.length > 0").toBool());
        evaluate("view.selected = '09:00'");
        QTRY_VERIFY(evaluate("view.review !== undefined").toBool());
        evaluate("view.editTitle()");
        QTRY_VERIFY(m_window->property("typing").toBool());
        press(Qt::Key_X);
        m_server.reviewKey = "k2";
        serverChanged();
        QTRY_COMPARE(evaluate("view.review.blockKey").toString(), "k2");
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_COMPARE(m_server.writes.size(), 1);
        QVERIFY(m_server.writes[0].path.startsWith("/api/reviews/k2?"));
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[0].body)["title"].toString(), "Cart fixx");
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        evaluate("view.selected = ''");
    }

    void anActivityRowIsSelectedOnlyAfterTheUserMovesToIt() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("list?.count > 0").toBool());
        press(Qt::Key_1);
        QTest::qWait(100);
        QVERIFY(m_server.writes.isEmpty());
        press(Qt::Key_J);
        press(Qt::Key_J);
        QTRY_COMPARE(evaluate("item?.detail").toString(), "notes");
    }

    void partOfABreakBecomesWorkForAClient() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("list?.count > 1").toBool());
        press(Qt::Key_K);
        QTRY_VERIFY(evaluate("!!view.bar.entry?.away").toBool());
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("breakDialog.get().opened").toBool());
        for (const char letter : QByteArray("call"))
            QTest::keyClick(m_window, letter);
        press(Qt::Key_Tab);
        for (const char letter : QByteArray("globex"))
            QTest::keyClick(m_window, letter);
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonObject work = QJsonDocument::fromJson(m_server.writes[0].body).object();
        QCOMPARE(m_server.writes[0].path, "/api/clients/breaks/5");
        QCOMPARE(work["title"].toString(), "call");
        QCOMPARE(work["to"].toString(), "2026-01-05T09:20:00Z");
        QCOMPARE(work["blocks"].toArray().first()["client"].toString(), "Globex");
    }

    void aBreakAcceptsAnHourWithoutAZero() {
        evaluate("breakDialog.get().show({ breakId: 5, from: new Date(2026, 0, 5, 9, 5, 30).toISOString(), to: new Date(2026, 0, 5, 11, 0, 0).toISOString() })");
        QTRY_VERIFY(evaluate("breakDialog.get().opened").toBool());
        QVERIFY(evaluate("Format.instantIn('9:05', breakDialog.get().entry.from, breakDialog.get().entry) === breakDialog.get().entry.from").toBool());
        QVERIFY(evaluate("Format.instantIn('9:05', breakDialog.get().entry.to, breakDialog.get().entry) === breakDialog.get().entry.from").toBool());
        QVERIFY(evaluate("Format.instantIn('12:00', breakDialog.get().entry.to, breakDialog.get().entry) === ''").toBool());
        evaluate("breakDialog.get().close()");
        QTRY_VERIFY(!evaluate("breakDialog.visible").toBool());
    }

    void aPrivateBrowserIsAlsoPrivateOnTheServer() {
        evaluate("Apps.ignoreApp({ app: 'Brave', bundleId: 'brave-browser' }, true)");
        QTRY_COMPARE(evaluate("Settings.ignoredApps.length").toInt(), 1);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/tracking-rules/browsers");
        QTest::qWait(50);
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(evaluate("Settings.ignoredApps.length").toInt(), 0);
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[1].body)["enabled"].toBool(), true);
    }

    /** The tracker reads the file at once. The server hears it when it is back. */
    void aBrowserBecomesPrivateWhileTheServerIsDown() {
        m_server.lostWrite = "brave";
        evaluate("Apps.ignoreApp({ app: 'Brave', bundleId: 'brave-browser' }, true)");
        QCOMPARE(evaluate("Settings.ignoredApps.join()").toString(), "brave-browser");
        QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
        QCOMPARE(evaluate("toast.message").toString(), "Brave is no longer recorded");
        m_server.lostWrite.clear();
        m_server.writes.clear();
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path + m_server.writes[0].body, "/api/tracking-rules/browsers{\"browser\":\"brave\",\"enabled\":false}");
        evaluate("Settings.ignoredApps = []");
        warnings.clear();
    }

    void addedTimeIsSentWithItsDateAndClient() {
        evaluate("Session.date = '2026-01-05'");
        press(Qt::Key_N);
        QTRY_VERIFY(evaluate("breakDialog.get().opened && breakDialog.get().isFree").toBool());
        QTRY_COMPARE(evaluate("breakDialog.get().entry.from").toString(), "2026-01-05T09:10:00Z");
        for (const char letter : QByteArray("visit"))
            QTest::keyClick(m_window, letter);
        press(Qt::Key_Tab);
        for (const char letter : QByteArray("globex"))
            QTest::keyClick(m_window, letter);
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonObject entry = QJsonDocument::fromJson(m_server.writes[0].body).object();
        QCOMPARE(m_server.writes[0].path, "/api/clients/entries");
        QCOMPARE(entry["client"].toString(), "Globex");
        QCOMPARE(entry["from"].toString() + " " + entry["to"].toString(), "2026-01-05T09:10:00Z 2026-01-05T09:20:00Z");
        QTRY_VERIFY(!evaluate("breakDialog.visible").toBool());
        evaluate("Session.date = Session.today");
    }

    void theProposedTimeIsTheLatestGap() {
        const auto gap = [this](const char *log, const char *now) {
            return evaluate(QString("(gap => gap ? gap.from.slice(11, 16) + ' ' + gap.to.slice(11, 16) : '')(Entries.latestGap(%1.map(([from, to, away]) => ({ from: '2026-01-05T' + from + ':00Z', to: '2026-01-05T' + to + ':00Z', away: !!away })), %2))").arg(log, now)).toString();
        };
        QCOMPARE(gap("[['09:00', '10:00'], ['10:20', '11:00'], ['11:04', '12:00']]", "null"), "10:00 10:20");
        QCOMPARE(gap("[['09:00', '10:00'], ['10:00', '10:30', true], ['10:30', '12:00']]", "new Date('2026-01-05T12:45:00Z')"), "10:00 10:30");
        QCOMPARE(gap("[['09:00', '10:00']]", "new Date('2026-01-05T10:25:00Z')"), "10:00 10:25");
        QCOMPARE(gap("[['09:00', '10:00']]", "null"), "");
        QCOMPARE(gap("[]", "new Date()"), "");
        QCOMPARE(gap("[['09:00', '09:54']]", "new Date('2026-01-05T23:58:00Z')"), "22:58 23:58");
        QCOMPARE(gap("[['09:00', '09:54'], ['09:54', '23:00', true]]", "new Date('2026-01-05T23:58:00Z')"), "22:58 23:58");
    }

    void freeTimeAtTheEndOfTheDayIsProposedInShortSteps() {
        const auto times = [this] { return evaluate("(range => [range.from, range.to].map(time => time.slice(11, 16)).join(' '))(breakDialog.get().rangeOn(Session.dayOf(breakDialog.get().entry.from)))").toString(); };
        evaluate("breakDialog.get().addAt('2026-01-05T09:00:00Z', '2026-01-05T09:30:00Z')");
        QTRY_VERIFY(evaluate("breakDialog.get().opened").toBool());
        evaluate("breakDialog.get().propose(Entries.latestGap([{ from: '2026-01-05T09:00:00Z', to: '2026-01-05T09:54:00Z' }], new Date('2026-01-05T23:58:00Z')))");
        QCOMPARE(times(), "22:58 23:58");
        const auto texts = [this] { return evaluate("(() => { const found = []; const walk = item => { if (!item.visible) return; if (typeof item.text === 'string') found.push(item.text); for (const child of item.children) walk(child) }; walk(breakDialog.get().contentItem); return found })()").toStringList(); };
        QVERIFY(texts().contains("1h 00m"));
        click("15m", "breakDialog.get().contentItem");
        QCOMPARE(times(), "23:43 23:58");
        QTRY_VERIFY(texts().contains("15m"));
        click("Whole gap", "breakDialog.get().contentItem");
        QCOMPARE(times(), "09:54 23:58");
        fill("breakDialog", "From", evaluate("Format.timeOf('2026-01-05T12:00:00Z')").toString().toUtf8().constData());
        click("30m", "breakDialog.get().contentItem");
        QCOMPARE(times(), "12:00 12:30");
        evaluate("breakDialog.get().close()");
        QTRY_VERIFY(!evaluate("breakDialog.visible").toBool());
        QVERIFY(m_server.writes.isEmpty());
    }

    void aLateProposalNeverChangesWhatWasTyped() {
        evaluate("Session.date = '2026-01-05'");
        m_server.heldPath = evaluate("Session.day('/api/clients/log')").toString();
        evaluate("breakDialog.get().add()");
        QTRY_VERIFY(evaluate("breakDialog.get().opened").toBool());
        QTRY_VERIFY(!m_server.held.isEmpty());
        const QString times = evaluate("breakDialog.get().typedTimes()").toString();
        type("call");
        m_server.heldPath.clear();
        m_server.release();
        QTest::qWait(100);
        QCOMPARE(evaluate("breakDialog.get().typedTimes()").toString(), times);
        evaluate("breakDialog.get().close(); Session.date = Session.today");
        QTRY_VERIFY(!evaluate("breakDialog.visible").toBool());
    }

    void typedTimesBelongToTheDateInTheDialog_data() {
        QTest::addColumn<QDateTime>("from");
        QTest::addColumn<QDateTime>("to");
        QTest::addColumn<QStringList>("typed");
        QTest::addColumn<QDateTime>("savedFrom");
        QTest::addColumn<QDateTime>("savedTo");
        const auto at = [](int day, int hour, int minute) { return QDateTime(QDate(2026, 1, day), QTime(hour, minute)); };
        QTest::newRow("proposed at 04:10") << at(5, 3, 40) << at(5, 4, 10) << QStringList{"", "", ""} << at(5, 3, 40) << at(5, 4, 10);
        QTest::newRow("another day at 04:10") << at(5, 3, 40) << at(5, 4, 10) << QStringList{"2026-01-05", "09:00", "10:00"} << at(5, 9, 0) << at(5, 10, 0);
        QTest::newRow("other times at 04:10") << at(5, 3, 40) << at(5, 4, 10) << QStringList{"", "09:00", "10:00"} << at(4, 9, 0) << at(4, 10, 0);
        QTest::newRow("shorter across the day start") << at(5, 3, 30) << at(5, 4, 30) << QStringList{"", "", "03:50"} << at(5, 3, 30) << at(5, 3, 50);
        QTest::newRow("until the next morning") << at(5, 9, 0) << at(5, 10, 0) << QStringList{"", "23:00", "04:30"} << at(5, 23, 0) << at(6, 4, 30);
    }

    void typedTimesBelongToTheDateInTheDialog() {
        QFETCH(QDateTime, from);
        QFETCH(QDateTime, to);
        QFETCH(QStringList, typed);
        QCOMPARE(evaluate("Settings.dayStartHour").toInt(), 4);
        evaluate(QString("breakDialog.get().show({ entryId: 21, detail: 'call', from: '%1', to: '%2' })").arg(from.toUTC().toString(Qt::ISODate), to.toUTC().toString(Qt::ISODate)));
        QTRY_VERIFY(evaluate("breakDialog.get().opened").toBool());
        const char *fields[] = {"Date", "From", "To"};
        for (int i = 0; i < 3; ++i)
            if (!typed[i].isEmpty())
                fill("breakDialog", fields[i], qPrintable(typed[i]));
        QFETCH(QDateTime, savedFrom);
        QFETCH(QDateTime, savedTo);
        QCOMPARE(evaluate("breakDialog.get().ending.startsWith('Ends on')").toBool(), savedFrom.date() != savedTo.date());
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonObject saved = QJsonDocument::fromJson(m_server.writes[0].body).object();
        QTEST(QDateTime::fromString(saved["from"].toString(), Qt::ISODateWithMs).toLocalTime(), "savedFrom");
        QTEST(QDateTime::fromString(saved["to"].toString(), Qt::ISODateWithMs).toLocalTime(), "savedTo");
        QTRY_VERIFY(!evaluate("breakDialog.visible").toBool());
    }

    void aLengthIsAnEnd_data() {
        QTest::addColumn<QString>("typed");
        QTest::addColumn<QString>("ending");
        QTest::addColumn<int>("minutes");
        QTest::newRow("minutes") << "45m" << "Ends at 09:45, 45m" << 45;
        QTest::newRow("hours and minutes") << "1h30" << "Ends at 10:30, 1h 30m" << 90;
        QTest::newRow("hours") << "2h" << "Ends at 11:00, 2h 00m" << 120;
        QTest::newRow("no unit") << "45" << "" << 0;
    }

    void aLengthIsAnEnd() {
        QFETCH(QString, typed);
        QFETCH(QString, ending);
        QFETCH(int, minutes);
        const QDateTime start(QDate(2026, 1, 5), QTime(9, 0));
        evaluate(QString("breakDialog.get().addAt('%1', '%2')").arg(start.toUTC().toString(Qt::ISODate), start.addSecs(600).toUTC().toString(Qt::ISODate)));
        QTRY_VERIFY(evaluate("breakDialog.get().opened").toBool());
        type("call");
        fill("breakDialog", "To", qPrintable(typed));
        QCOMPARE(evaluate("breakDialog.get().ending").toString(), ending);
        press(Qt::Key_Return);
        if (minutes == 0) {
            QTest::qWait(60);
            QVERIFY(m_server.writes.isEmpty());
            evaluate("breakDialog.get().close()");
        } else {
            QTRY_COMPARE(m_server.writes.size(), 1);
            QCOMPARE(QDateTime::fromString(bodyOf(m_server.writes[0])["to"].toString(), Qt::ISODateWithMs), start.addSecs(minutes * 60).toUTC());
        }
        QTRY_VERIFY(!evaluate("breakDialog.visible").toBool());
    }

    void twoProjectsOfOneClientAreTwoRows() {
        const auto part = [](const char *from, const char *to, const char *project) {
            return QJsonObject{{"time", QString(from) + ":00"}, {"from", QString("2026-01-05T%1:00Z").arg(from)}, {"to", QString("2026-01-05T%1:00Z").arg(to)}, {"away", false}, {"app", "zed"}, {"bundleId", "zed"},
                {"domain", QJsonValue()}, {"detail", "cart.ts"}, {"category", "Code"}, {"client", "Globex"}, {"project", QLatin1String(project)}, {"assigned", true}, {"seconds", 600}};
        };
        m_server.addedTime = {part("10:00", "10:10", "Shop"), part("10:10", "10:20", "Shop"), part("10:20", "10:30", "Call")};
        openLog();
        evaluate("Api.changed()");
        QTRY_COMPARE(evaluate("view.log.filter(row => row.app === 'zed').map(row => row.project + row.seconds).join()").toString(), "Call600,Shop1200");
        m_server.addedTime = {};
        evaluate("Api.changed()");
        QTRY_VERIFY(!evaluate("view.log.some(row => row.app === 'zed')").toBool());
    }

    void onlyTimeFromABreakCanBeAwayAgain() {
        QJsonObject added{{"time", "09:40:00"}, {"from", "2026-01-05T09:40:00Z"}, {"to", "2026-01-05T09:50:00Z"}, {"away", false}, {"app", "Offline work"}, {"bundleId", "offline"}, {"domain", QJsonValue()},
            {"detail", "call"}, {"category", "Meetings"}, {"client", "Globex"}, {"assigned", true}, {"breakId", 21}, {"entryId", 21}, {"entryFrom", "2026-01-05T09:30:00Z"}, {"entryTo", "2026-01-05T10:00:00Z"}, {"seconds", 600}};
        m_server.addedTime = {added};
        openLog();
        evaluate("Api.changed()");
        QTRY_VERIFY(evaluate("view.log.some(row => row.entryId)").toBool());
        selectInLog("row.entryId");
        QVERIFY(!rowMenu().contains("Mark as away"));
        press(Qt::Key_Escape);
        QTRY_VERIFY(!evaluate("menu.visible").toBool());
        added["fromBreak"] = true;
        m_server.addedTime = {added};
        evaluate("Api.changed()");
        QTRY_VERIFY(evaluate("view.log.some(row => row.fromBreak)").toBool());
        selectInLog("row.entryId");
        QVERIFY(rowMenu().contains("Mark as away"));
        pressInRowMenu("Mark as away");
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/breaks/21");
        const QJsonObject away = bodyOf(m_server.writes[0]);
        QCOMPARE(away["from"].toString() + " " + away["to"].toString(), "2026-01-05T09:30:00Z 2026-01-05T10:00:00Z");
        QCOMPARE(away["blocks"][0]["from"].toString(), "2026-01-05T09:30:00Z");
        m_server.addedTime = {};
        evaluate("Api.changed(); Session.date = Session.today");
    }

    void aProjectChosenInTheChooserIsSent() {
        openLog();
        selectInLog("row.detail === 'notes' && !row.client");
        press(Qt::Key_C);
        choose("globex shop");
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonValue block = QJsonDocument::fromJson(m_server.writes[0].body)[0];
        QCOMPARE(block["client"].toString() + "/" + block["project"].toString(), "Globex/Shop");
        QTRY_VERIFY(evaluate("toast.message").toString().endsWith(QString::fromUtf8("counts for Globex · Shop")));
        QTRY_VERIFY(!evaluate("item.client").toBool());
        press(Qt::Key_1);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QVERIFY(QJsonDocument::fromJson(m_server.writes[1].body)[0]["project"].isNull());
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        type("shop");
        press(Qt::Key_Tab);
        press(Qt::Key_Space);
        QTest::qWait(60);
        QCOMPARE(evaluate("assignDialog.get().rule('x')").toMap().value("client").toString() + "/" + evaluate("assignDialog.get().rule('x')").toMap().value("project").toString(), "Globex/Shop");
        QTest::qWait(300);
        evaluate("assignDialog.get().close(); Session.date = Session.today");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void anEndAtTheStartIsRefused() {
        evaluate("breakDialog.get().addAt(new Date(2026, 0, 5, 9, 0).toISOString(), new Date(2026, 0, 5, 10, 0).toISOString())");
        QTRY_VERIFY(evaluate("breakDialog.get().opened").toBool());
        type("call");
        fill("breakDialog", "To", "09:00");
        press(Qt::Key_Return);
        QTest::qWait(60);
        QVERIFY(m_server.writes.isEmpty());
        evaluate("breakDialog.get().close()");
        QTRY_VERIFY(!evaluate("breakDialog.visible").toBool());
    }

    void aGroupShowsEachOfItsClients() {
        openLog();
        const QVariantList clients = evaluate("view.grouped([...Array(4).keys()].map(at => ({ from: String(at), to: String(at), time: '', seconds: 20, app: 'foot', client: at % 2 ? 'Globex' : null })))[0].clients").toList();
        QCOMPARE(clients, QVariantList({"Globex", ""}));
    }

    void theTimelineShowsAllSelectedRows() {
        openLog();
        selectInLog("row.client === 'Globex'");
        press(Qt::Key_X);
        selectInLog("row.from === '2026-01-05T07:00:00Z'");
        press(Qt::Key_X);
        QCOMPARE(evaluate("(() => { const find = item => { if (item.draggable) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(view) })().marked.map(range => range.from).sort().join()").toString(), "2026-01-05T07:00:00Z,2026-01-05T09:00:00Z");
        press(Qt::Key_Escape);
        evaluate("list.leave()");
    }

    void aZoomGoesToTimeAndNotToAnEmptyHour() {
        openLog();
        evaluate("list.leave(); view.toggleWhole()");
        QTest::mouseMove(m_window, QPoint(5, 5));
        QTest::qWait(60);
        for (int at = 0; at < 6; ++at)
            press(Qt::Key_Plus);
        const QString bar = "(function find(item) { for (const child of item.children) { if (child.laneOf && child.pieces) return child; const found = find(child); if (found) return found } return null })(view)";
        QTRY_COMPARE(evaluate(bar + ".hours").toReal(), 1);
        QVERIFY(evaluate(bar + ".pieces.some(" + bar + ".isInView)").toBool());
        evaluate(bar + ".clear()");
    }

    void anAwayBlockOpensItsBreak() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 0").toBool());
        QTest::qWait(60);
        QVERIFY(evaluate("(() => { const find = item => { if (item.away) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const block = find(view); block.click(); return block.summary.startsWith('Away ') })()").toBool());
        QTRY_VERIFY(evaluate("breakDialog.get().opened").toBool());
        QCOMPARE(evaluate("breakDialog.get().entry.breakId").toInt(), 5);
        evaluate("breakDialog.get().close()");
        QTRY_VERIFY(!evaluate("breakDialog.visible").toBool());
    }

    void draggingOnTheTimelineChoosesARange() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("list?.count > 1").toBool());
        QTest::qWait(100);
        const QPoint start = evaluate("(() => { const find = item => { if (item.draggable) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const bar = find(view); const at = bar.mapToItem(contentItem, bar.width * 0.3, bar.barsTop + 18); return Qt.point(at.x, at.y) })()").toPointF().toPoint();
        QTest::mousePress(m_window, Qt::LeftButton, {}, start);
        for (int step = 1; step <= 10; ++step)
            QTest::mouseMove(m_window, start + QPoint(step * 12, 0), 5);
        QTest::mouseRelease(m_window, Qt::LeftButton, {}, start + QPoint(120, 0));
        QTRY_VERIFY(evaluate("breakDialog.get().opened || assignDialog.get().opened && assignDialog.get().once").toBool());
        evaluate("breakDialog.get().close(); assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("breakDialog.visible || assignDialog.visible").toBool());
    }

    void aZoomedDragChoosesTheExactMinutes() {
        openLog();
        const QString bar = "(() => { const find = item => { if (item.draggable) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(view) })()";
        selectInLog("row.detail === 'notes' && !row.client");
        for (int i = 0; i < 3; ++i)
            press(Qt::Key_Plus);
        QTRY_COMPARE(evaluate(bar + ".hours").toReal(), 1);
        const auto pointAt = [&](const char *instant) {
            return evaluate(QString("(() => { const bar = %1; const at = bar.mapToItem(contentItem, bar.at(bar.hourOf('%2')), bar.barsTop + 18); return Qt.point(at.x, at.y) })()").arg(bar, instant)).toPointF().toPoint();
        };
        const QPoint start = pointAt("2026-01-05T07:41:00Z"), end = pointAt("2026-01-05T07:45:00Z");
        QVERIFY(end.x() - start.x() > 40);
        QTest::mousePress(m_window, Qt::LeftButton, {}, start);
        for (int step = 1; step <= 10; ++step)
            QTest::mouseMove(m_window, start + (end - start) * step / 10, 5);
        QTest::mouseRelease(m_window, Qt::LeftButton, {}, end);
        QTRY_VERIFY(evaluate("assignDialog.get().opened && assignDialog.get().once").toBool());
        QCOMPARE(evaluate("[assignDialog.get().item.from, assignDialog.get().item.to].join()").toString(), "2026-01-05T07:41:00.000Z,2026-01-05T07:45:00.000Z");
        QVERIFY(evaluate("Entries.canExcludeTime(assignDialog.get().item)").toBool());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        const QString place = evaluate("(bar => bar.from + ' ' + bar.hours)(" + bar + ")").toString();
        evaluate("Api.changed()");
        QTest::qWait(100);
        QCOMPARE(evaluate("(bar => bar.from + ' ' + bar.hours)(" + bar + ")").toString(), place);
        press(Qt::Key_W);
        QTRY_VERIFY(!evaluate(bar + ".isZoomed").toBool());
    }

    void aSelectedRowShowsAllItsTimeOnTheTimeline() {
        openLog();
        selectInLog("row.detail?.startsWith('Q3 plan')");
        QCOMPARE(evaluate("(() => { const find = item => { if (item.draggable) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(view) })().marked.map(range => range.from).join()").toString(), "2026-01-05T07:00:00Z,2026-01-05T07:50:00Z");
        press(Qt::Key_Escape);
        QCOMPARE(evaluate("(() => { const find = item => { if (item.draggable) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(view) })().marked.length").toInt(), 0);
    }

    void anAddedEntryIsChangedDeletedAndPutBack() {
        const auto part = [](const char *from, const char *to, const QJsonValue &client, int seconds) {
            return QJsonObject{{"time", "09:30:20"}, {"from", from}, {"to", to}, {"away", false}, {"app", "Offline work"}, {"bundleId", "offline"}, {"domain", QJsonValue()},
                {"detail", "call"}, {"category", "Meetings"}, {"client", client}, {"project", QJsonValue()}, {"assigned", true}, {"breakId", 21}, {"entryId", 21},
                {"entryFrom", "2026-01-05T09:30:20Z"}, {"entryTo", "2026-01-05T10:00:00Z"}, {"seconds", seconds}};
        };
        m_server.addedTime = {part("2026-01-05T09:30:20Z", "2026-01-05T09:40:00Z", "Globex", 580), part("2026-01-05T09:40:00Z", "2026-01-05T10:00:00Z", QJsonValue(), 1200)};
        openLog();
        evaluate("Api.changed()");
        QTRY_VERIFY(evaluate("view.log.some(row => row.entryId)").toBool());
        selectInLog("row.entryId && row.client");
        QVERIFY(!rowMenu().contains(QString::fromUtf8("Exclude this time…")));
        m_server.reads.clear();
        pressInRowMenu("Edit…");
        QTRY_VERIFY(evaluate("breakDialog.get().opened && breakDialog.get().editing").toBool());
        QCOMPARE(m_server.reads, QStringList());
        QCOMPARE(evaluate("breakDialog.get().entry.clients.join()").toString(), "Globex,");
        press(Qt::Key_End);
        press(Qt::Key_X);
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].method + m_server.writes[0].path, "PUT/api/clients/entries/21");
        const QJsonObject saved = QJsonDocument::fromJson(m_server.writes[0].body).object();
        QCOMPARE(saved["title"].toString(), "callx");
        QCOMPARE(saved["from"].toString(), "2026-01-05T09:30:20Z");
        QCOMPARE(saved["to"].toString(), "2026-01-05T10:00:00Z");
        QCOMPARE(saved["client"].toString(), "Globex");
        const auto undo = [this](int writes) {
            QTRY_VERIFY(!evaluate("breakDialog.visible").toBool());
            press(Qt::Key_Z, Qt::ControlModifier);
            QTRY_COMPARE(m_server.writes.size(), writes);
            QCOMPARE(m_server.writes.last().path, "/api/clients/entries/undo");
            const QJsonObject answer = QJsonDocument::fromJson(m_server.writes.last().body).object();
            QCOMPARE(answer["entries"][0]["title"].toString(), "call");
            QCOMPARE(answer["blocks"].toArray().size(), 1);
        };
        undo(2);
        selectInLog("row.entryId && row.client");
        QVERIFY(rowMenu().contains("Delete"));
        pressInRowMenu("Delete");
        QTRY_COMPARE(m_server.writes.size(), 3);
        QCOMPARE(m_server.writes[2].method + m_server.writes[2].path, "DELETE/api/clients/entries/21");
        QTRY_VERIFY(evaluate("toast.message").toString().startsWith(QString::fromUtf8("Deleted “call”")));
        undo(4);
    }

    void aBilledRowOffersNoCorrection() {
        m_server.billedPeriod = {{"id", 1}, {"client", "Globex"}, {"project", QJsonValue()}, {"fromDate", "2026-01-01"}, {"toDate", "2026-01-31"}, {"seconds", 7200}};
        openLog();
        evaluate("Settings.billing = true; Api.changed()");
        QTRY_COMPARE(evaluate("Session.billed.length").toInt(), 1);
        QTRY_VERIFY(evaluate("view.log.some(row => row.entryId && row.billed)").toBool());
        for (const char *row : {"row.entryId && row.client", "row.client && !row.entryId"}) {
            selectInLog(row);
            const QStringList labels = rowMenu();
            QVERIFY2(!labels.contains(QString::fromUtf8("Edit…")) && !labels.contains("Delete") && !labels.contains(QString::fromUtf8("Exclude this time…")), qPrintable(labels.join(", ")));
            QVERIFY(labels.contains("Billed. Reopen it in Billing to change it"));
            QCOMPARE(labels.filter(QRegularExpression("^Assign|^Not client work|^Follow")), QStringList());
            press(Qt::Key_Escape);
            QTRY_VERIFY(!evaluate("menu.visible").toBool());
        }
        for (const Qt::Key key : {Qt::Key_0, Qt::Key_A, Qt::Key_C, Qt::Key_Return}) {
            evaluate("toast.hide(); toast.message = ''");
            press(key);
            QCOMPARE(evaluate("toast.message").toString(), "This time is billed. Reopen its period in Clients, Billing to change it.");
        }
        QVERIFY(m_server.writes.isEmpty() && !evaluate("hasPopup").toBool());
        press(Qt::Key_X);
        selectInLog("row.detail === 'notes' && !row.client");
        press(Qt::Key_X);
        press(Qt::Key_0);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[0].body).array().size(), 1);
        QTRY_VERIFY(evaluate("toast.message").toString().endsWith("1 billed row was left out"));
        evaluate("Settings.billing = false");
        selectInLog("row.client && !row.entryId");
        const QStringList labels = rowMenu();
        QVERIFY2(labels.contains("Not client work") && labels.filter("Billed").isEmpty(), qPrintable(labels.join(", ")));
        press(Qt::Key_Escape);
        QTRY_VERIFY(!evaluate("menu.visible").toBool());
        press(Qt::Key_0);
        QTRY_COMPARE(m_server.writes.size(), 2);
        m_server.billedPeriod = {};
        m_server.addedTime = {};
        evaluate("Api.changed()");
        QTRY_COMPARE(evaluate("Session.billed.length").toInt(), 0);
    }

    void excludedTimeShowsItsEffectFirstAndComesBack() {
        openLog();
        selectInLog("row.client === 'Globex'");
        QVERIFY(rowMenu().contains(QString::fromUtf8("Exclude this time…")));
        m_server.reads.clear();
        pressInRowMenu("Exclude this time…");
        QTRY_COMPARE(evaluate("excludeDialog.get().seconds").toInt(), 1260);
        QCOMPARE(m_server.reads.filter("/api/clients/exclusions/preview?from=2026-01-05T09%3A00%3A00Z&to=2026-01-05T09%3A10%3A00Z").size(), 1);
        QVERIFY(m_server.writes.isEmpty());
        press(Qt::Key_H);
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].method + m_server.writes[0].path, "POST/api/clients/exclusions");
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[0].body).object(), (QJsonObject{{"from", "2026-01-05T09:00:00Z"}, {"to", "2026-01-05T09:10:00Z"}, {"reason", "h"}}));
        QTRY_VERIFY(!evaluate("excludeDialog.visible").toBool());
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(m_server.writes[1].method + m_server.writes[1].path, "DELETE/api/clients/exclusions/31");

        QCOMPARE(evaluate("(() => { const find = item => { if (item.draggable) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(view) })().owners.reduce((sum, entry) => sum + entry.seconds, 0)").toInt(), 4200);
        selectInLog("row.excluded");
        QVERIFY(evaluate("item === null").toBool());
        press(Qt::Key_1);
        QCOMPARE(rowMenu(), QStringList{"Restore"});
        press(Qt::Key_Escape);
        QTRY_VERIFY(!evaluate("menu.visible").toBool());
        m_server.reads.clear();
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 3);
        QCOMPARE(m_server.writes[2].method + m_server.writes[2].path, "DELETE/api/clients/exclusions/8");
        QTRY_VERIFY(m_server.reads.filter("/api/clients/log").size() > 0);
        QCOMPARE(m_server.reads.filter("/api/clients/log").size(), 1);
        QTRY_VERIFY(evaluate("toast.message").toString().endsWith("counts again"));
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 4);
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[3].body).object(), (QJsonObject{{"from", "2026-01-05T08:10:00Z"}, {"to", "2026-01-05T08:40:00Z"}, {"reason", "private"}}));
        QTRY_COMPARE(evaluate("Entries.exclusionPath(8)").toString(), "/api/clients/exclusions/31");
        evaluate("Session.date = Session.today");
    }

    void aKeyFirstShowsARowOutsideTheActivityList() {
        openLog();
        m_window->resize(1000, 460);
        QTest::qWait(100);
        evaluate("list.select(list.count - 1)");
        QTest::qWait(50);
        press(Qt::Key_PageUp);
        evaluate("list.positionViewAtBeginning()");
        press(Qt::Key_1);
        QTest::qWait(100);
        QVERIFY(m_server.writes.isEmpty());
        QVERIFY(evaluate("list.contentY").toReal() > 0);
        press(Qt::Key_1);
        QTRY_COMPARE(m_server.writes.size(), 1);
        evaluate("list.leave(); Session.date = Session.today");
        m_window->resize(1280, 860);
    }

    void marksEndWithTheirDayAndTheirPage() {
        const auto mark = [this] {
            QTRY_VERIFY(evaluate("list?.rows?.length > 0").toBool());
            QTest::qWait(60);
            press(Qt::Key_J);
            press(Qt::Key_X);
            QCOMPARE(evaluate("list.marks.items.length").toInt(), 1);
        };
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        mark();
        press(Qt::Key_Left);
        QTRY_VERIFY(evaluate("list?.rows?.length > 0").toBool());
        QCOMPARE(evaluate("list.marks.items.length").toInt(), 0);
        mark();
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QCOMPARE(evaluate("list.marks.items.length").toInt(), 0);
        evaluate("Session.date = Session.today");
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        evaluate("list.client = ''");
        mark();
        evaluate("view.span = 'week'");
        QCOMPARE(evaluate("list.marks.items.length").toInt(), 0);
        evaluate("view.span = 'month'");
    }

    void aRefusedTitleShowsTheReasonAndTheSavedTitle() {
        openLog();
        evaluate("view.selected = '09:00'");
        QTRY_VERIFY(evaluate("view.review !== undefined").toBool());
        evaluate("view.editTitle()");
        QTRY_VERIFY(m_window->property("typing").toBool());
        m_server.refusedPath = "/api/reviews";
        press(Qt::Key_X);
        QCOMPARE(evaluate("activeFocusItem.text").toString(), "Cart fixx");
        press(Qt::Key_Return);
        QTRY_COMPARE(evaluate("toast.message").toString(), "The session was not saved. Globex is locked");
        QCOMPARE(evaluate("activeFocusItem.text").toString(), "Cart fix");
        m_server.refusedPath.clear();
        evaluate("view.selected = ''; Session.date = Session.today");
        QCOMPARE(m_server.writes.size(), 1);
    }
};

std::unique_ptr<QObject> activityTests() { return std::make_unique<ActivityTests>(); }

#include "activity_tests.moc"

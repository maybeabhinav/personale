#include "api.h"
#include "app_test.h"

/** Keys that are never lost, waits that never look like an empty day, and a timeline that never shows the wrong owner. */
class TrustTests : public AppTest {
    Q_OBJECT

    void openItems(int count) {
        m_server.itemCount = count;
        m_server.owners.clear();
        evaluate("Session.date = Session.today; toast.history = []; Api.changed()");
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "review"));
        QTRY_COMPARE(evaluate("view?.queue?.length ?? 0").toInt(), count);
        evaluate("view.shown = ''; view.keepShown()");
        QTRY_VERIFY(evaluate("Session.quickClients.join() === 'Globex' && view.entry.detail === 'item 1'").toBool());
        QTest::qWait(60);
    }

    void closeItems() {
        m_server.itemCount = 0;
        m_server.owners.clear();
        evaluate("toast.history = []; toast.hide(); Given.changes = []; Api.changed()");
        QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
    }

    QStringList startsOfWrites() const {
        QStringList starts;
        for (const auto &write : m_server.writes)
            if (const QString start = QJsonDocument::fromJson(write.body)[0]["from"].toString(); !starts.contains(start))
                starts << start;
        return starts;
    }

    /** The texts that can be seen now. */
    QStringList seenTexts() {
        return evaluate("(() => { const found = []; const walk = item => { if (!item.visible || item.opacity === 0) return; if (typeof item.text === 'string') found.push(item.text); for (const child of item.children) walk(child) }; walk(contentItem); return found })()").toStringList();
    }

    static QJsonObject visit(const QTime &start, int seconds, const QJsonValue &client) {
        const QDateTime from(QDate(2026, 1, 5), start, QTimeZone::UTC);
        return {{"time", start.toString("HH:mm:ss")}, {"from", from.toString(Qt::ISODate)}, {"to", from.addSecs(seconds).toString(Qt::ISODate)}, {"away", false}, {"app", "zed"}, {"bundleId", "zed"},
            {"domain", QJsonValue()}, {"detail", "v" + start.toString("HHmmss")}, {"category", "Code"}, {"client", client}, {"assigned", false}, {"seconds", seconds}};
    }

    const QString m_bar = "(() => { const find = item => { if (item.draggable) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(view) })()";

    /** In a strip, or in the row of the timeline with this name. */
    QPoint pointAt(const char *instant, const char *lane = "") {
        return evaluate(QString("(() => { const bar = %1; const lane = Math.max(0, bar.lanes.findIndex(lane => lane.name === '%3')); const at = bar.mapToItem(contentItem, bar.at(bar.hourOf('%2')), bar.barsTop + lane * bar.pitch + bar.laneHeight / 2); return Qt.point(at.x, at.y) })()").arg(m_bar, instant, lane)).toPointF().toPoint();
    }

private slots:
    void tenFastKeysWithARefusedFourth() {
        openItems(10);
        m_server.brokenWrite = "\"from\":\"" + FakeServer::startOf(3).toUtf8();
        m_server.isSlow = true;
        for (int key = 0; key < 10; ++key)
            press(Qt::Key_1);
        QCOMPARE(evaluate("view.queue.length").toInt(), 0);
        QCOMPARE(evaluate("Api.writes").toInt(), 10);
        QTest::qWait(60);
        QVERIFY(seenTexts().contains(QString::fromUtf8("Saving 10 changes…")));
        QVERIFY(seenTexts().filter("Finished").isEmpty() && !evaluate("view.isDone").toBool());
        QCOMPARE(m_server.writes.size(), 1);

        m_server.release();
        QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
        QStringList expected;
        for (int item = 0; item < 10; ++item)
            expected << FakeServer::startOf(item);
        QCOMPARE(startsOfWrites(), expected);
        QCOMPARE(m_server.owners.size(), 9);
        QTRY_COMPARE(evaluate("view.queue.map(item => item.detail).join()").toString(), "item 4");
        QTest::qWait(60);
        QVERIFY(!evaluate("view.isDone").toBool() && seenTexts().filter("Finished").isEmpty());
        QCOMPARE(evaluate("view.bar.suggested.client").toString(), "Globex");
        QVERIFY(seenTexts().contains("Not saved for Globex. The server had an error."));
        QCOMPARE(evaluate("toast.message").toString(), QString::fromUtf8("Not saved: 10m of “item 4” today for Globex. The server had an error. It is back in the list. Enter on it tries again."));
        QCOMPARE(evaluate("toast.history.length").toInt(), 9);

        m_server.brokenWrite.clear();
        press(Qt::Key_Return);
        QTRY_VERIFY(seenTexts().contains("Finished"));
        QCOMPARE(m_server.owners.size(), 10);
        closeItems();
    }

    void anUndoTakesBackTheLastKeyWhileWritesWait() {
        openItems(4);
        m_server.isSlow = true;
        press(Qt::Key_1);
        press(Qt::Key_0);
        press(Qt::Key_1);
        press(Qt::Key_Z, Qt::ControlModifier);
        press(Qt::Key_Z, Qt::ControlModifier);
        QCOMPARE(evaluate("view.queue.map(item => item.detail).sort().join()").toString(), "item 2,item 3,item 4");
        QCOMPARE(evaluate("view.entry.detail").toString(), "item 2");
        press(Qt::Key_1);
        m_server.release();
        QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
        QCOMPARE(m_server.owners.keys(), (QStringList{FakeServer::startOf(0), FakeServer::startOf(1)}));
        QCOMPARE(m_server.owners[FakeServer::startOf(1)].toString(), "Globex");
        QTRY_COMPARE(evaluate("view.queue.map(item => item.detail).sort().join()").toString(), "item 3,item 4");
        QCOMPARE(evaluate("toast.history.length").toInt(), 2);
        closeItems();
    }

    void anOldListNeverBringsAnAssignedItemBack() {
        openItems(3);
        m_server.isSlow = true;
        evaluate("Api.refresh()");
        press(Qt::Key_1);
        QTRY_VERIFY(m_server.held.size() > 3);
        for (const auto &send : std::exchange(m_server.held, {}))
            send();
        for (int look = 0; look < 10; ++look) {
            QTest::qWait(10);
            QCOMPARE(evaluate("view.queue.map(item => item.detail).join()").toString(), "item 2,item 3");
        }
        m_server.release();
        QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
        QTest::qWait(60);
        QCOMPARE(evaluate("view.queue.map(item => item.detail).join()").toString(), "item 2,item 3");
        closeItems();
    }

    void aServerThatIsGoneGetsNoMoreWrites() {
        openItems(5);
        m_server.lostWrite = "\"from\":\"" + FakeServer::startOf(1).toUtf8();
        m_server.isSlow = true;
        for (int key = 0; key < 5; ++key)
            press(Qt::Key_1);
        m_server.release();
        QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
        QCOMPARE(startsOfWrites(), (QStringList{FakeServer::startOf(0), FakeServer::startOf(1)}));
        QTRY_COMPARE(evaluate("view.queue.length").toInt(), 4);
        QVERIFY2(evaluate("toast.message").toString().startsWith("4 changes are not saved: The connection to the server broke."), qPrintable(evaluate("toast.message").toString()));
        m_server.lostWrite.clear();
        QTRY_VERIFY(evaluate("Api.online").toBool());
        QTest::qWait(60);
        press(Qt::Key_Return, Qt::ShiftModifier);
        QTRY_COMPARE(m_server.owners.size(), 5);
        closeItems();
    }

    void aBreakInTheConnectionHasOneMessageAndOnlyTheSentWriteIsInDoubt() {
        QSignalSpy failures(Api::instance(), &Api::failed);
        m_server.lostWrite = "first";
        for (const char *name : {"first", "second", "third"})
            evaluate(QString("Api.send('PUT', '/api/categories/assign', { name: '%1' }, (ok, answer) => Session.summaries = Object.assign({}, Session.summaries, { ['lost %1']: answer.unsure }))").arg(name));
        QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
        m_server.lostWrite.clear();
        QCOMPARE(evaluate("['first', 'second', 'third'].map(name => Session.summaries['lost ' + name]).join()").toString(), "true,false,false");
        QCOMPARE(failures.size(), 1);
        QCOMPARE(evaluate("toast.message").toString(), "3 changes are not saved: The connection to the server broke. One of them was sent, so look if it was saved. Try again.");
        evaluate("Session.summaries = {}");
        QTRY_VERIFY(evaluate("Api.online").toBool());
        QTest::qWait(60);
    }

    void fastKeysOnTodayAndActivityTakeTheRowsThatAreShown() {
        openItems(6);
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("list?.rows?.length === 6").toBool());
        QTest::qWait(60);
        m_server.isSlow = true;
        press(Qt::Key_J);
        for (int key = 0; key < 3; ++key)
            press(Qt::Key_1);
        QCOMPARE(evaluate("list.rows.map(row => row.detail).join()").toString(), "item 4,item 5,item 6");
        QCOMPARE(evaluate("view.report.unmatchedSeconds + ' ' + view.report.clients[0].seconds").toString(), "1800 1800");
        m_server.release();
        QTRY_COMPARE(m_server.owners.size(), 3);

        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("list?.count === 6 && view.log[3].client === 'Globex'").toBool());
        QTest::qWait(60);
        m_server.isSlow = true;
        for (int row = 0; row < 3; ++row) {
            press(Qt::Key_J);
            press(Qt::Key_0);
        }
        QCOMPARE(evaluate("view.log.map(row => row.client).join()").toString(), "Internal,Internal,Internal,Globex,Globex,Globex");
        m_server.release();
        QTRY_COMPARE(m_server.owners.size(), 6);
        evaluate("list.leave()");
        closeItems();
    }

    void aPageThatWaitsNeverLooksEmptyOrComplete_data() {
        QTest::addColumn<QString>("page");
        for (const char *page : {"today", "activity", "clients", "rules", "focus", "insights", "settings", "categories", "review"})
            QTest::newRow(page) << page;
    }

    void aPageThatWaitsNeverLooksEmptyOrComplete() {
        QFETCH(QString, page);
        static const QRegularExpression untrue("(^|\\s)0m\\b|^Away|Nothing|Finished|Reviewed|All time is|No recorded|No clients yet|No focus sessions|No apps|No sessions|^Connected|Not connected|^Ready$|^Tracking \u00b7|only time set by hand",
                                               QRegularExpression::CaseInsensitiveOption);
        const QString url = "http://localhost:" + QString::number(m_server.serverPort());
        m_server.isSlow = true;
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page));
        if (page == "settings")
            evaluate("view.section = 'System'");
        evaluate(QString("Settings.serverUrl = '%1'").arg(url));
        for (const int wait : {30, 800}) {
            QTest::qWait(wait);
            QVERIFY2(seenTexts().filter(untrue).isEmpty(), qPrintable(seenTexts().filter(untrue).join(" | ")));
        }
        m_server.release();
        QTRY_VERIFY(!evaluate("!!view.isBlank").toBool());

        m_server.broken = true;
        evaluate("Settings.serverUrl = ''");
        QTest::qWait(400);
        const QStringList seen = seenTexts();
        QVERIFY2(seen.filter(untrue).isEmpty(), qPrintable(seen.filter(untrue).join(" | ")));
        QVERIFY2(!seen.filter(QRegularExpression("the database is not available")).isEmpty(), qPrintable(seen.join(" | ")));
        m_server.broken = false;
        evaluate("Api.refresh()");
        QTRY_VERIFY(!evaluate("!!view.isBlank").toBool());
        QTest::qWait(60);
    }

    void aServerErrorIsASentenceForTheOwner() {
        m_server.brokenWrite = "Other";
        evaluate("Apps.assignCategory({ app: 'foot', category: 'Code' }, 'Other')");
        QTRY_COMPARE(evaluate("toast.message").toString(), "The category was not changed. The server had an error. Try again.");
        m_server.brokenWrite.clear();
    }

    void aShortVisitIsNeverDrawnInTheColorOfItsNeighbour() {
        m_server.addedTime = {visit(QTime(10, 0), 3600, "Globex"), visit(QTime(11, 0), 30, "Acme"), visit(QTime(11, 0, 30), 3570, "Globex")};
        for (int at = 0; at < 180; ++at)
            m_server.addedTime << visit(QTime(13, 0).addSecs(at * 20), 20, at % 2 ? "Acme" : "Globex");
        openLog();
        evaluate("Api.changed()");
        QTRY_VERIFY(evaluate("view.log.length > 20 || view.recorded.length > 180").toBool());
        QTest::qWait(100);
        const auto pieceAt = [this](const char *instant, const char *lane = "") {
            return evaluate(QString("(bar => { const hour = bar.hourOf('%1'); const piece = bar.pieces.find(piece => bar.lanes[piece.lane].name === '%3' && piece.start <= hour && piece.end > hour); return !piece ? 'nothing' : piece.isMixed ? 'mixed' : piece.isCrowded ? 'visits' : piece.block.name })(%2)").arg(instant, m_bar, lane)).toString();
        };
        QCOMPARE(evaluate(m_bar + ".lanes.map(lane => lane.name).join()").toString(), "Globex,Acme,Unassigned,Away,Excluded");
        QVERIFY(evaluate(m_bar + ".lanes.every(lane => lane.blocks.length > 0 && lane.blocks.every(block => block.name === lane.name))").toBool());
        QCOMPARE(pieceAt("2026-01-05T10:30:00Z", "Globex") + pieceAt("2026-01-05T10:30:00Z", "Acme"), "Globexnothing");
        QCOMPARE(pieceAt("2026-01-05T11:00:15Z", "Acme"), "Acme");
        for (const char *lane : {"Globex", "Acme"})
            QCOMPARE(pieceAt("2026-01-05T13:30:10Z", lane), "visits");
        const QColor globex = evaluate("Session.clientColor('Globex')").value<QColor>();
        const auto hasGlobex = [&](const QPoint &middle, int half) {
            const QImage image = m_window->grabWindow();
            for (int y = middle.y() - half; y < middle.y() + half; ++y)
                if (image.pixelColor(middle.x(), y).rgb() == globex.rgb())
                    return true;
            return false;
        };
        QVERIFY(!hasGlobex(pointAt("2026-01-05T11:00:15Z", "Acme"), 11) && hasGlobex(pointAt("2026-01-05T10:30:00Z", "Globex"), 11));
        QCOMPARE(evaluate(m_bar + ".owners.find(entry => entry.name === 'Acme').seconds").toInt(), 1830);
        QCOMPARE(evaluate(m_bar + ".owners.find(entry => entry.name === 'Globex').seconds").toInt(), 9570);

        m_window->resize(470, 700);
        QTRY_COMPARE(evaluate(m_bar + ".lanes.length").toInt(), 1);
        QTest::qWait(100);
        QCOMPARE(pieceAt("2026-01-05T10:30:00Z"), "Globex");
        QCOMPARE(pieceAt("2026-01-05T11:30:00Z"), "Globex");
        QCOMPARE(pieceAt("2026-01-05T11:00:15Z"), "Acme");
        for (const char *instant : {"2026-01-05T13:00:30Z", "2026-01-05T13:30:10Z", "2026-01-05T13:59:30Z"})
            QCOMPARE(pieceAt(instant), "mixed");
        const QString wide = "JSON.stringify(" + m_bar + ".piecesOf([['a', 0, 1], ['b', 1, 1.0001], ['c', 1.0001, 1.0002], ['a', 1.0002, 2]].map(([owner, start, end]) => ({ start, end, block: { owner, name: owner, durationSeconds: 1 } })), 0).filter(piece => !piece.isCrowded).map(piece => [piece.start, piece.end]))";
        QCOMPARE(evaluate(wide).toString(), "[[0,1],[1.0002,2]]");
        QVERIFY(!hasGlobex(pointAt("2026-01-05T11:00:15Z"), 15));
    }

    /** Two hours of work that ended at 09:54 have most of the width at any time of the day. */
    void anEveningWithoutWorkDoesNotSqueezeTheMorning() {
        const auto hours = [this](double now, double first, double last) {
            return evaluate(QString("(bar => { const range = bar.fitted(%2, %3, %1); return range.start + ' ' + range.end })(%4)").arg(now).arg(first).arg(last).arg(m_bar)).toString();
        };
        QCOMPARE(hours(19.97, 3.9, 5.9), "3.75 6.4");
        QCOMPARE(hours(6.8, 3.9, 5.9), "3.75 7");
        QCOMPARE(hours(6.95, 3.9, 5.9), "3.75 6.4");
        QCOMPARE(hours(0, 3.9, 5.9), "3.75 6");
        QCOMPARE(hours(23.9, 23.4, 23.8), "23 24");
        for (double first = 0; first < 20; first += 0.07) {
            const QStringList range = hours(first + 4, first, first + 2).split(' ');
            QVERIFY(2 / (range[1].toDouble() - range[0].toDouble()) >= 0.7);
        }
    }

    void theTimelineFitsTheHoursWithTime() {
        const auto range = [this] { return evaluate("(bar => bar.clock(bar.from) + ' ' + bar.hours)(" + m_bar + ")").toString(); };
        const QString fitted = QDateTime(QDate(2026, 1, 5), QTime(7, 0), QTimeZone::UTC).toLocalTime().toString("HH:mm:ss") + " 7";
        QCOMPARE(range(), fitted);
        press(Qt::Key_W);
        QCOMPARE(range(), "04:00:00 24");
        press(Qt::Key_W);
        QCOMPARE(range(), fitted);
        press(Qt::Key_Minus);
        QCOMPARE(range(), "04:00:00 24");
        press(Qt::Key_Plus);
        QTRY_COMPARE(evaluate(m_bar + ".hours").toReal(), 12);
        press(Qt::Key_W);
        QTRY_COMPARE(evaluate(m_bar + ".hours").toReal(), 24);
        press(Qt::Key_W);
        QCOMPARE(range(), fitted);
    }

    void aMixedStretchIsNeverEditedAsOne() {
        const QPoint start = pointAt("2026-01-05T13:20:00Z"), end = pointAt("2026-01-05T13:40:00Z");
        QTest::mousePress(m_window, Qt::LeftButton, {}, start);
        for (int step = 1; step <= 10; ++step)
            QTest::mouseMove(m_window, start + (end - start) * step / 10, 5);
        QTest::mouseRelease(m_window, Qt::LeftButton, {}, end);
        QTRY_VERIFY(evaluate(m_bar + ".isZoomed").toBool());
        QVERIFY(!evaluate("assignDialog.visible || breakDialog.visible || !!item").toBool());
        press(Qt::Key_W);
        QTRY_VERIFY(!evaluate(m_bar + ".isZoomed").toBool());
        m_window->resize(1280, 860);
        QTRY_VERIFY(evaluate(m_bar + ".isLanes").toBool());
        QTest::qWait(60);

        QTest::mouseClick(m_window, Qt::LeftButton, {}, pointAt("2026-01-05T13:30:10Z", "Acme"));
        QTRY_VERIFY(evaluate(m_bar + ".isZoomed && " + m_bar + ".hours <= 4").toBool());
        press(Qt::Key_1);
        for (int zoom = 0; zoom < 3; ++zoom)
            press(Qt::Key_Plus);
        QTRY_COMPARE(evaluate(m_bar + ".hours").toReal(), 1);
        QTest::qWait(60);
        m_window->resize(470, 700);
        QTest::qWait(100);
        QTest::mouseClick(m_window, Qt::LeftButton, {}, pointAt("2026-01-05T13:30:10Z"));
        QTest::qWait(60);
        QVERIFY(evaluate("list.currentIndex < 0 && view.log.some(row => row.detail === 'v133000')").toBool());
        press(Qt::Key_1);
        QTest::qWait(60);
        QVERIFY(m_server.writes.isEmpty());
        m_window->resize(1280, 860);
        m_server.addedTime = {};
        evaluate("Session.date = Session.today; Api.changed()");
    }

    void theSmallestClientsShareOneRowUntilItIsOpened() {
        const QStringList clients{"Globex", "Acme", "Umbrella", "Initech", "Hooli", "Stark"};
        m_server.addedTime = {};
        for (int at = 0; at < clients.size(); ++at)
            m_server.addedTime << visit(QTime(10 + at, 0), 600 * (at + 1), clients[at]);
        openLog();
        evaluate("Api.changed()");
        const auto lanes = [this] { return evaluate(m_bar + ".lanes.map(lane => lane.name).join()").toString(); };
        QTRY_VERIFY(lanes().contains("2 more clients"));
        QVERIFY(!lanes().contains("Acme") && !lanes().contains("Globex") && lanes().endsWith(",2 more clients,Unassigned,Away,Excluded"));
        const QString rest = "(bar => bar.lanes.find(lane => lane.isMore))(" + m_bar + ")";
        QCOMPARE(evaluate(rest + ".seconds").toInt(), 600 + 600 + 1200);
        QCOMPARE(evaluate(rest + ".blocks.map(block => block.name + String(block.color === Session.clientColor(block.name))).join()").toString(), "Globextrue,Globextrue,Acmetrue");
        QTest::mouseClick(m_window, Qt::LeftButton, {}, evaluate(QString("(bar => { const at = bar.mapToItem(contentItem, 20, bar.barsTop + 4 * bar.pitch + 8); return Qt.point(at.x, at.y) })(%1)").arg(m_bar)).toPointF().toPoint());
        QTRY_VERIFY(lanes().contains("Globex") && lanes().contains("Acme") && lanes().contains("Show less"));
        QVERIFY(evaluate("view.lane === null").toBool());
        evaluate(m_bar + ".isOpen = false");
        m_server.addedTime = {};
        evaluate("Session.date = Session.today; Api.changed()");
    }

    void theAssignBarSendsTheSameFromEachPage_data() {
        QTest::addColumn<QString>("page");
        for (const char *page : {"today", "activity", "review"})
            QTest::newRow(page) << page;
    }

    void theAssignBarSendsTheSameFromEachPage() {
        QFETCH(QString, page);
        openItems(3);
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page));
        QTRY_VERIFY(evaluate("!view.isBlank && !!view.list").toBool());
        QTest::qWait(60);
        const auto choose = [&] {
            evaluate(page == "review" ? "view.shown = Rules.itemKey(view.queue.find(row => row.detail === 'item 2'))" : page == "today" ? "list.select(list.rows.findIndex(row => row.detail === 'item 2'))" : "list.select(view.log.findIndex(row => row.detail === 'item 2'))");
            QCOMPARE(evaluate("item?.detail ?? ''").toString(), "item 2");
        };
        choose();
        QCOMPARE(evaluate("view.bar.text").toString(), "Assign 10m today to");
        QStringList sent;
        const auto send = [&](Qt::Key key) {
            const int before = m_server.writes.size();
            press(key);
            QTRY_COMPARE(m_server.writes.size(), before + 1);
            sent << m_server.writes.last().path + ' ' + m_server.writes.last().body;
            press(Qt::Key_Z, Qt::ControlModifier);
            QTRY_COMPARE(m_server.writes.size(), before + 2);
            QTRY_COMPARE(evaluate("Api.writes").toInt(), 0);
            QTest::qWait(60);
            choose();
        };
        send(Qt::Key_1);
        send(Qt::Key_0);
        press(Qt::Key_A);
        QTRY_VERIFY(evaluate("view.bar.always && !!view.bar.rule").toBool());
        QTest::qWait(60);
        QVERIFY(seenTexts().contains("50m on 31 days") && seenTexts().contains("Assign always to"));
        send(Qt::Key_1);
        static QStringList first;
        if (first.isEmpty())
            first = sent;
        QCOMPARE(sent, first);
        QVERIFY(sent[0].startsWith("/api/clients/blocks") && sent[2].startsWith("/api/clients/rules"));
        m_server.rules = {m_server.rules.first()};
        if (page == "activity")
            evaluate("list.leave()");
        closeItems();
    }
};

std::unique_ptr<QObject> trustTests() { return std::make_unique<TrustTests>(); }

#include "trust_tests.moc"

#include "app_test.h"

/** The server says that something changed. The app then asks for the live data only. */
class LiveTests : public AppTest {
    Q_OBJECT

    int reads(const char *path) const { return m_server.reads.count(path); }

    void waitForPush() {
        QTRY_VERIFY(evaluate("Api.isLive").toBool());
        QTRY_COMPARE(m_server.openListeners(), 1);
        QTest::qWait(1100);
        m_server.reads.clear();
    }

private slots:
    void aChangeAsksOnceForTheLiveDataOnly() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        waitForPush();
        QCOMPARE(m_server.listenerCount, 1);
        m_server.current = {{"detail", "globex cart"}};
        m_server.push();
        QTRY_COMPARE(evaluate("Tracking.current.detail").toString(), "globex cart");
        QTest::qWait(1200);
        QCOMPARE(reads("/api/clients/current"), 1);
        QCOMPARE(m_server.reads.size(), QSet<QString>(m_server.reads.cbegin(), m_server.reads.cend()).size());
        QCOMPARE(reads("/api/clients/rules") + reads("/api/categories") + reads("/api/clients/names"), 0);
    }

    void theReturnToTheWindowLoadsNothingAgainWhileTheServerPushes() {
        waitForPush();
        evaluate("Api.poll()");
        settle();
        m_server.reads.clear();
        evaluate("refresh()");
        settle();
        QCOMPARE(m_server.reads, QStringList());
        m_server.hasPush = false;
        m_server.dropListeners();
        QTRY_VERIFY(!evaluate("Api.isLive").toBool());
        evaluate("refresh()");
        settle();
        QVERIFY(reads("/api/clients/current") > 0 && reads("/api/clients/rules") > 0);
        m_server.hasPush = true;
        QTRY_VERIFY(evaluate("Api.isLive").toBool());
    }

    /** The setup is the only one that uses it, on a day without time. */
    void theTimeOfThirtyDaysIsAskedOnlyWhereItIsUsed() {
        const auto asked = [this] { return m_server.reads.filter("unmatchedLimit=0").size(); };
        m_server.reads.clear();
        evaluate("Api.changed()");
        settle();
        QCOMPARE(asked(), 0);
        m_server.isEmpty = true;
        serverChanged();
        QCOMPARE(asked(), 1);
        evaluate("Session.show('clients'); Api.changed()");
        settle();
        QCOMPARE(asked(), 1);
    }

    void tenChangesInASecondAskTwice() {
        waitForPush();
        for (int change = 0; change < 10; ++change) {
            m_server.push();
            QTest::qWait(20);
        }
        QTest::qWait(1500);
        QCOMPARE(reads("/api/clients/current"), 2);
    }

    void aReadFromBeforeAChangeIsFollowedByAnother() {
        waitForPush();
        m_server.heldPath = "/api/clients/current";
        evaluate("Api.refreshLive()");
        QTRY_COMPARE(m_server.held.size(), 1);
        m_server.heldPath.clear();
        m_server.current = {{"detail", "globex later"}};
        m_server.push();
        settle();
        m_server.held.takeFirst()();
        QTRY_COMPARE(evaluate("Tracking.current.detail").toString(), "globex later");
    }

    void aWriteDuringAPushKeepsItsResult() {
        const int before = m_server.rules.size();
        waitForPush();
        const QString report = evaluate("Session.range('/api/clients/report', Session.date, Session.date, { unmatchedLimit: 100 })").toString();
        m_server.heldPath = report;
        m_server.push();
        QTRY_COMPARE(m_server.held.size(), 1);
        m_server.heldPath.clear();
        m_server.isAssigned = true;
        evaluate("Api.send('POST', '/api/clients/rules', [{ client: 'Globex', keyword: 'late' }])");
        QTRY_COMPARE(evaluate("view.report.unmatchedSeconds").toInt(), 0);
        m_server.held.takeFirst()();
        for (int look = 0; look < 12; ++look) {
            settle();
            QCOMPARE(evaluate("view.report.unmatchedSeconds").toInt(), 0);
        }
        m_server.isAssigned = false;
        while (m_server.rules.size() > before)
            m_server.rules.removeLast();
        evaluate("Api.changed()");
        QTRY_COMPARE(evaluate("view.report.unmatchedSeconds").toInt(), 3600);
    }

    /** A read during a write can hold it already, and then the app would count it twice. */
    void aChangeWaitsUntilTheWritesAreDone() {
        waitForPush();
        m_server.isSlow = true;
        evaluate("Api.send('POST', '/api/clients/rules', [{ client: 'Globex', keyword: 'late' }])");
        QTRY_COMPARE(m_server.writes.size(), 1);
        m_server.push();
        QTest::qWait(1300);
        QCOMPARE(m_server.reads, QStringList());
        m_server.release();
        QTRY_VERIFY(reads("/api/clients/current") > 0);
        QTRY_COMPARE(evaluate("Session.clientRules.length").toInt(), 2);
    }

    void aHiddenWindowHasNoConnection() {
        waitForPush();
        m_window->hide();
        QTRY_COMPARE(m_server.openListeners(), 0);
        QVERIFY(!evaluate("Api.isLive").toBool());
        const int made = m_server.listenerCount;
        QTest::qWait(1200);
        QCOMPARE(m_server.listenerCount, made);
        m_window->show();
        QTRY_COMPARE(m_server.openListeners(), 1);
        QCOMPARE(m_server.listenerCount, made + 1);
        m_window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(m_window));
    }

    void withoutAPushTheAppPollsAndComesBack() {
        waitForPush();
        evaluate("Api.poll(); Api.poll()");
        settle();
        QVERIFY(reads("/api/clients/current") <= 1);

        m_server.hasPush = false;
        m_server.dropListeners();
        QTRY_VERIFY(!evaluate("Api.isLive").toBool());
        m_server.reads.clear();
        for (int look = 1; look <= 2; ++look) {
            evaluate("Api.poll()");
            QTRY_COMPARE(reads("/api/clients/current"), look);
            settle();
        }
        QVERIFY(evaluate("Api.online").toBool());

        m_server.hasPush = true;
        m_server.current = {{"detail", "globex missed"}};
        QTRY_VERIFY(evaluate("Api.isLive").toBool());
        QTRY_COMPARE(evaluate("Tracking.current.detail").toString(), "globex missed");
    }

    void anotherAddressGetsTheConnection() {
        waitForPush();
        FakeServer other;
        evaluate(QString("Settings.serverUrl = 'http://127.0.0.1:%1'").arg(other.serverPort()));
        QTRY_COMPARE(other.openListeners(), 1);
        QTRY_COMPARE(m_server.openListeners(), 0);
        evaluate("Settings.serverUrl = ''");
        QTRY_COMPARE(m_server.openListeners(), 1);
        QTRY_COMPARE(other.openListeners(), 0);
        QTRY_VERIFY(!evaluate("view.isBlank").toBool());
    }
};

std::unique_ptr<QObject> liveTests() { return std::make_unique<LiveTests>(); }

#include "live_tests.moc"

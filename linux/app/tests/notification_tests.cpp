#include "app_test.h"

/** Counts what Desktop.notify is asked to show. The bus is cut off, so nothing leaves the test. */
class NotificationTests : public AppTest {
    Q_OBJECT
    QObject *m_desktop = nullptr;
    std::unique_ptr<QSignalSpy> m_sent;

    void run(int secondsAgo) {
        m_server.focusId += 1;
        m_server.focusEndedAt = {};
        m_server.focusStartedAt = QDateTime::currentDateTimeUtc().addSecs(-secondsAgo);
        serverChanged();
        QTRY_COMPARE(evaluate("FocusTimer.running?.id ?? 0").toInt(), m_server.focusId);
    }

    void end(const char *status) {
        m_server.focusSessions = {m_server.focusSession(status)};
        m_server.focusStartedAt = {};
        QTest::qWait(60);
        evaluate("Api.refreshLive()");
        QTRY_VERIFY(!evaluate("FocusTimer.active").toBool());
        QTest::qWait(100);
    }

    void hideWithSession() {
        evaluate("close()");
        QTRY_VERIFY(!m_window->isVisible());
        QTest::qWait(60);
    }

private slots:
    void init() {
        AppTest::init();
        m_desktop = m_engine->singletonInstance<QObject *>("Personale", "Desktop");
        QVERIFY(m_desktop);
        m_sent = std::make_unique<QSignalSpy>(m_desktop, SIGNAL(notified(QString, QString)));
        QVERIFY(m_sent->isValid());
        QTRY_VERIFY(evaluate("FocusTimer.isKnown").toBool());
        evaluate("FocusTimer.hasFocus = false; Settings.focusHintSeen = true");
    }

    void cleanup() {
        m_server.focusStartedAt = {};
        m_server.focusEndedAt = {};
        m_server.focusSessions = {};
        m_server.brokenRead.clear();
        evaluate("leaving = false; quitting = false; show(); requestActivate(); Api.refresh()");
        QTRY_VERIFY(!evaluate("FocusTimer.active").toBool());
        AppTest::cleanup();
    }

    void aFullSessionIsAnnouncedOnceWithoutItsWords() {
        run(1500);
        end("completed");
        QCOMPARE(m_sent->size(), 1);
        QCOMPARE(m_sent->at(0), (QVariantList{"Focus session finished", "25 min recorded."}));
        evaluate("Api.refresh(); Api.refreshLive()");
        QTest::qWait(100);
        QCOMPARE(m_sent->size(), 1);
    }

    void aWindowInUseShowsTheEndItself() {
        evaluate("FocusTimer.hasFocus = true");
        run(1500);
        end("completed");
        QCOMPARE(m_sent->size(), 0);
        QCOMPARE(evaluate("toast.message").toString(), "Focus session finished. 25 min recorded.");
    }

    void anEarlyEndAndADiscardAreSilent() {
        run(600);
        end("completed");
        run(1500);
        end("discarded");
        run(600);
        evaluate("FocusTimer.end(false)");
        m_server.focusStartedAt = {};
        QTRY_VERIFY(!evaluate("FocusTimer.active || FocusTimer.ending").toBool());
        QTest::qWait(60);
        QCOMPARE(m_sent->size(), 0);
    }

    void aReplacedSessionIsSilent() {
        run(1500);
        m_server.focusSessions = {m_server.focusSession("completed")};
        run(10);
        QTest::qWait(100);
        QCOMPARE(m_sent->size(), 0);
    }

    void aSleepPastTheEndIsSilent() {
        run(1500 + 3600);
        m_server.focusEndedAt = QDateTime::currentDateTimeUtc().addSecs(-3600);
        end("completed");
        QCOMPARE(m_sent->size(), 0);
    }

    void aSessionOfAnotherServerIsNeverAnnounced() {
        run(1500);
        m_server.focusSessions = {m_server.focusSession("completed")};
        m_server.focusStartedAt = {};
        evaluate(QString("Settings.serverUrl = 'http://localhost:%1'").arg(m_server.serverPort()));
        QTRY_VERIFY(evaluate("FocusTimer.isKnown && !FocusTimer.active").toBool());
        QTest::qWait(150);
        QCOMPARE(m_sent->size(), 0);
        evaluate("Settings.serverUrl = ''");
        QTRY_VERIFY(evaluate("FocusTimer.isKnown").toBool());
        QTest::qWait(100);
        QCOMPARE(m_sent->size(), 0);
    }

    void aHiddenWindowExitsWhenTheResultCannotBeRead() {
        run(1500);
        hideWithSession();
        QVERIFY(!evaluate("leaving").toBool());
        m_server.brokenRead = "/api/pomodoro?";
        end("completed");
        QVERIFY(evaluate("leaving").toBool());
        QCOMPARE(m_sent->size(), 0);
    }

    void aHiddenWindowExitsWhenTheServerNeverAnswersAgain() {
        run(1500 + 117);
        hideWithSession();
        m_server.brokenRead = "/api/pomodoro";
        QVERIFY(!evaluate("leaving").toBool());
        QTRY_VERIFY(evaluate("leaving").toBool());
        QCOMPARE(m_sent->size(), 0);
    }

    void theHintAboutTheHiddenWindowIsGivenOnce() {
        evaluate("Settings.focusHintSeen = false");
        run(60);
        hideWithSession();
        QTRY_COMPARE(m_sent->size(), 1);
        QCOMPARE(m_sent->at(0).at(0).toString(), "Focus continues");
        evaluate("show()");
        hideWithSession();
        QTest::qWait(60);
        QCOMPARE(m_sent->size(), 1);
    }

    void aWindowClosedAfterARemoteEndLeavesWithoutAWord() {
        evaluate("Settings.focusHintSeen = false");
        run(60);
        m_server.focusStartedAt = {};
        hideWithSession();
        QTRY_VERIFY(evaluate("leaving").toBool());
        QCOMPARE(m_sent->size(), 0);
    }
};

std::unique_ptr<QObject> notificationTests() { return std::make_unique<NotificationTests>(); }

#include "notification_tests.moc"

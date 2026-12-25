#include "app_test.h"
#include "desktop.h"

class StartTests : public AppTest {
    Q_OBJECT

private slots:
    void eachPathIsRequestedOnceAtStart() {
        QTRY_VERIFY(evaluate("Session.clientsReady && !view.isBlank").toBool());
        QVERIFY(m_server.reads.contains("/api/tracking/state"));
        const qsizetype later = m_server.reads.indexOf(QRegularExpression("/api/(categories|clients/projects|clients/billed|tracking-rules|tracking/state|settings/billing|.*unmatchedLimit=0)$"));
        QVERIFY2(later > 0 && later <= 8, qPrintable(m_server.reads.join('\n')));
        QVERIFY(m_server.reads.filter("/api/clients/apps").isEmpty());
        QVERIFY(m_server.reads.filter("from=" + evaluate("Session.lastYear().from").toString()).isEmpty());
        QCOMPARE(m_server.billingSwitch, QStringList());
        QCOMPARE(m_server.reads.size(), QSet<QString>(m_server.reads.cbegin(), m_server.reads.cend()).size());
    }

    /** The clock goes from 2 to 3 on 29 March and from 3 to 2 on 25 October. */
    void theDayBeginsAtTheHourOfTheWallClock() {
        const QByteArray zone = qgetenv("TZ");
        const auto dayIn = [this](const char *name, const char *instant) {
            qputenv("TZ", name);
            tzset();
            evaluate("Date.timeZoneUpdated()");
            return evaluate(QString("Session.dayOf('%1')").arg(instant)).toString();
        };
        for (const auto &[name, instant, day] : {std::tuple{"Europe/Berlin", "2026-03-29T01:59:59Z", "2026-03-28"}, {"Europe/Berlin", "2026-03-29T02:00:00Z", "2026-03-29"}, {"Europe/Berlin", "2026-03-29T02:59:00Z", "2026-03-29"},
                 {"Europe/Berlin", "2026-10-25T02:30:00Z", "2026-10-24"}, {"Europe/Berlin", "2026-10-25T03:00:00Z", "2026-10-25"}, {"Asia/Kolkata", "2026-03-28T22:29:59Z", "2026-03-28"}, {"Asia/Kolkata", "2026-03-28T22:30:00Z", "2026-03-29"}})
            QCOMPARE(dayIn(name, instant), day);
        zone.isNull() ? qunsetenv("TZ") : qputenv("TZ", zone);
        tzset();
        evaluate("Date.timeZoneUpdated(); Session.tick()");
    }

    /** The place of a moment is the time since the start of its day. Two hours of 25 October have the same name, and a day can have 23, 24 or 25. */
    void eachMomentOfADayHasItsOwnPlace() {
        const QByteArray zone = qgetenv("TZ");
        qputenv("TZ", "Europe/Berlin");
        tzset();
        evaluate("Date.timeZoneUpdated(); Session.tick()");
        const auto spans = [this](const char *from, const char *to) {
            return evaluate(QString("(() => { const log = [{ from: '%1', to: '%2', away: true, seconds: 600 }]; const bar = Qt.createComponent('qrc:/Personale/DayTimeline.qml').createObject(contentItem, { log: log, isWhole: true });"
                                    "const span = bar.spanOf(log[0].from, log[0].to); const found = [span.start.toFixed(2), span.end.toFixed(2), bar.hours, bar.timeAt(span.start), bar.timeAt(span.end)].join(' '); bar.destroy(); return found })()").arg(from, to)).toString();
        };
        QStringList found;
        for (const auto &[from, to] : {std::pair{"2026-10-20T02:00:00Z", "2026-10-21T02:00:00Z"}, {"2026-10-25T00:30:00Z", "2026-10-25T00:45:00Z"}, {"2026-10-25T01:30:00Z", "2026-10-25T01:45:00Z"},
                 {"2026-10-25T00:50:00Z", "2026-10-25T01:10:00Z"}, {"2026-03-28T03:00:00Z", "2026-03-29T02:00:00Z"}})
            found << spans(from, to);
        zone.isNull() ? qunsetenv("TZ") : qputenv("TZ", zone);
        tzset();
        evaluate("Date.timeZoneUpdated(); Session.tick()");
        QCOMPARE(found, (QStringList{"0.00 24.00 24 04:00 04:00", "22.50 22.75 25 02:30 02:45", "23.50 23.75 25 02:30 02:45", "22.83 23.17 25 02:50 02:10", "0.00 23.00 23 04:00 04:00"}));
    }

    void appsArriveFromALateIndexAndAreKnownAtTheNextStart() {
        const QString folder = QStandardPaths::writableLocation(QStandardPaths::ApplicationsLocation);
        QVERIFY(folder.startsWith(m_config.path()) && QDir().mkpath(folder));
        QFile file(folder + "/dev.acme.Notes.desktop");
        QVERIFY(file.open(QIODevice::WriteOnly) && file.write("[Desktop Entry]\nName=Acme Notes\nIcon=" + m_config.filePath("systemctl").toUtf8() + "\nCategories=Office;\n") > 0);
        file.close();
        const QVariantMap known{{"name", "Acme Notes"}, {"icon", m_config.filePath("systemctl")}, {"category", "Writing"}};
        {
            Desktop desktop;
            QSignalSpy changed(&desktop, &Desktop::applicationsChanged);
            QCOMPARE(desktop.app("dev.acme.Notes", "", 0)["icon"].toString(), QString());
            QTRY_VERIFY(changed.size() == 1 && desktop.known());
            QCOMPARE(desktop.app("dev.acme.Notes", "", 1), known);
        }
        Desktop next;
        QSignalSpy changed(&next, &Desktop::applicationsChanged);
        QCOMPARE(next.app("dev.acme.Notes", "", 0), known);
        QTRY_VERIFY(next.known());
        QCOMPARE(changed.size(), 0);
        QVERIFY(file.remove());
    }

    void everyPageLoadsWithoutWarnings_data() {
        QTest::addColumn<QString>("page");
        for (const char *page : {"today", "activity", "clients", "rules", "focus", "insights", "settings", "categories", "review"})
            QTest::newRow(page) << page;
    }

    void everyPageLoadsWithoutWarnings() {
        QFETCH(QString, page);
        for (const QSize size : {QSize(1280, 860), QSize(420, 700)}) {
            m_window->resize(size);
            QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page));
            QTRY_COMPARE(m_window->property("page").toString(), page);
            settle();
            QVERIFY2(evaluate("view.contentItem ? view.contentItem.children[0].width <= view.width : true").toBool(), "page is wider than the window");
        }
    }

    void aSettingIsSavedAndUsedInRequests() {
        evaluate("Settings.dayStartHour = 6");
        QFile file(m_config.filePath("personale/settings.json"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        QCOMPARE(QJsonDocument::fromJson(file.readAll())["dayStartHour"].toInt(), 6);
        QVERIFY(evaluate("Session.day('/x')").toString().contains("dayStartHour=6"));
    }

    void privateWindowsAreCountedOrNotRecorded() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "settings"));
        evaluate("view.section = 'Privacy'");
        const auto pick = [this](Qt::Key key) {
            settle();
            evaluate("(() => { const find = item => { if (item.visible && item.Accessible?.name === 'Private windows' && item.popup) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; find(view).forceActiveFocus(Qt.TabFocusReason) })()");
            press(key);
            settle();
            return QJsonDocument::fromJson(savedSettings())["privateWindows"].toString();
        };
        QVERIFY(shownTexts().contains("Count without title"));
        QCOMPARE(pick(Qt::Key_Down), "skip");
        QVERIFY(shownTexts().contains("Do not record"));
        QCOMPARE(pick(Qt::Key_Up), "count");
    }

    void theOldSwitchForDesktopColorsStillCounts() {
        QFile file(m_config.filePath("personale/settings.json"));
        QVERIFY(file.open(QIODevice::WriteOnly) && file.write(R"({"desktopColors":true})") > 0);
        file.close();
        evaluate("Settings.reload()");
        QCOMPARE(evaluate("Settings.appearance").toString(), "desktop");
        evaluate("Settings.appearance = 'dark'");
        QCOMPARE(evaluate("Settings.appearance").toString(), "dark");
    }

    void aNarrowPageHasAtMostTwoRowsAboveItsContent() {
        m_window->resize(470, 700);
        for (const char *page : {"today", "activity", "clients", "rules", "focus", "insights", "settings", "categories", "review"}) {
            QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page));
            settle();
            const QString wide = evaluate("(() => { const find = item => { if (item.isStacked !== undefined && item.isTimed !== undefined) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const header = find(view); const right = Math.max(...[...header.children].filter(child => child.visible).map(child => child.x + child.width)); return header.height + ' ' + (right <= header.width + 9) })()").toString();
            QVERIFY2(wide.section(' ', 0, 0).toDouble() <= 76 && wide.endsWith("true"), qPrintable(QString(page) + " " + wide));
        }
    }

    void aBrokenSettingsFileIsNeverOverwritten() {
        const QByteArray broken = R"({"ignoredApps":["vault"],"dayStartHour":6,})";
        QFile file(m_config.filePath("personale/settings.json"));
        QVERIFY(file.open(QIODevice::WriteOnly) && file.write(broken) == broken.size());
        file.close();
        evaluate("Settings.focusMinutes = 50");
        QVERIFY(file.open(QIODevice::ReadOnly));
        QCOMPARE(file.readAll(), broken);
        file.close();
        QVERIFY(!evaluate("Settings.problem").toString().isEmpty());
        QCOMPARE(evaluate("Settings.focusMinutes").toInt(), 25);

        QVERIFY(file.open(QIODevice::WriteOnly) && file.write(R"({"ignoredApps":["vault"],"idleMinutes":null})") > 0);
        file.close();
        evaluate("Settings.focusMinutes = 50");
        QVERIFY(evaluate("Settings.problem").toString().isEmpty());
        QCOMPARE(evaluate("Settings.ignoredApps[0]").toString(), "vault");
        QCOMPARE(evaluate("Settings.idleMinutes").toInt(), 3);
    }

    void theAppRecoversWhenTheServerReturns() {
        const QString url = evaluate("Api.baseUrl").toString();
        evaluate("toast.show('x', done => done(true)); Settings.serverUrl = 'http://127.0.0.1:1'");
        QTRY_VERIFY(!evaluate("Api.online").toBool());
        evaluate("Settings.serverUrl = ''");
        QTRY_VERIFY(evaluate("Api.online").toBool());
        QCOMPARE(evaluate("Api.baseUrl").toString(), url);
        QCOMPARE(evaluate("toast.history.length").toInt(), 0);
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 0").toBool());
    }

    void aServerErrorIsShownAndNotAnEmptyPage() {
        m_server.broken = true;
        evaluate("Session.date = '2026-01-02'");
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("unreachable.visible").toBool());
        QVERIFY(evaluate("unreachable.detail").toString().contains("database"));
        m_server.broken = false;
        serverChanged();
        QTRY_VERIFY(!evaluate("unreachable.visible").toBool());
    }

    void cardsNeverOverlapOrLeaveThePage_data() {
        QTest::addColumn<QString>("page");
        for (const char *page : {"today", "activity", "clients", "rules", "focus", "insights", "settings", "review"})
            QTest::newRow(page) << page;
    }

    void cardsNeverOverlapOrLeaveThePage() {
        QFETCH(QString, page);
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page));
        QTRY_COMPARE(m_window->property("page").toString(), page);
        for (const QSize size : {QSize(2560, 1440), QSize(1920, 1080), QSize(1280, 860), QSize(1000, 700), QSize(420, 700)}) {
            m_window->resize(size);
            settle();
            const QString wrong = evaluate(R"((() => {
                const cards = []
                const outside = []
                const walk = item => {
                    if (!item.visible) return
                    if (item.actions !== undefined && item.hint !== undefined) {
                        const at = item.mapToItem(view, 0, 0)
                        cards.push({ name: item.title, x: at.x, y: at.y, w: item.width, h: item.height })
                        const inside = child => {
                            if (!child.visible || child.opacity === 0) return
                            const right = child.mapToItem(item, child.width, 0).x
                            if (child.text && right > item.width + 1) outside.push(child.text + ' leaves ' + item.title)
                            for (const next of child.children) inside(next)
                        }
                        inside(item)
                        return
                    }
                    for (const child of item.children) walk(child)
                }
                walk(view)
                const wrong = cards.filter(card => card.x < 0 || card.x + card.w > view.width + 1).map(card => card.name + ' leaves the page')
                for (const a of cards) for (const b of cards)
                    if (a !== b && a.x + 1 < b.x + b.w && b.x + 1 < a.x + a.w && a.y + 1 < b.y + b.h && b.y + 1 < a.y + a.h) wrong.push(a.name + ' covers ' + b.name)
                return cards.length === 0 ? 'no cards' : [...wrong, ...outside].join(', ')
            })())").toString();
            QVERIFY2(wrong.isEmpty(), qPrintable(QString::number(size.width()) + ": " + wrong));
        }
    }

    void anAnswerFromBeforeAWriteNeverReplacesTheStateAfterIt() {
        const QString path = "/api/clients/rules";
        settle();
        QCOMPARE(evaluate("Session.clientRules.length").toInt(), m_server.rules.size());
        m_server.reads.clear();
        m_server.heldPath = path;
        evaluate("Api.refresh()");
        evaluate("Api.refresh()");
        QTRY_COMPARE(m_server.held.size(), 1);
        m_server.heldPath.clear();
        const int before = m_server.rules.size();
        evaluate("Api.send('POST', '/api/clients/rules', [{ client: 'Late', keyword: 'late' }])");
        QTRY_COMPARE(evaluate("Session.clientRules.length").toInt(), before + 1);
        m_server.held.takeFirst()();
        settle();
        QCOMPARE(evaluate("Session.clientRules.length").toInt(), before + 1);
        QCOMPARE(m_server.reads.count(path), 2);
        m_server.rules.removeLast();
        evaluate("Api.changed()");
        QTRY_COMPARE(evaluate("Session.clientRules.length").toInt(), before);
    }

    void aHiddenPageAsksOnceWhenItIsShownAgain() {
        const auto overviews = [this] { return m_server.reads.filter("/api/insights/overview").size(); };
        const auto open = [this](const char *page) {
            QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page));
            settle();
        };
        open("insights");
        open("today");
        m_server.reads.clear();
        evaluate("Api.refresh()");
        evaluate("Api.refreshLive()");
        evaluate("Api.changed()");
        settle();
        QVERIFY(!m_server.reads.isEmpty());
        QCOMPARE(overviews(), 0);
        open("insights");
        QCOMPARE(overviews(), 1);
        open("today");
        m_server.reads.clear();
        open("insights");
        open("today");
        QCOMPARE(m_server.reads, QStringList());
    }

    void anAnswerThatArrivesWhileThePageIsHiddenConfirmsIt() {
        const auto open = [this](const char *page) { QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page)); };
        open("review");
        open("today");
        evaluate("Session.date = '2026-01-07'");
        QTRY_VERIFY(evaluate("view.isConfirmed ?? !view.isBlank").toBool());
        settle();
        evaluate("Api.changed()");
        open("review");
        evaluate("Session.date = '2026-01-07'");
        QVERIFY(!evaluate("view.isConfirmed").toBool());
        open("today");
        evaluate("Session.date = '2026-01-07'");
        settle();
        evaluate("Session.show('review')");
        QVERIFY(evaluate("view.isConfirmed").toBool());
        evaluate("Session.date = Session.today");
        open("today");
    }

    void theSnapshotIsPrivateAndBelongsToOneServerAndVersion() {
        const QString path = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + "/snapshot";
        const QString server = evaluate("Api.baseUrl").toString();
        QVERIFY(path.startsWith(m_config.path()));
        settle();
        evaluate("Api.changed()");
        QTRY_VERIFY(!QFile::exists(path));
        QTRY_VERIFY(QFile::exists(path));
        QCOMPARE(QFile::permissions(path) & ~(QFile::ReadUser | QFile::WriteUser), QFile::ReadOwner | QFile::WriteOwner);
        Snapshot snapshot;
        const Snapshot::Answers answers = snapshot.load(server);
        QVERIFY(answers.contains("/api/clients/names"));
        for (const QString &saved : answers.keys())
            QVERIFY2(!saved.contains("/current") && !saved.contains("/pomodoro") && !saved.contains("/browsers") && !saved.contains("/backup"), qPrintable(saved));
        QVERIFY(snapshot.load("http://elsewhere").isEmpty());
        QVERIFY(!QFile::exists(path));
        snapshot.save(server, answers);
        QCoreApplication::setApplicationVersion("newer");
        QVERIFY(snapshot.load(server).isEmpty());
        QVERIFY(!QFile::exists(path));
        QCoreApplication::setApplicationVersion("test");
    }

    void aSnapshotIsShownWithItsTimeWhenTheServerIsDown() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        settle();
        const QString report = evaluate("Session.range('/api/clients/report', Session.date, Session.date, { unmatchedLimit: 100 })").toString();
        const QString server = "http://127.0.0.1:1";
        const QDateTime at = QDateTime::currentDateTime().addSecs(-60);
        Snapshot snapshot;
        snapshot.save(server, {{"/api/clients/rules", {R"([{"id":1,"client":"Saved","keyword":"saved"}])", at}},
            {report, {R"({"totalSeconds":60,"clients":[],"unmatchedSeconds":60,"unmatched":[]})", at}},
            {evaluate("Session.day('/api/clients/log')").toString(), {"[]", at}},
            {"/api/pomodoro/active", {R"({"id":7,"status":"running","startedAt":"2026-01-05T09:00:00Z","targetSeconds":1500})", at}}});
        QVERIFY(!snapshot.load(server).isEmpty());
        evaluate("Settings.serverUrl = 'http://127.0.0.1:1'");
        QCOMPARE(evaluate("Session.clientRules[0].client").toString(), "Saved");
        QCOMPARE(evaluate("view.total").toInt(), 60);
        QVERIFY(!evaluate("FocusTimer.active").toBool());
        QTRY_VERIFY(!evaluate("Api.online").toBool());
        QVERIFY(evaluate("trackingBar.notice !== null").toBool());
        QVERIFY(evaluate("trackingBar.age").toString().contains(at.toString("HH:mm")));
        QVERIFY(!evaluate("unreachable.visible").toBool());
        evaluate("Settings.serverUrl = ''");
        QTRY_VERIFY(evaluate("Api.online && trackingBar.notice === null && Session.clientRules[0].client === 'Globex'").toBool());
    }

    void rowsAreInsertedOnceAndUpdatedInPlace() {
        const auto row = [](const char *key, int value) { return QVariant(QVariantMap{{"key", key}, {"value", value}}); };
        Rows rows;
        rows.setProperty("keys", QStringList{"key"});
        QSignalSpy inserted(&rows, &Rows::rowsInserted), removed(&rows, &Rows::rowsRemoved), moved(&rows, &Rows::rowsMoved), changed(&rows, &Rows::dataChanged);
        rows.setItems({row("a", 1), row("b", 1), row("c", 1)});
        QCOMPARE(inserted.size(), 1);
        rows.setItems({row("a", 1), row("b", 2), row("c", 1)});
        QCOMPARE(changed.size(), 1);
        QCOMPARE(inserted.size() + removed.size() + moved.size(), 1);
        const QVariantList mixed{row("new", 1), row("c", 1), row("a", 1), row("a", 3), row("d", 1)};
        rows.setItems(mixed);
        QCOMPARE(rows.items(), mixed);
        QCOMPARE(removed.size(), 1);
        QCOMPARE(moved.size(), 1);
        rows.setItems({});
        QCOMPARE(rows.rowCount(), 0);
    }
};

std::unique_ptr<QObject> startTests() { return std::make_unique<StartTests>(); }

#include "start_tests.moc"

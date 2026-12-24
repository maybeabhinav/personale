#include <QClipboard>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlExpression>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QUrlQuery>
#include <QtQml/qqmlextensionplugin.h>
#include <QtTest>

#include "icons.h"
#include "rows.h"
#include "snapshot.h"

Q_IMPORT_QML_PLUGIN(PersonalePlugin)

namespace {

QStringList warnings;

void collectWarnings(QtMsgType type, const QMessageLogContext &, const QString &message) {
    if (type != QtDebugMsg && type != QtInfoMsg)
        warnings << message;
}

class FakeServer : public QTcpServer {
public:
    struct Request {
        QString method, path;
        QByteArray body;
    };
    QList<Request> writes;
    QStringList reads;
    QString heldPath;
    QList<std::function<void()>> held;
    QDateTime focusStartedAt;
    QByteArray reviewKey = "k";
    QByteArray newItem;
    bool hasShortVisits = false;
    bool isAssigned = false;
    bool broken = false;
    QString refusedPath;
    QString takenWord = "notes";
    QJsonObject notes;
    QString lineCurrency;
    QJsonArray addedTime;
    QJsonArray billingRows;
    QJsonArray billingClients;
    QJsonArray billingTotals;
    QJsonObject billedPeriod;
    QJsonArray rules{QJsonObject{{"id", 1}, {"client", "Globex"}, {"keyword", "globex"}}};

    FakeServer() {
        listen(QHostAddress::LocalHost);
        connect(this, &QTcpServer::newConnection, this, [this] {
            QTcpSocket *socket = nextPendingConnection();
            connect(socket, &QTcpSocket::readyRead, this, [this, socket] { read(socket); });
        });
    }

private:
    void read(QTcpSocket *socket) {
        QByteArray data = socket->property("data").toByteArray() + socket->readAll();
        const int head = data.indexOf("\r\n\r\n");
        static const QRegularExpression length("content-length: (\\d+)", QRegularExpression::CaseInsensitiveOption);
        const int size = head < 0 ? 0 : length.match(QString::fromLatin1(data.left(head))).captured(1).toInt();
        if (head < 0 || data.size() < head + 4 + size) {
            socket->setProperty("data", data);
            return;
        }
        socket->setProperty("data", QByteArray());
        const QList<QByteArray> line = data.left(data.indexOf("\r\n")).split(' ');
        const Request request{line[0], line[1], data.mid(head + 4, size)};
        const QByteArray body = broken ? QByteArray(R"({"message":"the database is not available"})") : answer(request);
        const bool isRefused = request.method != "GET" && !refusedPath.isEmpty() && request.path.startsWith(refusedPath);
        const QByteArray reply = QByteArray(broken ? "HTTP/1.1 500 Error" : isRefused ? "HTTP/1.1 409 Conflict" : "HTTP/1.1 200 OK") + "\r\nContent-Type: application/json\r\nContent-Length: "
                                 + QByteArray::number(body.size()) + "\r\n\r\n" + body;
        if (request.method == "GET")
            reads << request.path;
        if (request.method == "GET" && request.path == heldPath)
            held << [socket = QPointer(socket), reply] { if (socket) socket->write(reply); };
        else
            socket->write(reply);
    }

    QByteArray answer(const Request &request) {
        const QString path = request.path.section('?', 0, 0);
        if (request.method != "GET" && path != "/api/clients/rules/preview")
            writes << request;
        if (request.method != "GET" && !refusedPath.isEmpty() && request.path.startsWith(refusedPath))
            return R"({"status":409,"message":"Globex is billed"})";
        if (path == "/api/clients/timesheet/note") {
            const QJsonObject note = QJsonDocument::fromJson(request.body).object();
            notes[note["date"].toString()] = note["note"].toString().isEmpty() ? QJsonValue() : note["note"];
        }
        if (path == "/api/clients/rules") {
            if (request.method == "POST") {
                QJsonObject rule = QJsonDocument::fromJson(request.body).array().first().toObject();
                rule["id"] = 2;
                rules << rule;
            }
            return QJsonDocument(rules).toJson();
        }
        if (path == "/api/clients/rules/preview") {
            QJsonArray answers;
            for (const QJsonValue &rule : QJsonDocument::fromJson(request.body)["rules"].toArray()) {
                const QString keyword = rule["keyword"].toString();
                answers << QJsonObject{{"keyword", keyword}, {"seconds", keyword == "Studio Northwind" ? 9000 : 3000},
                    {"movedSeconds", keyword == takenWord ? 1800 : 0}, {"movedFrom", keyword == takenWord ? QJsonArray{"Acme"} : QJsonArray{}}, {"days", 31}};
            }
            return QJsonDocument(answers).toJson();
        }
        if (path == "/api/clients/report" && isAssigned)
            return R"({"totalSeconds":7200,"clients":[{"client":"Globex","project":null,"seconds":7200,"percent":100}],"unmatchedSeconds":0,"unmatched":[]})";
        if (path == "/api/clients/report")
            return R"({"totalSeconds":7200,"clients":[{"client":"Globex","project":null,"seconds":3600,"percent":50}],
                "unmatchedSeconds":)" + QByteArray(hasShortVisits ? "3690" : "3600") + R"(,"unmatched":[)" + newItem + R"(
                {"app":"firefox","bundleId":"firefox","domain":null,"detail":"Q3 plan - Studio Northwind - 3 new items — Firefox","category":"Code","seconds":3000},
                {"app":"foot","bundleId":"foot","domain":null,"detail":"notes","category":"Code","seconds":600})"
                + QByteArray(hasShortVisits ? R"(,{"app":"mpv","bundleId":"mpv","domain":null,"detail":"clip","category":"Code","seconds":90})" : "") + "]}";
        if (path == "/api/clients/apps")
            return R"([{"app":"firefox","bundleId":"firefox","domain":"github.com","category":"Code","seconds":3600},
                {"app":"foot","bundleId":"foot","domain":null,"category":"Other","seconds":3600}])";
        if (path == "/api/stats/sessions")
            return R"([{"name":"Code","startTime":"09:00","endTime":"10:30","startedAt":"2026-01-05T09:00:00Z","endedAt":"2026-01-05T10:30:00Z","durationSeconds":5400,"apps":[
                {"appName":"foot","bundleId":"foot","category":"Code","totalSeconds":5400,"percent":100}],
                "categories":[],"topDomains":[{"domain":"github.com","seconds":60}]}])";
        if (path == "/api/clients/current")
            return R"({"app":"foot","bundleId":"foot","domain":null,"detail":"globex api","category":"Code","client":"Globex","project":null,"ruleId":1,"keyword":"globex","lastDate":null,"seconds":0})";
        if (path == "/api/clients/profiles")
            return R"([{"client":"Globex","rate":80,"monthlyHours":60,"archived":false}])";
        if (path == "/api/clients/statement") {
            const QUrlQuery query(QUrl(request.path));
            const double tax = query.queryItemValue("taxPercent").toDouble();
            const double rate = query.hasQueryItem("rate") ? query.queryItemValue("rate").toDouble() : 80;
            const auto line = [&](const char *date, const QJsonValue &project, const QJsonArray &texts, double hours, double amount) {
                return QJsonObject{{"date", date}, {"project", project}, {"seconds", 3700}, {"hours", hours}, {"rate", rate}, {"amount", amount},
                    {"descriptions", texts}, {"note", notes.value(date)}, {"raw", false}};
            };
            QJsonObject second = line("2026-01-06", "Shop", {"Shop"}, 0.44, 33.33);
            if (!lineCurrency.isEmpty())
                second["currency"] = lineCurrency;
            return QJsonDocument(QJsonObject{{"client", query.queryItemValue("client")}, {"from", query.queryItemValue("from")}, {"to", query.queryItemValue("to")},
                {"rounding", query.queryItemValue("rounding").toInt()}, {"taxPercent", tax}, {"currency", "CHF"}, {"rate", rate}, {"uniformRate", true}, {"billedId", billedPeriod.value("id")},
                {"lines", QJsonArray{line("2026-01-05", QJsonValue(), {"Cart fix", "Call, \"launch\""}, 1.11, 77.77), second}},
                {"seconds", 7400}, {"hours", 1.57}, {"net", 111.12}, {"tax", tax ? 21.07 : 0}, {"gross", tax ? 132.19 : 111.12}, {"missing", 0}}).toJson();
        }
        if (path == "/api/clients/billing")
            return QJsonDocument(QJsonObject{{"unassignedSeconds", 5400}, {"rows", billingRows}, {"clients", billingClients}, {"totals", billingTotals}}).toJson();
        if (path == "/api/clients/billed" && request.method == "GET")
            return QJsonDocument(billedPeriod.isEmpty() ? QJsonArray() : QJsonArray{billedPeriod}).toJson();
        if (path == "/api/invoices/4/page")
            return R"({"page":"<h1>Invoice 2026-08</h1>"})";
        if (path == "/api/clients/days")
            return QJsonDocument(QJsonArray{QJsonObject{{"date", QDate::currentDate().toString(Qt::ISODate)}, {"client", "Globex"}, {"project", QJsonValue()}, {"seconds", 3600}}}).toJson();
        if (path == "/api/clients/billed" && request.method == "POST")
            return R"({"id":3,"client":"Globex","fromDate":"2026-01-01","toDate":"2026-01-31","seconds":3600})";
        if (path == "/api/invoices")
            return request.method == "POST" ? R"({"id":4,"number":"2026-08","client":"Globex"})" : R"([{"id":3,"number":"2026-07","client":"Globex","project":null,"fromDate":"2025-12-01","toDate":"2025-12-31","issuedOn":"2026-01-02","dueOn":"2026-01-16","net":100,"tax":19,"currency":"NOK","billedId":1,"paidOn":null,"canceled":false}])";
        if (path == "/api/clients/entries")
            return R"({"ids":[1],"breaks":[],"blocks":[]})";
        if (path.startsWith("/api/clients/entries/"))
            return R"({"ids":[],"breaks":[],"blocks":[{"from":"2026-01-05T09:30:00Z","to":"2026-01-05T09:40:00Z","client":"Globex"}],
                "entries":[{"id":21,"title":"call","from":"2026-01-05T09:30:20Z","to":"2026-01-05T10:00:00Z"}]})";
        if (path == "/api/clients/exclusions/preview")
            return R"({"seconds":1260,"billed":false})";
        if (path == "/api/clients/exclusions")
            return R"({"id":31,"from":"2026-01-05T09:00:00Z","to":"2026-01-05T09:10:00Z","reason":null,"seconds":1260})";
        if (path == "/api/clients/timesheet/day")
            return R"([{"client":"Globex","project":"Shop","seconds":3000,"note":null,"descriptions":["secret title"],"raw":true,"billed":false},
                {"client":"Globex","project":null,"seconds":600,"note":null,"descriptions":["old"],"raw":false,"billed":true}])";
        if (path == "/api/clients/log") {
            const auto entry = [](const char *from, const char *to, const char *app, const char *detail, int seconds) {
                return QJsonObject{{"time", QString(from) + ":00"}, {"from", QString("2026-01-05T%1:00Z").arg(from)}, {"to", QString("2026-01-05T%1:00Z").arg(to)},
                    {"assigned", false}, {"away", false}, {"app", app}, {"bundleId", app}, {"domain", QJsonValue()}, {"detail", QString::fromUtf8(detail)},
                    {"category", "Code"}, {"client", QJsonValue()}, {"seconds", seconds}};
            };
            const char *plan = "Q3 plan - Studio Northwind - 3 new items — Firefox";
            QJsonArray log;
            if (!isAssigned)
                log = {entry("07:00", "07:40", "firefox", plan, 2400), entry("07:40", "07:50", "foot", "notes", 600), entry("07:50", "08:00", "firefox", plan, 600)};
            if (hasShortVisits && !isAssigned)
                log << entry("08:00", "08:01", "mpv", "clip", 45) << entry("08:10", "08:11", "mpv", "clip", 45);
            QJsonObject excluded = entry("08:20", "08:40", "", "private", 1200);
            excluded["excluded"] = true;
            excluded["exclusionId"] = 8;
            log << excluded;
            for (const QJsonValue &row : QJsonDocument::fromJson(R"([{"time":"09:00:00","from":"2026-01-05T09:00:00Z","to":"2026-01-05T09:10:00Z","assigned":false,"away":false,"app":"foot","bundleId":"foot","domain":null,"detail":"notes","category":"Code","client":"Globex","seconds":600},
                {"time":"09:10:00","from":"2026-01-05T09:10:00Z","to":"2026-01-05T09:20:00Z","assigned":false,"away":true,"app":null,"bundleId":null,"domain":null,"detail":null,"category":null,"client":null,"breakId":5,"seconds":600}])").array())
                log << row;
            for (const QJsonValue &row : std::as_const(addedTime))
                log << row;
            for (QJsonValueRef row : log)
                if (QJsonObject entry = row.toObject(); !billedPeriod.isEmpty() && entry["client"].toString() == "Globex") {
                    entry["billed"] = true;
                    row = entry;
                }
            return QJsonDocument(log).toJson();
        }
        if (path == "/api/clients/activities")
            return R"([{"app":"foot","bundleId":"foot","domain":null,"detail":"globex api","category":"Code","client":"Globex","project":null,"ruleId":1,"keyword":"globex","seconds":3600}])";
        if (path == "/api/reviews")
            return R"([{"blockKey":")" + reviewKey + R"(","startTime":"09:00","endTime":"10:30","title":"Cart fix","description":null}])";
        if (path == "/api/categories")
            return R"([{"name":"Code","focus":true},{"name":"Other","focus":false}])";
        if (path == "/api/pomodoro" && focusStartedAt.isValid())
            return QJsonDocument(QJsonArray{QJsonObject{{"id", 7}, {"goal", "Write"}, {"status", "running"},
                {"startedAt", focusStartedAt.toString(Qt::ISODateWithMs)}, {"targetSeconds", 1500}, {"durationSeconds", 0}}}).toJson();
        if (path == "/api/activity/current")
            return R"({"app":"foot","category":"Code"})";
        if (path == "/api/stats/range")
            return R"({"days":[{"date":"2026-01-05","totalTrackedSeconds":3600,"categories":[{"category":"Code","seconds":3600}]}]})";
        if (path == "/api/insights/overview")
            return R"({"daysWithData":1,"totalTrackedSeconds":7200,"totalProductiveSeconds":3600,"totalContextSwitches":4,
                "heatmap":[{"weekday":1,"hour":9,"productiveSeconds":3600,"totalSeconds":3600}],
                "dayOfWeek":[{"weekday":1,"avgProductiveSeconds":3600,"avgTotalSeconds":7200,"days":1}],
                "dailyTrend":[{"date":"2026-01-05","productiveSeconds":3600,"totalSeconds":7200}],
                "topDistractions":[{"appName":"Slack","bundleId":"Slack","category":"Other","totalSeconds":60,"sessionCount":1}],
                "longestFocusSessions":[{"date":"2026-01-05","startTime":"09:00","endTime":"10:00","durationSeconds":3600,"category":"Code","label":"foot"}],
                "categoryBreakdown":[{"category":"Code","totalSeconds":3600,"percent":50}],
                "categoryBreakdownPriorPeriod":[{"category":"Code","totalSeconds":3600,"percent":40}]})";
        return "[]";
    }
};

} // namespace

class AppTests : public QObject {
    Q_OBJECT

    QTemporaryDir m_config;
    FakeServer m_server;
    std::unique_ptr<QQmlApplicationEngine> m_engine;
    QQuickWindow *m_window = nullptr;

    void press(Qt::Key key, Qt::KeyboardModifiers modifiers = Qt::NoModifier) { QTest::keyClick(m_window, key, modifiers); }

    QVariant evaluate(const QString &expression) {
        QQmlExpression query(QQmlEngine::contextForObject(m_window), m_window, expression);
        return query.evaluate();
    }

    void openReview() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "review"));
        QTRY_VERIFY(evaluate("!!view?.queue && !view.isBlank").toBool());
        evaluate("view.passed = []; view.shown = ''; view.keepShown()");
        QTRY_VERIFY(evaluate("view.isDone || view.entryKey !== ''").toBool());
    }

    QStringList shownTexts() {
        return evaluate("(() => { const found = []; const walk = item => { if (!item.visible) return; if (typeof item.text === 'string') found.push(item.text); for (const child of item.children) walk(child) }; walk(view); return found })()").toStringList();
    }

    static QJsonObject billingRow(const char *client, const QJsonValue &project, double hours, double amount, const char *currency) {
        return {{"client", client}, {"project", project}, {"seconds", 7200}, {"hours", hours}, {"rate", 70}, {"currency", currency}, {"amount", amount},
            {"lines", 2}, {"missing", 1}, {"billed", QJsonValue()}, {"billedParts", QJsonArray()}, {"invoice", QJsonValue()}};
    }

    void openBilling(const QJsonArray &rows, const QJsonArray &totals) {
        m_server.billingRows = rows;
        m_server.billingTotals = totals;
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "billing"));
        QTest::qWait(60);
        evaluate("Api.changed()");
        QTRY_VERIFY(!evaluate("view.isBlank").toBool());
        QTRY_COMPARE(evaluate("view.billing.rows.length").toInt(), rows.size());
        QTest::qWait(60);
    }

    QStringList menuLabels() { return evaluate("chooser.get().options.map(option => option.label)").toStringList(); }

    QStringList rowMenu() {
        press(Qt::Key_M);
        const bool isOpen = QTest::qWaitFor([this] { return evaluate("menu.get().opened").toBool(); });
        return isOpen ? evaluate("(() => { const found = []; const walk = item => { if (!item.visible) return; if (item.swatch !== undefined) found.push(item.text); for (const child of item.children) walk(child) }; walk(menu.get().contentItem); return found })()").toStringList() : QStringList();
    }

    void pressInRowMenu(const char *label) {
        for (int i = 0; i < 14 && evaluate("activeFocusItem.text").toString() != QString::fromUtf8(label); ++i)
            press(Qt::Key_Down);
        press(Qt::Key_Return);
        QTRY_VERIFY(!evaluate("menu.visible").toBool());
    }

    void openLog() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        evaluate("Session.date = '2026-01-05'");
        QTRY_VERIFY(evaluate("list?.count > 1").toBool());
        QTest::qWait(60);
    }

    void selectInLog(const QString &condition) {
        evaluate(QString("list.select(view.log.findIndex(row => %1))").arg(condition));
        QTest::qWait(20);
    }

    QStringList takeCommands() {
        QFile file(m_config.filePath("commands"));
        const QString text = file.open(QIODevice::ReadOnly) ? QString::fromUtf8(file.readAll()) : QString();
        return text.split('\n', Qt::SkipEmptyParts).filter(QRegularExpression("^(?!systemctl --user show)"));
    }

    void openMenuOf(int row) {
        evaluate(QString("list.select(%1)").arg(row));
        press(Qt::Key_M);
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
    }

    void closeMenu() {
        evaluate("chooser.get().close()");
        QTRY_VERIFY(!evaluate("chooser.visible").toBool());
    }

    void click(const char *name) {
        QTest::qWait(80);
        const QPointF at = evaluate(QString("(() => { const find = item => { if (item.visible && item.text === '%1' && (item.cursorPosition !== undefined || item.iconSpace !== undefined)) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const item = find(timesheet.get().contentItem); const at = item.mapToItem(null, item.width / 2, item.height / 2); return Qt.point(at.x, at.y) })()").arg(name)).toPointF();
        QTest::mouseClick(m_window, Qt::LeftButton, {}, at.toPoint());
    }

    void openTimesheet() {
        evaluate("timesheet.get().show('Globex', undefined, '2026-01-01', '2026-01-31', 'January 2026', false)");
        QTRY_COMPARE(evaluate("timesheet.get().rows.length").toInt(), 2);
        QTest::qWait(100);
    }

    void closeTimesheet() {
        evaluate("timesheet.get().close()");
        QTRY_VERIFY(!evaluate("timesheet.visible").toBool());
    }

    void type(const char *text) {
        for (const char letter : QByteArray(text))
            QTest::keyClick(m_window, letter);
    }

    void serverChanged() {
        QTest::qWait(60);
        evaluate("Api.refresh()");
    }

private slots:
    void initTestCase() {
        qputenv("XDG_CONFIG_HOME", m_config.path().toUtf8());
        qputenv("XDG_CACHE_HOME", m_config.filePath("cache").toUtf8());
        qputenv("PERSONALE_BASE_URL", "http://127.0.0.1:" + QByteArray::number(m_server.serverPort()));
        for (const char *name : {"systemctl", "systemd-run"}) {
            QFile program(m_config.filePath(name));
            QVERIFY(program.open(QIODevice::WriteOnly) && program.write("#!/bin/sh\necho \"$(basename \"$0\") $*\" >> \"$(dirname \"$0\")/commands\"\n[ ! -e \"$0.broken\" ] || { echo \"no user bus\" >&2; exit 1; }\n") > 0);
            program.setPermissions(QFile::ReadOwner | QFile::ExeOwner);
        }
        qputenv("PATH", m_config.path().toUtf8() + ":" + qgetenv("PATH"));
        QQuickStyle::setStyle("Basic");
        qInstallMessageHandler(collectWarnings);
        m_engine = std::make_unique<QQmlApplicationEngine>();
        m_engine->addImageProvider("icon", new Icons);
        m_engine->load(QUrl("qrc:/Personale/Main.qml"));
        QVERIFY2(!m_engine->rootObjects().isEmpty(), qPrintable(warnings.join('\n')));
        m_window = qobject_cast<QQuickWindow *>(m_engine->rootObjects().constFirst());
        m_window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(m_window));
    }

    void init() {
        warnings.clear();
        m_server.writes.clear();
    }

    void eachPathIsRequestedOnceAtStart() {
        QTRY_VERIFY(evaluate("Session.clientsReady && FocusTimer.ready && !view.isBlank").toBool());
        QTest::qWait(200);
        QVERIFY(m_server.reads.size() > 10);
        QCOMPARE(m_server.reads.size(), QSet<QString>(m_server.reads.cbegin(), m_server.reads.cend()).size());
    }

    void cleanup() { QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n'))); }

    void everyPageLoadsWithoutWarnings_data() {
        QTest::addColumn<QString>("page");
        for (const char *page : {"today", "activity", "clients", "billing", "focus", "insights", "settings", "categories", "review"})
            QTest::newRow(page) << page;
    }

    void everyPageLoadsWithoutWarnings() {
        QFETCH(QString, page);
        for (const QSize size : {QSize(1280, 860), QSize(420, 700)}) {
            m_window->resize(size);
            QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page));
            QTRY_COMPARE(m_window->property("page").toString(), page);
            QTest::qWait(120);
            QVERIFY2(evaluate("view.contentItem ? view.contentItem.children[0].width <= view.width : true").toBool(), "page is wider than the window");
        }
        m_window->resize(1280, 860);
    }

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

    void aSettingIsSavedAndUsedInRequests() {
        evaluate("Settings.dayStartHour = 6");
        QFile file(m_config.filePath("personale/settings.json"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        QCOMPARE(QJsonDocument::fromJson(file.readAll())["dayStartHour"].toInt(), 6);
        QVERIFY(evaluate("Session.day('/x')").toString().contains("dayStartHour=6"));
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
        evaluate("Settings.focusMinutes = 25");
        evaluate("Settings.ignoredApps = []");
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

    void aRuleIsSavedOnlyAfterItsFiguresAreShown() {
        openReview();
        QVERIFY(evaluate("item.detail").toString().startsWith("Q3 plan"));
        QVERIFY(!evaluate("view.always").toBool());
        QTRY_VERIFY(evaluate("!!view.rule").toBool());
        QCOMPARE(evaluate("view.rule.keyword + ' ' + Session.figures(view.rule)").toString(), "Q3 plan 50m on 31 days");
        press(Qt::Key_A);
        QVERIFY(evaluate("view.always").toBool());
        QVERIFY(m_server.writes.isEmpty());
        press(Qt::Key_1);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/rules");
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[0].body).array().first()["keyword"].toString(), "Q3 plan");
        QTest::qWait(100);
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(m_server.writes[1].path, "/api/clients/rules/2");
        m_server.rules.removeLast();
        serverChanged();
    }

    void aRuleWithoutFiguresOpensTheDialog() {
        openReview();
        evaluate("view.always = true; view.rule = null");
        press(Qt::Key_1);
        QTRY_VERIFY(evaluate("assignDialog.get().opened && !assignDialog.get().once").toBool());
        QVERIFY(m_server.writes.isEmpty());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void severalRulesShowTheirFiguresBeforeTheyAreSaved() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 0").toBool());
        evaluate("list.select(0); list.marks.toggle(item)");
        press(Qt::Key_1);
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        QVERIFY(m_server.writes.isEmpty());
        QCOMPARE(evaluate("chooser.get().options[0].detail").toString(), "50m on 31 days");
        evaluate("chooser.get().close(); list.marks.clear()");
        QTRY_VERIFY(!evaluate("chooser.visible").toBool());
    }

    void aRuleThatTakesTimeFromAnotherClientAsksFirst() {
        openReview();
        press(Qt::Key_S);
        QCOMPARE(evaluate("item.detail").toString(), "notes");
        QTRY_VERIFY(evaluate("!!view.rule").toBool());
        press(Qt::Key_A);
        press(Qt::Key_1);
        QTRY_VERIFY(evaluate("assignDialog.visible").toBool());
        QVERIFY(m_server.writes.isEmpty());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void aCategoryChangeIsUndoneToTheEarlierCategory() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 1").toBool());
        evaluate("list.select(1)");
        QTRY_COMPARE(evaluate("item?.detail").toString(), "notes");
        evaluate("Session.assignCategory(item, 'Other')");
        QTRY_COMPARE(m_server.writes.size(), 1);
        QTest::qWait(50);
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[1].body).array().first()["category"].toString(), "Code");
    }

    void aClientOpensToItsTimeAndEscapeCloses() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 0").toBool());
        evaluate("list.client = 'Globex'");
        QTRY_COMPARE(evaluate("item?.keyword").toString(), "globex");
        press(Qt::Key_Escape);
        QTRY_COMPARE(evaluate("item?.detail").toString().left(7), "Q3 plan");
        press(Qt::Key_Left);
        QVERIFY(evaluate("view.to < view.start(Session.today) && view.from === view.to.slice(0, 8) + '01'").toBool());
        press(Qt::Key_T);
        QCOMPARE(evaluate("view.to").toString(), evaluate("Session.today").toString());
    }

    void enterPressesTheFocusedControl() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTest::qWait(50);
        for (int i = 0; i < 60 && evaluate("focused?.label").toString() != "Clients"; ++i)
            press(Qt::Key_Tab, Qt::ShiftModifier);
        QCOMPARE(evaluate("focused?.label").toString(), "Clients");
        press(Qt::Key_Return);
        QTRY_COMPARE(m_window->property("page").toString(), "clients");
    }

    void anAddedRuleHasAHeadingAndNoOldNumbers() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        evaluate("assignDialog.get().preview = { x: { seconds: 1 } }");
        evaluate("assignDialog.get().show({ app: '', detail: '' })");
        QTRY_VERIFY(evaluate("assignDialog.visible").toBool());
        QVERIFY(evaluate("assignDialog.get().isGeneral && Object.keys(assignDialog.get().preview).length === 0").toBool());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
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

    void anUnknownAppGetsAReadableName() {
        QCOMPARE(evaluate("Session.appName({ app: 'app.slack.example.com' })").toString(), "app.slack.example.com");
        QCOMPARE(evaluate("Session.appName({ app: 'org.example.Notes' })").toString(), "Notes");
        QCOMPARE(evaluate("Session.appName({ app: 'unknown-editor' })").toString(), "Unknown-editor");
    }

    void tabScrollsToTheFocusedControl() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "settings"));
        QTRY_COMPARE(m_window->property("page").toString(), "settings");
        m_window->resize(900, 500);
        QTRY_VERIFY(evaluate("view.contentHeight > view.height").toBool());
        for (int i = 0; i < 40 && evaluate("view.contentY").toReal() == 0; ++i)
            press(Qt::Key_Tab);
        QVERIFY(evaluate("view.contentY > 0").toBool());
        m_window->resize(1280, 860);
    }

    void partOfABreakBecomesWorkForAClient() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("list?.count > 1").toBool());
        press(Qt::Key_K);
        QTRY_VERIFY(evaluate("list.currentBreak").isValid());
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

    void aClientKeepsItsNumber() {
        evaluate("Settings.clientOrder = ['Umbrella', 'Globex', 'Acme']");
        const QString first = evaluate("Session.quickClients[0]").toString();
        QCOMPARE(first, "Globex");
        m_server.rules << QJsonObject{{"id", 12}, {"client", "Umbrella"}, {"keyword", "umbrella"}};
        serverChanged();
        QTRY_COMPARE(evaluate("Session.quickClients[0]").toString(), "Umbrella");
        m_server.rules.removeLast();
        evaluate("Settings.clientOrder = []");
        serverChanged();
        QTRY_COMPARE(evaluate("Session.quickClients[0]").toString(), "Globex");
    }

    void aFailedUndoCanBeTriedAgain() {
        evaluate("toast.show('x', done => done(false))");
        const int before = evaluate("toast.history.length").toInt();
        press(Qt::Key_Z, Qt::ControlModifier);
        QCOMPARE(evaluate("toast.history.length").toInt(), before);
        evaluate("toast.history = []");
    }

    void searchFindsClientsAndDates() {
        QCOMPARE(evaluate("Format.readDate('2026-02-03')").toString(), "2026-02-03");
        QCOMPARE(evaluate("Format.readDate('3 oct 2025')").toString(), "2025-10-03");
        QCOMPARE(evaluate("Format.readDate('globex')").toString(), "");
        QCOMPARE(evaluate("Format.readDate('2026-02-31')").toString(), "");
        QCOMPARE(evaluate("Format.readDate('15.11.2025')").toString(), "2025-11-15");
        evaluate("openClient('Globex')");
        QTRY_COMPARE(evaluate("item?.keyword").toString(), "globex");
    }

    void enterInTheClientFieldSavesTheTypedClient_data() {
        QTest::addColumn<QString>("typed");
        QTest::addColumn<QString>("saved");
        QTest::newRow("part of a name") << "glo" << "Globex";
        QTest::newRow("other case") << "gLOBEX" << "Globex";
    }

    void enterInTheClientFieldSavesTheTypedClient() {
        QFETCH(QString, typed);
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("list?.rows?.length > 0").toBool());
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        for (const QChar letter : typed)
            QTest::keyClick(m_window, letter.toLatin1());
        press(Qt::Key_Return);
        if (typed == "glo") {
            QCOMPARE(evaluate("assignDialog.get().clientName()").toString(), "Globex");
            press(Qt::Key_Return);
        }
        QTRY_COMPARE(m_server.writes.size(), 1);
        QFETCH(QString, saved);
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[0].body).array().first()["client"].toString(), saved);
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void oneBlockOfTimeIsAssignedWithoutARule() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("list?.count > 1").toBool());
        evaluate("assignDialog.get().show(Object.assign({}, view.log[1], { once: true, newClient: 'Globex' }))");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/blocks");
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[0].body).array().first()["from"].toString(), "2026-01-05T09:00:00Z");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void timeWithoutATitleCanBeAssigned() {
        QCOMPARE(evaluate("Session.keywords({ app: 'spotify', bundleId: 'spotify', detail: '' })[0]").toString(), "spotify");
    }

    void theFirstTabGoesToThePageNotTheSidebar() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "focus"));
        QTRY_COMPARE(m_window->property("page").toString(), "focus");
        QTest::qWait(50);
        press(Qt::Key_Tab);
        QCOMPARE(evaluate("focused?.text").toString(), QString::fromUtf8("–"));
    }

    void enterOpensAPickerAndKeepsItOpen() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "settings"));
        QTRY_COMPARE(m_window->property("page").toString(), "settings");
        QTest::qWait(50);
        for (int i = 0; i < 12 && !evaluate("!!focused?.popup").toBool(); ++i)
            press(Qt::Key_Tab);
        press(Qt::Key_Return);
        QTest::qWait(50);
        QVERIFY(evaluate("focused.popup.visible").toBool());
        press(Qt::Key_Escape);
        QTRY_VERIFY(!evaluate("!!focused?.popup?.visible").toBool());
    }

    void timeThatHasAClientAsksBeforeItMoves() {
        evaluate("Session.assignClient({ app: 'foot', detail: 'globex api', client: 'Globex', seconds: 60 }, 'Acme')");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        QVERIFY(m_server.writes.isEmpty());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void aRowAssignedByHandStaysAnExactTime() {
        evaluate("Session.assignClient({ app: 'foot', detail: 'x', client: 'Globex', assigned: true, from: '2026-01-05T09:00:00Z', to: '2026-01-05T09:10:00Z' }, 'Acme')");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/blocks");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void enterPressesAButtonInsideADialog() {
        evaluate("assignDialog.get().show({ app: 'foot', detail: 'notes' })");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        for (int i = 0; i < 12 && evaluate("activeFocusItem?.text").toString() != "Cancel"; ++i)
            press(Qt::Key_Tab);
        QCOMPARE(evaluate("activeFocusItem?.text").toString(), "Cancel");
        press(Qt::Key_Return);
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        QVERIFY(m_server.writes.isEmpty());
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
        evaluate("Session.date = Session.today");
    }

    void theRowMenuWorksWithArrowsAndEnter() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("list?.count > 1").toBool());
        press(Qt::Key_J);
        press(Qt::Key_J);
        press(Qt::Key_M);
        QTRY_VERIFY(evaluate("menu.get().opened").toBool());
        QVERIFY(evaluate("menu.get().item.client !== activeFocusItem.text").toBool());
        for (int i = 0; i < 12 && evaluate("activeFocusItem.text").toString() != QString::fromUtf8("Assign only this time…"); ++i)
            press(Qt::Key_Down);
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("assignDialog.get().opened && assignDialog.get().once").toBool());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void aClientButtonFillsTheField() {
        evaluate("assignDialog.get().show({ app: 'foot', detail: 'notes' })");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        press(Qt::Key_Tab);
        press(Qt::Key_Space);
        QTRY_COMPARE(evaluate("assignDialog.get().clientName()").toString(), "Globex");
        QTest::qWait(300);
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void enterInTheFilterGoesToTheFirstResult() {
        press(Qt::Key_Slash);
        QTRY_VERIFY(m_window->property("typing").toBool());
        for (const char letter : QByteArray("notes"))
            QTest::keyClick(m_window, letter);
        press(Qt::Key_Return);
        QTRY_COMPARE(evaluate("item?.detail").toString(), "notes");
        QVERIFY(!m_window->property("typing").toBool());
        press(Qt::Key_Escape);
        QTRY_VERIFY(evaluate("list.count > 1").toBool());
    }

    void aDateInAnotherYearShowsItsYear() {
        QVERIFY(evaluate("Format.longDate('2020-01-01')").toString().endsWith("2020"));
        QVERIFY(!evaluate("Format.shortDate(Session.today)").toString().contains("20" + QString::number(QDate::currentDate().year() % 100)));
    }

    void notClientWorkIsNeverShownAsAClient() {
        m_server.rules << QJsonObject{{"id", 9}, {"client", "Internal"}, {"keyword", "music"}};
        serverChanged();
        QTRY_VERIFY(evaluate("Session.clientRules.some(rule => rule.client === 'Internal')").toBool());
        QVERIFY(!evaluate("Session.clients.includes('Internal')").toBool());
        evaluate("assignDialog.get().edit(Session.clientRules.find(rule => rule.client === 'Internal'))");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        QCOMPARE(evaluate("assignDialog.get().clientName()").toString(), "Internal");
        QVERIFY(!evaluate("assignDialog.get().isNewClient").toBool());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        m_server.rules.removeLast();
        serverChanged();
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

    void aKeyNeverClaimsAWholeApp() {
        evaluate("Session.assignClient({ app: 'Zotero', bundleId: 'Zotero', detail: '', seconds: 60 }, 'Globex')");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        QVERIFY(m_server.writes.isEmpty());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void theClientsPageKeepsItsPeriod() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        QTRY_VERIFY(evaluate("!!view?.openClient").toBool());
        evaluate("view.step(-1)");
        const QString from = evaluate("view.from").toString();
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_COMPARE(m_window->property("page").toString(), "today");
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        QTRY_COMPARE(evaluate("view?.from ?? ''").toString(), from);
        evaluate("view.step(0)");
    }

    void theAiButtonsSendTheirRequests() {
        evaluate("Session.summarize('2026-01-01', '2026-01-07')");
        QTRY_COMPARE(m_server.writes.size(), 1);
        QVERIFY(m_server.writes[0].path.startsWith("/api/insights/narrative?from=2026-01-01"));
        evaluate("Session.writeSession('k', '/api/reviews/k/generate')");
        QTRY_COMPARE(m_server.writes.size(), 2);
        QTRY_VERIFY(evaluate("Session.summarizing === '' && Session.writingSession === ''").toBool());
    }

    void tabLeavesTheNotesForTheNextControl() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("view.sessions?.length > 0").toBool());
        evaluate("view.selected = '09:00'");
        QTRY_VERIFY(evaluate("view.review !== undefined").toBool());
        QTest::qWait(50);
        evaluate("view.editTitle()");
        press(Qt::Key_Tab);
        press(Qt::Key_Tab);
        QCOMPARE(evaluate("focused?.text").toString(), "Write with AI");
        evaluate("view.selected = ''");
    }

    void aFailedSaveKeepsTheDialogOpen() {
        evaluate("assignDialog.get().show({ app: 'foot', detail: 'notes', newClient: 'Globex' })");
        QTRY_VERIFY(evaluate("assignDialog.get().opened").toBool());
        QTest::qWait(100);
        m_server.broken = true;
        press(Qt::Key_Return);
        QTest::qWait(200);
        QVERIFY(evaluate("assignDialog.get().opened && !assignDialog.get().saving && assignDialog.get().clientName() === 'Globex'").toBool());
        m_server.broken = false;
        press(Qt::Key_Return);
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        QCOMPARE(m_server.writes.size(), 1);
    }

    void aClientKeepsItsColor() {
        evaluate("Settings.clientOrder = ['Zeta', 'Globex']");
        const QString color = evaluate("String(Session.clientColor('Globex'))").toString();
        evaluate("Settings.clientOrder = ['Zeta', 'Globex', 'Beta']");
        QCOMPARE(evaluate("String(Session.clientColor('Globex'))").toString(), color);
        evaluate("Settings.clientOrder = []");
    }

    void keysDoNothingWhileTheListIsHidden() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("list?.count > 1").toBool());
        press(Qt::Key_J);
        press(Qt::Key_J);
        QTRY_VERIFY(evaluate("!!item").toBool());
        evaluate("view.mode = 'week'");
        QVERIFY(evaluate("item === null").toBool());
        press(Qt::Key_1);
        QTest::qWait(50);
        QVERIFY(m_server.writes.isEmpty());
        evaluate("view.mode = 'day'");
    }

    void tabAfterEscapeStaysOnThePage() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "clients"));
        QTRY_VERIFY(evaluate("!!view?.focusFilter").toBool());
        QTest::qWait(50);
        press(Qt::Key_Slash);
        QTRY_VERIFY(m_window->property("typing").toBool());
        press(Qt::Key_Escape);
        QTest::qWait(50);
        press(Qt::Key_Tab);
        QCOMPARE(evaluate("focused?.text").toString(), "Time");
    }

    void aBreakAcceptsAnHourWithoutAZero() {
        evaluate("breakDialog.get().show({ breakId: 5, from: new Date(2026, 0, 5, 9, 5, 30).toISOString(), to: new Date(2026, 0, 5, 11, 0, 0).toISOString() })");
        QTRY_VERIFY(evaluate("breakDialog.get().opened").toBool());
        QVERIFY(evaluate("breakDialog.get().instantOf('9:05', breakDialog.get().entry.from) === breakDialog.get().entry.from").toBool());
        QVERIFY(evaluate("breakDialog.get().instantOf('9:05', breakDialog.get().entry.to) === breakDialog.get().entry.from").toBool());
        QVERIFY(evaluate("breakDialog.get().instantOf('12:00', breakDialog.get().entry.to) === ''").toBool());
        evaluate("breakDialog.get().close()");
        QTRY_VERIFY(!evaluate("breakDialog.visible").toBool());
    }

    void buttonsShowTheirWholeText() {
        for (const char *page : {"today", "clients", "billing", "focus", "settings"}) {
            QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page));
            QTRY_COMPARE(m_window->property("page").toString(), page);
            QTest::qWait(100);
            const QString cut = evaluate(R"((() => {
                const cut = []
                const walk = item => {
                    if (!item.visible) return
                    if (item.iconSpace !== undefined && item.width + 1 < item.implicitWidth) cut.push(item.text)
                    if (item.truncated && item.parent?.parent?.parent?.iconSpace !== undefined) cut.push(item.text)
                    for (const child of item.children) walk(child)
                }
                walk(contentItem)
                return cut.join('|')
            })())").toString();
            QCOMPARE(cut, "");
        }
    }

    void aPrivateBrowserIsAlsoPrivateOnTheServer() {
        evaluate("Session.ignoreApp({ app: 'Brave', bundleId: 'brave-browser' }, true)");
        QTRY_COMPARE(evaluate("Settings.ignoredApps.length").toInt(), 1);
        QCOMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/tracking-rules/browsers");
        QTest::qWait(50);
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(evaluate("Settings.ignoredApps.length").toInt(), 0);
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[1].body)["enabled"].toBool(), true);
    }

    void aHeatmapCellOpensItsHour() {
        evaluate("Session.momentRequested('2026-01-05', '09:00')");
        QTRY_COMPARE(evaluate("item?.detail").toString(), "notes");
        evaluate("Session.date = Session.today");
    }

    void cardsNeverOverlapOrLeaveThePage_data() {
        QTest::addColumn<QString>("page");
        for (const char *page : {"today", "activity", "clients", "billing", "focus", "insights", "settings", "review"})
            QTest::newRow(page) << page;
    }

    void cardsNeverOverlapOrLeaveThePage() {
        QFETCH(QString, page);
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page));
        QTRY_COMPARE(m_window->property("page").toString(), page);
        for (const QSize size : {QSize(2560, 1440), QSize(1920, 1080), QSize(1280, 860), QSize(1000, 700), QSize(420, 700)}) {
            m_window->resize(size);
            QTest::qWait(120);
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
        m_window->resize(1280, 860);
    }

    void aTimesheetShowsAndExportsTheNumbersOfTheServer() {
        evaluate("timesheet.get().show('Globex', undefined, '2026-01-01', '2026-01-31', 'January 2026', false)");
        QTRY_COMPARE(evaluate("timesheet.get().rows.length").toInt(), 2);
        QCOMPARE(evaluate("timesheet.get().table(true)").toString(), QString("\"Date\",\"Project\",\"Description\",\"Hours\",\"Amount CHF\"\n"
            "\"2026-01-05\",\"\",\"Cart fix, Call, \"\"launch\"\"\",\"1.11\",\"77.77\"\n\"2026-01-06\",\"Shop\",\"Shop\",\"0.44\",\"33.33\"\n\"Total\",\"\",\"\",\"1.57\",\"111.12\"\n"));
        const QString page = evaluate("timesheet.get().page('')").toString();
        for (const char *shown : {"Timesheet", "1.11", "CHF 77.77", "1.57", "CHF 111.12"})
            QVERIFY2(page.contains(shown), shown);
        evaluate("Settings.rounding = 15");
        QTRY_VERIFY(m_server.reads.last().contains("rounding=15"));
        qputenv("HOME", m_config.path().toUtf8());
        const QString pdf = evaluate("Desktop.savePdf('Globex.pdf', timesheet.get().page(''))").toString();
        QFile file(pdf);
        QVERIFY2(pdf.startsWith(m_config.path()) && file.open(QIODevice::ReadOnly) && file.read(4) == "%PDF", qPrintable(pdf));
        evaluate("Settings.rounding = 0");
        evaluate("timesheet.get().close()");
        QTRY_VERIFY(!evaluate("timesheet.visible").toBool());
    }

    void anInvoiceIsSentWithTheAmountsOfTheServer() {
        qputenv("HOME", m_config.path().toUtf8());
        evaluate("Settings.taxPercent = 19; timesheet.get().show('Globex', undefined, '2026-01-01', '2026-01-31', 'January 2026', false)");
        QTRY_VERIFY(evaluate("timesheet.get().opened && timesheet.get().canInvoice").toBool());
        QTRY_COMPARE(evaluate("timesheet.get().nextNumber").toString(), "2026-08");
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("timesheet.get().invoicing").toBool());
        QVERIFY(m_server.writes.isEmpty());
        evaluate("timesheet.get().createInvoice()");
        QTRY_COMPARE(m_server.writes.size(), 1);
        const QJsonObject invoice = QJsonDocument::fromJson(m_server.writes[0].body).object();
        QCOMPARE(m_server.writes[0].path, "/api/invoices");
        QCOMPARE(invoice["number"].toString(), "2026-08");
        QCOMPARE(invoice["net"].toDouble(), 111.12);
        QCOMPARE(invoice["tax"].toDouble(), 21.07);
        QCOMPARE(invoice["taxPercent"].toDouble(), 19.0);
        QCOMPARE(invoice["currency"].toString(), "CHF");
        QCOMPARE(invoice["bill"]["currency"].toString(), "CHF");
        QVERIFY(!invoice["bill"].toObject().contains("rate"));
        QVERIFY(invoice["page"].toString().contains("Invoice 2026-08") && invoice["page"].toString().contains("CHF 132.19"));
        QTRY_VERIFY(evaluate("timesheet.get().saved").toString().endsWith("Invoice 2026-08 Globex.pdf"));
        QVERIFY(m_server.reads.contains("/api/invoices/4/page"));
        evaluate("Settings.taxPercent = 0; timesheet.get().close()");
        QTRY_VERIFY(!evaluate("timesheet.visible").toBool());
    }

    void billingOpensOnTheLastCompletedMonthAndARowOpensItsTimesheet() {
        openBilling({billingRow("Acme", QJsonValue(), 9.99, 12.34, "CHF"), billingRow("Globex", QJsonValue(), 1.23, 45.67, "$")},
            {QJsonObject{{"currency", "CHF"}, {"hours", 9.98}, {"amount", 12.35}, {"billedAmount", 0}, {"openAmount", 12.35}},
                QJsonObject{{"currency", "$"}, {"hours", 1.24}, {"amount", 45.68}, {"billedAmount", 1.01}, {"openAmount", 44.67}}});
        const QDate today = QDate::fromString(evaluate("Session.today").toString(), Qt::ISODate);
        const QDate first = QDate(today.year(), today.month(), 1);
        QCOMPARE(evaluate("view.from").toString(), first.addMonths(-1).toString(Qt::ISODate));
        QCOMPARE(evaluate("view.to").toString(), first.addDays(-1).toString(Qt::ISODate));
        const QStringList shown = shownTexts();
        for (const char *text : {"9.99", "CHF 12.34", "1.23", "$ 45.67", "9.98", "CHF 12.35", "1.24", "$ 45.68", "$ 1.01", "$ 44.67", "1h 30m of this month has no client yet"})
            QVERIFY2(shown.contains(text), text);
        QVERIFY(shown.contains("NOK 100.00  +  NOK 19.00 tax"));
        press(Qt::Key_Left);
        QCOMPARE(evaluate("view.from").toString(), first.addMonths(-2).toString(Qt::ISODate));
        press(Qt::Key_T);
        QCOMPARE(evaluate("view.from").toString(), first.addMonths(-1).toString(Qt::ISODate));
        press(Qt::Key_Right);
        press(Qt::Key_Right);
        QCOMPARE(evaluate("view.from").toString(), first.toString(Qt::ISODate));
        press(Qt::Key_T);
        evaluate("list.select(0)");
        press(Qt::Key_J);
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("timesheet.get().opened").toBool());
        QCOMPARE(evaluate("timesheet.get().client + ' ' + timesheet.get().from").toString(), "Globex " + first.addMonths(-1).toString(Qt::ISODate));
        evaluate("timesheet.get().close()");
        QTRY_VERIFY(!evaluate("timesheet.visible").toBool());
    }

    void aBilledProjectOffersNoInvoice() {
        const QString month = evaluate("view.from").toString();
        m_server.billedPeriod = {{"id", 1}, {"client", "Globex"}, {"project", "Shop"}, {"fromDate", month}, {"toDate", evaluate("view.to").toString()}, {"seconds", 7200}, {"rate", 70}, {"rounding", 0}};
        QJsonObject billed = billingRow("Globex", "Shop", 2, 140, "CHF");
        billed["billed"] = m_server.billedPeriod;
        billed["invoice"] = QJsonObject{{"id", 3}, {"number", "2026-07"}, {"paidOn", QJsonValue()}, {"canceled", false}, {"net", 100}, {"tax", 19}, {"currency", "NOK"}};
        openBilling({billingRow("Globex", QJsonValue(), 2, 140, "CHF"), billed}, {});
        QVERIFY(shownTexts().contains("Partly billed") && shownTexts().contains("2026-07 overdue") && shownTexts().contains("NOK 100.00"));
        openMenuOf(0);
        QVERIFY(!menuLabels().contains("Create invoice") && !menuLabels().contains("Mark as billed"));
        closeMenu();
        openMenuOf(1);
        QVERIFY(menuLabels().contains("Create invoice") && menuLabels().contains("Mark as billed"));
        closeMenu();
        openMenuOf(2);
        QVERIFY(!menuLabels().contains("Create invoice") && menuLabels().contains("Mark as paid"));
        closeMenu();
        evaluate("Session.timesheetRequested('Globex', 'Shop', view.from, view.to, 'x', true)");
        QTRY_VERIFY(evaluate("!!timesheet.get().statement && !!timesheet.get().invoice").toBool());
        QVERIFY(!evaluate("timesheet.get().canInvoice || timesheet.get().invoicing").toBool());
        evaluate("timesheet.get().close()");
        QTRY_VERIFY(!evaluate("timesheet.visible").toBool());
        m_server.billedPeriod = {};
        openBilling({}, {});
    }

    void theExportHasTheNumbersOfTheServer() {
        openBilling({billingRow("Globex", "Shop", 9.99, 12.34, "CHF")}, {});
        press(Qt::Key_Tab);
        press(Qt::Key_Tab);
        QCOMPARE(evaluate("focused?.text").toString(), "Export");
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        QCOMPARE(evaluate("chooser.get().options[0].detail").toString(), "Exact hours");
        press(Qt::Key_Return);
        QTRY_COMPARE(QGuiApplication::clipboard()->text(), "Client\tProject\tRecorded seconds\tHours\tRate\tAmount\tCurrency\nGlobex\tShop\t7200\t9.99\t70.00\t12.34\tCHF\n");
        openBilling({}, {});
    }

    void thePaletteOffersTheTimesheetOfAClient() {
        press(Qt::Key_K, Qt::ControlModifier);
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        for (const char letter : QByteArray("time glob"))
            QTest::keyClick(m_window, letter);
        QCOMPARE(evaluate("chooser.get().matches[0].label").toString(), "Timesheet: Globex, last month");
        press(Qt::Key_Return);
        QTRY_VERIFY(evaluate("timesheet.get().opened").toBool());
        QCOMPARE(evaluate("timesheet.get().from").toString(), evaluate("Format.month(Session.today, -1)").toString());
        evaluate("timesheet.get().close()");
        QTRY_VERIFY(!evaluate("timesheet.visible").toBool());
    }

    void aClickedButtonUsesTheTextThatIsStillBeingTyped() {
        qputenv("HOME", m_config.path().toUtf8());
        evaluate("timesheet.get().show('Globex', undefined, '2026-01-01', '2026-01-31', 'January 2026', false)");
        QTRY_COMPARE(evaluate("timesheet.get().rows.length").toInt(), 2);
        QTest::qWait(100);
        click("Shop");
        press(Qt::Key_A, Qt::ControlModifier);
        for (const char letter : QByteArray("Built it"))
            QTest::keyClick(m_window, letter);
        QVERIFY(m_server.writes.isEmpty());
        click("Save PDF");
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/timesheet/note");
        QVERIFY(evaluate("timesheet.get().page('')").toString().contains("Built it"));
        QTRY_VERIFY(evaluate("timesheet.get().saved").toString().endsWith(".pdf"));
        click("Invoice…");
        QTRY_VERIFY(evaluate("timesheet.get().invoicing").toBool());
        for (int i = 0; i < 3; ++i)
            press(Qt::Key_Tab);
        press(Qt::Key_9);
        press(Qt::Key_5);
        click("Mark as billed");
        QTRY_COMPARE(m_server.writes.size(), 2);
        QCOMPARE(m_server.writes[1].path, "/api/clients/billed");
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[1].body).object()["rate"].toDouble(), 95.0);
        evaluate("timesheet.get().close()");
        QTRY_VERIFY(!evaluate("timesheet.visible").toBool());
    }

    void addedTimeIsSentWithItsDateAndClient() {
        evaluate("Session.date = '2026-01-05'");
        press(Qt::Key_N);
        QTRY_VERIFY(evaluate("breakDialog.get().opened && breakDialog.get().isFree").toBool());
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
        QCOMPARE(QDateTime::fromString(entry["from"].toString(), Qt::ISODateWithMs).toLocalTime(), QDateTime(QDate(2026, 1, 5), QTime(9, 30)));
        QTRY_VERIFY(!evaluate("breakDialog.visible").toBool());
        evaluate("Session.date = Session.today");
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
        m_server.rules = rules;
        serverChanged();
        QTRY_VERIFY(!evaluate("Session.hasNoRules").toBool());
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

    void aSelectedRowGetsAnExactTimeWithOneKey() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("list?.count > 1").toBool());
        evaluate("list.select(1)");
        press(Qt::Key_X);
        QCOMPARE(evaluate("list.marks.items.length").toInt(), 1);
        press(Qt::Key_Escape);
        QCOMPARE(evaluate("list.marks.items.length").toInt(), 0);
        press(Qt::Key_X);
        press(Qt::Key_0);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(m_server.writes[0].path, "/api/clients/blocks");
        QVERIFY(m_server.writes[0].body.contains("Internal"));
        QTRY_COMPARE(evaluate("list.marks.items.length").toInt(), 0);
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 2);
    }

    void changingARowNeverPicksTheWholeApp() {
        evaluate("assignDialog.get().show({ app: 'foot', bundleId: 'foot', detail: 'globex api / routes.go', keyword: 'globex', client: 'Globex', ruleId: 1 })");
        QTRY_VERIFY(evaluate("assignDialog.get().opened && Object.keys(assignDialog.get().preview).length > 0").toBool());
        QCOMPARE(evaluate("assignDialog.get().keyword").toString(), "globex");
        QVERIFY(evaluate("assignDialog.get().keywords.includes('foot')").toBool());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
    }

    void draggingOnTheTimelineChoosesARange() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("list?.count > 1").toBool());
        QTest::qWait(100);
        const QPoint start = evaluate("(() => { const find = item => { if (item.draggable) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const bar = find(view); const at = bar.mapToItem(contentItem, bar.width * 0.3, 18); return Qt.point(at.x, at.y) })()").toPointF().toPoint();
        QTest::mousePress(m_window, Qt::LeftButton, {}, start);
        for (int step = 1; step <= 10; ++step)
            QTest::mouseMove(m_window, start + QPoint(step * 12, 0), 5);
        QTest::mouseRelease(m_window, Qt::LeftButton, {}, start + QPoint(120, 0));
        QTRY_VERIFY(evaluate("breakDialog.get().opened || assignDialog.get().opened && assignDialog.get().once").toBool());
        evaluate("breakDialog.get().close(); assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("breakDialog.visible || assignDialog.visible").toBool());
    }

    void aWrongDateIsNotOffered() {
        QCOMPARE(evaluate("Format.readDate('2026-13-05') + Format.readDate('2026-00-15') + Format.readDate('31.02')").toString(), "");
        QCOMPARE(evaluate("Format.readDate('Dec 15 2025')").toString(), "2025-12-15");
        QCOMPARE(evaluate("Format.readDate('15 december 2025')").toString(), "2025-12-15");
    }

    void theReservedNameIsAlwaysNotClientWork() {
        QCOMPARE(evaluate("[' not CLIENT work', 'internal', 'glObex'].map(Session.clientNamed).join()").toString(), "Internal,Internal,Globex");
    }

    void arrowsMoveInsideAChoice() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "insights"));
        QTRY_VERIFY(evaluate("view?.days === 30").toBool());
        QTest::qWait(50);
        press(Qt::Key_Tab);
        press(Qt::Key_Right);
        QCOMPARE(evaluate("view.days").toInt(), 90);
        press(Qt::Key_Left);
        QCOMPARE(evaluate("view.days").toInt(), 30);
        QVERIFY(evaluate("view.isNow").toBool());
    }

    void anArchivedClientHasNoKey() {
        QVERIFY(evaluate("Session.quickClients.includes('Globex')").toBool());
        QVERIFY(evaluate("Session.activeClients.includes('Globex') && Session.profileOf('Nobody').archived === false").toBool());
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

    void undoReachesBackPastTheLastMessage() {
        evaluate("Session.ignoreApp({ app: 'a', bundleId: 'a' }, true)");
        evaluate("Session.ignoreApp({ app: 'b', bundleId: 'b' }, true)");
        evaluate("Session.toast('Copied', undefined)");
        QCOMPARE(evaluate("Settings.ignoredApps.length").toInt(), 2);
        press(Qt::Key_Z, Qt::ControlModifier);
        QCOMPARE(evaluate("Settings.ignoredApps.length").toInt(), 1);
        press(Qt::Key_Z, Qt::ControlModifier);
        QCOMPARE(evaluate("Settings.ignoredApps.length").toInt(), 0);
    }

    void anAnswerFromBeforeAWriteNeverReplacesTheStateAfterIt() {
        const QString path = "/api/clients/rules";
        QTest::qWait(60);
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
        QTest::qWait(60);
        QCOMPARE(evaluate("Session.clientRules.length").toInt(), before + 1);
        QCOMPARE(m_server.reads.count(path), 2);
        m_server.rules.removeLast();
        evaluate("Api.changed()");
        QTRY_COMPARE(evaluate("Session.clientRules.length").toInt(), before);
        evaluate("Settings.clientOrder = []");
    }

    void aHiddenPageAsksOnceWhenItIsShownAgain() {
        const auto overviews = [this] { return m_server.reads.filter("/api/insights/overview").size(); };
        const auto open = [this](const char *page) {
            QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, page));
            QTest::qWait(80);
        };
        open("insights");
        open("today");
        m_server.reads.clear();
        evaluate("Api.refresh()");
        evaluate("Api.refreshLive()");
        evaluate("Api.changed()");
        QTest::qWait(80);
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

    void theSnapshotIsPrivateAndBelongsToOneServerAndVersion() {
        const QString path = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + "/snapshot";
        const QString server = evaluate("Api.baseUrl").toString();
        QVERIFY(path.startsWith(m_config.path()));
        QTest::qWait(60);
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
        QTest::qWait(60);
        const QString pomodoro = evaluate("'/api/pomodoro' + Format.query({ date: Session.today, dayStartHour: Settings.dayStartHour })").toString();
        const QString report = evaluate("Session.range('/api/clients/report', Session.date, Session.date, { unmatchedLimit: 100 })").toString();
        const QString server = "http://127.0.0.1:1";
        const QDateTime at = QDateTime::currentDateTime().addSecs(-60);
        Snapshot snapshot;
        snapshot.save(server, {{"/api/clients/rules", {R"([{"id":1,"client":"Saved","keyword":"saved"}])", at}},
            {report, {R"({"totalSeconds":60,"clients":[],"unmatchedSeconds":60,"unmatched":[]})", at}},
            {pomodoro, {R"([{"id":7,"status":"running","startedAt":"2026-01-05T09:00:00Z","targetSeconds":1500}])", at}}});
        QVERIFY(!snapshot.load(server).isEmpty());
        evaluate("Settings.serverUrl = 'http://127.0.0.1:1'");
        QCOMPARE(evaluate("Session.clientRules[0].client").toString(), "Saved");
        QCOMPARE(evaluate("view.total").toInt(), 60);
        QVERIFY(!evaluate("FocusTimer.active").toBool());
        QTRY_VERIFY(!evaluate("Api.online").toBool());
        QVERIFY(evaluate("banner.visible").toBool());
        QVERIFY(evaluate("banner.age").toString().contains(at.toString("HH:mm")));
        QVERIFY(!evaluate("unreachable.visible").toBool());
        evaluate("Settings.serverUrl = ''");
        QTRY_VERIFY(evaluate("Api.online && !banner.visible && Session.clientRules[0].client === 'Globex'").toBool());
        evaluate("Settings.clientOrder = []");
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

    void allControlsShareOneTooltip() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "insights"));
        QTRY_VERIFY(evaluate("!view.isBlank").toBool());
        for (int i = 0; i < 12 && !evaluate("!!Session.hint").toBool(); ++i)
            press(Qt::Key_Tab);
        QTRY_VERIFY(evaluate("tip.opened && tip.text !== '' && tip.text === Session.hint.text").toBool());
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("!tip.visible && !Session.hint").toBool());
    }

    void typingInTheFilterDoesNotTriggerShortcuts() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "activity"));
        QTRY_VERIFY(evaluate("!!view?.focusFilter").toBool());
        press(Qt::Key_Slash);
        QTRY_VERIFY(m_window->property("typing").toBool());
        press(Qt::Key_1);
        press(Qt::Key_C);
        QTest::qWait(50);
        QVERIFY(m_server.writes.isEmpty());
        press(Qt::Key_Escape);
        QTRY_VERIFY(!m_window->property("typing").toBool());
        QVERIFY(evaluate("list.count").toInt() == 0);
        press(Qt::Key_Escape);
        QTRY_VERIFY(evaluate("list.count").toInt() > 0);
    }

    void aZoomedDragChoosesTheExactMinutes() {
        openLog();
        const QString bar = "(() => { const find = item => { if (item.draggable) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(view) })()";
        selectInLog("row.detail === 'notes' && !row.client");
        for (int i = 0; i < 3; ++i)
            press(Qt::Key_Plus);
        QVERIFY(evaluate(bar + ".isZoomed").toBool());
        const auto pointAt = [&](const char *instant) {
            return evaluate(QString("(() => { const bar = %1; const at = bar.mapToItem(contentItem, bar.at(bar.hourOf('%2')), 18); return Qt.point(at.x, at.y) })()").arg(bar, instant)).toPointF().toPoint();
        };
        const QPoint start = pointAt("2026-01-05T07:41:00Z"), end = pointAt("2026-01-05T07:45:00Z");
        QVERIFY(end.x() - start.x() > 40);
        QTest::mousePress(m_window, Qt::LeftButton, {}, start);
        for (int step = 1; step <= 10; ++step)
            QTest::mouseMove(m_window, start + (end - start) * step / 10, 5);
        QTest::mouseRelease(m_window, Qt::LeftButton, {}, end);
        QTRY_VERIFY(evaluate("assignDialog.get().opened && assignDialog.get().once").toBool());
        QCOMPARE(evaluate("[assignDialog.get().item.from, assignDialog.get().item.to].join()").toString(), "2026-01-05T07:41:00.000Z,2026-01-05T07:45:00.000Z");
        QVERIFY(evaluate("Session.canExcludeTime(assignDialog.get().item)").toBool());
        evaluate("assignDialog.get().close()");
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
        const QString place = evaluate("(bar => bar.from + ' ' + bar.hours)(" + bar + ")").toString();
        evaluate("Api.changed()");
        QTest::qWait(100);
        QCOMPARE(evaluate("(bar => bar.from + ' ' + bar.hours)(" + bar + ")").toString(), place);
        press(Qt::Key_W);
        QVERIFY(!evaluate(bar + ".isZoomed").toBool());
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
                {"detail", "call"}, {"category", "Meetings"}, {"client", client}, {"project", QJsonValue()}, {"assigned", true}, {"breakId", 21}, {"entryId", 21}, {"seconds", seconds}};
        };
        m_server.addedTime = {part("2026-01-05T09:30:20Z", "2026-01-05T09:40:00Z", "Globex", 580), part("2026-01-05T09:40:00Z", "2026-01-05T10:00:00Z", QJsonValue(), 1200)};
        openLog();
        evaluate("Api.changed()");
        QTRY_VERIFY(evaluate("view.log.some(row => row.entryId)").toBool());
        selectInLog("row.entryId && row.client");
        QVERIFY(!rowMenu().contains(QString::fromUtf8("Exclude this time…")));
        pressInRowMenu("Edit…");
        QTRY_VERIFY(evaluate("breakDialog.get().opened && breakDialog.get().editing").toBool());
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
        evaluate("Api.changed()");
        QTRY_COMPARE(evaluate("Session.billed.length").toInt(), 1);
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
            QVERIFY(evaluate("toast.message").toString().startsWith("This time is billed"));
        }
        QVERIFY(m_server.writes.isEmpty() && !evaluate("hasPopup").toBool());
        press(Qt::Key_X);
        selectInLog("row.detail === 'notes' && !row.client");
        press(Qt::Key_X);
        press(Qt::Key_0);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[0].body).array().size(), 1);
        QTRY_VERIFY(evaluate("toast.message").toString().endsWith("1 billed row was left out"));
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

        QCOMPARE(evaluate("(() => { const find = item => { if (item.draggable) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; return find(view) })().legend.reduce((sum, entry) => sum + entry.seconds, 0)").toInt(), 4200);
        selectInLog("row.excluded");
        QVERIFY(evaluate("item === null").toBool());
        press(Qt::Key_1);
        QCOMPARE(rowMenu(), QStringList{"Restore"});
        press(Qt::Key_Escape);
        QTRY_VERIFY(!evaluate("menu.visible").toBool());
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 3);
        QCOMPARE(m_server.writes[2].method + m_server.writes[2].path, "DELETE/api/clients/exclusions/8");
        QTRY_VERIFY(evaluate("toast.message").toString().endsWith("counts again"));
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(m_server.writes.size(), 4);
        QCOMPARE(QJsonDocument::fromJson(m_server.writes[3].body).object(), (QJsonObject{{"from", "2026-01-05T08:20:00Z"}, {"to", "2026-01-05T08:40:00Z"}, {"reason", "private"}}));
        QTRY_COMPARE(evaluate("Session.exclusionPath(8)").toString(), "/api/clients/exclusions/31");
        evaluate("Session.date = Session.today");
    }

    void aPauseReplacesTheTimerOfTheLastPause() {
        const QString stop = "systemctl --user stop personale-resume*.timer personale-tracker.service";
        const QString resume = "systemd-run --user --collect --unit=personale-resume --on-active=15min systemctl --user start personale-tracker.service";
        QFile::remove(m_config.filePath("commands"));
        evaluate("Desktop.stopTracker(15)");
        QTRY_COMPARE(takeCommands(), (QStringList{stop, resume}));
        evaluate("Desktop.stopTracker(0)");
        QTRY_COMPARE(takeCommands(), (QStringList{stop, resume, stop}));
        QFile broken(m_config.filePath("systemd-run.broken"));
        QVERIFY(broken.open(QIODevice::WriteOnly));
        evaluate("Desktop.stopTracker(15)");
        QTRY_COMPARE(evaluate("toast.message").toString(), "Tracking stays paused until you resume it. no user bus");
        broken.remove();
        QFile::remove(m_config.filePath("commands"));
        evaluate("Desktop.startTracker()");
        QTRY_COMPARE(takeCommands(), (QStringList{"systemctl --user start personale-tracker.service", "systemctl --user stop personale-resume*.timer"}));
        QTRY_VERIFY(!evaluate("Desktop.busy").toBool());
    }

    void startFocusIsVisibleInASmallWindow() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "focus"));
        m_window->resize(800, 640);
        QTest::qWait(120);
        QVERIFY(evaluate("(() => { const find = item => { if (item.visible && item.text === 'Start focus' && item.iconSpace !== undefined) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const button = find(view); return button.mapToItem(view, 0, button.height).y <= view.height })()").toBool());
        m_window->resize(1280, 860);
    }

    void aClientRowShowsTheNumbersOfTheWholeClient() {
        const QJsonArray rows{billingRow("Globex", QJsonValue(), 1.11, 11.11, "CHF"), billingRow("Globex", "Shop", 2.22, 22.22, "CHF")};
        const QJsonArray totals{QJsonObject{{"currency", "CHF"}, {"hours", 3.34}, {"amount", 33.34}, {"billedAmount", 0}, {"openAmount", 33.34}}};
        QJsonObject whole{{"client", "Globex"}, {"seconds", 14400}, {"hours", 3.34}, {"amount", 33.34}, {"currency", "CHF"}, {"lines", 4}, {"missing", 2},
            {"billed", QJsonValue()}, {"invoice", QJsonValue()}, {"perProject", false}};
        m_server.billingClients = {whole};
        m_server.reads.clear();
        openBilling(rows, totals);
        QCOMPARE(shownTexts().count("3.34"), 2);
        QVERIFY(shownTexts().contains("CHF 11.11") && shownTexts().contains("CHF 22.22"));
        QCOMPARE(m_server.reads.filter("/api/clients/statement").size(), 0);
        whole["perProject"] = true;
        m_server.billingClients = {whole};
        openBilling(rows, totals);
        QTRY_COMPARE(shownTexts().count("3.34"), 1);
        m_server.billingClients = {};
        openBilling({billingRow("Globex", QJsonValue(), 1.11, 11.11, "CHF")}, {});
        QVERIFY(shownTexts().contains("CHF 11.11"));
        openBilling({}, {});
    }

    void aClearedDescriptionIsNotExported() {
        qputenv("HOME", m_config.path().toUtf8());
        m_server.notes = {{"2026-01-06", "Old text"}};
        openTimesheet();
        click("Old text");
        press(Qt::Key_A, Qt::ControlModifier);
        press(Qt::Key_Backspace);
        click("Save CSV");
        QTRY_VERIFY(evaluate("timesheet.get().saved").toString().endsWith(".csv"));
        QFile file(evaluate("timesheet.get().saved").toString());
        QVERIFY(file.open(QIODevice::ReadOnly));
        const QByteArray text = file.readAll();
        QVERIFY2(text.contains("\"Shop\",\"Shop\",\"0.44\"") && !text.contains("Old text"), text);
        closeTimesheet();
        m_server.notes = {};
    }

    void aPendingInvoiceNeverRunsLater() {
        openTimesheet();
        click("Invoice…");
        QTRY_VERIFY(evaluate("timesheet.get().invoicing").toBool());
        for (int i = 0; i < 3; ++i)
            press(Qt::Key_Tab);
        const auto statement = [this](int rate) { return evaluate(QString("Session.statementPath('Globex', undefined, '2026-01-01', '2026-01-31', { rate: %1 })").arg(rate)).toString(); };
        m_server.heldPath = statement(9);
        press(Qt::Key_9);
        click("Create invoice");
        click("Back");
        QVERIFY(!evaluate("timesheet.get().invoicing").toBool());
        m_server.heldPath.clear();
        QTest::qWait(50);
        for (const auto &answer : std::exchange(m_server.held, {}))
            answer();
        QTest::qWait(150);
        QVERIFY(m_server.writes.isEmpty());

        click("Invoice…");
        for (int i = 0; i < 3; ++i)
            press(Qt::Key_Tab);
        m_server.broken = true;
        press(Qt::Key_5);
        click("Create invoice");
        QTest::qWait(150);
        m_server.broken = false;
        evaluate("Api.refresh()");
        QTest::qWait(150);
        QVERIFY(m_server.writes.isEmpty());
        closeTimesheet();
    }

    void aTimesheetWithSeveralCurrenciesShowsNoSum() {
        m_server.lineCurrency = "$";
        openTimesheet();
        QVERIFY(evaluate("timesheet.get().table(true)").toString().endsWith("\"33.33\",\"$\"\n\"Total\",\"\",\"\",\"1.57\",\"\",\"Several currencies\"\n"));
        const QString page = evaluate("timesheet.get().page('')").toString();
        QVERIFY(page.contains("$ 33.33") && page.contains("CHF 77.77") && !page.contains("111.12"));
        closeTimesheet();
        m_server.lineCurrency.clear();
        QJsonObject row = billingRow("Globex", QJsonValue(), 2, 140, "CHF");
        row["mixedCurrency"] = true;
        openBilling({row}, {});
        QVERIFY(shownTexts().contains("Several currencies") && !shownTexts().contains("CHF 140.00"));
        openBilling({}, {});
    }

    void aKeyFirstShowsARowOutsideTheActivityList() {
        openLog();
        m_window->resize(1000, 460);
        QTest::qWait(100);
        evaluate("list.select(list.count - 1)");
        QTest::qWait(50);
        press(Qt::Key_PageUp);
        press(Qt::Key_PageUp);
        QCOMPARE(evaluate("list.contentY").toReal(), 0);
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

    void aChangedRuleWaitsForItsOwnFigures() {
        evaluate("assignDialog.get().edit({ id: 1, client: 'Globex', keyword: 'globex', app: 'slack' })");
        QTRY_VERIFY(evaluate("assignDialog.get().opened && !!assignDialog.get().preview.globex").toBool());
        evaluate("(() => { const find = item => { if (item.placeholderText === 'firefox or github.com') return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; find(assignDialog.get().contentItem).forceActiveFocus() })()");
        press(Qt::Key_A, Qt::ControlModifier);
        press(Qt::Key_Backspace);
        press(Qt::Key_Return);
        QTest::qWait(150);
        QVERIFY(m_server.writes.isEmpty());
        press(Qt::Key_Return);
        QTRY_COMPARE(m_server.writes.size(), 1);
        QVERIFY(QJsonDocument::fromJson(m_server.writes[0].body)["app"].isNull());
        QTRY_VERIFY(!evaluate("assignDialog.visible").toBool());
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

    void aRefusedUndoSaysWhyAndLeavesTheHistory() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "today"));
        QTRY_VERIFY(evaluate("!!item?.times?.length").toBool());
        QTest::qWait(60);
        const int before = evaluate("toast.history.length").toInt();
        press(Qt::Key_1);
        QTRY_COMPARE(evaluate("toast.history.length").toInt(), before + 1);
        m_server.refusedPath = "/api/clients/blocks";
        press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_COMPARE(evaluate("toast.message").toString(), "Not undone. Globex is billed");
        QCOMPARE(evaluate("toast.history.length").toInt(), before);
        m_server.refusedPath.clear();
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
        QTRY_COMPARE(evaluate("toast.message").toString(), "Globex is billed");
        QCOMPARE(evaluate("activeFocusItem.text").toString(), "Cart fix");
        m_server.refusedPath.clear();
        evaluate("view.selected = ''; Session.date = Session.today");
        QCOMPARE(m_server.writes.size(), 1);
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

    void enterNeverOpensAResultOfAnEarlierText() {
        evaluate("chooser.get().choose({ options: [], placeholder: '', search: (text, done) => { if (text === 'ab') done([{ label: 'Old', value: 'old' }]) }, handler: value => Session.toast('Chose ' + value, undefined) })");
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        type("ab");
        QTRY_COMPARE(evaluate("chooser.get().matches.length").toInt(), 1);
        type("c");
        press(Qt::Key_Return);
        QVERIFY(evaluate("chooser.get().opened").toBool());
        press(Qt::Key_Backspace);
        QTest::qWait(150);
        press(Qt::Key_Return);
        QTRY_COMPARE(evaluate("toast.message").toString(), "Chose old");
    }
};

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
    app.setApplicationVersion("test");
    AppTests tests;
    return QTest::qExec(&tests, argc, argv);
}

#include "app_tests.moc"

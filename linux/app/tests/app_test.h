#pragma once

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
#include <QtTest>

#include "icons.h"
#include "rows.h"
#include "snapshot.h"

inline QStringList warnings;

inline void collectWarnings(QtMsgType type, const QMessageLogContext &, const QString &message) {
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
    QString dayNote;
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
            return R"([{"client":"Globex","project":"Shop","seconds":3000,"note":)" + (dayNote.isEmpty() ? QByteArray("null") : '"' + dayNote.toUtf8() + '"') + R"(,"descriptions":["secret title"],"raw":true,"billed":false},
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
                "dailyTrend":[{"date":"2026-01-05","productiveSeconds":3600,"totalSeconds":7200},{"date":"2026-01-06","productiveSeconds":0,"totalSeconds":30}],
                "topDistractions":[{"appName":"Slack","bundleId":"Slack","category":"Other","totalSeconds":60,"sessionCount":1}],
                "longestFocusSessions":[{"date":"2026-01-05","startTime":"09:00","endTime":"10:00","durationSeconds":3600,"category":"Code","label":"foot"}],
                "categoryBreakdown":[{"category":"Code","totalSeconds":3600,"percent":50}],
                "categoryBreakdownPriorPeriod":[{"category":"Code","totalSeconds":3600,"percent":40}]})";
        return "[]";
    }
};

class AppTest : public QObject {
    Q_OBJECT

protected:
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

    /** Types into the field with this accessible name. */
    void fill(const char *dialog, const char *name, const char *text) {
        QVERIFY(evaluate(QString("(() => { const find = item => { if (item.placeholderText !== undefined && item.Accessible.name === '%2') return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const field = find(%1.get().contentItem); field?.forceActiveFocus(); field?.selectAll(); return !!field })()").arg(dialog, name)).toBool());
        type(text);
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

    void cleanup() { QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n'))); }
};

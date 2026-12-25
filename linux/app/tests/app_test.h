#pragma once

#include <QClipboard>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlExpression>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QTimeZone>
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

/** The requests of the app that have no full answer yet. The live push has none. */
int openRequests();

/** What the server says. Each test starts with these values. */
struct Answers {
    QString heldPath;
    /** Every answer waits until release(). */
    bool isSlow = false;
    /** The writes with this text in their body get a server error, or no answer at all. */
    QByteArray brokenWrite;
    QByteArray lostWrite;
    /** A day of this many items of 10 minutes that keeps what the app gives. */
    int itemCount = 0;
    QMap<QString, QJsonValue> owners;
    QDateTime focusStartedAt;
    /** Without a value a session ends now. */
    QDateTime focusEndedAt;
    /** Reads of this path get a server error. */
    QString brokenRead;
    QJsonArray focusSessions;
    QJsonObject work;
    QJsonObject lastWork;
    QJsonArray given;
    /** Fields that replace those of the current window. */
    QJsonObject current;
    /** Null as long as the tracker has never reported. */
    QJsonValue silentSeconds = 4;
    QJsonArray openDays;
    QByteArray reviewKey = "k";
    QByteArray newItem;
    QString dayNote;
    bool hasShortVisits = false;
    bool isAssigned = false;
    /** A day without recorded time. */
    bool isEmpty = false;
    bool broken = false;
    QString refusedPath;
    QString refusal = "Globex is locked";
    QString takenWord = "notes";
    QString takenFrom = "Acme";
    QJsonObject notes;
    QString lineCurrency;
    QJsonArray storedItems;
    QJsonArray addedTime;
    QJsonArray billingRows;
    QJsonArray billingClients;
    QJsonArray billingTotals;
    QJsonObject billedPeriod;
    QJsonObject clientTerms{{"taxPercent", QJsonValue()}, {"dueDays", QJsonValue()}, {"invoiceNote", QJsonValue()}, {"layout", "day"}};
    QJsonObject invoiceFields;
    QJsonArray invoiceSums;
    QJsonArray openMonths;
    int unwrittenDays = 0;
    QJsonArray rules{QJsonObject{{"id", 1}, {"client", "Globex"}, {"keyword", "globex"}}};

    bool hasPush = true;
    /** What another client has in any range, with the parts that are free. */
    QJsonObject rangePreview{{"seconds", 600}, {"conflicts", QJsonArray()}, {"apart", QJsonArray()}};
    QJsonArray places;
    /** A time without input, as the server lists it, and whose answer it keeps. */
    QJsonObject untouched;
    /** The short pauses of the day, and what was answered to them by their id. */
    QJsonArray pauses;
    QMap<int, QJsonObject> pauseAnswers;
    QJsonObject sessionWork;
    /** The rule that the server offers after a change by hand, and what it was asked and told about it. */
    QJsonObject offer;
    QJsonArray browsers;
    QJsonArray names;
    QJsonObject ruleTest;
    /** The log of single days. The other days have the log of the start. */
    QMap<QString, QJsonArray> logs;
    /** Fields that the preview of a rule for a project has besides its figures. */
    QJsonObject projectFigures;
};

class FakeServer : public QTcpServer, public Answers {
public:
    struct Request {
        QString method, path;
        QByteArray body;
    };
    struct Held {
        QPointer<QTcpSocket> socket;
        QByteArray reply;
        void operator()() const {
            if (socket)
                socket->write(reply);
        }
    };
    QList<Request> writes;
    /** What the app said about the switch. It is not in the writes. */
    QStringList billingSwitch;
    bool protectsBilled = false;
    QList<QJsonObject> pricings;
    QStringList reads;
    QStringList ruleTexts;
    QList<QJsonObject> offersAsked;
    QList<Held> held;
    int focusId = 7;
    int workId = 0;

    /** The open connections of the live push, and all that were ever made. */
    QList<QPointer<QTcpSocket>> listeners;
    int listenerCount = 0;

    int openListeners() const {
        return int(std::count_if(listeners.cbegin(), listeners.cend(), [](const auto &socket) { return socket && socket->state() == QAbstractSocket::ConnectedState; }));
    }

    void push() {
        for (const auto &socket : std::as_const(listeners))
            if (socket)
                socket->write("event:change\ndata:{\"at\":\"2026-01-05T09:00:00Z\"}\n\n");
    }

    void dropListeners() {
        for (const auto &socket : std::exchange(listeners, {}))
            if (socket)
                socket->disconnectFromHost();
    }

    QDateTime endOfFocus() const { return focusEndedAt.isValid() ? focusEndedAt : QDateTime::currentDateTimeUtc(); }

    QJsonObject focusSession(const char *status) const {
        return {{"id", focusId}, {"goal", "Write"}, {"status", status}, {"client", "Globex"}, {"startedAt", focusStartedAt.toString(Qt::ISODateWithMs)}, {"targetSeconds", 1500},
            {"durationSeconds", focusStartedAt.secsTo(endOfFocus())}, {"endedAt", QLatin1String(status) == "running" ? QJsonValue() : QJsonValue(endOfFocus().toString(Qt::ISODateWithMs))}, {"given", QLatin1String(status) == "completed" ? given : QJsonArray()}};
    }

    static QJsonArray ranges(int count) {
        QJsonArray found;
        const QDateTime start(QDate(2026, 1, 5), QTime(7, 0), QTimeZone::UTC);
        for (int at = 0; at < count; ++at)
            found << QJsonObject{{"from", start.addSecs(at * 20).toString(Qt::ISODate)}, {"to", start.addSecs(at * 20 + 10).toString(Qt::ISODate)}};
        return found;
    }

    FakeServer() {
        listen(QHostAddress::LocalHost);
        connect(this, &QTcpServer::newConnection, this, [this] {
            QTcpSocket *socket = nextPendingConnection();
            connect(socket, &QTcpSocket::readyRead, this, [this, socket] { read(socket); });
        });
    }

    void release() {
        isSlow = false;
        for (const auto &send : std::exchange(held, {}))
            send();
    }

    /** The answers that a test holds back from a request that the app still waits for. */
    int heldAnswers() const {
        return int(std::count_if(held.cbegin(), held.cend(), [](const Held &answer) { return answer.socket && answer.socket->state() == QAbstractSocket::ConnectedState; }));
    }

    void forget() {
        static_cast<Answers &>(*this) = {};
        release();
    }

    static QString startOf(int item) { return QDateTime(QDate(2026, 1, 5), QTime(7, 0), QTimeZone::UTC).addSecs(item * 600).toString(Qt::ISODate); }

private:
    QJsonArray items(bool isLog) const {
        QJsonArray rows;
        for (int at = 0; at < itemCount; ++at) {
            const QString from = startOf(at), name = QString("item %1").arg(at + 1);
            const QJsonValue client = owners.value(from);
            if (isLog || !client.isString())
                rows << QJsonObject{{"time", from.mid(11, 8)}, {"from", from}, {"to", startOf(at + 1)}, {"away", false}, {"app", "zed"}, {"bundleId", "zed"}, {"domain", QJsonValue()},
                    {"detail", name}, {"category", "Code"}, {"client", client.isString() ? client : QJsonValue()}, {"assigned", client.isString()}, {"seconds", 600}};
        }
        return rows;
    }

    QByteArray give(const QJsonArray &blocks) {
        QJsonArray replaced;
        for (const QJsonValue &block : blocks) {
            const QString from = block["from"].toString();
            if (owners.contains(from))
                replaced << QJsonObject{{"from", from}, {"to", block["to"]}, {"client", owners[from]}};
            if (block["client"].isString())
                owners[from] = block["client"];
            else
                owners.remove(from);
        }
        return QJsonDocument(replaced).toJson();
    }

    QByteArray itemReport() const {
        QMap<QString, int> sums;
        for (const QJsonValue &client : owners)
            sums[client.toString()] += 600;
        QJsonArray clients;
        for (auto sum = sums.cbegin(); sum != sums.cend(); ++sum)
            clients << QJsonObject{{"client", sum.key()}, {"project", QJsonValue()}, {"seconds", sum.value()}};
        const QJsonArray open = items(false);
        return QJsonDocument(QJsonObject{{"totalSeconds", itemCount * 600}, {"clients", clients}, {"unmatchedSeconds", open.size() * 600}, {"unmatched", open}}).toJson();
    }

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
        if (hasPush && request.path == "/api/live") {
            ++listenerCount;
            listeners << socket;
            socket->write("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nConnection: close\r\n\r\n:ok\n\n");
            return;
        }
        const bool isWrite = request.method != "GET";
        if (isWrite && !lostWrite.isEmpty() && request.body.contains(lostWrite)) {
            writes << request;
            socket->abort();
            return;
        }
        const bool isBroken = broken || !isWrite && !brokenRead.isEmpty() && request.path.startsWith(brokenRead) || isWrite && !brokenWrite.isEmpty() && request.body.contains(brokenWrite);
        if (isBroken && !broken)
            writes << request;
        const QByteArray body = isBroken && !broken ? QByteArray(R"({"status":500,"message":"Internal error"})") : broken ? QByteArray(R"({"message":"the database is not available"})") : answer(request);
        const bool isRefused = request.method != "GET" && !refusedPath.isEmpty() && request.path.startsWith(refusedPath);
        const QByteArray reply = QByteArray(isBroken ? "HTTP/1.1 500 Error" : isRefused ? "HTTP/1.1 409 Conflict" : "HTTP/1.1 200 OK") + "\r\nContent-Type: application/json\r\nContent-Length: "
                                 + QByteArray::number(body.size()) + "\r\n\r\n" + body;
        if (request.method == "GET")
            reads << request.path;
        if (isSlow || request.method == "GET" && request.path == heldPath)
            held << Held{socket, reply};
        else
            socket->write(reply);
    }

    QByteArray answer(const Request &request) {
        const QString path = request.path.section('?', 0, 0);
        if (path == "/api/settings/billing") {
            if (request.method != "GET") {
                billingSwitch << request.method + ' ' + request.body;
                protectsBilled = request.body.contains("true");
            }
            return QJsonDocument(QJsonObject{{"enabled", protectsBilled}}).toJson();
        }
        if (path == "/api/clients/rules/offer") {
            offersAsked << QJsonDocument::fromJson(request.body).object();
            return offer.isEmpty() ? QByteArray("null") : QJsonDocument(offer).toJson();
        }
        if (request.method != "GET" && path != "/api/clients/rules/preview" && path != "/api/clients/statement" && path != "/api/clients/blocks/preview")
            writes << request;
        if (request.method != "GET" && !refusedPath.isEmpty() && request.path.startsWith(refusedPath))
            return QJsonDocument(QJsonObject{{"status", 409}, {"message", refusal}}).toJson();
        if (path == "/api/clients/timesheet/note") {
            const QJsonObject note = QJsonDocument::fromJson(request.body).object();
            notes[note["date"].toString()] = note["note"].toString().isEmpty() ? QJsonValue() : note["note"];
        }
        if (path == "/api/clients/rules/use") {
            QJsonArray used;
            for (const QJsonValue &rule : std::as_const(rules)) {
                QJsonObject row = rule.toObject();
                for (const auto &[key, value] : std::initializer_list<std::pair<QString, QJsonValue>>{{"seconds", 5400}, {"lastMatch", "2026-01-04"}, {"stale", false}})
                    if (!row.contains(key))
                        row[key] = value;
                used << row;
            }
            return QJsonDocument(used).toJson();
        }
        if (path == "/api/clients/rules/test") {
            ruleTexts << QUrlQuery(QUrl(request.path)).queryItemValue("text", QUrl::FullyDecoded);
            return QJsonDocument(ruleTest).toJson();
        }
        if (path == "/api/clients/names/suggestions")
            return QJsonDocument(names).toJson();
        if (path == "/api/events/browsers")
            return QJsonDocument(browsers).toJson();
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
                QJsonObject answer{{"keyword", keyword}, {"seconds", keyword == "Studio Northwind" ? 9000 : 3000},
                    {"movedSeconds", keyword == takenWord ? 1800 : 0}, {"movedFrom", keyword == takenWord ? QJsonArray{takenFrom} : QJsonArray{}}, {"days", 31}};
                if (rule["scope"].toString() == "project")
                    for (auto field = projectFigures.constBegin(); field != projectFigures.constEnd(); ++field)
                        answer[field.key()] = field.value();
                answers << answer;
            }
            return QJsonDocument(answers).toJson();
        }
        if (path == "/api/clients/no-input")
            return QJsonDocument(untouched.isEmpty() ? QJsonArray() : QJsonArray{untouched}).toJson();
        if (path.startsWith("/api/clients/no-input/")) {
            const QJsonObject before{{"id", untouched["id"]}, {"answer", untouched["answer"]}};
            untouched["answer"] = QJsonDocument::fromJson(request.body)["answer"];
            untouched["review"] = untouched["answer"].isNull();
            return QJsonDocument(before).toJson();
        }
        if (path == "/api/clients/pauses")
            return request.method == "PUT" ? answerPauses(QJsonDocument::fromJson(request.body).array()) : openPauses();
        if (path == "/api/clients/blocks/preview")
            return QJsonDocument(rangePreview).toJson();
        if (path == "/api/clients/places")
            return request.method == "PUT" ? QByteArray(R"({"name":"website","shared":null})") : QJsonDocument(places).toJson();
        if (itemCount && path == "/api/clients/blocks")
            return give(QJsonDocument::fromJson(request.body).array());
        if (itemCount && path == "/api/clients/report")
            return itemReport();
        if (itemCount && path == "/api/clients/log")
            return QJsonDocument(items(true)).toJson();
        if (isEmpty && path == "/api/clients/log")
            return "[]";
        if (isEmpty && path == "/api/clients/report")
            return R"({"totalSeconds":0,"clients":[],"unmatchedSeconds":0,"unmatched":[]})";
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
            return R"([{"work":)" + (sessionWork.isEmpty() ? QByteArray("null") : QJsonDocument(sessionWork).toJson()) + R"(,"name":"Code","startTime":"09:00","endTime":"10:30","startedAt":"2026-01-05T09:00:00Z","endedAt":"2026-01-05T10:30:00Z","durationSeconds":5400,"apps":[
                {"appName":"foot","bundleId":"foot","category":"Code","totalSeconds":5400,"percent":100}],
                "categories":[],"topDomains":[{"domain":"github.com","seconds":60}]}])";
        if (path == "/api/clients/current")
        {
            QJsonObject window = QJsonDocument::fromJson(R"({"app":"foot","bundleId":"foot","domain":null,"detail":"globex api","category":"Code","client":"Globex","project":null,"ruleId":1,"keyword":"globex","lastDate":null,"seconds":0,
                "reason":{"kind":"rule","keyword":"globex","ruleId":1},"since":"2026-01-05T09:00:00Z","lastEventAt":"2026-01-05T09:00:00Z"})").object();
            for (auto field = current.constBegin(); field != current.constEnd(); ++field)
                window[field.key()] = field.value();
            if (silentSeconds.isNull())
                window["lastEventAt"] = QJsonValue();
            window["work"] = work.isEmpty() ? QJsonValue() : QJsonValue(work);
            return QJsonDocument(window).toJson();
        }
        if (path == "/api/tracking/state")
            return QJsonDocument(QJsonObject{{"lastEventAt", "2026-01-05T09:00:00Z"}, {"trackerSilentSeconds", silentSeconds}, {"openSession", true}}).toJson();
        if (path == "/api/clients/work")
            return changeWork(request);
        if (path == "/api/clients/work/last")
            return lastWork.isEmpty() ? QByteArray("null") : QJsonDocument(lastWork).toJson();
        if (path.startsWith("/api/clients/work/") && path.endsWith("/undo")) {
            lastWork["given"] = QJsonArray();
            return "[]";
        }
        if (path.startsWith("/api/clients/work/") && path.endsWith("/resume")) {
            work = QJsonObject{{"client", "Globex"}, {"project", QJsonValue()}, {"startedAt", "2026-01-05T08:00:00Z"}};
            return QJsonDocument(work).toJson();
        }
        if (path == "/api/clients/profiles")
            return R"([{"client":"Globex","rate":80,"monthlyHours":60,"archived":false}])";
        if (path == "/api/clients/statement")
            return QJsonDocument(statement(request)).toJson();
        if (path == "/api/clients/billing/months")
            return QJsonDocument(openMonths).toJson();
        if (path == "/api/clients/projects")
            return R"([{"client":"Globex","project":"Shop"},{"client":"Globex","project":"Call"},{"client":"Acme","project":"Other"}])";
        if (path == "/api/clients/billing")
            return QJsonDocument(QJsonObject{{"unassignedSeconds", 5400}, {"rows", billingRows}, {"clients", billingClients}, {"totals", billingTotals}}).toJson();
        if (path == "/api/clients/billed" && request.method == "GET")
            return QJsonDocument(billedPeriod.isEmpty() ? QJsonArray() : QJsonArray{billedPeriod}).toJson();
        if (path == "/api/invoices/4/page")
            return R"({"page":"<h1>Invoice 2026-08</h1>"})";
        if (path == "/api/clients/days")
        {
            QJsonArray days = openDays;
            days << QJsonObject{{"date", QDateTime::currentDateTime().addSecs(-4 * 3600).date().toString(Qt::ISODate)}, {"client", "Globex"}, {"project", QJsonValue()}, {"seconds", 3600}};
            return QJsonDocument(days).toJson();
        }
        if (path == "/api/clients/billed" && request.method == "POST")
            return R"({"id":3,"client":"Globex","fromDate":"2026-01-01","toDate":"2026-01-31","seconds":3600})";
        if (path == "/api/invoices/summary")
            return QJsonDocument(invoiceSums).toJson();
        if (path == "/api/invoices" && request.method == "POST")
            return R"({"id":4,"number":"2026-08","client":"Globex","net":500.01,"tax":95.02,"gross":595.04,"taxPercent":19,"madePeriod":true})";
        if (path == "/api/invoices") {
            QJsonObject invoice = QJsonDocument::fromJson(R"({"id":3,"number":"2026-07","client":"Globex","project":null,"fromDate":"2025-12-01","toDate":"2025-12-31","issuedOn":"2026-01-02",
                "dueOn":"2026-01-16","net":100,"tax":19,"gross":119.01,"taxPercent":19,"currency":"NOK","billedId":1,"paidOn":null,"canceled":false,"madePeriod":true,"state":"overdue","restorable":false,"items":[]})").object();
            for (auto field = invoiceFields.constBegin(); field != invoiceFields.constEnd(); ++field)
                invoice[field.key()] = field.value();
            return QJsonDocument(QJsonArray{invoice}).toJson();
        }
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
                {"client":"Globex","project":null,"seconds":600,"note":null,"descriptions":["old"],"raw":false,"billed":)" + (protectsBilled ? "true" : "false") + "}]";
        if (const QString date = QUrlQuery(QUrl(request.path)).queryItemValue("date"); path == "/api/clients/log" && logs.contains(date))
            return QJsonDocument(logs[date]).toJson();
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
            excluded["exclusionFrom"] = "2026-01-05T08:10:00Z";
            excluded["exclusionTo"] = "2026-01-05T08:40:00Z";
            log << excluded;
            for (const QJsonValue &row : QJsonDocument::fromJson(R"([{"time":"09:00:00","from":"2026-01-05T09:00:00Z","to":"2026-01-05T09:10:00Z","assigned":false,"away":false,"app":"foot","bundleId":"foot","domain":null,"detail":"notes","category":"Code","client":"Globex","seconds":600},
                {"time":"09:10:00","from":"2026-01-05T09:10:00Z","to":"2026-01-05T09:20:00Z","assigned":false,"away":true,"app":null,"bundleId":null,"domain":null,"detail":null,"category":null,"client":null,"breakId":5,"seconds":600}])").array())
                log << row;
            for (const QJsonValue &row : std::as_const(addedTime)) {
                QJsonObject entry = row.toObject();
                if (QJsonObject part = entry["noInput"][0].toObject(); untouched["answer"].isString() && !part.isEmpty()) {
                    part["answer"] = untouched["answer"];
                    entry["noInput"] = QJsonArray{part};
                }
                log << entry;
            }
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
        if (path == "/api/pomodoro/active")
            return focusStartedAt.isValid() ? QJsonDocument(focusSession("running")).toJson() : QByteArray("null");
        if (path == "/api/pomodoro")
            return QJsonDocument(focusSessions).toJson();
        if (path.startsWith("/api/pomodoro/") && path.endsWith("/end"))
            return QJsonDocument(focusSession("completed")).toJson();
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

    QByteArray openPauses() const {
        QJsonArray parts;
        int seconds = 0;
        for (const QJsonValue &pause : pauses)
            if (!pauseAnswers.contains(pause["id"].toInt())) {
                parts << pause;
                seconds += pause["seconds"].toInt();
            }
        return parts.isEmpty() ? QByteArray("[]") : QJsonDocument(QJsonArray{QJsonObject{{"date", "2026-01-05"}, {"count", parts.size()}, {"seconds", seconds}, {"parts", parts}}}).toJson();
    }

    QByteArray answerPauses(const QJsonArray &answers) {
        QJsonArray before;
        for (const QJsonValue &answer : answers) {
            const int id = answer["id"].toInt();
            before << pauseAnswers.value(id, QJsonObject{{"id", id}, {"answer", QJsonValue()}, {"blocks", QJsonArray()}});
            if (answer["answer"].isString())
                pauseAnswers[id] = answer.toObject();
            else
                pauseAnswers.remove(id);
        }
        return QJsonDocument(before).toJson();
    }

    QByteArray changeWork(const Request &request) {
        const QJsonObject ended = work;
        if (request.method == "GET")
            return work.isEmpty() ? QByteArray("null") : QJsonDocument(work).toJson();
        const QJsonObject asked = QJsonDocument::fromJson(request.body).object();
        work = request.method == "DELETE" ? QJsonObject() : QJsonObject{{"client", asked["client"]}, {"project", asked["project"]}, {"startedAt", QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs)}};
        QJsonObject answer = request.method == "DELETE" ? ended : work;
        if (!ended.isEmpty()) {
            QJsonObject result = ended;
            result["id"] = ++workId;
            result["given"] = given;
            result["seconds"] = 180;
            lastWork = result;
            if (request.method == "DELETE")
                answer = result;
            else
                answer["ended"] = result;
        }
        return QJsonDocument(answer).toJson();
    }

    /** Its numbers never add up, so a sum made by the app shows. */
    QJsonObject statement(const Request &request) {
        QJsonObject wanted = QJsonDocument::fromJson(request.body).object();
        if (request.method == "POST")
            pricings << wanted;
        const auto query = QUrlQuery(QUrl(request.path)).queryItems(QUrl::FullyDecoded);
        for (const auto &[key, value] : query)
            wanted[key] = value;
        const auto number = [&](const char *key) { return wanted[QLatin1String(key)].toVariant().toDouble(); };
        const double tax = wanted.contains("tax") ? number("tax") : clientTerms["taxPercent"].toDouble(number("taxPercent"));
        const double rate = wanted.contains("rate") ? number("rate") : 80;
        const QString layout = wanted["layout"].toString(clientTerms["layout"].toString());
        const auto line = [&](const QString &date, const QJsonValue &project, const QJsonArray &texts, double hours, double amount, bool isRaw) {
            return QJsonObject{{"date", date}, {"project", project}, {"seconds", 3700}, {"hours", hours}, {"rate", rate}, {"amount", amount},
                {"descriptions", texts}, {"note", notes.value(date)}, {"raw", isRaw}};
        };
        QJsonObject second = line("2026-01-06", "Shop", {"Shop"}, 0.44, 33.33, false);
        if (!lineCurrency.isEmpty())
            second["currency"] = lineCurrency;
        QJsonArray lines{line("2026-01-05", QJsonValue(), {"Cart fix", "Call, \"launch\""}, 1.11, 77.77, false), second};
        if (unwrittenDays > 0)
            lines = {};
        for (int day = 1; day <= unwrittenDays; ++day)
            lines << line(QDate(2026, 1, day).toString(Qt::ISODate), day % 2 ? QJsonValue() : QJsonValue("Shop"), {QString("secret %1").arg(day)}, 1, 80, true);
        QJsonArray printed;
        if (layout == "day")
            for (const QJsonValue &day : std::as_const(lines))
                printed << QJsonObject{{"text", day["date"]}, {"hours", day["hours"]}, {"rate", day["rate"]}, {"amount", day["amount"]}};
        else if (layout == "project")
            printed = {QJsonObject{{"text", QJsonValue()}, {"hours", 1.12}, {"rate", 80}, {"amount", 77.78}}, QJsonObject{{"text", "Shop"}, {"hours", 0.45}, {"rate", QJsonValue()}, {"amount", 33.34}}};
        else
            printed = {QJsonObject{{"text", "2026-01-01 to 2026-01-31"}, {"hours", 1.58}, {"rate", 80}, {"amount", 111.13}}};
        QJsonArray items;
        for (const QJsonValue &item : storedItems.isEmpty() ? wanted["items"].toArray() : storedItems) {
            QJsonObject priced = item.toObject();
            priced["amount"] = item["price"].toDouble() < 0 ? -12.34 : 56.78;
            items << priced;
        }
        const double net = items.isEmpty() ? 111.12 : 500.01;
        return {{"client", wanted["client"]}, {"from", wanted["from"]}, {"to", wanted["to"]}, {"rounding", number("rounding")}, {"taxPercent", tax}, {"currency", "CHF"},
            {"rate", rate}, {"uniformRate", true}, {"billedId", billedPeriod.value("id")}, {"lines", lines}, {"invoiceLines", printed}, {"layout", layout},
            {"dueDays", clientTerms["dueDays"].isNull() ? QJsonValue(number("dueDays")) : clientTerms["dueDays"]}, {"invoiceNote", clientTerms["invoiceNote"]}, {"items", items},
            {"seconds", 7400}, {"hours", 1.57}, {"timeNet", 111.12}, {"net", net}, {"tax", tax ? (items.isEmpty() ? 21.07 : 95.02) : 0},
            {"gross", !tax ? net : items.isEmpty() ? 132.19 : 595.04}, {"missing", unwrittenDays}};
    }
};

class AppTest : public QObject {
    Q_OBJECT

protected:
    QTemporaryDir m_config;
    FakeServer m_server;
    std::unique_ptr<QQmlApplicationEngine> m_engine;
    QQuickWindow *m_window = nullptr;
    bool m_hasBilling = false;
    QByteArray m_settings;

    void press(Qt::Key key, Qt::KeyboardModifiers modifiers = Qt::NoModifier) { QTest::keyClick(m_window, key, modifiers); }

    QVariant evaluate(const QString &expression) {
        QQmlExpression query(QQmlEngine::contextForObject(m_window), m_window, expression);
        return query.evaluate();
    }

    /** The app has no more connections than these. The next request waits in the app. */
    static constexpr int connections = 7;

    /** Nothing of the app is on its way: no request, no short wait of a timer, no change that is not drawn. An answer that the test holds back does not count. */
    void settle() {
        const auto isIdle = [this] {
            const int held = m_server.heldAnswers();
            return (openRequests() == held || held + m_server.openListeners() == connections) && !hasShortWait();
        };
        QSignalSpy frames(m_window, &QQuickWindow::frameSwapped);
        do {
            for (const QDeadlineTimer end(10000); !isIdle(); QTest::qWait(1))
                QVERIFY2(!end.hasExpired(), qPrintable(QString("%1 requests are open").arg(openRequests())));
            if (!m_window->isExposed())
                return;
            m_window->update();
            QVERIFY(frames.wait());
        } while (!isIdle());
    }

    /** A field or a page waits this long before it asks the server. */
    bool hasShortWait() {
        QList<QObject *> found{m_window};
        for (const char *name : {"Session", "Work", "FocusTimer"})
            found << m_engine->singletonInstance<QObject *>("Personale", name);
        QSet<QObject *> seen;
        while (!found.isEmpty()) {
            QObject *object = found.takeLast();
            if (!object || seen.contains(object))
                continue;
            seen << object;
            if (object->inherits("QQmlTimer")) {
                if (object->property("running").toBool() && !object->property("repeat").toBool() && object->property("interval").toInt() <= 300)
                    return true;
                continue;
            }
            found << object->children();
            if (const auto *item = qobject_cast<QQuickItem *>(object))
                for (QQuickItem *child : item->childItems())
                    found << child;
        }
        return false;
    }

    QString settingsPath() const { return m_config.filePath("personale/settings.json"); }

    QByteArray savedSettings() const {
        QFile file(settingsPath());
        return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
    }

    /** The state that each test starts with: Today with nothing chosen, no dialog, no undo, and the settings of the start. */
    void startAgain() {
        m_server.forget();
        QTRY_VERIFY(evaluate("Api.online").toBool());
        settle();
        QFile settings(settingsPath());
        QVERIFY(settings.open(QIODevice::WriteOnly) && settings.write(m_settings) == m_settings.size());
        settings.close();
        evaluate("for (const popup of [chooser, assignDialog, breakDialog, excludeDialog, timesheet, profile, shortcuts, menu]) if (popup.visible) popup.made.close()");
        QTRY_VERIFY(!evaluate("hasPopup").toBool());
        evaluate("leaving = false; quitting = false; show(); requestActivate(); Settings.reload(); Tracking.patience = 15000");
        if (QFile::exists(m_config.filePath("units")))
            forgetTracker();
        m_window->resize(1280, 860);
        evaluate("Session.tick(); Session.date = Session.today; Session.summaries = {}; Given.changes = []; Entries.renewed = {}; toast.steps = []; toast.forget(); toast.message = ''");
        evaluate(R"((() => {
            const pages = Array.from({ length: stages.count }, (_, at) => stages.itemAt(at).item).filter(page => page)
            const start = { pane: "log", span: "month", anchor: "", month: "", days: 30, by: "focus", section: "Tracking", part: "apps", showsAll: false, passed: [], visited: [], contentY: 0 }
            for (const page of pages) {
                page.showAll?.()
                for (const name of Object.keys(start))
                    if (typeof page[name] === typeof start[name])
                        page[name] = start[name]
                if (page.opened !== undefined)
                    page.opened = page.pane === undefined ? null : {}
                if (page.list?.client !== undefined)
                    Object.assign(page.list, { client: "", project: undefined, showsSmall: false })
                if (page.bar)
                    page.bar.always = false
                const walk = item => {
                    if (item.isWhole !== undefined && item.clear)
                        item.clear()
                    if (item.isWhole !== undefined && item.toggleWhole)
                        item.isWhole = false
                    if (item.isUsed !== undefined)
                        item.isUsed = item.isNeeded
                    if (item.byClient !== undefined && item.isOpen !== undefined)
                        item.isOpen = false
                    for (const child of item.children)
                        walk(child)
                }
                walk(page)
            }
            Session.dateChanged()
            Session.show("today")
            view.forceActiveFocus()
            Api.changed()
        })())");
        settle();
        QTRY_VERIFY(evaluate("Session.clientsReady && !view.isBlank").toBool());
    }

    void openReview() {
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "review"));
        settle();
        QTRY_VERIFY(evaluate("!!view?.queue && !view.isBlank").toBool());
        evaluate("view.passed = []; view.shown = ''; view.keepShown()");
        QTRY_VERIFY(evaluate("view.isDone || view.entryKey !== ''").toBool());
    }

    QStringList shownTexts() {
        return evaluate("(() => { const found = []; const walk = item => { if (!item.visible) return; if (typeof item.text === 'string') found.push(item.text); for (const child of item.children) walk(child) }; walk(view); return found })()").toStringList();
    }

    static QJsonObject billingRow(const char *client, const QJsonValue &project, double hours, double amount, const char *currency) {
        return {{"client", client}, {"project", project}, {"seconds", 7200}, {"hours", hours}, {"rate", 70}, {"currency", currency}, {"amount", amount},
            {"uniformRate", true}, {"lines", 2}, {"missing", 1}, {"billed", QJsonValue()}, {"billedParts", QJsonArray()}, {"invoice", QJsonValue()}};
    }

    void openBilling(const QJsonArray &rows, const QJsonArray &totals) {
        m_server.billingRows = rows;
        m_server.billingTotals = totals;
        QMetaObject::invokeMethod(m_window, "open", Q_ARG(QVariant, "billing"));
        settle();
        evaluate("Api.changed()");
        QTRY_VERIFY(!evaluate("view.isBlank").toBool());
        QTRY_COMPARE(evaluate("view.billing.rows.length").toInt(), rows.size());
        settle();
    }

    QStringList menuLabels() { return evaluate("chooser.get().options.map(option => option.label)").toStringList(); }

    QStringList rowMenu() {
        settle();
        press(Qt::Key_M);
        const bool isOpen = QTest::qWaitFor([this] { return evaluate("menu.get().opened").toBool(); });
        return isOpen ? evaluate("(() => { const found = []; const walk = item => { if (!item.visible) return; if (item.hasMark !== undefined) found.push(item.text); for (const child of item.children) walk(child) }; walk(menu.get().contentItem); return found })()").toStringList() : QStringList();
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
        settle();
        QTRY_VERIFY(evaluate("list?.count > 1").toBool());
    }

    void selectInLog(const QString &condition) {
        evaluate(QString("list.select(view.log.findIndex(row => %1))").arg(condition));
        settle();
    }

    QStringList takeCommands() {
        QFile file(m_config.filePath("commands"));
        const QString text = file.open(QIODevice::ReadOnly) ? QString::fromUtf8(file.readAll()) : QString();
        return text.split('\n', Qt::SkipEmptyParts).filter(QRegularExpression("^(?!systemctl --user show)"));
    }

    /** What systemd says about the tracker, and about the timer of a pause if there is one. */
    void setTracker(const char *state, const char *timer = "LoadState=not-found\nActiveState=inactive") {
        QFile units(m_config.filePath("units"));
        QVERIFY(units.open(QIODevice::WriteOnly) && units.write(QByteArray("LoadState=loaded\nActiveState=") + state + "\n\n" + timer + "\n") > 0);
        units.close();
        evaluate("Desktop.refresh()");
    }

    void forgetTracker() {
        QFile::remove(m_config.filePath("units"));
        evaluate("Desktop.refresh()");
        QTRY_VERIFY(!evaluate("Desktop.installed").toBool());
    }

    /** Types into the field with this accessible name. */
    void fill(const char *dialog, const char *name, const char *text) { fillIn(QString("%1.get().contentItem").arg(dialog), name, text); }

    void fillIn(const QString &area, const char *name, const char *text) {
        QVERIFY2(evaluate(QString("(() => { const find = item => { if (item.visible && item.selectionStart !== undefined && item.Accessible.name === '%2') return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const field = find(%1); field?.forceActiveFocus(); field?.selectAll(); return !!field })()").arg(area, name)).toBool(), name);
        type(text);
    }

    /** The page as text, with plain spaces. */
    QString page(const char *number = "") { return evaluate(QString("timesheet.get().page('%1').replace(/\\u00a0/g, ' ')").arg(number)).toString(); }

    /** Opens the invoice step of the timesheet of January. */
    void openInvoice() {
        evaluate("Settings.business = 'Jane Doe'");
        openTimesheet();
        click("Invoice…");
        QTRY_VERIFY(evaluate("timesheet.get().invoicing").toBool());
    }

    static QJsonObject bodyOf(const FakeServer::Request &request) { return QJsonDocument::fromJson(request.body).object(); }

    void openMenuOf(int row) {
        evaluate(QString("list.select(%1)").arg(row));
        press(Qt::Key_M);
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
    }

    void closeMenu() {
        evaluate("chooser.get().close()");
        QTRY_VERIFY(!evaluate("chooser.visible").toBool());
    }

    void click(const char *name, const char *area = "timesheet.get().contentItem") {
        settle();
        const QPointF at = evaluate(QString("(() => { const find = item => { if (item.visible && item.text === '%1' && (item.cursorPosition !== undefined || item.checked !== undefined)) return item; for (const child of item.children) { const found = find(child); if (found) return found } return null }; const item = find(%2); const at = item.mapToItem(null, item.width / 2, item.height / 2); return Qt.point(at.x, at.y) })()").arg(name, area)).toPointF();
        QTest::mouseClick(m_window, Qt::LeftButton, {}, at.toPoint());
    }

    void openTimesheet() {
        evaluate("timesheet.get().show('Globex', undefined, '2026-01-01', '2026-01-31', 'January 2026', false)");
        QTRY_COMPARE(evaluate("timesheet.get().rows.length").toInt(), m_server.unwrittenDays ? m_server.unwrittenDays : 2);
        settle();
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
        settle();
        evaluate("Api.refresh()");
        settle();
    }

    void choose(const char *text) {
        QTRY_VERIFY(evaluate("chooser.get().opened").toBool());
        type(text);
        press(Qt::Key_Return);
        QTRY_VERIFY(!evaluate("chooser.visible").toBool());
    }

    /** The last write clears all ranges that were given. */
    void verifyCleared(int count) {
        QCOMPARE(m_server.writes.last().method + m_server.writes.last().path, "PUT/api/clients/blocks");
        const QJsonArray cleared = QJsonDocument::fromJson(m_server.writes.last().body).array();
        QCOMPARE(cleared.size(), count);
        for (const QJsonValue &range : cleared)
            QVERIFY(range["client"].isUndefined() && !range["from"].toString().isEmpty());
    }

protected slots:
    void initTestCase() {
        qputenv("XDG_CONFIG_HOME", m_config.path().toUtf8());
        qputenv("HOME", m_config.path().toUtf8());
        QDir(m_config.path()).mkpath(".t3/userdata");
        QVERIFY(QFile(m_config.filePath(".t3/userdata/statev2.sqlite")).open(QIODevice::WriteOnly));
        qputenv("XDG_CACHE_HOME", m_config.filePath("cache").toUtf8());
        qputenv("PERSONALE_BASE_URL", "http://127.0.0.1:" + QByteArray::number(m_server.serverPort()));
        for (const char *name : {"systemctl", "systemd-run", "xdg-open", "notify-send", "wl-copy"}) {
            QFile program(m_config.filePath(name));
            QVERIFY(program.open(QIODevice::WriteOnly) && program.write("#!/bin/sh\necho \"$(basename \"$0\") $*\" >> \"$(dirname \"$0\")/commands\"\n[ \"$2\" != show ] || cat \"$(dirname \"$0\")/units\" 2>/dev/null\n[ ! -e \"$0.broken\" ] || { echo \"no user bus\" >&2; exit 1; }\n") > 0);
            program.setPermissions(QFile::ReadOwner | QFile::ExeOwner);
        }
        qputenv("PATH", m_config.path().toUtf8() + ":" + qgetenv("PATH"));
        if (m_hasBilling) {
            QDir(m_config.path()).mkpath("personale");
            QFile settings(settingsPath());
            QVERIFY(settings.open(QIODevice::WriteOnly) && settings.write(R"({"billing":true})") > 0);
        }
        QQuickStyle::setStyle("Basic");
        qInstallMessageHandler(collectWarnings);
        m_engine = std::make_unique<QQmlApplicationEngine>();
        m_engine->addImageProvider("icon", new Icons);
        m_engine->load(QUrl("qrc:/Personale/Main.qml"));
        QVERIFY2(!m_engine->rootObjects().isEmpty(), qPrintable(warnings.join('\n')));
        m_window = qobject_cast<QQuickWindow *>(m_engine->rootObjects().constFirst());
        for (QObject *timer : m_window->findChildren<QObject *>())
            if (timer->inherits("QQmlTimer") && timer->property("interval").toInt() >= 20000)
                delete timer;
        m_window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(m_window));
        QTRY_VERIFY(evaluate("Session.hasStarted && Settings.focusCheckedOn === Session.today").toBool());
        settle();
        m_settings = savedSettings();
    }

    void init() {
        warnings.clear();
        m_server.writes.clear();
    }

    void cleanup() {
        startAgain();
        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
    }
};

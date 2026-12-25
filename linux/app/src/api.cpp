#include "api.h"

#include <QCoreApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QHttp1Configuration>
#include <QJSEngine>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QQmlEngine>
#include <QQuickItem>
#include <QRegularExpression>

namespace {

constexpr int patienceMs = 1000;
constexpr int saveDelayMs = 2000;
constexpr int maxCacheEntries = 200;
constexpr int longestRetryMs = 10000;
constexpr int readTimeoutMs = 15000;
constexpr int writeTimeoutMs = 180000;
constexpr int longestRedialMs = 30000;
/** The server says something at least every 25 seconds. */
constexpr int longestQuietMs = 60000;
constexpr int slowPollMs = 55000;
constexpr int paceMs = 1000;
constexpr int longestLine = 4096;
/** The six that Qt has, and one for the push. */
constexpr int connections = 7;

int statusOf(QNetworkReply *reply) { return reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt(); }

/** The text of an exception is for a programmer and says nothing to the owner. */
bool isSentence(const QString &text) {
    static const QRegularExpression technical(R"(internal (server )?error|exception|sql|no (message|static)|parse error|[\[\]{}`]|\b(org|java|com)\.)",
                                              QRegularExpression::CaseInsensitiveOption);
    return !text.isEmpty() && text.size() <= 200 && !technical.match(text).hasMatch();
}

QString errorText(QNetworkReply *reply, const QVariantMap &answer) {
    if (const QString text = answer["message"].toString(); isSentence(text))
        return text;
    if (const int status = statusOf(reply))
        return status >= 500 ? "The server had an error." : QString("The server refused this (%1).").arg(status);
    switch (reply->error()) {
    case QNetworkReply::OperationCanceledError:
    case QNetworkReply::TimeoutError:
        return "The server took too long to answer.";
    case QNetworkReply::ConnectionRefusedError:
    case QNetworkReply::HostNotFoundError:
        return "The server cannot be reached.";
    default:
        return "The connection to the server broke.";
    }
}

/** Without an answer nobody knows what the server did, unless the request never reached it. */
bool isUnsure(QNetworkReply *reply) {
    return !statusOf(reply) && reply->error() != QNetworkReply::ConnectionRefusedError && reply->error() != QNetworkReply::HostNotFoundError;
}

bool isUnreachable(QNetworkReply *reply) {
    return statusOf(reply) == 0;
}

/** The outermost loader. A page can hold cards that have a loader of their own. */
QQuickItem *pageOf(QObject *object) {
    while (object && !qobject_cast<QQuickItem *>(object))
        object = object->parent();
    QQuickItem *page = nullptr;
    for (auto *item = static_cast<QQuickItem *>(object); item; item = item->parentItem())
        if ((!item->parentItem() && !page) || item->inherits("QQuickLoader"))
            page = item;
    return page;
}

} // namespace

Api::Api(QObject *parent) : QObject(parent) {
    m_retry.setSingleShot(true);
    connect(&m_retry, &QTimer::timeout, this, &Api::probe);
    m_patience.setSingleShot(true);
    m_patience.setInterval(patienceMs);
    connect(&m_patience, &QTimer::timeout, this, &Api::snapshotTimeChanged);
    m_redial.setSingleShot(true);
    connect(&m_redial, &QTimer::timeout, this, &Api::listen);
    m_pace.setSingleShot(true);
    m_pace.setInterval(paceMs);
    connect(&m_pace, &QTimer::timeout, this, [this] {
        if (m_isBehind)
            catchUp();
    });
    m_save.setSingleShot(true);
    m_save.setInterval(saveDelayMs);
    connect(&m_save, &QTimer::timeout, this, &Api::save);
    connect(QCoreApplication::instance(), &QCoreApplication::aboutToQuit, this, &Api::save);
}

Api *Api::instance() {
    static QPointer<Api> api;
    if (!api)
        api = new Api(QCoreApplication::instance());
    return api;
}

Api *Api::create(QQmlEngine *, QJSEngine *) {
    QJSEngine::setObjectOwnership(instance(), QJSEngine::CppOwnership);
    return instance();
}

void Api::setBaseUrl(const QString &url) {
    QString clean = url;
    while (clean.endsWith('/'))
        clean.chop(1);
    if (clean == m_baseUrl)
        return;
    m_baseUrl = clean;
    m_answered = false;
    hangUp();
    m_hasMissed = false;
    dropReads();
    m_save.stop();
    m_unsaved = false;
    m_cache.clear();
    const Snapshot::Answers saved = m_snapshot.load(clean);
    for (auto answer = saved.cbegin(); answer != saved.cend(); ++answer)
        m_cache.insert(answer.key(), {answer->raw, {}, answer->at, false, true, m_revision});
    emit baseUrlChanged();
    emit onlineChanged();
    const auto queries = m_queries;
    for (Query *query : queries)
        if (m_queries.contains(query))
            query->restart();
}

double Api::snapshotTime() const {
    if (m_online && m_patience.isActive())
        return 0;
    double live = 0, other = 0;
    for (const Query *query : m_queries) {
        const auto entry = m_cache.constFind(query->path());
        if (!query->isShown() || entry == m_cache.constEnd() || !entry->fromSnapshot || !entry->at.isValid())
            continue;
        double &oldest = query->live ? live : other;
        const double at = entry->at.toMSecsSinceEpoch();
        oldest = oldest ? std::min(oldest, at) : at;
    }
    return live ? live : other;
}

QNetworkRequest Api::request(const QString &path) const {
    QNetworkRequest request(QUrl(m_baseUrl + path));
    request.setTransferTimeout(readTimeoutMs);
    QHttp1Configuration http;
    http.setNumberOfConnectionsPerHost(connections);
    request.setHttp1Configuration(http);
    return request;
}

const Api::Entry *Api::cached(const QString &path) {
    const auto it = m_cache.find(path);
    if (it == m_cache.end())
        return nullptr;
    if (!it->data.isValid())
        it->data = QJsonDocument::fromJson(it->raw).toVariant();
    return &*it;
}

void Api::fetch(const QString &path) {
    if (m_baseUrl.isEmpty() || path.isEmpty())
        return;
    if (const auto entry = m_cache.find(path); entry != m_cache.end()) {
        entry->fresh = false;
        if (entry->fromSnapshot && !m_reads.contains(path))
            m_patience.start();
    }
    emit snapshotTimeChanged();
    if (m_reads.contains(path))
        return;
    QNetworkReply *reply = m_network.get(request(path));
    m_reads.insert(path, reply);
    connect(reply, &QNetworkReply::finished, this, [this, reply, path] {
        reply->deleteLater();
        if (m_reads.value(path) != reply)
            return;
        m_reads.remove(path);
        receive(path, reply);
    });
}

void Api::receive(const QString &path, QNetworkReply *reply) {
    const QByteArray body = reply->readAll();
    setOnline(!isUnreachable(reply));
    if (reply->error() != QNetworkReply::NoError) {
        deliver(path, errorText(reply, QJsonDocument::fromJson(body).toVariant().toMap()));
        return;
    }
    Entry &entry = m_cache[path];
    const bool changed = entry.raw != body;
    if (changed || !entry.at.isValid())
        m_save.start();
    m_unsaved = true;
    entry = {body, changed ? QVariant() : entry.data, QDateTime::currentDateTime(), true, false, m_revision};
    emit snapshotTimeChanged();
    deliver(path, {});
    if (m_cache.size() > maxCacheEntries)
        forgetUnused();
}

void Api::dropReads() {
    const auto reads = std::exchange(m_reads, {});
    for (QNetworkReply *reply : reads)
        if (reply->error() == QNetworkReply::NoError)
            reply->abort();
}

void Api::save() {
    if (!m_unsaved)
        return;
    Snapshot::Answers answers;
    for (const Query *query : std::as_const(m_queries)) {
        const auto entry = m_cache.constFind(query->path());
        if (query->snapshot && entry != m_cache.constEnd() && entry->at.isValid())
            answers.insert(entry.key(), {entry->raw, entry->at});
    }
    if (answers.isEmpty())
        return;
    m_unsaved = false;
    m_snapshot.save(m_baseUrl, answers);
}

void Api::forgetUnused() {
    QSet<QString> used;
    for (Query *query : std::as_const(m_queries))
        used.insert(query->path());
    m_cache.removeIf([&used](const auto &entry) { return !used.contains(entry.key()); });
}

void Api::deliver(const QString &path, const QString &error) {
    const auto queries = m_queries;
    for (Query *query : queries)
        if (m_queries.contains(query) && query->path() == path && query->isShown())
            query->update(error);
}

void Api::refresh() { refetch(false); }

void Api::refreshLive() {
    if (m_online)
        refetch(true);
}

void Api::poll() {
    const QDateTime now = QDateTime::currentDateTime();
    if (m_push && m_heardAt.msecsTo(now) > longestQuietMs) {
        hangUp();
        listen();
    }
    if (m_isLive && m_polledAt.isValid() && m_polledAt.msecsTo(now) < slowPollMs)
        return;
    m_polledAt = now;
    refreshLive();
}

void Api::setWatched(bool watched) {
    if (watched == m_isWatched)
        return;
    m_isWatched = watched;
    emit watchedChanged();
    listen();
}

/** Keeps one connection while the window is visible and the server answers. */
void Api::listen() {
    if (!m_isWatched || !m_online || !m_answered) {
        hangUp();
        return;
    }
    if (m_push || m_redial.isActive())
        return;
    QNetworkRequest head = request("/api/live");
    head.setTransferTimeout(0);
    head.setRawHeader("Accept", "text/event-stream");
    m_push = m_network.get(head);
    m_heardAt = QDateTime::currentDateTime();
    connect(m_push, &QNetworkReply::readyRead, this, &Api::readPush);
    connect(m_push, &QNetworkReply::metaDataChanged, this, [this] {
        const bool isStream = statusOf(m_push) == 200 && m_push->header(QNetworkRequest::ContentTypeHeader).toString().startsWith("text/event-stream");
        setLive(isStream);
        if (isStream && std::exchange(m_hasMissed, true))
            hearChange();
    });
    connect(m_push, &QNetworkReply::finished, this, [this] {
        hangUp();
        m_redial.start(m_redialWait);
        m_redialWait = std::min(2 * m_redialWait, longestRedialMs);
    });
}

void Api::hangUp() {
    m_redial.stop();
    m_pace.stop();
    m_isBehind = false;
    m_line.clear();
    if (QNetworkReply *push = m_push) {
        m_push = nullptr;
        push->disconnect(this);
        push->abort();
        push->deleteLater();
    }
    setLive(false);
}

void Api::setLive(bool live) {
    if (live == m_isLive)
        return;
    m_isLive = live;
    emit liveChanged();
}

/** Only the name of the event counts. The server sends no content with it. */
void Api::readPush() {
    m_heardAt = QDateTime::currentDateTime();
    m_line += m_push->readAll();
    if (!m_isLive)
        return;
    m_redialWait = firstRedialMs;
    const QList<QByteArray> lines = m_line.split('\n');
    m_line = lines.last().right(longestLine);
    for (const QByteArray &line : lines.first(lines.size() - 1))
        if (line.startsWith("event:") && line.sliced(6).trimmed() == "change")
            hearChange();
}

void Api::hearChange() {
    if (m_pace.isActive())
        m_isBehind = true;
    else
        catchUp();
}

/** At most once per second, and not while a write waits: its answer would drop the read, or the read could count the write twice. A read that is on its way can be from before the change, so it is followed by another look. */
void Api::catchUp() {
    m_isBehind = m_writes > 0 || !m_reads.isEmpty();
    if (!m_writes)
        refreshLive();
    m_pace.start();
}

void Api::refetch(bool onlyLive) {
    QSet<QString> paths;
    for (const Query *query : std::as_const(m_queries)) {
        if (onlyLive && !query->live)
            continue;
        if (const auto entry = m_cache.find(query->path()); entry != m_cache.end())
            entry->fresh = false;
        if (query->isShown())
            paths.insert(query->path());
    }
    for (const QString &path : std::as_const(paths))
        fetch(path);
}

void Api::probe() {
    QNetworkReply *reply = m_network.get(request("/api/health"));
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        reply->deleteLater();
        setOnline(!isUnreachable(reply));
    });
}

void Api::setOnline(bool online) {
    if (online) {
        m_retry.stop();
        m_wait = retryMs;
    } else if (!m_retry.isActive()) {
        m_retry.start(m_wait);
        m_wait = std::min(2 * m_wait, longestRetryMs);
    }
    const bool isFirst = !std::exchange(m_answered, true);
    if (online == m_online) {
        if (isFirst)
            emit onlineChanged();
        listen();
        return;
    }
    m_online = online;
    m_redialWait = firstRedialMs;
    listen();
    if (online)
        for (Query *query : std::as_const(m_queries))
            query->forgetError();
    emit onlineChanged();
    emit snapshotTimeChanged();
    if (online)
        refresh();
}

Api::Message Api::message(const QString &method, const QString &path, const QVariant &body, const QJSValue &callback, bool quiet) {
    const QVariant value = body.metaType() == QMetaType::fromType<QJSValue>() ? body.value<QJSValue>().toVariant() : body;
    return {method, path, value.isValid() ? QJsonDocument::fromVariant(value).toJson(QJsonDocument::Compact) : QByteArray(), callback, quiet};
}

void Api::send(const QString &method, const QString &path, const QVariant &body, const QJSValue &callback, bool quiet) {
    m_queue.insert(m_next < 0 ? m_queue.size() : m_next++, message(method, path, body, callback, quiet));
    ++m_writes;
    emit writesChanged();
    if (m_next < 0)
        sendNext();
}

void Api::ask(const QString &method, const QString &path, const QVariant &body, const QJSValue &callback, bool quiet) {
    const Message question = message(method, path, body, callback, quiet);
    QNetworkReply *reply = post(question);
    connect(reply, &QNetworkReply::finished, this, [this, reply, question] { finish(question, read(reply), false); });
}

void Api::sendNext() {
    if (m_sending)
        return;
    if (m_queue.isEmpty()) {
        if (std::exchange(m_unread, false))
            refresh();
        return;
    }
    m_sending = true;
    const Message write = m_queue.takeFirst();
    QNetworkReply *reply = post(write);
    connect(reply, &QNetworkReply::finished, this, [this, reply, write] {
        const Answer answer = read(reply);
        m_sending = false;
        if (answer.isReached || m_queue.isEmpty())
            settle(write, answer);
        else
            giveUp(write, answer);
        sendNext();
    });
}

/** Nobody knows what happened to the write that was sent. The ones that waited were never sent. All of them have one message. */
void Api::giveUp(Message write, Answer answer) {
    QVariantMap problem = answer.data.toMap();
    problem["lost"] = m_queue.size() + 1;
    problem["wasSent"] = problem["unsure"];
    answer.data = problem;
    bool isTold = !write.quiet;
    settle(write, answer);
    problem["unsure"] = false;
    answer.data = problem;
    while (!m_queue.isEmpty()) {
        write = m_queue.takeFirst();
        write.quiet = write.quiet || std::exchange(isTold, isTold || !write.quiet);
        settle(write, answer);
    }
}

void Api::settle(const Message &write, const Answer &answer) {
    if (answer.ok) {
        forgetAnswers();
        m_unread = true;
    }
    m_next = 0;
    finish(write, answer, true);
    m_next = -1;
    --m_writes;
    emit writesChanged();
}

void Api::changed() {
    forgetAnswers();
    refresh();
}

void Api::forgetAnswers() {
    ++m_revision;
    dropReads();
    for (Entry &entry : m_cache) {
        entry.fresh = false;
        entry.at = {};
    }
    m_unsaved = false;
    m_snapshot.remove();
}

QNetworkReply *Api::post(const Message &message) {
    QNetworkRequest head = request(message.path);
    head.setTransferTimeout(writeTimeoutMs);
    head.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
    return m_network.sendCustomRequest(head, message.method.toUtf8(), message.body);
}

Api::Answer Api::read(QNetworkReply *reply) {
    reply->deleteLater();
    const bool ok = reply->error() == QNetworkReply::NoError;
    const QVariant data = QJsonDocument::fromJson(reply->readAll()).toVariant();
    setOnline(!isUnreachable(reply));
    if (ok)
        return {ok, true, data};
    QVariantMap problem = data.toMap();
    problem["message"] = errorText(reply, problem);
    if (const int status = statusOf(reply))
        problem["status"] = status;
    problem["unsure"] = isUnsure(reply);
    return {ok, !isUnreachable(reply), problem};
}

void Api::finish(const Message &message, const Answer &answer, bool isWrite) {
    if (!answer.ok && !message.quiet)
        emit failed(message.path, isWrite, answer.data);
    if (!message.callback.isCallable())
        return;
    QJSEngine *engine = qjsEngine(this);
    message.callback.call({answer.ok, engine ? engine->toScriptValue(answer.data) : QJSValue()});
}

Query::Query(QObject *parent) : QObject(parent), m_api(Api::instance()) { m_api->subscribe(this); }

Query::~Query() {
    if (m_api)
        m_api->unsubscribe(this);
}

void Query::componentComplete() {
    m_host = pageOf(parent());
    if (m_host)
        connect(m_host, &QQuickItem::visibleChanged, this, &Query::sync);
    m_complete = true;
    sync();
}

bool Query::isShown() const { return m_complete && !m_waits && (!m_host || m_host->isVisible()); }

void Query::setWaits(bool waits) {
    m_waits = waits;
    sync();
}

void Query::setPath(const QString &path) {
    if (path == m_path)
        return;
    m_path = path;
    emit pathChanged();
    sync();
}

/** The data of another server is not the last known data of this one. */
void Query::restart() {
    m_syncedPath.clear();
    sync();
}

void Query::sync() {
    if (m_complete && m_waits && snapshot)
        if (const Api::Entry *entry = m_api->cached(m_path))
            show(*entry);
    if (!isShown())
        return;
    const bool moved = m_path != m_syncedPath;
    m_syncedPath = m_path;
    const Api::Entry *entry = m_api->cached(m_path);
    const bool isFresh = entry && entry->fresh;
    if (moved)
        m_raw.clear();
    if (entry && (isFresh || snapshot)) {
        show(*entry);
    } else if (moved && m_data.isValid()) {
        m_data = {};
        emit dataChanged();
    }
    if (moved || isFresh) {
        setError({});
        setConfirmed(isFresh);
    }
    if (moved || !isFresh)
        m_api->fetch(m_path);
}

void Query::update(const QString &error) {
    if (const Api::Entry *entry = m_api->cached(m_path); entry && error.isEmpty()) {
        show(*entry);
        setConfirmed(true);
    }
    setError(error);
}

void Query::show(const Api::Entry &entry) {
    const bool isNew = entry.raw != m_raw || !m_data.isValid();
    const bool isLater = std::exchange(m_revision, entry.revision) != entry.revision;
    if (isNew) {
        m_raw = entry.raw;
        m_data = entry.data;
        emit dataChanged();
    }
    if (isLater)
        emit revisionChanged();
}

void Query::setConfirmed(bool confirmed) {
    if (confirmed == m_confirmed)
        return;
    m_confirmed = confirmed;
    emit confirmedChanged();
}

void Query::setError(const QString &error) {
    if (error == m_error)
        return;
    m_error = error;
    emit errorChanged();
}

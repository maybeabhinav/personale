#include "api.h"

#include <QCoreApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJSEngine>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QQmlEngine>
#include <QQuickItem>

namespace {

constexpr int patienceMs = 1000;
constexpr int saveDelayMs = 2000;
constexpr int maxCacheEntries = 200;
constexpr int longestRetryMs = 10000;
constexpr int readTimeoutMs = 15000;
constexpr int writeTimeoutMs = 180000;

QString errorText(QNetworkReply *reply, const QByteArray &body) {
    const QString message = QJsonDocument::fromJson(body).object().value("message").toString();
    return message.isEmpty() ? reply->errorString() : message;
}

bool isUnreachable(QNetworkReply *reply) {
    return !reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).isValid();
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
    dropReads();
    m_save.stop();
    m_unsaved = false;
    m_cache.clear();
    const Snapshot::Answers saved = m_snapshot.load(clean);
    for (auto answer = saved.cbegin(); answer != saved.cend(); ++answer)
        m_cache.insert(answer.key(), {answer->raw, {}, answer->at, false, true});
    emit baseUrlChanged();
    const auto queries = m_queries;
    for (Query *query : queries)
        if (m_queries.contains(query))
            query->sync();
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
        deliver(path, errorText(reply, body));
        return;
    }
    Entry &entry = m_cache[path];
    const bool changed = entry.raw != body;
    if (changed || !entry.at.isValid())
        m_save.start();
    m_unsaved = true;
    entry = {body, changed ? QVariant() : entry.data, QDateTime::currentDateTime(), true, false};
    emit snapshotTimeChanged();
    deliver(path, {});
    if (m_cache.size() > maxCacheEntries)
        forgetUnused();
}

void Api::dropReads() {
    const auto reads = std::exchange(m_reads, {});
    for (QNetworkReply *reply : reads)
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
    if (online == m_online)
        return;
    m_online = online;
    if (online)
        for (Query *query : std::as_const(m_queries))
            query->forgetError();
    emit onlineChanged();
    emit snapshotTimeChanged();
    if (online)
        refresh();
}

void Api::send(const QString &method, const QString &path, const QVariant &body, const QJSValue &callback, bool quiet) {
    exchange(method, path, body, callback, true, quiet);
}

void Api::ask(const QString &method, const QString &path, const QVariant &body, const QJSValue &callback, bool quiet) {
    exchange(method, path, body, callback, false, quiet);
}

void Api::changed() {
    dropReads();
    for (Entry &entry : m_cache) {
        entry.fresh = false;
        entry.at = {};
    }
    m_unsaved = false;
    m_snapshot.remove();
    refresh();
}

void Api::exchange(const QString &method, const QString &path, const QVariant &body, const QJSValue &callback,
                   bool isWrite, bool quiet) {
    QNetworkRequest message = request(path);
    message.setTransferTimeout(writeTimeoutMs);
    message.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
    QVariant value = body;
    if (value.metaType() == QMetaType::fromType<QJSValue>())
        value = value.value<QJSValue>().toVariant();
    const QByteArray json = value.isValid() ? QJsonDocument::fromVariant(value).toJson(QJsonDocument::Compact)
                                            : QByteArray();
    QNetworkReply *reply = m_network.sendCustomRequest(message, method.toUtf8(), json);
    if (isWrite) {
        ++m_writes;
        emit writesChanged();
    }
    connect(reply, &QNetworkReply::finished, this, [this, reply, callback, isWrite, quiet] {
        reply->deleteLater();
        const QByteArray answer = reply->readAll();
        const bool ok = reply->error() == QNetworkReply::NoError;
        setOnline(!isUnreachable(reply));
        if (ok && isWrite) {
            changed();
        } else if (!ok && !quiet) {
            emit failed(errorText(reply, answer), QJsonDocument::fromJson(answer).toVariant());
        }
        if (callback.isCallable()) {
            QJSEngine *engine = qjsEngine(this);
            const QVariant data = QJsonDocument::fromJson(answer).toVariant();
            callback.call({ok, engine ? engine->toScriptValue(data) : QJSValue()});
        }
        if (isWrite) {
            --m_writes;
            emit writesChanged();
        }
    });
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

bool Query::isShown() const { return m_complete && (!m_host || m_host->isVisible()); }

void Query::setPath(const QString &path) {
    if (path == m_path)
        return;
    m_path = path;
    emit pathChanged();
    sync();
}

void Query::sync() {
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
    if (moved) {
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
    if (entry.raw == m_raw && m_data.isValid())
        return;
    m_raw = entry.raw;
    m_data = entry.data;
    emit dataChanged();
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

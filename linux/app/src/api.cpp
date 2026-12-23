#include "api.h"

#include <QCoreApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJSEngine>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QQmlEngine>

namespace {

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

} // namespace

Api::Api(QObject *parent) : QObject(parent) {
    m_retry.setSingleShot(true);
    connect(&m_retry, &QTimer::timeout, this, &Api::probe);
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
    m_cache.clear();
    m_refetch.clear();
    const auto reads = m_network.findChildren<QNetworkReply *>();
    for (QNetworkReply *reply : reads)
        if (reply->operation() == QNetworkAccessManager::GetOperation)
            reply->abort();
    emit baseUrlChanged();
    refresh();
}

QNetworkRequest Api::request(const QString &path) const {
    QNetworkRequest request(QUrl(m_baseUrl + path));
    request.setTransferTimeout(readTimeoutMs);
    return request;
}

const Api::Entry *Api::cached(const QString &path) const {
    const auto it = m_cache.constFind(path);
    return it == m_cache.constEnd() ? nullptr : &*it;
}

void Api::fetch(const QString &path) {
    if (m_baseUrl.isEmpty() || path.isEmpty())
        return;
    if (m_inFlight.contains(path)) {
        m_refetch.insert(path);
        return;
    }
    m_inFlight.insert(path);
    QNetworkReply *reply = m_network.get(request(path));
    connect(reply, &QNetworkReply::finished, this, [this, reply, path, base = m_baseUrl] {
        reply->deleteLater();
        m_inFlight.remove(path);
        const bool again = m_refetch.remove(path);
        if (again)
            fetch(path);
        if (again || base != m_baseUrl)
            return;
        const QByteArray body = reply->readAll();
        setOnline(!isUnreachable(reply));
        if (reply->error() != QNetworkReply::NoError) {
            deliver(path, errorText(reply, body));
            return;
        }
        Entry &entry = m_cache[path];
        if (entry.raw != body)
            entry = {body, QJsonDocument::fromJson(body).toVariant()};
        deliver(path, {});
        if (m_cache.size() > maxCacheEntries)
            forgetUnused();
    });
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
        if (m_queries.contains(query) && query->path() == path)
            query->update(error);
}

void Api::refresh() {
    QSet<QString> paths;
    for (Query *query : std::as_const(m_queries))
        paths.insert(query->path());
    for (const QString &path : std::as_const(paths))
        fetch(path);
}

void Api::refreshLive() {
    if (!m_online)
        return;
    QSet<QString> paths;
    for (Query *query : std::as_const(m_queries))
        if (query->live)
            paths.insert(query->path());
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
    emit onlineChanged();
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
    m_cache.clear();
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
            emit failed(errorText(reply, answer));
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

void Query::setPath(const QString &path) {
    if (path == m_path)
        return;
    m_path = path;
    emit pathChanged();
    m_raw.clear();
    if (m_api->cached(path)) {
        update({});
    } else if (m_data.isValid()) {
        m_data = {};
        emit dataChanged();
    }
    if (!m_error.isEmpty()) {
        m_error.clear();
        emit errorChanged();
    }
    m_api->fetch(path);
}

void Query::update(const QString &error) {
    const Api::Entry *entry = m_api->cached(m_path);
    if (entry && error.isEmpty() && (entry->raw != m_raw || !m_data.isValid())) {
        m_raw = entry->raw;
        m_data = entry->data;
        emit dataChanged();
    }
    if (error != m_error) {
        m_error = error;
        emit errorChanged();
    }
}

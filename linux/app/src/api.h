#pragma once

#include <QHash>
#include <QJSValue>
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QSet>
#include <QTimer>
#include <QVariant>
#include <qqmlregistration.h>

class QQmlEngine;
class QJSEngine;
class Query;

class Api : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool online READ online NOTIFY onlineChanged)
    Q_PROPERTY(int writes READ writes NOTIFY writesChanged)
    Q_PROPERTY(QString baseUrl READ baseUrl WRITE setBaseUrl NOTIFY baseUrlChanged)

public:
    static Api *create(QQmlEngine *, QJSEngine *);
    static Api *instance();

    bool online() const { return m_online; }
    int writes() const { return m_writes; }
    QString baseUrl() const { return m_baseUrl; }
    void setBaseUrl(const QString &url);

    Q_INVOKABLE void send(const QString &method, const QString &path, const QVariant &body = {},
                          const QJSValue &callback = {}, bool quiet = false);
    Q_INVOKABLE void ask(const QString &method, const QString &path, const QVariant &body, const QJSValue &callback,
                         bool quiet = false);
    Q_INVOKABLE void changed();
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void refreshLive();

    struct Entry {
        QByteArray raw;
        QVariant data;
    };
    const Entry *cached(const QString &path) const;
    void fetch(const QString &path);
    void subscribe(Query *query) { m_queries.insert(query); }
    void unsubscribe(Query *query) { m_queries.remove(query); }

signals:
    void onlineChanged();
    void writesChanged();
    void baseUrlChanged();
    void failed(const QString &message);

private:
    explicit Api(QObject *parent);
    void exchange(const QString &method, const QString &path, const QVariant &body, const QJSValue &callback,
                  bool isWrite, bool quiet = false);
    QNetworkRequest request(const QString &path) const;
    void setOnline(bool online);
    void probe();
    void forgetUnused();
    void deliver(const QString &path, const QString &error);

    QNetworkAccessManager m_network;
    QString m_baseUrl;
    QHash<QString, Entry> m_cache;
    QSet<QString> m_inFlight;
    QSet<QString> m_refetch;
    QSet<Query *> m_queries;
    static constexpr int retryMs = 2000;
    int m_wait = retryMs;
    QTimer m_retry;
    bool m_online = true;
    int m_writes = 0;
};

class Query : public QObject {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString path READ path WRITE setPath NOTIFY pathChanged)
    Q_PROPERTY(QVariant data READ data NOTIFY dataChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY dataChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    Q_PROPERTY(bool live MEMBER live)

public:
    bool live = true;

    explicit Query(QObject *parent = nullptr);
    ~Query() override;

    QString path() const { return m_path; }
    void setPath(const QString &path);
    QVariant data() const { return m_data; }
    bool ready() const { return m_data.isValid(); }
    QString error() const { return m_error; }

    void update(const QString &error);

signals:
    void pathChanged();
    void dataChanged();
    void errorChanged();

private:
    QPointer<Api> m_api;
    QString m_path;
    QByteArray m_raw;
    QVariant m_data;
    QString m_error;
};

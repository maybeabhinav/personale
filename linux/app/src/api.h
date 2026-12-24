#pragma once

#include <QHash>
#include <QJSValue>
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QSet>
#include <QQmlParserStatus>
#include <QTimer>
#include <QVariant>
#include <qqmlregistration.h>

#include "snapshot.h"

class QNetworkReply;
class QQmlEngine;
class QQuickItem;
class QJSEngine;
class Query;

class Api : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool online READ online NOTIFY onlineChanged)
    Q_PROPERTY(int writes READ writes NOTIFY writesChanged)
    Q_PROPERTY(QString baseUrl READ baseUrl WRITE setBaseUrl NOTIFY baseUrlChanged)
    Q_PROPERTY(double snapshotTime READ snapshotTime NOTIFY snapshotTimeChanged)

public:
    static Api *create(QQmlEngine *, QJSEngine *);
    static Api *instance();

    bool online() const { return m_online; }
    int writes() const { return m_writes; }
    QString baseUrl() const { return m_baseUrl; }
    void setBaseUrl(const QString &url);
    double snapshotTime() const;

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
        QDateTime at;
        bool fresh = false;
        bool fromSnapshot = false;
    };
    const Entry *cached(const QString &path);
    void fetch(const QString &path);
    void subscribe(Query *query) { m_queries.insert(query); }
    void unsubscribe(Query *query) { m_queries.remove(query); }

signals:
    void onlineChanged();
    void writesChanged();
    void baseUrlChanged();
    void snapshotTimeChanged();
    /** The answer is empty when the server did not answer. */
    void failed(const QString &message, const QVariant &answer);

private:
    explicit Api(QObject *parent);
    void exchange(const QString &method, const QString &path, const QVariant &body, const QJSValue &callback,
                  bool isWrite, bool quiet = false);
    QNetworkRequest request(const QString &path) const;
    void setOnline(bool online);
    void probe();
    void refetch(bool onlyLive);
    void receive(const QString &path, QNetworkReply *reply);
    void dropReads();
    void save();
    void forgetUnused();
    void deliver(const QString &path, const QString &error);

    QNetworkAccessManager m_network;
    QString m_baseUrl;
    QHash<QString, Entry> m_cache;
    QHash<QString, QNetworkReply *> m_reads;
    QSet<Query *> m_queries;
    static constexpr int retryMs = 2000;
    int m_wait = retryMs;
    QTimer m_retry;
    Snapshot m_snapshot;
    QTimer m_save;
    bool m_unsaved = false;
    QTimer m_patience;
    bool m_online = true;
    int m_writes = 0;
};

class Query : public QObject, public QQmlParserStatus {
    Q_OBJECT
    QML_ELEMENT
    Q_INTERFACES(QQmlParserStatus)
    Q_PROPERTY(QString path READ path WRITE setPath NOTIFY pathChanged)
    Q_PROPERTY(QVariant data READ data NOTIFY dataChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY dataChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    Q_PROPERTY(bool confirmed READ confirmed NOTIFY confirmedChanged)
    Q_PROPERTY(bool live MEMBER live)
    Q_PROPERTY(bool snapshot MEMBER snapshot)

public:
    bool live = true;
    bool snapshot = true;

    explicit Query(QObject *parent = nullptr);
    ~Query() override;

    QString path() const { return m_path; }
    void setPath(const QString &path);
    QVariant data() const { return m_data; }
    bool ready() const { return m_data.isValid(); }
    QString error() const { return m_error; }
    /** False while the data is the last known one and the server has not answered for this path. */
    bool confirmed() const { return m_confirmed; }

    bool isShown() const;
    void sync();
    void update(const QString &error);
    void forgetError() { setError({}); }

signals:
    void pathChanged();
    void dataChanged();
    void errorChanged();
    void confirmedChanged();

protected:
    void classBegin() override {}
    void componentComplete() override;

private:
    void show(const Api::Entry &entry);
    void setError(const QString &error);
    void setConfirmed(bool confirmed);

    QPointer<Api> m_api;
    QPointer<QQuickItem> m_host;
    bool m_complete = false;
    bool m_confirmed = false;
    QString m_path;
    QString m_syncedPath;
    QByteArray m_raw;
    QVariant m_data;
    QString m_error;
};

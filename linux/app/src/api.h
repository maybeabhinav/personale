#pragma once

#include <QDateTime>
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
    Q_PROPERTY(bool answered READ answered NOTIFY onlineChanged)
    Q_PROPERTY(int writes READ writes NOTIFY writesChanged)
    Q_PROPERTY(QString baseUrl READ baseUrl WRITE setBaseUrl NOTIFY baseUrlChanged)
    Q_PROPERTY(bool isWatched MEMBER m_isWatched WRITE setWatched NOTIFY watchedChanged)
    Q_PROPERTY(bool isLive READ isLive NOTIFY liveChanged)
    Q_PROPERTY(double snapshotTime READ snapshotTime NOTIFY snapshotTimeChanged)

public:
    static Api *create(QQmlEngine *, QJSEngine *);
    static Api *instance();

    bool online() const { return m_online; }
    /** False until the server has answered or failed for the first time. */
    bool answered() const { return m_answered; }
    /** The writes that wait or are on their way. */
    int writes() const { return m_writes; }
    QString baseUrl() const { return m_baseUrl; }
    void setBaseUrl(const QString &url);
    double snapshotTime() const;
    /** The server pushes changes only while somebody can see them. */
    void setWatched(bool watched);
    bool isLive() const { return m_isLive; }

    /** Writes leave one at a time, in this order. A write that is sent from a callback goes before the ones that wait. */
    Q_INVOKABLE void send(const QString &method, const QString &path, const QVariant &body = {},
                          const QJSValue &callback = {}, bool quiet = false);
    Q_INVOKABLE void ask(const QString &method, const QString &path, const QVariant &body, const QJSValue &callback,
                         bool quiet = false);
    Q_INVOKABLE void changed();
    /** Counts the known changes. An answer holds all changes up to its own number. */
    Q_INVOKABLE int revision() const { return m_revision; }
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void refreshLive();
    /** Asks for the live data, less often while the server pushes changes. */
    Q_INVOKABLE void poll();

    struct Entry {
        QByteArray raw;
        QVariant data;
        QDateTime at;
        bool fresh = false;
        bool fromSnapshot = false;
        int revision = 0;
    };
    const Entry *cached(const QString &path);
    void fetch(const QString &path);
    void subscribe(Query *query) { m_queries.insert(query); }
    void unsubscribe(Query *query) { m_queries.remove(query); }

signals:
    void onlineChanged();
    void watchedChanged();
    void liveChanged();
    void writesChanged();
    void baseUrlChanged();
    void snapshotTimeChanged();
    /** The answer has a status only when the server answered, and always a message that can be shown. */
    void failed(const QString &path, bool isWrite, const QVariant &answer);

private:
    explicit Api(QObject *parent);
    struct Message {
        QString method, path;
        QByteArray body;
        QJSValue callback;
        bool quiet;
    };
    struct Answer {
        bool ok, isReached;
        QVariant data;
    };
    static Message message(const QString &method, const QString &path, const QVariant &body, const QJSValue &callback, bool quiet);
    QNetworkReply *post(const Message &message);
    Answer read(QNetworkReply *reply);
    void finish(const Message &message, const Answer &answer, bool isWrite);
    void sendNext();
    void settle(const Message &message, const Answer &answer);
    void giveUp(Message write, Answer answer);
    void forgetAnswers();
    QNetworkRequest request(const QString &path) const;
    void setOnline(bool online);
    void probe();
    void listen();
    void hangUp();
    void setLive(bool live);
    void readPush();
    void hearChange();
    void catchUp();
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
    bool m_isWatched = false;
    bool m_isLive = false;
    bool m_hasMissed = false;
    bool m_isBehind = false;
    QPointer<QNetworkReply> m_push;
    QByteArray m_line;
    QDateTime m_heardAt;
    QDateTime m_polledAt;
    int m_redialWait = firstRedialMs;
    static constexpr int firstRedialMs = 1000;
    QTimer m_redial;
    QTimer m_pace;
    Snapshot m_snapshot;
    QTimer m_save;
    bool m_unsaved = false;
    QTimer m_patience;
    bool m_online = true;
    bool m_answered = false;
    QList<Message> m_queue;
    bool m_sending = false;
    /** The place in the queue for a write from a callback, or -1 outside of one. */
    qsizetype m_next = -1;
    bool m_unread = false;
    int m_writes = 0;
    int m_revision = 0;
};

class Query : public QObject, public QQmlParserStatus {
    Q_OBJECT
    QML_ELEMENT
    Q_INTERFACES(QQmlParserStatus)
    Q_PROPERTY(QString path READ path WRITE setPath NOTIFY pathChanged)
    Q_PROPERTY(QVariant data READ data NOTIFY dataChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY dataChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)
    Q_PROPERTY(bool confirmed READ confirmed NOTIFY confirmedChanged)
    Q_PROPERTY(bool live MEMBER live)
    Q_PROPERTY(bool snapshot MEMBER snapshot)
    Q_PROPERTY(bool waits MEMBER m_waits WRITE setWaits)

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
    int revision() const { return m_revision; }
    /** False while the data is the last known one and the server has not answered for this path. */
    bool confirmed() const { return m_confirmed; }
    /** Shows only the last known data until it may ask. */
    void setWaits(bool waits);

    bool isShown() const;
    void sync();
    void restart();
    void update(const QString &error);
    void forgetError() { setError({}); }

signals:
    void pathChanged();
    void dataChanged();
    void revisionChanged();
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
    bool m_waits = false;
    bool m_confirmed = false;
    QString m_path;
    QString m_syncedPath;
    QByteArray m_raw;
    int m_revision = 0;
    QVariant m_data;
    QString m_error;
};

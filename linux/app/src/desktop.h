#pragma once

#include <QFileSystemWatcher>
#include <QHash>
#include <QLocalSocket>
#include <QObject>
#include <QThreadPool>
#include <QTimer>
#include <QVariantMap>
#include <functional>
#include <qqmlregistration.h>

class Desktop : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool installed READ installed NOTIFY servicesChanged)
    Q_PROPERTY(bool trackerRunning READ trackerRunning NOTIFY servicesChanged)
    Q_PROPERTY(bool trackerFailed READ trackerFailed NOTIFY servicesChanged)
    Q_PROPERTY(double resumesAt READ resumesAt NOTIFY servicesChanged)
    Q_PROPERTY(bool known READ known NOTIFY servicesChanged)
    Q_PROPERTY(bool autostart READ autostart WRITE setAutostart NOTIFY servicesChanged)
    Q_PROPERTY(bool hasT3Code READ hasT3Code CONSTANT)
    Q_PROPERTY(QVariantMap colors READ colors NOTIFY colorsChanged)
    Q_PROPERTY(int rounding READ rounding NOTIFY roundingChanged)
    Q_PROPERTY(int textSize READ textSize NOTIFY textSizeChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY servicesChanged)
    Q_PROPERTY(int refusedEvents READ refusedEvents NOTIFY refusedChanged)
    Q_PROPERTY(double refusedAt READ refusedAt NOTIFY refusedChanged)
    Q_PROPERTY(bool retriesRefused READ retriesRefused NOTIFY refusedChanged)
    Q_PROPERTY(int applications READ applications NOTIFY applicationsChanged)

public:
    explicit Desktop(QObject *parent = nullptr);

    /** False until systemd answered once. */
    bool known() const { return m_known; }
    bool installed() const { return m_tracker.value("LoadState") == "loaded"; }
    bool trackerRunning() const { return m_tracker.value("ActiveState") == "active"; }
    /** It ended by itself. systemd can be waiting to start it again. */
    bool trackerFailed() const { return QStringList{"failed", "activating"}.contains(m_tracker.value("ActiveState")); }
    /** When a timed pause ends, in milliseconds, or 0. */
    double resumesAt() const;
    bool autostart() const { return m_tracker.value("UnitFileState") == "enabled"; }
    bool busy() const { return m_busy > 0; }
    bool hasT3Code() const;
    QVariantMap colors() const { return m_colors; }
    /** The corners of the windows of Hyprland, or -1 without it. */
    int rounding() const { return m_rounding; }
    /** The size that “omarchy display text size” sets for the whole desktop. 12 is its default. */
    int textSize() const { return m_textSize; }
    void setAutostart(bool enabled);
    /** The events that could not be stored while later ones could. The tracker keeps them in a file with one line for each. */
    int refusedEvents() const { return m_refusedEvents; }
    /** When the last one came, in milliseconds. */
    double refusedAt() const { return double(m_refusedAt); }
    /** The tracker has not taken them back yet. */
    bool retriesRefused() const { return m_retriesRefused; }
    Q_INVOKABLE void countRefused();
    /** An empty file asks the tracker to send them again. */
    Q_INVOKABLE void retryRefused();

    Q_INVOKABLE void startTracker();
    Q_INVOKABLE void restartTracker() { systemctl({"restart", trackerUnit}); }
    Q_INVOKABLE void stopTracker(int minutes = 0);
    Q_INVOKABLE void startBackend() { systemctl({"restart", backendUnit}); }
    /** One silent card. The desktop decides if and how long it is shown. */
    Q_INVOKABLE void notify(const QString &title, const QString &body);
    /** Closes the card if it is still open. */
    Q_INVOKABLE void withdraw();
    Q_INVOKABLE void openUrl(const QString &url);
    /** The folder that the browser loads, empty until “personale install” made it, and the installed browsers that can load it. */
    Q_INVOKABLE QVariantMap extension() const;
    Q_INVOKABLE void launch(const QString &program);
    Q_INVOKABLE void copy(const QString &text);
    Q_INVOKABLE QString saveText(const QString &name, const QString &text);
    Q_INVOKABLE QString savePdf(const QString &name, const QString &html);
    /** Counts the lists of installed apps that this object has had. */
    int applications() const { return m_revision; }
    /** What is known now. The revision lets a binding ask again when a new list arrives. */
    Q_INVOKABLE QVariantMap app(const QString &id, const QString &name, int revision);

public slots:
    void refresh();
    void refreshSoon() { m_soon.start(); }

signals:
    void servicesChanged();
    void colorsChanged();
    void roundingChanged();
    void textSizeChanged();
    void refusedChanged();
    void applicationsChanged();
    void failed(const QString &message);
    void notified(const QString &title, const QString &body);

private:
    void closeCard(uint card);
    static constexpr auto trackerUnit = "personale-tracker.service";
    static constexpr auto resumeUnit = "personale-resume";
    static constexpr auto resumeTimer = "personale-resume.timer";
    /** A pattern, because systemctl fails for the name of a timer that is not there. */
    static constexpr auto resumeTimers = "personale-resume*.timer";
    static constexpr auto backendUnit = "personale-backend.service";
    using State = QHash<QString, QString>;
    using Done = std::function<void(bool ok, const QByteArray &output)>;

    void run(const QString &program, const QStringList &arguments, const Done &done);
    void change(const QString &program, const QStringList &arguments, const QString &problem, const std::function<void()> &next = {});
    void systemctl(const QStringList &arguments, const std::function<void()> &next = {}) { change("systemctl", arguments, {}, next); }
    using Applications = QHash<QString, QVariantMap>;
    static Applications readApplications();
    void indexApplications();
    QString knownIcon(const QString &name);
    void watch(const QStringList &paths);
    static QString refusedPath();
    void readColors();
    void readTextSize();
    void followRounding();
    void readRounding();
    QString documentPath(const QString &name) const;

    State m_tracker, m_resume;
    bool m_known = false;
    int m_busy = 0;
    uint m_card = 0;
    bool m_isCardWanted = false;
    bool m_indexed = false;
    QVariantMap m_colors;
    int m_rounding = -1;
    int m_textSize = 12;
    int m_refusedEvents = 0;
    qint64 m_refusedAt = 0;
    bool m_retriesRefused = false;
    QString m_hyprland;
    QLocalSocket m_events;
    QFileSystemWatcher m_themes;
    QTimer m_soon;
    Applications m_applications;
    int m_revision = 0;
    QHash<QString, QString> m_icons;
    QThreadPool m_disk;
};

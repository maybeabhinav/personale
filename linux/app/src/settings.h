#pragma once

#include <QObject>
#include <QVariantMap>
#include <qqmlregistration.h>

class Settings : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(int dayStartHour READ dayStartHour WRITE setDayStartHour NOTIFY changed)
    Q_PROPERTY(int targetHours READ targetHours WRITE setTargetHours NOTIFY changed)
    Q_PROPERTY(int focusMinutes READ focusMinutes WRITE setFocusMinutes NOTIFY changed)
    Q_PROPERTY(int idleMinutes READ idleMinutes WRITE setIdleMinutes NOTIFY trackerSettingsChanged)
    Q_PROPERTY(bool remoteWork READ remoteWork WRITE setRemoteWork NOTIFY trackerSettingsChanged)
    Q_PROPERTY(int remoteGapMinutes READ remoteGapMinutes WRITE setRemoteGapMinutes NOTIFY trackerSettingsChanged)
    Q_PROPERTY(QStringList ignoredApps READ ignoredApps WRITE setIgnoredApps NOTIFY trackerSettingsChanged)
    Q_PROPERTY(QString serverUrl READ serverUrl WRITE setServerUrl NOTIFY serverUrlChanged)

public:
    explicit Settings(QObject *parent = nullptr);

    int dayStartHour() const { return number("dayStartHour", 4, 0, 23); }
    int targetHours() const { return number("targetHours", 0, 0, 16); }
    int focusMinutes() const { return number("focusMinutes", 25, 5, 180); }
    int idleMinutes() const { return number("idleMinutes", 3, 1, 60); }
    bool remoteWork() const { return m_values.value("remoteWork", true).toBool(); }
    int remoteGapMinutes() const { return number("remoteGapMinutes", 10, 1, 60); }
    QStringList ignoredApps() const { return m_values.value("ignoredApps").toStringList(); }
    QString serverUrl() const;

    void setDayStartHour(int value) { set("dayStartHour", value, &Settings::changed); }
    void setTargetHours(int value) { set("targetHours", value, &Settings::changed); }
    void setFocusMinutes(int value) { set("focusMinutes", value, &Settings::changed); }
    void setIdleMinutes(int value) { set("idleMinutes", value, &Settings::trackerSettingsChanged); }
    void setRemoteWork(bool value) { set("remoteWork", value, &Settings::trackerSettingsChanged); }
    void setRemoteGapMinutes(int value) { set("remoteGapMinutes", value, &Settings::trackerSettingsChanged); }
    void setIgnoredApps(const QStringList &value) { set("ignoredApps", value, &Settings::trackerSettingsChanged); }
    void setServerUrl(const QString &value) { set("serverUrl", value.trimmed(), &Settings::serverUrlChanged); }

signals:
    void changed();
    void trackerSettingsChanged();
    void serverUrlChanged();
    void saveFailed(const QString &message);

private:
    int number(const QString &key, int fallback, int low, int high) const;
    void set(const QString &key, const QVariant &value, void (Settings::*notify)());

    QString m_path;
    QVariantMap m_values;
};

#pragma once

#include <QLocale>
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
    Q_PROPERTY(int remoteGapMinutes READ remoteGapMinutes WRITE setRemoteGapMinutes NOTIFY trackerSettingsChanged)
    Q_PROPERTY(bool remoteWork READ remoteWork WRITE setRemoteWork NOTIFY trackerSettingsChanged)
    Q_PROPERTY(QStringList ignoredApps READ ignoredApps WRITE setIgnoredApps NOTIFY trackerSettingsChanged)
    Q_PROPERTY(QString privateWindows READ privateWindows WRITE setPrivateWindows NOTIFY trackerSettingsChanged)
    Q_PROPERTY(QStringList clientOrder READ clientOrder WRITE setClientOrder NOTIFY changed)
    Q_PROPERTY(QStringList keyOrder READ keyOrder WRITE setKeyOrder NOTIFY changed)
    Q_PROPERTY(bool billing READ billing WRITE setBilling NOTIFY changed)
    Q_PROPERTY(int rounding READ rounding WRITE setRounding NOTIFY changed)
    Q_PROPERTY(QString currency READ currency WRITE setCurrency NOTIFY changed)
    Q_PROPERTY(double taxPercent READ taxPercent WRITE setTaxPercent NOTIFY changed)
    Q_PROPERTY(int dueDays READ dueDays WRITE setDueDays NOTIFY changed)
    Q_PROPERTY(bool decimalComma READ decimalComma WRITE setDecimalComma NOTIFY changed)
    Q_PROPERTY(bool windowTitles READ windowTitles WRITE setWindowTitles NOTIFY changed)
    Q_PROPERTY(int remindAtHour READ remindAtHour WRITE setRemindAtHour NOTIFY trackerSettingsChanged)
    Q_PROPERTY(QString business READ business WRITE setBusiness NOTIFY changed)
    Q_PROPERTY(QVariantMap answered READ answered WRITE setAnswered NOTIFY changed)
    Q_PROPERTY(QVariantMap refusedSeen READ refusedSeen WRITE setRefusedSeen NOTIFY changed)
    Q_PROPERTY(int focusSeen READ focusSeen WRITE setFocusSeen NOTIFY changed)
    Q_PROPERTY(QString focusCheckedOn READ focusCheckedOn WRITE setFocusCheckedOn NOTIFY changed)
    Q_PROPERTY(bool focusHintSeen READ focusHintSeen WRITE setFocusHintSeen NOTIFY changed)
    Q_PROPERTY(int workSeen READ workSeen WRITE setWorkSeen NOTIFY changed)
    Q_PROPERTY(bool setupDone READ setupDone WRITE setSetupDone NOTIFY changed)
    Q_PROPERTY(bool setupStarted READ setupStarted WRITE setSetupStarted NOTIFY changed)
    Q_PROPERTY(bool byClient READ byClient WRITE setByClient NOTIFY changed)
    Q_PROPERTY(int askAfterMinutes READ askAfterMinutes WRITE setAskAfterMinutes NOTIFY trackerSettingsChanged)
    Q_PROPERTY(QString appearance READ appearance WRITE setAppearance NOTIFY changed)
    Q_PROPERTY(QString problem READ problem NOTIFY problemChanged)
    Q_PROPERTY(QString path READ path CONSTANT)
    Q_PROPERTY(QString localUrl READ localUrl CONSTANT)
    Q_PROPERTY(QString serverUrl READ serverUrl WRITE setServerUrl NOTIFY serverUrlChanged)

public:
    explicit Settings(QObject *parent = nullptr);

    int dayStartHour() const { return number("dayStartHour", 4, 0, 23); }
    int targetHours() const { return number("targetHours", 0, 0, 16); }
    int focusMinutes() const { return number("focusMinutes", 25, 5, 180); }
    int idleMinutes() const { return number("idleMinutes", 3, 1, 60); }
    int remoteGapMinutes() const { return number("remoteGapMinutes", 10, 1, 60); }
    bool remoteWork() const { return m_values.value("remoteWork", true).toBool(); }
    QStringList ignoredApps() const { return m_values.value("ignoredApps").toStringList(); }
    /** "count" keeps the time without a title, "skip" records nothing. */
    QString privateWindows() const { return m_values.value("privateWindows").toString() == "skip" ? "skip" : "count"; }
    /** The clients in the order in which they came. It gives each its color. */
    QStringList clientOrder() const { return m_values.value("clientOrder").toStringList(); }
    /** The clients in the order of their number keys, if the owner changed it. */
    QStringList keyOrder() const { return m_values.value("keyOrder").toStringList(); }
    bool billing() const { return m_values.value("billing").toBool(); }
    int rounding() const { return number("rounding", 0, 0, 60); }
    QString currency() const { return m_values.value("currency", "€").toString(); }
    double taxPercent() const { return m_values.value("taxPercent").toDouble(); }
    int dueDays() const { return number("dueDays", 14, 0, 120); }
    bool decimalComma() const { return m_values.value("decimalComma", QLocale::system().decimalPoint() == ",").toBool(); }
    bool windowTitles() const { return m_values.value("windowTitles").toBool(); }
    int remindAtHour() const { return number("remindAtHour", 0, 0, 23); }
    QString business() const { return m_values.value("business").toString(); }
    QVariantMap answered() const { return m_values.value("answered").toMap(); }
    /** The refused events that the owner knows: how many, and the time of their file. */
    QVariantMap refusedSeen() const { return m_values.value("refusedSeen").toMap(); }
    int focusSeen() const { return m_values.value("focusSeen").toInt(); }
    QString focusCheckedOn() const { return m_values.value("focusCheckedOn").toString(); }
    bool focusHintSeen() const { return m_values.value("focusHintSeen").toBool(); }
    int workSeen() const { return m_values.value("workSeen").toInt(); }
    bool setupDone() const { return m_values.value("setupDone").toBool(); }
    /** The first client is there, so the setup goes on after a restart. */
    bool setupStarted() const { return m_values.value("setupStarted").toBool(); }
    bool byClient() const { return m_values.value("byClient", true).toBool(); }
    int askAfterMinutes() const { return number("askAfterMinutes", 0, 0, 60); }
    /** "dark", "light" or "desktop". A new installation follows the desktop. An older file has only the switch for desktop colors. */
    QString appearance() const { return m_values.value("appearance", m_values.value("desktopColors").toBool() ? "desktop" : "dark").toString(); }
    QString serverUrl() const;
    QString problem() const { return m_problem; }
    QString path() const { return m_path; }
    QString localUrl() const { return "http://localhost:" + qEnvironmentVariable("PERSONALE_PORT", "8696"); }

    Q_INVOKABLE void reload();

    void setDayStartHour(int value) { set("dayStartHour", value); }
    void setTargetHours(int value) { set("targetHours", value); }
    void setFocusMinutes(int value) { set("focusMinutes", value); }
    void setIdleMinutes(int value) { set("idleMinutes", value); }
    void setRemoteGapMinutes(int value) { set("remoteGapMinutes", value); }
    void setRemoteWork(bool value) { set("remoteWork", value); }
    void setIgnoredApps(const QStringList &value) { set("ignoredApps", value); }
    void setPrivateWindows(const QString &value) { set("privateWindows", value); }
    void setClientOrder(const QStringList &value) { set("clientOrder", value); }
    void setKeyOrder(const QStringList &value) { set("keyOrder", value); }
    void setBilling(bool value) { set("billing", value); }
    void setRounding(int value) { set("rounding", value); }
    void setCurrency(const QString &value) { set("currency", value.trimmed()); }
    void setTaxPercent(double value) { set("taxPercent", value); }
    void setDueDays(int value) { set("dueDays", value); }
    void setDecimalComma(bool value) { set("decimalComma", value); }
    void setWindowTitles(bool value) { set("windowTitles", value); }
    void setRemindAtHour(int value) { set("remindAtHour", value); }
    void setBusiness(const QString &value) { set("business", value.trimmed()); }
    void setAnswered(const QVariantMap &value) { set("answered", value); }
    void setRefusedSeen(const QVariantMap &value) { set("refusedSeen", value); }
    void setFocusSeen(int value) { set("focusSeen", value); }
    void setFocusCheckedOn(const QString &value) { set("focusCheckedOn", value); }
    void setFocusHintSeen(bool value) { set("focusHintSeen", value); }
    void setWorkSeen(int value) { set("workSeen", value); }
    void setSetupDone(bool value) { set("setupDone", value); }
    void setSetupStarted(bool value) { set("setupStarted", value); }
    void setByClient(bool value) { set("byClient", value); }
    void setAskAfterMinutes(int value) { set("askAfterMinutes", value); }
    void setAppearance(const QString &value) { set("appearance", value); }
    void setServerUrl(const QString &value) { set("serverUrl", withScheme(value.trimmed())); }

signals:
    void changed();
    void trackerSettingsChanged();
    void serverUrlChanged();
    void problemChanged();
    void saveFailed(const QString &message);

private:
    static QString withScheme(const QString &url);
    int number(const QString &key, int fallback, int low, int high) const;
    void set(const QString &key, const QVariant &value);
    bool load();
    void announce();

    QString m_path;
    QString m_problem;
    QVariantMap m_values;
};

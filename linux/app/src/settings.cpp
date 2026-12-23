#include "settings.h"

#include <QDir>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>

Settings::Settings(QObject *parent)
    : QObject(parent),
      m_path(QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + "/personale/settings.json") {
    QFile file(m_path);
    if (file.open(QIODevice::ReadOnly))
        m_values = QJsonDocument::fromJson(file.readAll()).object().toVariantMap();
}

QString Settings::serverUrl() const {
    const QString port = qEnvironmentVariable("PERSONALE_PORT", "8696");
    const QString fallback = qEnvironmentVariable("PERSONALE_BASE_URL", "http://localhost:" + port);
    const QString url = m_values.value("serverUrl").toString();
    return url.isEmpty() ? fallback : url;
}

int Settings::number(const QString &key, int fallback, int low, int high) const {
    return std::clamp(m_values.value(key, fallback).toInt(), low, high);
}

void Settings::set(const QString &key, const QVariant &value, void (Settings::*notify)()) {
    if (m_values.value(key) == value)
        return;
    m_values.insert(key, value);
    QDir().mkpath(QFileInfo(m_path).absolutePath());
    QSaveFile file(m_path);
    file.setDirectWriteFallback(false);
    const QByteArray json = QJsonDocument(QJsonObject::fromVariantMap(m_values)).toJson();
    if (!file.open(QIODevice::WriteOnly) || file.write(json) != json.size() || !file.commit())
        emit saveFailed(tr("Could not save %1: %2").arg(m_path, file.errorString()));
    emit (this->*notify)();
}

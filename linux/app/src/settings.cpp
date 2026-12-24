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
    load();
}

bool Settings::load() {
    QFile file(m_path);
    QVariantMap values;
    QString problem;
    if (file.open(QIODevice::ReadOnly)) {
        QJsonParseError error;
        const QJsonDocument document = QJsonDocument::fromJson(file.readAll(), &error);
        if (document.isObject())
            values = document.object().toVariantMap();
        else
            problem = error.error ? error.errorString() : tr("it is not a JSON object");
    } else if (file.exists()) {
        problem = file.errorString();
    } else {
        values.insert("appearance", "desktop");
    }
    if (problem != m_problem) {
        m_problem = problem;
        emit problemChanged();
    }
    if (!problem.isEmpty())
        return false;
    m_values = values;
    return true;
}

void Settings::reload() {
    const QVariantMap before = m_values;
    if (load() && m_values != before)
        announce();
}

void Settings::announce() {
    emit changed();
    emit trackerSettingsChanged();
    emit serverUrlChanged();
}

QString Settings::serverUrl() const {
    const QString fallback = qEnvironmentVariable("PERSONALE_BASE_URL", localUrl());
    const QString url = m_values.value("serverUrl").toString();
    return withScheme(url.isEmpty() ? fallback : url);
}

QString Settings::withScheme(const QString &url) { return url.isEmpty() || url.contains("://") ? url : "http://" + url; }

int Settings::number(const QString &key, int fallback, int low, int high) const {
    bool isNumber = false;
    const int value = m_values.value(key).toInt(&isNumber);
    return std::clamp(isNumber ? value : fallback, low, high);
}

void Settings::set(const QString &key, const QVariant &value) {
    const QVariantMap known = m_values;
    if (!load()) {
        emit saveFailed(tr("Not saved. %1 has an error: %2").arg(m_path, m_problem));
        announce();
        return;
    }
    if (m_values.value(key) == value) {
        if (m_values != known)
            announce();
        return;
    }
    const QVariantMap before = m_values;
    m_values.insert(key, value);
    QDir().mkpath(QFileInfo(m_path).absolutePath());
    QSaveFile file(m_path);
    file.setDirectWriteFallback(false);
    const QByteArray json = QJsonDocument(QJsonObject::fromVariantMap(m_values)).toJson();
    if (!file.open(QIODevice::WriteOnly) || file.write(json) != json.size() || !file.commit()) {
        m_values = before;
        emit saveFailed(tr("Could not save %1: %2").arg(m_path, file.errorString()));
    }
    announce();
}

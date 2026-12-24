#include "icons.h"

#include <QFile>
#include <QFileInfo>
#include <QIcon>
#include <QPainter>
#include <QSvgRenderer>

static QImage appIcon(const QString &name, const QSize &pixels) {
    const QIcon icon = QFileInfo(name).isAbsolute() ? QIcon(name) : QIcon::fromTheme(name);
    const QSize large = pixels.expandedTo({64, 64});
    return icon.pixmap(large, 1.0).toImage().scaled(pixels, Qt::KeepAspectRatio, Qt::SmoothTransformation);
}

static QImage lineIcon(const QString &name, const QString &color, const QSize &pixels) {
    QImage image(pixels, QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::transparent);
    QFile file(":/Personale/assets/icons/" + name + ".svg");
    if (!file.open(QIODevice::ReadOnly)) {
        qWarning("no icon named %s", qPrintable(name));
        return image;
    }
    QByteArray svg = file.readAll();
    svg.replace("currentColor", "#" + color.toUtf8());
    svg.replace("stroke-width=\"2\"", "stroke-width=\"1.75\"");
    QPainter painter(&image);
    QSvgRenderer(svg).render(&painter);
    return image;
}

QImage Icons::requestImage(const QString &id, QSize *size, const QSize &requested) {
    const bool isApp = id.startsWith("app/");
    const QSize pixels = requested.isValid() ? requested : isApp ? QSize(32, 32) : QSize(24, 24);
    *size = pixels;
    const QString key = id + ' ' + QString::number(pixels.width()) + 'x' + QString::number(pixels.height());
    const QMutexLocker lock(&m_mutex);
    if (const QImage *known = m_images.object(key))
        return *known;
    const QImage image = isApp ? appIcon(id.mid(4), pixels) : lineIcon(id.section('/', 0, 0), id.section('/', 1, 1), pixels);
    m_images.insert(key, new QImage(image), image.sizeInBytes());
    return image;
}

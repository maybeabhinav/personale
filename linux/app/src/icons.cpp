#include "icons.h"

#include <QFile>
#include <QFileInfo>
#include <QIcon>
#include <QPainter>
#include <QSvgRenderer>

static QImage appIcon(const QString &name, QSize *size, const QSize &pixels) {
    const QIcon icon = QFileInfo(name).isAbsolute() ? QIcon(name) : QIcon::fromTheme(name);
    *size = pixels;
    const QSize large = pixels.expandedTo({64, 64});
    return icon.pixmap(large, 1.0).toImage().scaled(pixels, Qt::KeepAspectRatio, Qt::SmoothTransformation);
}

QImage Icons::requestImage(const QString &id, QSize *size, const QSize &requested) {
    if (id.startsWith("app/"))
        return appIcon(id.mid(4), size, requested.isValid() ? requested : QSize(32, 32));
    const QString name = id.section('/', 0, 0);
    const QString color = id.section('/', 1, 1);
    const QSize pixels = requested.isValid() ? requested : QSize(24, 24);
    *size = pixels;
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

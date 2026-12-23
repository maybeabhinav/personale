#include "rows.h"

QVariant Rows::data(const QModelIndex &index, int role) const {
    return index.isValid() && role == Qt::UserRole ? m_items.value(index.row()) : QVariant();
}

QString Rows::keyOf(const QVariant &item) const {
    const QVariantMap fields = item.toMap();
    QString key;
    for (const QString &name : m_keys)
        key += fields.value(name).toString() + QChar(0x1f);
    return key;
}

void Rows::setItems(const QVariantList &items) {
    for (int row = 0; row < items.size(); ++row) {
        const QString key = keyOf(items[row]);
        int found = row;
        while (found < m_items.size() && keyOf(m_items[found]) != key)
            ++found;
        if (found == m_items.size()) {
            beginInsertRows({}, row, row);
            m_items.insert(row, items[row]);
            endInsertRows();
            continue;
        }
        if (found != row) {
            beginMoveRows({}, found, found, {}, row);
            m_items.move(found, row);
            endMoveRows();
        }
        if (m_items[row] != items[row]) {
            m_items[row] = items[row];
            emit dataChanged(index(row), index(row));
        }
    }
    if (m_items.size() > items.size()) {
        beginRemoveRows({}, int(items.size()), int(m_items.size()) - 1);
        m_items.resize(items.size());
        endRemoveRows();
    }
    emit itemsChanged();
}

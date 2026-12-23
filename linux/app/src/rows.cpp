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
    if (m_keyed != m_keys) {
        m_keyed = m_keys;
        for (int row = 0; row < m_items.size(); ++row)
            m_itemKeys[row] = keyOf(m_items[row]);
    }
    for (int row = 0; row < items.size(); ++row) {
        const QString key = keyOf(items[row]);
        int found = row;
        while (found < m_itemKeys.size() && m_itemKeys[found] != key)
            ++found;
        if (found == m_items.size()) {
            beginInsertRows({}, row, row);
            m_items.insert(row, items[row]);
            m_itemKeys.insert(row, key);
            endInsertRows();
            continue;
        }
        if (found != row) {
            beginMoveRows({}, found, found, {}, row);
            m_items.move(found, row);
            m_itemKeys.move(found, row);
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
        m_itemKeys.resize(items.size());
        endRemoveRows();
    }
    emit itemsChanged();
}

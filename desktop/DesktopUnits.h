#pragma once

#include <QObject>

class DesktopUnits final : public QObject
{
    Q_OBJECT

public:
    explicit DesktopUnits(QObject *parent = nullptr)
        : QObject(parent)
    {
    }

    Q_INVOKABLE qreal gu(qreal value) const
    {
        return value * 8.0;
    }

    Q_INVOKABLE qreal dp(qreal value) const
    {
        return value;
    }
};

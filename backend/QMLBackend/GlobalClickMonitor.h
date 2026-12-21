#pragma once

#include <QQuickItem>
#include <QPointer>
#include <QPointF>

class QQuickWindow;

// Observes completed primary-button clicks without accepting or consuming
// input events, so buttons, text fields and Flickables keep their behaviour.
class GlobalClickMonitor : public QQuickItem
{
    Q_OBJECT

public:
    explicit GlobalClickMonitor(QQuickItem *parent = nullptr);

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

signals:
    void clicked(qreal clickX, qreal clickY);

private:
    void attachToWindow(QQuickWindow *window);
    // Boolean state
    bool m_primaryPressed = false;

    // Value state
    QPointF m_pressPosition;

    // QObject reference
    QPointer<QQuickWindow> m_window;
};

#include "GlobalClickMonitor.h"

#include <QEvent>
#include <QMouseEvent>
#include <QQuickWindow>
#include <QTouchEvent>

GlobalClickMonitor::GlobalClickMonitor(QQuickItem *parent)
    : QQuickItem(parent)
{
    setAcceptedMouseButtons(Qt::NoButton);
    setFlag(QQuickItem::ItemHasContents, false);

    connect(this, &QQuickItem::windowChanged,
            this, &GlobalClickMonitor::attachToWindow);
}

void GlobalClickMonitor::attachToWindow(QQuickWindow *window)
{
    if (m_window)
        m_window->removeEventFilter(this);

    m_window = window;

    if (m_window)
        m_window->installEventFilter(this);
}

bool GlobalClickMonitor::eventFilter(QObject *watched, QEvent *event)
{
    if (watched == m_window && event->type() == QEvent::TouchEnd) {
        const auto *touchEvent = static_cast<QTouchEvent *>(event);
        if (!touchEvent->touchPoints().isEmpty()) {
            const QPointF position = touchEvent->touchPoints().first().pos();
            emit clicked(position.x(), position.y());
        }
    } else if (watched == m_window && event->type() == QEvent::MouseButtonRelease) {
        const auto *mouseEvent = static_cast<QMouseEvent *>(event);

        if (mouseEvent->button() == Qt::LeftButton) {
            // QQuickWindow mouse coordinates match the full-window overlay.
            emit clicked(mouseEvent->localPos().x(),
                         mouseEvent->localPos().y());
        }
    }

    // Never consume the event: the original target handles it normally.
    return false;
}

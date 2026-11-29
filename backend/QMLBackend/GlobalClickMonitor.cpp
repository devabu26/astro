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
    if (watched != m_window)
        return false;

    // A short movement threshold distinguishes a tap/click from a swipe,
    // so scrolling a Flickable does not produce decorative particle bursts.
    const qreal clickThreshold = 18.0;

    if (event->type() == QEvent::TouchBegin) {
        const auto *touchEvent = static_cast<QTouchEvent *>(event);
        if (!touchEvent->touchPoints().isEmpty()) {
            m_pressPosition = touchEvent->touchPoints().first().pos();
            m_primaryPressed = true;
        }
    } else if (event->type() == QEvent::TouchEnd) {
        const auto *touchEvent = static_cast<QTouchEvent *>(event);
        if (m_primaryPressed && !touchEvent->touchPoints().isEmpty()) {
            const QPointF position = touchEvent->touchPoints().first().pos();
            if ((position - m_pressPosition).manhattanLength()
                <= clickThreshold) {
                emit clicked(position.x(), position.y());
            }
        }
        m_primaryPressed = false;
    } else if (event->type() == QEvent::TouchCancel) {
        m_primaryPressed = false;
    } else if (event->type() == QEvent::MouseButtonPress) {
        const auto *mouseEvent = static_cast<QMouseEvent *>(event);
        if (mouseEvent->button() == Qt::LeftButton) {
            m_pressPosition = mouseEvent->localPos();
            m_primaryPressed = true;
        }
    } else if (event->type() == QEvent::MouseButtonRelease) {
        const auto *mouseEvent = static_cast<QMouseEvent *>(event);
        if (mouseEvent->button() == Qt::LeftButton) {
            const QPointF position = mouseEvent->localPos();
            if (m_primaryPressed &&
                (position - m_pressPosition).manhattanLength()
                    <= clickThreshold) {
                emit clicked(position.x(), position.y());
            }
            m_primaryPressed = false;
        }
    }

    // Never consume the event: the original target handles it normally.
    return false;
}

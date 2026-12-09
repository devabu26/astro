#include "RenderLifecycleMonitor.h"

#include <QDebug>
#include <QEvent>
#include <QQuickWindow>
#include <QPlatformSurfaceEvent>
#include <QTimer>
#include <QWindow>

RenderLifecycleMonitor::RenderLifecycleMonitor(QQuickItem *parent)
    : QQuickItem(parent)
    , m_reportTimer(new QTimer(this))
{
    setFlag(QQuickItem::ItemHasContents, false);

    connect(this, &QQuickItem::windowChanged,
            this, &RenderLifecycleMonitor::attachToWindow);
    connect(m_reportTimer, &QTimer::timeout,
            this, &RenderLifecycleMonitor::reportRenderLifecycle);
    m_reportTimer->setInterval(2000);
}

bool RenderLifecycleMonitor::monitoringEnabled() const
{
    return m_monitoringEnabled;
}

void RenderLifecycleMonitor::setMonitoringEnabled(bool enabled)
{
    if (m_monitoringEnabled == enabled)
        return;

    m_monitoringEnabled = enabled;
    if (enabled) {
        m_reportTimer->start();
        qInfo() << "ASTRO_RENDER_DIAG: monitoring enabled"
                << "windowAttached:" << !m_window.isNull();
    } else {
        m_reportTimer->stop();
        qInfo() << "ASTRO_RENDER_DIAG: monitoring disabled";
    }

    emit monitoringEnabledChanged();
}

void RenderLifecycleMonitor::attachToWindow(QQuickWindow *window)
{
    for (const QMetaObject::Connection &connection : m_windowConnections)
        disconnect(connection);
    m_windowConnections.clear();
    if (m_window)
        m_window->removeEventFilter(this);
    m_window = window;

    if (!m_window) {
        qInfo() << "ASTRO_RENDER_DIAG: detached from Quick window";
        return;
    }

    // Observe native surface/exposure transitions on the GUI thread. These
    // events reveal whether Mir changes the app's own surface during RTC teardown.
    m_window->installEventFilter(this);

    // Render-thread callbacks only increment atomics. All logging and window
    // state inspection happens later on this item's GUI thread.
    m_windowConnections.append(connect(
        window, &QQuickWindow::beforeSynchronizing, this,
        [this]() { m_beforeSynchronizing.fetch_add(1, std::memory_order_relaxed); },
        Qt::DirectConnection));
    m_windowConnections.append(connect(
        window, &QQuickWindow::afterRendering, this,
        [this]() { m_afterRendering.fetch_add(1, std::memory_order_relaxed); },
        Qt::DirectConnection));
    m_windowConnections.append(connect(
        window, &QQuickWindow::frameSwapped, this,
        [this]() { m_frameSwapped.fetch_add(1, std::memory_order_relaxed); },
        Qt::DirectConnection));
    m_windowConnections.append(connect(
        window, &QQuickWindow::sceneGraphInitialized, this,
        [this]() { m_sceneGraphInitialized.fetch_add(1, std::memory_order_relaxed); },
        Qt::DirectConnection));
    m_windowConnections.append(connect(
        window, &QQuickWindow::sceneGraphInvalidated, this,
        [this]() { m_sceneGraphInvalidated.fetch_add(1, std::memory_order_relaxed); },
        Qt::DirectConnection));

    m_windowConnections.append(connect(
        window, &QWindow::activeChanged, this, [this]() {
            if (m_window)
                qInfo() << "ASTRO_RENDER_DIAG: window active changed"
                        << m_window->isActive();
        }, Qt::QueuedConnection));
    m_windowConnections.append(connect(
        window, &QWindow::visibilityChanged, this,
        [this](QWindow::Visibility visibility) {
            qInfo() << "ASTRO_RENDER_DIAG: window visibility changed"
                    << static_cast<int>(visibility);
        }, Qt::QueuedConnection));

    qInfo() << "ASTRO_RENDER_DIAG: attached to Quick window"
            << "visible:" << window->isVisible()
            << "exposed:" << window->isExposed()
            << "active:" << window->isActive()
            << "visibility:" << static_cast<int>(window->visibility());
}

bool RenderLifecycleMonitor::eventFilter(QObject *watched, QEvent *event)
{
    if (watched == m_window && event) {
        switch (event->type()) {
        case QEvent::Expose:
            qInfo() << "ASTRO_RENDER_DIAG: native expose event"
                    << "exposed:" << m_window->isExposed()
                    << "visible:" << m_window->isVisible()
                    << "active:" << m_window->isActive();
            break;
        case QEvent::PlatformSurface: {
            const auto *surfaceEvent =
                static_cast<const QPlatformSurfaceEvent *>(event);
            const auto surfaceType = surfaceEvent->surfaceEventType();
            const char *surfaceTypeName = "unknown";
            switch (surfaceType) {
            case QPlatformSurfaceEvent::SurfaceCreated:
                surfaceTypeName = "SurfaceCreated";
                break;
            case QPlatformSurfaceEvent::SurfaceAboutToBeDestroyed:
                surfaceTypeName = "SurfaceAboutToBeDestroyed";
                break;
            }
            qInfo() << "ASTRO_RENDER_DIAG: native platform surface event"
                    << "surfaceEvent:" << surfaceTypeName
                    << "surfaceEventType:" << static_cast<int>(surfaceType)
                    << "exposed:" << m_window->isExposed()
                    << "visible:" << m_window->isVisible()
                    << "active:" << m_window->isActive();
            break;
        }
        case QEvent::Show:
        case QEvent::Hide:
        case QEvent::WindowStateChange:
            qInfo() << "ASTRO_RENDER_DIAG: native window state event"
                    << "event:" << (event->type() == QEvent::Show
                        ? "Show"
                        : event->type() == QEvent::Hide
                            ? "Hide" : "WindowStateChange")
                    << "exposed:" << m_window->isExposed()
                    << "visible:" << m_window->isVisible()
                    << "active:" << m_window->isActive()
                    << "visibility:" << static_cast<int>(m_window->visibility())
                    << "windowState:" << static_cast<int>(m_window->windowState());
            break;
        default:
            break;
        }
    }

    return QQuickItem::eventFilter(watched, event);
}

void RenderLifecycleMonitor::reportRenderLifecycle()
{
    if (!m_monitoringEnabled || !m_window)
        return;

    const quint64 beforeSync =
        m_beforeSynchronizing.load(std::memory_order_relaxed);
    const quint64 afterRender =
        m_afterRendering.load(std::memory_order_relaxed);
    const quint64 frames =
        m_frameSwapped.load(std::memory_order_relaxed);
    const quint64 graphInit =
        m_sceneGraphInitialized.load(std::memory_order_relaxed);
    const quint64 graphInvalid =
        m_sceneGraphInvalidated.load(std::memory_order_relaxed);

    qInfo() << "ASTRO_RENDER_DIAG: render lifecycle"
            << "windowVisible:" << m_window->isVisible()
            << "windowExposed:" << m_window->isExposed()
            << "windowActive:" << m_window->isActive()
            << "visibility:" << static_cast<int>(m_window->visibility())
            << "beforeSyncDelta:" << beforeSync - m_reportedBeforeSynchronizing
            << "afterRenderingDelta:" << afterRender - m_reportedAfterRendering
            << "frameSwappedDelta:" << frames - m_reportedFrameSwapped
            << "sceneGraphInitDelta:" << graphInit - m_reportedSceneGraphInitialized
            << "sceneGraphInvalidDelta:" << graphInvalid - m_reportedSceneGraphInvalidated
            << "frameSwappedTotal:" << frames;

    m_reportedBeforeSynchronizing = beforeSync;
    m_reportedAfterRendering = afterRender;
    m_reportedFrameSwapped = frames;
    m_reportedSceneGraphInitialized = graphInit;
    m_reportedSceneGraphInvalidated = graphInvalid;
}

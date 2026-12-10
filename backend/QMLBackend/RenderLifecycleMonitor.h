#pragma once

#include <QList>
#include <QMetaObject>
#include <QPointer>
#include <QEvent>
#include <QQuickItem>
#include <atomic>

class QQuickWindow;
class QTimer;

// Samples Qt Quick render lifecycle callbacks without doing work on the
// render thread. A GUI-thread timer reports callback counts and window state.
class RenderLifecycleMonitor : public QQuickItem
{
    Q_OBJECT
    Q_PROPERTY(bool monitoringEnabled READ monitoringEnabled
               WRITE setMonitoringEnabled NOTIFY monitoringEnabledChanged)

public:
    explicit RenderLifecycleMonitor(QQuickItem *parent = nullptr);

    bool monitoringEnabled() const;
    void setMonitoringEnabled(bool enabled);

signals:
    void monitoringEnabledChanged();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    void attachToWindow(QQuickWindow *window);
    void reportRenderLifecycle();

    QPointer<QQuickWindow> m_window;
    QTimer *m_reportTimer = nullptr;
    QList<QMetaObject::Connection> m_windowConnections;

    std::atomic<quint64> m_beforeSynchronizing{0};
    std::atomic<quint64> m_afterRendering{0};
    std::atomic<quint64> m_frameSwapped{0};
    std::atomic<quint64> m_sceneGraphInitialized{0};
    std::atomic<quint64> m_sceneGraphInvalidated{0};

    quint64 m_reportedBeforeSynchronizing = 0;
    quint64 m_reportedAfterRendering = 0;
    quint64 m_reportedFrameSwapped = 0;
    quint64 m_reportedSceneGraphInitialized = 0;
    quint64 m_reportedSceneGraphInvalidated = 0;
    bool m_monitoringEnabled = false;
};

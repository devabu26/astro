

#include "Backend.h"
#include "NetworkDiagnostics.h"
#include "NativeAalCamera.h"
#include "StorageWorker/StorageWorker.h"
#include "notifications/NotificationManager.h"

#include <QCoreApplication>
#include <QGuiApplication>
#include <QOpenGLContext>
#include <QOffscreenSurface>
#include <QSurfaceFormat>
#include <QStandardPaths>
#include <QDir>
#include <QFileInfo>
#include <QFile>
#include <QSaveFile>
#include <QDebug>
#include <QUuid>
#include <QMap>
#include <QVariantMap>
#include <QList>
#include <QThread>
#include <QMetaObject>
#include <functional>

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusReply>
#include <QDBusObjectPath>
#include <QDBusVariant>
#include <QDBusArgument>
#include <QDBusMetaType>
#include <QSettings>
#include <QTimer>
#include <QWindow>
#include <QQuickWindow>
#include <QPlatformSurfaceEvent>
#include <QPointer>
#include <QBackingStore>
#include <QPainter>
#include <QPixmap>
#include <QRegion>
#include <atomic>
#include <chrono>
#include <thread>




// A short-lived raster window that holds the last rendered frame while
// QtUbuntu recreates the application's native surface.
class AstroWindowSnapshotCover final : public QWindow
{
public:
    AstroWindowSnapshotCover(QWindow *parentWindow, const QPixmap &snapshot)
        : m_snapshot(snapshot)
    {
        setSurfaceType(QWindow::RasterSurface);
        setFlags(Qt::Tool | Qt::FramelessWindowHint |
                 Qt::WindowStaysOnTopHint | Qt::WindowDoesNotAcceptFocus);
        setTransientParent(parentWindow);
        setScreen(parentWindow->screen());
        setGeometry(parentWindow->geometry());
        m_backingStore = new QBackingStore(this);
    }

protected:
    bool event(QEvent *event) override
    {
        const bool handled = QWindow::event(event);
        if (event->type() == QEvent::Expose ||
            event->type() == QEvent::Resize) {
            if (isExposed())
                paintSnapshot();
        }
        return handled;
    }

private:
    void paintSnapshot()
    {
        if (!m_backingStore || !isExposed() || m_snapshot.isNull())
            return;

        const QSize pixelSize = size() * devicePixelRatio();
        m_backingStore->resize(pixelSize);
        const QRegion region(QRect(QPoint(0, 0), pixelSize));
        m_backingStore->beginPaint(region);
        QPainter painter(m_backingStore->paintDevice());
        painter.setRenderHint(QPainter::SmoothPixmapTransform, false);
        painter.drawPixmap(QRect(QPoint(0, 0), pixelSize), m_snapshot);
        painter.end();
        m_backingStore->endPaint();
        m_backingStore->flush(region, this);
    }

    QPixmap m_snapshot;
    QBackingStore *m_backingStore = nullptr;
};

// Temporary diagnostics for the Ubuntu Touch screen-share rendering issue.
// Monitor every QQuickWindow independently: call UI may use a different window.
namespace {
class AstroWindowLifecycleDiagnostics final : public QObject
{
    struct WindowCounters {
        QPointer<QQuickWindow> window;
        std::atomic<int> beforeSynchronizing{0};
        std::atomic<int> afterSynchronizing{0};
        std::atomic<int> beforeRendering{0};
        std::atomic<int> afterRendering{0};
        std::atomic<int> frameSwaps{0};
        std::atomic<int> sceneGraphInitialized{0};
        std::atomic<int> sceneGraphInvalidated{0};
    };

public:
    explicit AstroWindowLifecycleDiagnostics(QObject *parent = nullptr)
        : QObject(parent)
    {
        m_guiHeartbeatNs.store(steadyNowNs(), std::memory_order_release);
        m_watchdogThread = std::thread([this]() {
            bool stallReported = false;
            qint64 stallStartNs = 0;
            while (!m_watchdogStop.load(std::memory_order_acquire)) {
                std::this_thread::sleep_for(std::chrono::milliseconds(250));
                const qint64 now = steadyNowNs();
                const qint64 lastBeat =
                    m_guiHeartbeatNs.load(std::memory_order_acquire);
                const qint64 gapMs = (now - lastBeat) / 1000000;
                if (gapMs >= 1500 && !stallReported) {
                    stallReported = true;
                    stallStartNs = lastBeat;
                    qWarning() << "ASTRO_GUI_WATCHDOG: GUI heartbeat stalled"
                               << "gapMs:" << gapMs
                               << "watchdogThread:" << QThread::currentThreadId();
                } else if (gapMs < 750 && stallReported) {
                    qWarning() << "ASTRO_GUI_WATCHDOG: GUI heartbeat recovered"
                               << "stallMs:" << (now - stallStartNs) / 1000000
                               << "watchdogThread:" << QThread::currentThreadId();
                    stallReported = false;
                }
            }
        });

        m_timer.setInterval(1000);
        connect(&m_timer, &QTimer::timeout, this, [this]() {
            m_guiHeartbeatNs.store(steadyNowNs(), std::memory_order_release);
            if (qGuiApp) {
                const auto windows = qGuiApp->allWindows();
                for (QWindow *window : windows)
                    attachWindow(window);
                qInfo() << "ASTRO_WINDOW_DIAG: window inventory"
                        << "count:" << windows.size();
            }

            for (auto it = m_monitors.begin(); it != m_monitors.end(); ++it) {
                WindowCounters *c = it.value();
                QQuickWindow *w = c->window;
                if (!w)
                    continue;
                qInfo() << "ASTRO_WINDOW_DIAG: 1s"
                        << "window:" << static_cast<const void *>(w)
                        << "objectName:" << w->objectName()
                        << "title:" << w->title()
                        << "type:" << static_cast<int>(w->type())
                        << "visible:" << w->isVisible()
                        << "exposed:" << w->isExposed()
                        << "active:" << w->isActive()
                        << "visibility:" << static_cast<int>(w->visibility())
                        << "size:" << w->size()
                        << "sceneGraphReady:" << w->isSceneGraphInitialized()
                        << "beforeSync:" << c->beforeSynchronizing.exchange(0)
                        << "afterSync:" << c->afterSynchronizing.exchange(0)
                        << "beforeRender:" << c->beforeRendering.exchange(0)
                        << "afterRender:" << c->afterRendering.exchange(0)
                        << "frameSwaps:" << c->frameSwaps.exchange(0)
                        << "sceneGraphInit:" << c->sceneGraphInitialized.exchange(0)
                        << "sceneGraphInvalidated:" << c->sceneGraphInvalidated.exchange(0)
                        << "guiThread:" << QThread::currentThreadId();
            }
        });
        m_timer.start();
    }

    ~AstroWindowLifecycleDiagnostics() override
    {
        m_watchdogStop.store(true, std::memory_order_release);
        if (m_watchdogThread.joinable())
            m_watchdogThread.join();
    }

protected:
    bool eventFilter(QObject *watched, QEvent *event) override
    {
        auto *window = qobject_cast<QWindow *>(watched);
        if (!window)
            return QObject::eventFilter(watched, event);

        attachWindow(window);
        switch (event->type()) {
        case QEvent::PlatformSurface: {
            const auto *surfaceEvent = static_cast<const QPlatformSurfaceEvent *>(event);
            logWindowEvent("platformSurface", window,
                           static_cast<int>(surfaceEvent->surfaceEventType()));
            break;
        }
        case QEvent::Expose:
        case QEvent::Show:
        case QEvent::Hide:
        case QEvent::WindowStateChange: {
            const int eventType = static_cast<int>(event->type());
            logWindowEvent("preDispatch", window, eventType);
            QPointer<QWindow> guardedWindow(window);
            QTimer::singleShot(0, this, [guardedWindow, eventType]() {
                if (guardedWindow)
                    logWindowEvent("postDispatch", guardedWindow, eventType);
            });
            break;
        }
        default:
            break;
        }
        return QObject::eventFilter(watched, event);
    }

private:
    static qint64 steadyNowNs()
    {
        return std::chrono::duration_cast<std::chrono::nanoseconds>(
            std::chrono::steady_clock::now().time_since_epoch()
        ).count();
    }

    static void logWindowEvent(const char *stage, QWindow *w, int eventType)
    {
        qInfo() << "ASTRO_WINDOW_DIAG:" << stage
                << "event:" << eventType
                << "window:" << static_cast<const void *>(w)
                << "objectName:" << w->objectName()
                << "title:" << w->title()
                << "visible:" << w->isVisible()
                << "exposed:" << w->isExposed()
                << "active:" << w->isActive()
                << "visibility:" << static_cast<int>(w->visibility())
                << "size:" << w->size()
                << "thread:" << QThread::currentThreadId();
    }

    void attachWindow(QWindow *window)
    {
        if (!window || m_seenWindows.contains(window))
            return;
        m_seenWindows.insert(window);

        qInfo() << "ASTRO_WINDOW_DIAG: window discovered"
                << "window:" << static_cast<const void *>(window)
                << "class:" << window->metaObject()->className()
                << "objectName:" << window->objectName()
                << "title:" << window->title()
                << "type:" << static_cast<int>(window->type())
                << "visible:" << window->isVisible()
                << "exposed:" << window->isExposed()
                << "size:" << window->size();

        connect(window, &QObject::destroyed, this, [this, window]() {
            m_seenWindows.remove(window);
            m_monitors.remove(static_cast<QQuickWindow *>(window));
            qInfo() << "ASTRO_WINDOW_DIAG: window destroyed"
                    << "window:" << static_cast<const void *>(window);
        });

        auto *quickWindow = qobject_cast<QQuickWindow *>(window);
        if (!quickWindow)
            return;

        auto *c = new WindowCounters;
        c->window = quickWindow;
        m_monitors.insert(quickWindow, c);

        connect(quickWindow, &QQuickWindow::beforeSynchronizing, this,
                [c]() { c->beforeSynchronizing.fetch_add(1); }, Qt::DirectConnection);
        connect(quickWindow, &QQuickWindow::afterSynchronizing, this,
                [c]() { c->afterSynchronizing.fetch_add(1); }, Qt::DirectConnection);
        connect(quickWindow, &QQuickWindow::beforeRendering, this,
                [c]() { c->beforeRendering.fetch_add(1); }, Qt::DirectConnection);
        connect(quickWindow, &QQuickWindow::afterRendering, this,
                [c]() { c->afterRendering.fetch_add(1); }, Qt::DirectConnection);
        connect(quickWindow, &QQuickWindow::frameSwapped, this,
                [c]() { c->frameSwaps.fetch_add(1); }, Qt::DirectConnection);
        connect(quickWindow, &QQuickWindow::sceneGraphInitialized, this, [c, quickWindow]() {
            c->sceneGraphInitialized.fetch_add(1);
            qInfo() << "ASTRO_WINDOW_DIAG: sceneGraphInitialized"
                    << "window:" << static_cast<const void *>(quickWindow)
                    << "thread:" << QThread::currentThreadId();
        }, Qt::DirectConnection);
        connect(quickWindow, &QQuickWindow::sceneGraphInvalidated, this, [c, quickWindow]() {
            c->sceneGraphInvalidated.fetch_add(1);
            qWarning() << "ASTRO_WINDOW_DIAG: sceneGraphInvalidated"
                       << "window:" << static_cast<const void *>(quickWindow)
                       << "thread:" << QThread::currentThreadId();
        }, Qt::DirectConnection);
        connect(quickWindow, &QQuickWindow::sceneGraphError, this,
                [quickWindow](QQuickWindow::SceneGraphError error, const QString &message) {
            qCritical() << "ASTRO_WINDOW_DIAG: sceneGraphError"
                        << "window:" << static_cast<const void *>(quickWindow)
                        << "error:" << static_cast<int>(error)
                        << "message:" << message
                        << "thread:" << QThread::currentThreadId();
        }, Qt::DirectConnection);
    }

    QTimer m_timer;
    std::atomic<qint64> m_guiHeartbeatNs{0};
    std::atomic<bool> m_watchdogStop{false};
    std::thread m_watchdogThread;
    QSet<QWindow *> m_seenWindows;
    QHash<QQuickWindow *, WindowCounters *> m_monitors;
};
} // namespace

// =============================================================
// Backend construction and worker-thread setup
// =============================================================



Backend::Backend(QObject *parent)
    : QObject(parent)
{
    QCoreApplication::setApplicationName(
        QStringLiteral("astro.madabu")
    );

    const QString privacyPath =
        QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation);
    if (!privacyPath.isEmpty()) {
        QDir privacyDirectory(privacyPath);
        if (privacyDirectory.mkpath(QStringLiteral("."))) {
            QSettings privacySettings(
                privacyDirectory.filePath(QStringLiteral("privacy.ini")),
                QSettings::IniFormat
            );
            m_onlySendToVerifiedUsers = privacySettings.value(
                QStringLiteral("encryption/onlySendToVerifiedUsers"), false
            ).toBool();
            m_allowUnverifiedRtcDevices = privacySettings.value(
                QStringLiteral("rtc/allowUnverifiedDevices"), false
            ).toBool();
        }
    }

    m_notificationManager = new NotificationManager(this);
    m_networkDiagnostics = new NetworkDiagnostics(this);

    m_nativeRtcCamera = new NativeAalCamera(this);
    connect(
        m_nativeRtcCamera,
        &NativeAalCamera::frameReceived,
        this,
        [this](const QString &roomId, const QImage &image) {
            if (roomId == m_rtcCameraRoomId)
                processRtcCameraImage(roomId, image);
        },
        Qt::QueuedConnection
    );

    if (qGuiApp) {
        auto *windowDiagnostics =
            new AstroWindowLifecycleDiagnostics(qGuiApp);
        qGuiApp->installEventFilter(windowDiagnostics);
        qInfo() << "ASTRO_WINDOW_DIAG: lifecycle monitor installed";
    }

    if (qGuiApp) {
        m_applicationState = static_cast<int>(qGuiApp->applicationState());
        m_applicationActive =
            qGuiApp->applicationState() == Qt::ApplicationActive;

        qInfo() << "ASTRO_APP_LIFECYCLE: initial state"
                << m_applicationState
                << "active:" << m_applicationActive
                << "applicationId:" << QCoreApplication::applicationName();

        connect(
            qGuiApp,
            &QGuiApplication::applicationStateChanged,
            this,
            [this](Qt::ApplicationState state) {
                const bool active = state == Qt::ApplicationActive;
                const int stateValue = static_cast<int>(state);
                if (m_applicationState == stateValue)
                    return;

                const int previousState = m_applicationState;
                m_applicationState = stateValue;
                qInfo() << "ASTRO_APP_LIFECYCLE: state transition"
                        << previousState << "->" << stateValue
                        << "active:" << active
                        << "thread:" << QThread::currentThreadId();

                emit applicationStateChanged(stateValue);
                if (m_applicationActive != active) {
                    m_applicationActive = active;
                    if (!active)
                        cancelVoiceRecording();
                    emit applicationActiveChanged(active);
                }
            }
        );
    }

    // ---------------------------------------------------------
    // Create the dedicated storage thread and worker.
    // ---------------------------------------------------------

    m_storageThread = new QThread(this);
    m_storageWorker = new StorageWorker();

    // QtUbuntu's camera backend supplies GLTextureHandle frames. Give the
    // camera worker its own context, created on the GUI thread and shared
    // with Qt Quick where a global share context is available.
    QOpenGLContext *cameraContext = new QOpenGLContext(m_storageWorker);
    QOpenGLContext *shareContext = QOpenGLContext::globalShareContext();
    if (shareContext)
        cameraContext->setShareContext(shareContext);

    cameraContext->setScreen(QGuiApplication::primaryScreen());
    cameraContext->setFormat(
        shareContext ? shareContext->format() : QSurfaceFormat::defaultFormat()
    );

    if (cameraContext->create()) {
        QOffscreenSurface *cameraSurface = new QOffscreenSurface(
            QGuiApplication::primaryScreen(), this
        );
        cameraSurface->setFormat(cameraContext->format());
        cameraSurface->create();

        if (cameraSurface->isValid()) {
            m_storageWorker->setRtcCameraOpenGLContext(
                cameraContext, cameraSurface
            );
            qInfo() << "RTC camera OpenGL context initialised;"
                    << "shared:" << (shareContext != nullptr);
        } else {
            qWarning() << "RTC camera offscreen OpenGL surface unavailable";
            delete cameraSurface;
            delete cameraContext;
        }
    } else {
        qWarning() << "RTC camera OpenGL context could not be created";
        delete cameraContext;
    }

    // Moving the worker also moves its child OpenGL context. The offscreen
    // surface remains GUI-thread-owned, as required by Qt.
    m_storageWorker->moveToThread(m_storageThread);

    // Defer Mir teardown until Astro is backgrounded. No main-window
    // visibility or native-surface manipulation is needed on Stop.
    connect(this, &Backend::applicationActiveChanged,
            m_storageWorker, &StorageWorker::setApplicationActive,
            Qt::QueuedConnection);

    connect(
        m_storageThread,
        &QThread::finished,
        m_storageWorker,
        &QObject::deleteLater
    );

    // ---------------------------------------------------------
    // Encrypted storage request connections
    // ---------------------------------------------------------

    connect(
        this,
        &Backend::requestOpenStorage,
        m_storageWorker,
        &StorageWorker::openStorage,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestSetRtcAllowUnverifiedDevices,
        m_storageWorker,
        &StorageWorker::setRtcAllowUnverifiedDevices,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestCloseStorage,
        m_storageWorker,
        &StorageWorker::closeStorage,
        Qt::QueuedConnection
    );

    // ---------------------------------------------------------
    // Matrix account request connections
    // ---------------------------------------------------------

    connect(
        this,
        &Backend::requestLoginMatrix,
        m_storageWorker,
        &StorageWorker::loginMatrix,
        Qt::QueuedConnection
    );

    connect(this, &Backend::requestListMatrixAccounts, m_storageWorker, &StorageWorker::listMatrixAccounts, Qt::QueuedConnection);
    connect(this, &Backend::requestAddMatrixAccount, m_storageWorker, &StorageWorker::addMatrixAccount, Qt::QueuedConnection);
    connect(this, &Backend::requestSwitchMatrixAccount, m_storageWorker, &StorageWorker::switchMatrixAccount, Qt::QueuedConnection);
    connect(this, &Backend::requestReauthenticateMatrixAccount, m_storageWorker, &StorageWorker::reauthenticateMatrixAccount, Qt::QueuedConnection);
    connect(this, &Backend::requestRemoveMatrixAccount, m_storageWorker, &StorageWorker::removeMatrixAccount, Qt::QueuedConnection);

    connect(
        this,
        &Backend::requestLogoutMatrix,
        m_storageWorker,
        &StorageWorker::logoutMatrix,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestSetPushToken,
        m_storageWorker,
        &StorageWorker::setPushToken,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestSetPushPrivacyLevel,
        m_storageWorker,
        &StorageWorker::setPushPrivacyLevel,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestSetPushNotificationsEnabled,
        m_storageWorker,
        &StorageWorker::setPushNotificationsEnabled,
        Qt::QueuedConnection
    );

    // ---------------------------------------------------------
    // Matrix room and Space request connections
    // ---------------------------------------------------------

    connect(
        this,
        &Backend::requestFetchMatrixRooms,
        m_storageWorker,
        &StorageWorker::fetchMatrixRooms,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestFetchMatrixAccountProfile,
        m_storageWorker,
        &StorageWorker::fetchMatrixAccountProfile,
        Qt::QueuedConnection
    );

    connect(this, &Backend::requestFetchMatrixAccountEmails, m_storageWorker,
            &StorageWorker::fetchMatrixAccountEmails, Qt::QueuedConnection);
    connect(this, &Backend::requestAddMatrixAccountEmail, m_storageWorker,
            &StorageWorker::requestAddMatrixAccountEmail, Qt::QueuedConnection);
    connect(this, &Backend::requestCompleteMatrixAccountEmail, m_storageWorker,
            &StorageWorker::completeMatrixAccountEmail, Qt::QueuedConnection);
    connect(this, &Backend::requestRemoveMatrixAccountEmail, m_storageWorker,
            &StorageWorker::removeMatrixAccountEmail, Qt::QueuedConnection);

    connect(
        this,
        &Backend::requestFetchMatrixUserProfile,
        m_storageWorker,
        &StorageWorker::fetchMatrixUserProfile,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestSetMatrixAccountTimeZone,
        m_storageWorker,
        &StorageWorker::setMatrixAccountTimeZone,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestSetMatrixAccountPronouns,
        m_storageWorker,
        &StorageWorker::setMatrixAccountPronouns,
        Qt::QueuedConnection
    );
    connect(
        this,
        &Backend::requestSetMatrixAccountDescription,
        m_storageWorker,
        &StorageWorker::setMatrixAccountDescription,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestSetMatrixAccountDisplayName,
        m_storageWorker,
        &StorageWorker::setMatrixAccountDisplayName,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestUploadMatrixAccountAvatar,
        m_storageWorker,
        &StorageWorker::uploadMatrixAccountAvatar,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestRemoveMatrixAccountAvatar,
        m_storageWorker,
        &StorageWorker::removeMatrixAccountAvatar,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestFetchMatrixDevices,
        m_storageWorker,
        &StorageWorker::fetchMatrixDevices,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestStartDeviceVerification,
        m_storageWorker,
        &StorageWorker::requestDeviceVerification,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestMatrixDeviceManagementUrl,
        m_storageWorker,
        &StorageWorker::checkMatrixDeviceManagementUrl,
        Qt::QueuedConnection
    );

    connect(
        m_storageWorker,
        &StorageWorker::matrixDeviceManagementUrlReady,
        this,
        &Backend::matrixDeviceManagementUrlReady,
        Qt::QueuedConnection
    );

   connect(
       this,
       &Backend::requestLogoutAllMatrixDevices,
       m_storageWorker,
       &StorageWorker::logoutAllMatrixDevices,
       Qt::QueuedConnection
   );

   connect(
       this,
       &Backend::requestRevokeMatrixDevice,
       m_storageWorker,
       &StorageWorker::revokeMatrixDevice,
       Qt::QueuedConnection
   );
   connect(
       this,
       &Backend::requestExportMatrixRoomKeys,
       m_storageWorker,
       &StorageWorker::exportMatrixRoomKeys,
       Qt::QueuedConnection
   );
   connect(
       this,
       &Backend::requestImportMatrixRoomKeys,
       m_storageWorker,
       &StorageWorker::importMatrixRoomKeys,
       Qt::QueuedConnection
   );

   connect(
       this,
       &Backend::requestRenameMatrixDevice,
       m_storageWorker,
       &StorageWorker::renameMatrixDevice,
       Qt::QueuedConnection
   );
// ---------------------------------------------------------
    connect(
       this,
       &Backend::requestSyncMatrixRooms,
       m_storageWorker,
       &StorageWorker::syncMatrixRooms,
       Qt::QueuedConnection
   );

   connect(
       this,
       &Backend::requestResumeMatrixSync,
       m_storageWorker,
       &StorageWorker::resumeMatrixSync,
       Qt::QueuedConnection
   );

   // Matrix room timeline request connection.
   connect(
        m_storageWorker,
        &StorageWorker::matrixLiveTimelineUpdated,
        this,
        &Backend::matrixLiveTimelineUpdated
   );

   // Forward MatrixRTC membership updates directly to Backend.
   // These must not pass through NotificationManager.
   connect(
       m_storageWorker,
       &StorageWorker::matrixRtcMembershipsUpdated,
       this,
       &Backend::matrixRtcMembershipsUpdated
   );

   connect(
       m_storageWorker,
       &StorageWorker::matrixRtcActionFinished,
       this,
       &Backend::matrixRtcActionFinished
   );

   // Forward LiveKit audio events and action results separately from MatrixRTC.
   connect(
       m_storageWorker,
       &StorageWorker::matrixRtcAudioEventsUpdated,
       this,
       &Backend::matrixRtcAudioEventsUpdated
   );

   connect(
       m_storageWorker,
       &StorageWorker::matrixRtcAudioActionFinished,
       this,
       &Backend::matrixRtcAudioActionFinished
   );

   connect(
        m_storageWorker,
        &StorageWorker::matrixRtcVideoActionFinished,
        this,
        &Backend::matrixRtcVideoActionFinished
    );

    connect(
        m_storageWorker,
        &StorageWorker::matrixRtcBackgroundCameraActionFinished,
        this,
        &Backend::matrixRtcBackgroundCameraActionFinished
    );

   connect(
        m_storageWorker,
        &StorageWorker::matrixRtcScreenShareActionFinished,
        this,
        [this](const QString &roomId, const QString &error) {
            qInfo() << "ASTRO_SCREEN_SHARE_DIAG: backend completion received"
                    << "room:" << roomId
                    << "error:" << error;
            emit matrixRtcScreenShareActionFinished(roomId, error);
        }
    );

    connect(
        m_storageWorker,
        &StorageWorker::matrixRtcRemoteVideoFrame,
        this,
        &Backend::matrixRtcRemoteVideoFrame
    );

    connect(
        m_storageWorker,
        &StorageWorker::matrixRtcLocalVideoFrame,
        this,
        &Backend::matrixRtcLocalVideoFrame
    );

   connect(
       m_storageWorker,
       &StorageWorker::matrixLiveTimelineUpdated,
       m_notificationManager,
       &NotificationManager::processTimelineJson
   );

   connect(
       m_notificationManager,
       &NotificationManager::notificationReceived,
       this,
       &Backend::notificationReceived
   );

   connect(
       this,
       &Backend::requestFetchRoomMembers,
       m_storageWorker,
       &StorageWorker::fetchRoomMembers,
       Qt::QueuedConnection
   );

   connect(
       this,
       &Backend::requestFetchSharedRoomMemberships,
       m_storageWorker,
       &StorageWorker::fetchSharedRoomMemberships,
       Qt::QueuedConnection
   );

   connect(
       this,
       &Backend::requestFetchRoomTimeline,
       m_storageWorker,
       &StorageWorker::fetchRoomTimeline,
       Qt::QueuedConnection
   );

   connect(
       this,
       &Backend::requestReleaseRoomTimeline,
       m_storageWorker,
       &StorageWorker::deactivateRoomTimeline,
       Qt::QueuedConnection
   );

   connect(
       this,
       &Backend::requestRefreshRoomTimelineWorker,
       m_storageWorker,
       &StorageWorker::refreshRoomTimeline,
       Qt::QueuedConnection
   );

   connect(
       this,
       &Backend::requestLeaveMatrixRoom,
       m_storageWorker,
       &StorageWorker::leaveMatrixRoom,
       Qt::QueuedConnection
   );

   connect(
       m_storageWorker,
       &StorageWorker::matrixRoomLeaveFinished,
       this,
       [this](const QString &roomId, const QString &error) {
           emit matrixRoomLeaveFinished(roomId, error);
       }
   );

   connect(
       this,
       &Backend::requestInviteUserToRoom,
       m_storageWorker,
       &StorageWorker::inviteUserToRoom,
       Qt::QueuedConnection
   );

   connect(
       m_storageWorker,
       &StorageWorker::matrixRoomInviteFinished,
       this,
       [this](const QString &roomId, const QString &userId, const QString &error) {
           emit matrixRoomInviteFinished(roomId, userId, error);
       }
   );

   connect(
       this,
       &Backend::requestSetRoomNotificationsMuted,
       m_storageWorker,
       &StorageWorker::setRoomNotificationsMuted,
       Qt::QueuedConnection
   );

   connect(
       m_storageWorker,
       &StorageWorker::matrixRoomNotificationsMuteFinished,
       this,
       [this](const QString &roomId, bool muted, const QString &error) {
           if (error.isEmpty()) {
               const QString configPath =
                   QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation);
               if (!configPath.isEmpty()) {
                   QDir directory(configPath);
                   if (directory.mkpath(QStringLiteral("."))) {
                       QSettings settings(
                           directory.filePath(QStringLiteral("privacy.ini")),
                           QSettings::IniFormat
                       );
                       settings.setValue(
                           QStringLiteral("roomNotificationsMuted/") + roomId,
                           muted
                       );
                       settings.sync();
                       if (settings.status() != QSettings::NoError)
                           qWarning() << "ASTRO_NOTIFICATIONS: could not persist room mute state for" << roomId;
                   }
               }
           }
           emit matrixRoomNotificationsMuteFinished(roomId, muted, error);
       }
   );

   connect(
        this,
        &Backend::requestPaginateRoomTimeline,
        m_storageWorker,
        &StorageWorker::paginateRoomTimeline,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestMarkRoomAsRead,
        m_storageWorker,
        &StorageWorker::markRoomAsRead,
        Qt::QueuedConnection
    );

    connect(this, &Backend::requestWatchRoomTyping, m_storageWorker, &StorageWorker::watchRoomTyping, Qt::QueuedConnection);
    connect(this, &Backend::requestSetRoomTyping, m_storageWorker, &StorageWorker::setRoomTyping, Qt::QueuedConnection);
    connect(m_storageWorker, &StorageWorker::matrixTypingUsersChanged, this, &Backend::matrixTypingUsersChanged);

    connect(
        this,
        &Backend::requestSendRoomMessage,
        m_storageWorker,
        &StorageWorker::sendRoomMessage,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestCreateRoomPoll,
        m_storageWorker,
        &StorageWorker::createRoomPoll,
        Qt::QueuedConnection
    );
    connect(
        this,
        &Backend::requestVoteRoomPoll,
        m_storageWorker,
        &StorageWorker::voteRoomPoll,
        Qt::QueuedConnection
    );
    connect(
        this,
        &Backend::requestEndRoomPoll,
        m_storageWorker,
        &StorageWorker::endRoomPoll,
        Qt::QueuedConnection
    );
    connect(
        m_storageWorker,
        &StorageWorker::matrixPollActionFinished,
        this,
        &Backend::matrixPollActionFinished
    );

    connect(
        this,
        &Backend::requestCreateDirectChat,
        m_storageWorker,
        &StorageWorker::createDirectChat,
        Qt::QueuedConnection
    );

    connect(
        m_storageWorker,
        &StorageWorker::matrixDirectChatCreated,
        this,
        [this](const QString &roomId, const QString &error) {
            emit matrixDirectChatCreated(roomId, error);
        }
    );

    connect(
        this,
        &Backend::requestCreateSpace,
        m_storageWorker,
        &StorageWorker::createSpace,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestCreateRoom,
        m_storageWorker,
        &StorageWorker::createRoom,
        Qt::QueuedConnection
    );

    connect(
        m_storageWorker,
        &StorageWorker::matrixRoomCreated,
        this,
        [this](const QString &roomId, const QString &error) {
            emit matrixRoomCreated(roomId, error);
        }
    );

    connect(
        m_storageWorker,
        &StorageWorker::matrixSpaceCreated,
        this,
        [this](const QString &roomId, const QString &error) {
            emit matrixSpaceCreated(roomId, error);
        }
    );

    connect(
        this,
        &Backend::requestSendRoomAttachment,
        m_storageWorker,
        &StorageWorker::sendRoomAttachment,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestSendRoomVoiceMessage,
        m_storageWorker,
        &StorageWorker::sendRoomVoiceMessage,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestAcceptRtcCall,
        m_storageWorker,
        &StorageWorker::acceptRtcCall,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestDeclineRtcCall,
        m_storageWorker,
        &StorageWorker::declineRtcCall,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestJoinRtcRoom,
        m_storageWorker,
        &StorageWorker::joinRtcRoom,
        Qt::QueuedConnection
    );

   connect(
       this,
       &Backend::requestLeaveRtcRoom,
       m_storageWorker,
       &StorageWorker::leaveRtcRoom,
       Qt::QueuedConnection
   );

   connect(
       this,
       &Backend::requestStartRtcAudio,
       m_storageWorker,
       &StorageWorker::startRtcAudio,
       Qt::QueuedConnection
   );

   connect(
       this,
       &Backend::requestSetRtcAudioProcessingOptions,
       m_storageWorker,
       &StorageWorker::setRtcAudioProcessingOptions,
       Qt::QueuedConnection
   );
    connect(
        this,
        &Backend::requestStartRtcVideo,
        m_storageWorker,
        &StorageWorker::startRtcVideo,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestStopRtcVideo,
        m_storageWorker,
        &StorageWorker::stopRtcVideo,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestStartRtcBackgroundCamera,
        m_storageWorker,
        &StorageWorker::startRtcBackgroundCamera,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestStopRtcBackgroundCamera,
        m_storageWorker,
        &StorageWorker::stopRtcBackgroundCamera,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestStartRtcScreenShare,
        m_storageWorker,
        &StorageWorker::startRtcScreenShare,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestStopRtcScreenShare,
        m_storageWorker,
        &StorageWorker::stopRtcScreenShare,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestSwitchRtcCamera,
        m_storageWorker,
        &StorageWorker::switchRtcCamera,
        Qt::QueuedConnection
    );

   connect(
       this,
       &Backend::requestStopRtcAudio,
       m_storageWorker,
       &StorageWorker::stopRtcAudio,
       Qt::QueuedConnection
   );

   connect(
       this,
       &Backend::requestSetRtcAudioMuted,
       m_storageWorker,
       &StorageWorker::setRtcAudioMuted,
       Qt::QueuedConnection
   );

   connect(
       this,
       &Backend::requestSetRtcMicrophoneGain,
       m_storageWorker,
       &StorageWorker::setRtcMicrophoneGain,
       Qt::QueuedConnection
   );

   connect(
       this,
       &Backend::requestSetRtcScreenShareAudioGain,
       m_storageWorker,
       &StorageWorker::setRtcScreenShareAudioGain,
       Qt::QueuedConnection
   );

   connect(
       this,
       &Backend::requestSetRtcMicrophoneDevice,
       m_storageWorker,
       &StorageWorker::setRtcMicrophoneDevice,
       Qt::QueuedConnection
   );

   connect(
       this,
       &Backend::requestToggleRoomReaction,
        m_storageWorker,
        &StorageWorker::toggleRoomReaction,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestSendRoomReply,
        m_storageWorker,
        &StorageWorker::sendRoomReply,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestEditRoomMessage,
        m_storageWorker,
        &StorageWorker::editRoomMessage,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestRedactRoomEvent,
        m_storageWorker,
        &StorageWorker::redactRoomEvent,
        Qt::QueuedConnection
    );

    connect(
        m_storageWorker,
        &StorageWorker::matrixMessageActionFinished,
        this,
        &Backend::matrixMessageActionFinished,
        Qt::QueuedConnection
    );

    // ---------------------------------------------------------
    // Matrix device verification request connections
    // ---------------------------------------------------------

    connect(
        this,
        &Backend::requestAcceptVerificationRequest,
        m_storageWorker,
        &StorageWorker::acceptVerificationRequest,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestCancelVerificationRequest,
        m_storageWorker,
        &StorageWorker::cancelVerificationRequest,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestConfirmVerification,
        m_storageWorker,
        &StorageWorker::confirmVerification,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestMismatchVerification,
        m_storageWorker,
        &StorageWorker::mismatchVerification,
        Qt::QueuedConnection
    );

    // Forward verification action results back to QML.
    connect(
        m_storageWorker,
        &StorageWorker::matrixVerificationActionFinished,
        this,
        &Backend::matrixVerificationActionFinished,
        Qt::QueuedConnection
    );


   connect(
       m_storageWorker,
       &StorageWorker::matrixRoomMembersUpdated,
       this,
       &Backend::matrixRoomMembersRetrieved
   );

   connect(
       m_storageWorker,
       &StorageWorker::sharedRoomMembershipsUpdated,
       this,
       &Backend::matrixSharedRoomsRetrieved
   );

   // Forward room timeline results to QML.
   connect(
       m_storageWorker,
       &StorageWorker::matrixTimelineUpdated,
       this,
       [this](
           const QString &roomId,
           quint64 requestId,
           const QString &json,
           const QString &error
       )
       {
           if (requestId != 0 && m_timelineRequestIds.value(roomId, 0) != requestId)
               return;
           emit matrixTimelineRetrieved(roomId, requestId, json, error);
       }
   );

   connect(
        m_storageWorker,
        &StorageWorker::matrixOlderTimelineUpdated,
        this,
        [this](
            const QString &roomId,
            quint64 requestId,
            const QString &json,
            const QString &error
        )
        {
            if (requestId != 0 && m_timelineRequestIds.value(roomId, 0) != requestId)
                return;
            emit matrixOlderTimelineRetrieved(roomId, requestId, json, error);
        }
    );

    connect(
        m_storageWorker,
        &StorageWorker::matrixMessageSent,
        this,
        [this](
            const QString &roomId,
            const QString &eventId,
            const QString &error
        )
        {
            emit matrixMessageSent(roomId, eventId, error);
        }
    );

    connect(
        m_storageWorker,
        &StorageWorker::matrixAttachmentSent,
        this,
        [this](
            const QString &requestKey,
            const QString &roomId,
            const QString &eventId,
            const QString &error
        )
        {
            emit matrixAttachmentSent(
                requestKey, roomId, eventId, error
            );
        }
    );

    connect(
        m_storageWorker,
        &StorageWorker::matrixAttachmentProgress,
        this,
        &Backend::matrixAttachmentProgress,
        Qt::QueuedConnection
    );

    connect(
        m_storageWorker,
        &StorageWorker::matrixReactionToggled,
        this,
        [this](
            const QString &roomId,
            const QString &eventId,
            const QString &reactionKey,
            bool added,
            const QString &error
        )
        {
            emit matrixReactionToggled(
                roomId, eventId, reactionKey, added, error
            );
        }
    );


   // Matrix media request connections
    // ---------------------------------------------------------

    connect(
        this,
        &Backend::requestFetchRoomAvatar,
        m_storageWorker,
        &StorageWorker::fetchRoomAvatar,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestFetchSenderAvatar,
        m_storageWorker,
        &StorageWorker::fetchSenderAvatar,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestFetchMessageImage,
        m_storageWorker,
        &StorageWorker::fetchMessageImage,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestExportMessageImage,
        m_storageWorker,
        &StorageWorker::exportMessageImage,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestFetchMessageThumbnail,
        m_storageWorker,
        &StorageWorker::fetchMessageThumbnail,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestFetchMessageVideo,
        m_storageWorker,
        &StorageWorker::fetchMessageVideo,
        Qt::QueuedConnection
    );

    connect(
        this,
        &Backend::requestFetchMessagePdf,
        m_storageWorker,
        &StorageWorker::fetchMessagePdf,
        Qt::QueuedConnection
    );

    // =========================================================
    // Storage worker response connections
    // =========================================================

    // ---------------------------------------------------------
    // Successful storage opening
    // ---------------------------------------------------------

    connect(
        m_storageWorker,
        &StorageWorker::storageOpened,
        this,
        [this]()
        {
            m_storageOperationInProgress = false;

            setStorageReady(true);

            if (!m_pendingStoragePassphrase.isEmpty()) {
                if (automaticStorageUnlockAvailable()
                    && !requireStoragePasswordAtStartup()) {
                    const QString keyPath = QDir(
                        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
                    ).filePath(QStringLiteral("automatic-storage-unlock.key"));
                    QSaveFile keyFile(keyPath);
                    if (keyFile.open(QIODevice::WriteOnly)) {
                        const bool ownerOnly = keyFile.setPermissions(
                            QFileDevice::ReadOwner | QFileDevice::WriteOwner
                        );
                        const QByteArray encoded = m_pendingStoragePassphrase.toUtf8();
                        if (ownerOnly && keyFile.write(encoded) == encoded.size()) {
                            if (!keyFile.commit())
                                qWarning() << "ASTRO_STORAGE: Could not commit startup key";
                        } else {
                            keyFile.cancelWriting();
                            qWarning() << "ASTRO_STORAGE: Could not write owner-only startup key";
                        }
                    } else {
                        qWarning() << "ASTRO_STORAGE: Could not open startup key file";
                    }
                }
                m_pendingStoragePassphrase.fill(QChar(0));
                m_pendingStoragePassphrase.clear();
            }

            emit storageStatusChanged(
                QStringLiteral(
                    "Encrypted storage opened successfully"
                )
            );
        }
    );

    // ---------------------------------------------------------
    // Successful storage closing
    // ---------------------------------------------------------

    connect(
        m_storageWorker,
        &StorageWorker::storageClosed,
        this,
        [this]()
        {
            m_storageOperationInProgress = false;

            setStorageReady(false);
            m_matrixSessionActive = false;

            emit storageStatusChanged(
                tr("Encrypted storage closed")
            );
        }
    );

    // ---------------------------------------------------------
    // Storage errors
    // ---------------------------------------------------------

    connect(
        m_storageWorker,
        &StorageWorker::storageFailed,
        this,
        [this](const QString &error)
        {
            m_storageOperationInProgress = false;
            m_pendingStoragePassphrase.fill(QChar(0));
            m_pendingStoragePassphrase.clear();

            emit storageStatusChanged(error);
        }
    );

    // ---------------------------------------------------------
    connect(
        m_storageWorker,
        &StorageWorker::matrixRoomsFailed,
        this,
        [this](const QString &error)
        {
            m_storageOperationInProgress = false;

            emit storageStatusChanged(
                tr("Matrix room sync failed: ") + error
            );
        },
        Qt::QueuedConnection
    );

    // Deliver the encrypted Astro room snapshot as soon as storage is unlocked.
    connect(
        m_storageWorker,
        &StorageWorker::roomCacheLoaded,
        this,
        [this](const QString &json) {
            emit matrixRoomCacheLoaded(json);
        },
        Qt::QueuedConnection
    );

    connect(
        m_storageWorker,
        &StorageWorker::sessionRestoreStarted,
        this,
        &Backend::matrixSessionRestoreStarted,
        Qt::QueuedConnection
    );

    // Matrix session restoration
    // ---------------------------------------------------------

    connect(
        m_storageWorker,
        &StorageWorker::sessionRestored,
        this,
        [this](bool restored)
        {
            m_matrixSessionActive = restored;
            emit matrixSessionRestored(restored);

            emit storageStatusChanged(
                restored
                    ? tr("Matrix session restored")
                    : QStringLiteral(
                        "Storage unlocked. Please sign in to Matrix."
                    )
            );
        }
    );

    // =========================================================
    // Matrix account response connections
    // =========================================================

    // ---------------------------------------------------------
    // Matrix login
    // ---------------------------------------------------------

    connect(
        m_storageWorker,
        &StorageWorker::matrixLoginSucceeded,
        this,
        [this]()
        {
            m_storageOperationInProgress = false;
            m_matrixSessionActive = true;

            emit matrixLoginSucceeded();
        }
    );

    connect(m_storageWorker, &StorageWorker::matrixAccountsUpdated, this,
        [this](const QString &json, const QString &error) { emit matrixAccountsRetrieved(json, error); }, Qt::QueuedConnection);
    connect(m_storageWorker, &StorageWorker::matrixAccountReauthenticated, this,
        [this](const QString &accountId, const QString &error) {
            m_storageOperationInProgress = false;
            if (error.isEmpty()) {
                m_matrixSessionActive = true;
                emit matrixAccountReauthenticationFinished(accountId, QString());
            } else {
                emit matrixAccountReauthenticationFinished(accountId, error);
            }
        }, Qt::QueuedConnection);
    connect(m_storageWorker, &StorageWorker::matrixActiveAccountChanged, this,
        [this](const QString &accountId, const QString &error) {
            m_storageOperationInProgress = false;
            if (error.isEmpty()) {
                m_matrixSessionActive = !accountId.isEmpty();
                emit matrixActiveAccountChanged(accountId, QString());
                if (!accountId.isEmpty()) emit matrixLoginSucceeded();
            } else emit matrixActiveAccountChanged(accountId, error);
        }, Qt::QueuedConnection);

    // ---------------------------------------------------------
    // Matrix logout
    // ---------------------------------------------------------

    connect(
        m_storageWorker,
        &StorageWorker::matrixLogoutSucceeded,
        this,
        [this]()
        {
            m_storageOperationInProgress = false;
            m_matrixSessionActive = false;

            emit matrixLogoutSucceeded();

            emit storageStatusChanged(
                tr("Logged out of Matrix")
            );
        }
    );

    // =========================================================
   connect(
        m_storageWorker,
        &StorageWorker::dataDeletionFinished,
        this,
        [this](
            bool deleted,
            bool storageWasUnlocked,
            bool logoutAttempted,
            bool logoutSucceeded,
            const QString &logoutError,
            const QString &deletionError
        )
        {
            m_storageOperationInProgress = false;

            if (deleted) {
                setStorageReady(false);

                if (m_onlySendToVerifiedUsers) {
                    m_onlySendToVerifiedUsers = false;
                    emit onlySendToVerifiedUsersChanged();
                }

                emit dataDeleted();
            }

            emit dataDeletionFinished(
                deleted,
                storageWasUnlocked,
                logoutAttempted,
                logoutSucceeded,
                logoutError,
                deletionError
            );
        }
    );

    // Matrix room and Space response connections
   // =========================================================

   connect(
       m_storageWorker,
       &StorageWorker::matrixRoomsUpdated,
       this,
       [this](const QString &json, bool finished)
       {
           // Forward cached or freshly synchronised rooms to QML.
           // QML can queue avatar requests while handling the cached list.
           emit matrixRoomsRetrieved(json, finished);

           // Deliver cached rooms, then perform the network catch-up sync.
           if (!finished) {
               emit requestSyncMatrixRooms();
               return;
           }

           m_storageOperationInProgress = false;

           emit storageStatusChanged(
               tr("Matrix rooms retrieved")
           );
       },
       Qt::QueuedConnection
   );

   connect(
       m_storageWorker,
       &StorageWorker::matrixSyncResumeFinished,
       this,
       [this](const QString &error) {

           if (!error.isEmpty()) {
               emit storageStatusChanged(
                   tr("Matrix sync resume failed: ") + error
               );
           }
       },
       Qt::QueuedConnection
   );

   connect(
       m_storageWorker,
       &StorageWorker::matrixAccountProfileUpdated,
       this,
       [this](const QString &json, const QString &error) {
           emit matrixAccountProfileRetrieved(json, error);
       },
       Qt::QueuedConnection
   );

   connect(m_storageWorker, &StorageWorker::matrixAccountEmailsUpdated, this,
       [this](const QString &json, const QString &error) {
           emit matrixAccountEmailsRetrieved(json, error);
       }, Qt::QueuedConnection);
   connect(m_storageWorker, &StorageWorker::matrixAccountEmailActionFinished, this,
       [this](const QString &action, const QString &email, const QString &error) {
           emit matrixAccountEmailActionFinished(action, email, error);
       }, Qt::QueuedConnection);

   connect(
       m_storageWorker,
       &StorageWorker::matrixUserProfileUpdated,
       this,
       [this](const QString &userId, const QString &json, const QString &error) {
           emit matrixUserProfileRetrieved(userId, json, error);
       },
       Qt::QueuedConnection
   );

   connect(
       m_storageWorker,
       &StorageWorker::matrixAccountProfileChangeFinished,
       this,
       &Backend::matrixAccountProfileChangeFinished,
       Qt::QueuedConnection
   );

   connect(
       m_storageWorker,
       &StorageWorker::matrixDevicesUpdated,
       this,
       [this](const QString &json, const QString &error) {
           emit matrixDevicesRetrieved(json, error);
       },
       Qt::QueuedConnection
   );

   connect(
       m_storageWorker,
       &StorageWorker::matrixDeviceVerificationFinished,
       this,
       &Backend::matrixDeviceVerificationFinished,
       Qt::QueuedConnection
   );


   connect(
       m_storageWorker,
       &StorageWorker::matrixAllDevicesLogoutFinished,
       this,
       &Backend::matrixAllDevicesLogoutFinished,
       Qt::QueuedConnection
   );

   connect(
       m_storageWorker,
       &StorageWorker::matrixDeviceRevocationFinished,
       this,
       &Backend::matrixDeviceRevocationFinished,
       Qt::QueuedConnection
   );
   connect(
       m_storageWorker,
       &StorageWorker::matrixRoomKeysExported,
       this,
       &Backend::matrixRoomKeysExported,
       Qt::QueuedConnection
   );
   connect(
       m_storageWorker,
       &StorageWorker::matrixRoomKeysImported,
       this,
       &Backend::matrixRoomKeysImported,
       Qt::QueuedConnection
   );

   connect(
       m_storageWorker,
       &StorageWorker::matrixDeviceRenameFinished,
       this,
       &Backend::matrixDeviceRenameFinished,
       Qt::QueuedConnection
   );
// =========================================================
     // Matrix media and room avatar response connections
   // =========================================================

   // ---------------------------------------------------------
   // Successfully retrieved room avatar
   // ---------------------------------------------------------

   connect(
        m_storageWorker,
        &StorageWorker::roomAvatarRetrieved,
        this,
        [this](
            const QString &roomId,
            const QString &dataUrl
        )
        {
            emit roomAvatarRetrieved(roomId, dataUrl);
        }
    );

    // ---------------------------------------------------------
    // Room avatar retrieval failure
    // ---------------------------------------------------------

    connect(
        m_storageWorker,
        &StorageWorker::roomAvatarFailed,
        this,
        [this](
            const QString &roomId,
            const QString &error
        )
        {
            emit roomAvatarFailed(roomId, error);
        }
    );

    connect(
        m_storageWorker,
        &StorageWorker::senderAvatarRetrieved,
        this,
        [this](
            const QString &requestKey,
            const QString &dataUrl
        )
        {
            emit senderAvatarRetrieved(requestKey, dataUrl);
        }
    );

    connect(
        m_storageWorker,
        &StorageWorker::senderAvatarFailed,
        this,
        [this](
            const QString &requestKey,
            const QString &error
        )
        {
            emit senderAvatarFailed(requestKey, error);
        }
    );

    connect(
        m_storageWorker,
        &StorageWorker::messageImageRetrieved,
        this,
        [this](
            const QString &requestKey,
            const QString &dataUrl
        )
        {
            emit messageImageRetrieved(requestKey, dataUrl);
        }
    );

    connect(
        m_storageWorker,
        &StorageWorker::messageImageFailed,
        this,
        [this](
            const QString &requestKey,
            const QString &error
        )
        {
            emit messageImageFailed(requestKey, error);
        }
    );

    connect(
        m_storageWorker,
        &StorageWorker::messageImageExported,
        this,
        [this](
            const QString &requestKey,
            const QString &fileUrl,
            const QString &fileName
        )
        {
            emit messageImageExported(
                requestKey,
                fileUrl,
                fileName
            );
        }
    );

    connect(
        m_storageWorker,
        &StorageWorker::messageImageExportFailed,
        this,
        [this](
            const QString &requestKey,
            const QString &error
        )
        {
            emit messageImageExportFailed(requestKey, error);
        }
    );

    connect(
        m_storageWorker,
        &StorageWorker::messageThumbnailRetrieved,
        this,
        [this](
            const QString &requestKey,
            const QString &dataUrl
        )
        {
            emit messageThumbnailRetrieved(requestKey, dataUrl);
        }
    );

    connect(
        m_storageWorker,
        &StorageWorker::messageThumbnailFailed,
        this,
        [this](
            const QString &requestKey,
            const QString &error
        )
        {
            emit messageThumbnailFailed(requestKey, error);
        }
    );

    connect(
        m_storageWorker,
        &StorageWorker::messageVideoRetrieved,
        this,
        [this](
            const QString &requestKey,
            const QString &fileUrl
        )
        {
            emit messageVideoRetrieved(requestKey, fileUrl);
        }
    );

    connect(
        m_storageWorker,
        &StorageWorker::messageVideoFailed,
        this,
        [this](
            const QString &requestKey,
            const QString &error
        )
        {
            emit messageVideoFailed(requestKey, error);
        }
    );

    connect(m_storageWorker, &StorageWorker::messagePdfRetrieved,
            this, [this](const QString &key, const QString &url) {
        emit messagePdfRetrieved(key, url);
    });
    connect(m_storageWorker, &StorageWorker::messagePdfFailed,
            this, [this](const QString &key, const QString &error) {
        emit messagePdfFailed(key, error);
    });

    // ---------------------------------------------------------
    // Start the worker thread after all connections exist.
    // ---------------------------------------------------------

    m_storageThread->start();
    emit requestSetRtcAllowUnverifiedDevices(m_allowUnverifiedRtcDevices);

    // ---------------------------------------------------------
    // Report the application data directory.
    // Do not create it here.
    // ---------------------------------------------------------

    const QString path =
        QStandardPaths::writableLocation(
            QStandardPaths::AppDataLocation
        );

    if (path.isEmpty()) {
        qWarning()
            << "Astro: Could not determine application data directory";
    } else {
        qInfo()
            << "Astro: Application data directory:"
            << path;
    }
}

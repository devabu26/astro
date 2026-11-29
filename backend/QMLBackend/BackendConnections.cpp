

#include "Backend.h"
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
#include <QStringList>
#include <limits>

namespace {

QString defaultRouteInterface()
{
    QString bestInterface;
    quint32 bestMetric = std::numeric_limits<quint32>::max();

    // IPv4 routes: interface, destination, gateway, flags, ..., metric.
    QFile ipv4Routes(QStringLiteral("/proc/net/route"));
    if (ipv4Routes.open(QIODevice::ReadOnly | QIODevice::Text)) {
        while (!ipv4Routes.atEnd()) {
            const QStringList fields =
                QString::fromLatin1(ipv4Routes.readLine()).simplified()
                    .split(QLatin1Char(' '));
            if (fields.size() < 8 ||
                fields.at(1) != QStringLiteral("00000000"))
                continue;

            bool flagsOk = false;
            bool metricOk = false;
            const quint32 flags = fields.at(3).toUInt(&flagsOk, 16);
            const quint32 metric = fields.at(6).toUInt(&metricOk);
            if (!flagsOk || !metricOk || !(flags & 0x1))
                continue;

            if (metric < bestMetric) {
                bestMetric = metric;
                bestInterface = fields.at(0);
            }
        }
    }

    // IPv6 routes: destination, prefix, source, prefix, next hop,
    // metric, refcount, use, flags, interface. Consider these as well
    // when the device has no IPv4 default route.
    QFile ipv6Routes(QStringLiteral("/proc/net/ipv6_route"));
    if (ipv6Routes.open(QIODevice::ReadOnly | QIODevice::Text)) {
        while (!ipv6Routes.atEnd()) {
            const QStringList fields =
                QString::fromLatin1(ipv6Routes.readLine()).simplified()
                    .split(QLatin1Char(' '));
            if (fields.size() < 10 ||
                fields.at(0) != QString(32, QLatin1Char('0')) ||
                fields.at(1) != QStringLiteral("00"))
                continue;

            bool flagsOk = false;
            bool metricOk = false;
            const quint32 metric = fields.at(5).toUInt(&metricOk, 16);
            const quint32 flags = fields.at(8).toUInt(&flagsOk, 16);
            if (!flagsOk || !metricOk || !(flags & 0x1))
                continue;

            if (metric < bestMetric) {
                bestMetric = metric;
                bestInterface = fields.at(9);
            }
        }
    }

    return bestInterface;
}

QString connectionTypeForInterface(const QString &interfaceName)
{
    const QString name = interfaceName.toLower();

    if (name.startsWith(QStringLiteral("wlan")) ||
        name.startsWith(QStringLiteral("wlp")) ||
        name.startsWith(QStringLiteral("wl")))
        return QStringLiteral("wifi");

    if (name.startsWith(QStringLiteral("rmnet")) ||
        name.startsWith(QStringLiteral("ccmni")) ||
        name.startsWith(QStringLiteral("wwan")) ||
        name.startsWith(QStringLiteral("pdp")))
        return QStringLiteral("cellular");

    if (name.startsWith(QStringLiteral("eth")) ||
        name.startsWith(QStringLiteral("en")) ||
        name.startsWith(QStringLiteral("usb")))
        return QStringLiteral("ethernet");

    return QStringLiteral("unknown");
}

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

    const QString configPath =
        QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation);
    if (!configPath.isEmpty()) {
        QDir configDirectory(configPath);
        if (configDirectory.mkpath(QStringLiteral("."))) {
            QSettings networkSettings(
                configDirectory.filePath(QStringLiteral("network.ini")),
                QSettings::IniFormat
            );
            const QString savedPolicy = networkSettings.value(
                QStringLiteral("network/mobileDataPolicy"),
                QStringLiteral("allow_all")
            ).toString();
            if (savedPolicy == QStringLiteral("allow_all") ||
                savedPolicy == QStringLiteral("restrict_background") ||
                savedPolicy == QStringLiteral("block_all")) {
                m_mobileDataPolicy = savedPolicy;
            }
        }
    }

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
        }
    }

    m_notificationManager = new NotificationManager(this);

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
                    emit applicationActiveChanged(active);
                    applyMobileDataPolicy();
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

   connect(
       this,
       &Backend::requestPauseMatrixSync,
       m_storageWorker,
       &StorageWorker::pauseMatrixSync,
       Qt::QueuedConnection
   );

   connect(
       this,
       &Backend::requestEnforceMobileDataBlock,
       m_storageWorker,
       &StorageWorker::enforceMobileDataBlock,
       Qt::QueuedConnection
   );

   connect(
       m_storageWorker,
       &StorageWorker::matrixSyncPauseFinished,
       this,
       [this](const QString &error) {
           if (!error.isEmpty())
               emit storageStatusChanged(
                   QStringLiteral("Could not pause Matrix syncing: ") + error
               );
       },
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
       &Backend::requestFetchRoomTimeline,
       m_storageWorker,
       &StorageWorker::fetchRoomTimeline,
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

    connect(
        this,
        &Backend::requestSendRoomMessage,
        m_storageWorker,
        &StorageWorker::sendRoomMessage,
        Qt::QueuedConnection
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
        &Backend::requestSendRoomAttachment,
        m_storageWorker,
        &StorageWorker::sendRoomAttachment,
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

    // ASTRO_RTC_VIDEO_STAGE3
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


   // Forward room timeline results to QML.
   connect(
       m_storageWorker,
       &StorageWorker::matrixTimelineUpdated,
       this,
       [this](
           const QString &roomId,
           const QString &json,
           const QString &error
       )
       {
           emit matrixTimelineRetrieved(roomId, json, error);
       }
   );

   connect(
        m_storageWorker,
        &StorageWorker::matrixOlderTimelineUpdated,
        this,
        [this](
            const QString &roomId,
            const QString &json,
            const QString &error
        )
        {
            emit matrixOlderTimelineRetrieved(roomId, json, error);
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
                QStringLiteral("Encrypted storage closed")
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
                QStringLiteral("Matrix room sync failed: ") + error
            );
        },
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
            if (restored)
                applyMobileDataPolicy();

            emit storageStatusChanged(
                restored
                    ? QStringLiteral("Matrix session restored")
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
            applyMobileDataPolicy();

            emit storageStatusChanged(
                QStringLiteral("Matrix login successful")
            );
        }
    );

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
                QStringLiteral("Logged out of Matrix")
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

                // Clear cached preferences as well as their files. The
                // application remains alive after a reset, so these values
                // must not survive in Backend's in-memory state.
                if (m_mobileDataPolicy != QStringLiteral("allow_all")) {
                    m_mobileDataPolicy = QStringLiteral("allow_all");
                    emit mobileDataPolicyChanged();
                }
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

           // The first response is the cached room snapshot. Do not
           // start a background catch-up sync when mobile-data policy pauses it.
           if (!finished) {
               if (continuousSyncAllowed())
                   emit requestSyncMatrixRooms();
               else
                   emit storageStatusChanged(
                       QStringLiteral("Background synchronisation is paused by network settings")
                   );
               return;
           }

           m_storageOperationInProgress = false;

           emit storageStatusChanged(
               QStringLiteral("Matrix rooms retrieved")
           );
       },
       Qt::QueuedConnection
   );

   connect(
       m_storageWorker,
       &StorageWorker::matrixSyncResumeFinished,
       this,
       [this](const QString &error) {
           m_matrixResumeInProgress = false;

           if (!error.isEmpty()) {
               emit storageStatusChanged(
                   QStringLiteral("Matrix sync resume failed: ") + error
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

    // ---------------------------------------------------------
    // Start the worker thread after all connections exist.
    // ---------------------------------------------------------

    m_storageThread->start();

    // QtSystemInfo's NetworkInfo reports UnknownMode on some Ubuntu Touch
    // images even while Wi-Fi is carrying the default route. Determine the
    // active connection from the kernel routing tables instead. Polling also
    // catches Wi-Fi/cellular handovers without relying on a QML plugin signal.
    auto updateNetworkConnection = [this]() {
        const QString interfaceName = defaultRouteInterface();
        const QString type = connectionTypeForInterface(interfaceName);

        qInfo() << "ASTRO_NETWORK: default route interface"
                << (interfaceName.isEmpty()
                        ? QStringLiteral("<none>") : interfaceName)
                << "classified as" << type;
        setNetworkConnectionType(type);
    };

    QTimer *networkRouteMonitor = new QTimer(this);
    networkRouteMonitor->setInterval(3000);
    connect(networkRouteMonitor, &QTimer::timeout,
            this, updateNetworkConnection);
    updateNetworkConnection();
    networkRouteMonitor->start();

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

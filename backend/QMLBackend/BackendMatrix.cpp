

#include "Backend.h"
#include "NativeAalCamera.h"
#include "StorageWorker/StorageWorker.h"
#include "notifications/NotificationManager.h"

#include <QCoreApplication>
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
#include <QCamera>
#include <QAbstractVideoSurface>
#include <QCameraInfo>
#include <QTimer>
#include <QUrl>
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


// =============================================================


void Backend::setPushToken(const QString &token)
{
    if (!networkAccessAllowed())
        return;

    if (token.isEmpty()) {
        return;
    }

    emit requestSetPushToken(token);
}


void Backend::setPushNotificationsEnabled(bool enabled)
{
    if (!networkAccessAllowed()) {
        emit storageStatusChanged(QStringLiteral("Push settings cannot be changed while network access is blocked"));
        return;
    }

    emit requestSetPushNotificationsEnabled(enabled);
}


void Backend::setPushPrivacyLevel(const QString &privacyLevel)
{
    if (!networkAccessAllowed()) {
        emit storageStatusChanged(QStringLiteral("Push settings cannot be changed while network access is blocked"));
        return;
    }

    if (privacyLevel != "sender_room"
        && privacyLevel != "full_message"
        && privacyLevel != "private") {
        qWarning() << "ASTRO: Invalid notification privacy level";
        return;
    }

    emit requestSetPushPrivacyLevel(privacyLevel);
}


void Backend::loginMatrix(
    const QString &homeserver,
    const QString &username,
    const QString &password
)
{
    if (!networkAccessAllowed()) {
        emit storageStatusChanged(QStringLiteral("Matrix access is blocked by the mobile-data policy"));
        return;
    }

    if (m_storageOperationInProgress) {
        emit storageStatusChanged(
            QStringLiteral(
                "Another operation is already in progress"
            )
        );

        return;
    }

    if (!m_storageReady) {
        emit storageStatusChanged(
            QStringLiteral("Unlock encrypted storage first")
        );

        return;
    }

    m_storageOperationInProgress = true;

    emit storageStatusChanged(
        QStringLiteral("Connecting to Matrix...")
    );

    emit requestLoginMatrix(
        homeserver,
        username,
        password,
        m_onlySendToVerifiedUsers
    );
}

// =============================================================
// Matrix room and Space retrieval
// =============================================================


void Backend::refreshMatrixAccountProfile()
{
    if (!networkAccessAllowed()) {
        emit matrixAccountProfileRetrieved(QString(), QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady) {
        emit matrixAccountProfileRetrieved(
            QString(),
            QStringLiteral("Unlock encrypted storage to view your Matrix account.")
        );
        return;
    }

    emit requestFetchMatrixAccountProfile();
}


void Backend::setMatrixAccountDisplayName(const QString &displayName)
{
    if (!networkAccessAllowed()) {
        emit matrixAccountProfileChangeFinished(QStringLiteral("display-name"), QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady) {
        emit matrixAccountProfileChangeFinished(
            QStringLiteral("display-name"),
            QStringLiteral("Unlock encrypted storage first")
        );
        return;
    }

    if (displayName.trimmed().isEmpty()) {
        emit matrixAccountProfileChangeFinished(
            QStringLiteral("display-name"),
            QStringLiteral("Display name must not be empty")
        );
        return;
    }

    emit requestSetMatrixAccountDisplayName(displayName.trimmed());
}

void Backend::uploadMatrixAccountAvatar(const QString &fileUrl)
{
    if (!networkAccessAllowed()) {
        emit matrixAccountProfileChangeFinished(QStringLiteral("avatar"), QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady) {
        emit matrixAccountProfileChangeFinished(
            QStringLiteral("avatar"),
            QStringLiteral("Unlock encrypted storage first")
        );
        return;
    }

    if (fileUrl.trimmed().isEmpty()) {
        emit matrixAccountProfileChangeFinished(
            QStringLiteral("avatar"),
            QStringLiteral("No profile picture was selected")
        );
        return;
    }

    emit requestUploadMatrixAccountAvatar(fileUrl);
}

void Backend::removeMatrixAccountAvatar()
{
    if (!networkAccessAllowed()) {
        emit matrixAccountProfileChangeFinished(QStringLiteral("remove-avatar"), QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady) {
        emit matrixAccountProfileChangeFinished(
            QStringLiteral("remove-avatar"),
            QStringLiteral("Unlock encrypted storage first")
        );
        return;
    }

    emit requestRemoveMatrixAccountAvatar();
}

void Backend::refreshMatrixDevices()
{
    if (!networkAccessAllowed()) {
        emit matrixDevicesRetrieved(QString(), QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady) {
        emit matrixDevicesRetrieved(
            QString(),
            QStringLiteral("Encrypted storage is not open")
        );
        return;
    }

    emit requestFetchMatrixDevices();
}


bool Backend::refreshMatrixRooms()
{
    if (!networkAccessAllowed()) {
        emit storageStatusChanged(QStringLiteral("Matrix access is blocked by the mobile-data policy"));
        return false;
    }

    if (m_storageOperationInProgress) {
        emit storageStatusChanged(
            QStringLiteral(
                "Another operation is already in progress"
            )
        );

        return false;
    }

    if (!m_storageReady) {
        emit storageStatusChanged(
            QStringLiteral("Unlock encrypted storage first")
        );

        return false;
    }

    m_storageOperationInProgress = true;

    emit storageStatusChanged(
        QStringLiteral("Retrieving Matrix rooms...")
    );

    emit requestFetchMatrixRooms();
    return true;
}

void Backend::resumeMatrixSync()
{
    if (!continuousSyncAllowed()) {
        if (m_storageReady)
            emit requestPauseMatrixSync(!networkAccessAllowed());
        m_matrixResumeInProgress = false;
        return;
    }

    if (!m_storageReady || !m_matrixSessionActive || m_matrixResumeInProgress)
        return;

    m_matrixResumeInProgress = true;
    emit requestResumeMatrixSync();
}

// =============================================================
// Matrix media and room avatar requests
// =============================================================


void Backend::requestDeviceVerification(const QString &deviceId)
{
    if (!networkAccessAllowed()) {
        emit matrixDeviceVerificationFinished(deviceId, QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady || deviceId.isEmpty()) {
        emit matrixDeviceVerificationFinished(
            deviceId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Device ID is empty")
        );
        return;
    }

    emit requestStartDeviceVerification(deviceId);
}


void Backend::renameMatrixDevice(
    const QString &deviceId,
    const QString &displayName
)
{
    if (!networkAccessAllowed()) {
        emit matrixDeviceRenameFinished(deviceId, QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady || deviceId.isEmpty() || displayName.trimmed().isEmpty()) {
        emit matrixDeviceRenameFinished(
            deviceId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : deviceId.isEmpty()
                    ? QStringLiteral("Device ID is empty")
                    : QStringLiteral("Device name cannot be empty")
        );
        return;
    }

    emit requestRenameMatrixDevice(deviceId, displayName.trimmed());
}


void Backend::checkMatrixDeviceManagementUrl(
    const QString &deviceId
) {
    if (!networkAccessAllowed()) {
        emit matrixDeviceManagementUrlReady(deviceId, QString(), QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady || deviceId.isEmpty()) {
        emit matrixDeviceManagementUrlReady(
            deviceId,
            QString(),
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Device ID is empty")
        );
        return;
    }

    emit requestMatrixDeviceManagementUrl(deviceId);
}


void Backend::revokeMatrixDevice(
    const QString &deviceId,
    const QString &password
)
{
    if (!networkAccessAllowed()) {
        emit matrixDeviceRevocationFinished(deviceId, QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady || deviceId.isEmpty() || password.isEmpty()) {
        emit matrixDeviceRevocationFinished(
            deviceId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : deviceId.isEmpty()
                    ? QStringLiteral("Device ID is empty")
                    : QStringLiteral("Account password is required")
        );
        return;
    }

    emit requestRevokeMatrixDevice(deviceId, password);
}



QString Backend::matrixRoomKeyExportPath() const
{
    const QString dataPath =
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    if (dataPath.isEmpty())
        return QString();

    QDir directory(dataPath);
    if (!directory.mkpath(QStringLiteral(".")))
        return QString();

    return directory.filePath(QStringLiteral("matrix-room-keys.txt"));
}

void Backend::cleanupMatrixRoomKeyExport(const QString &path)
{
    if (path.isEmpty() || path != matrixRoomKeyExportPath())
        return;

    if (QFile::exists(path) && !QFile::remove(path))
        qWarning() << "ASTRO: Could not remove temporary Matrix room-key export";
}

void Backend::exportMatrixRoomKeys(
    const QString &path,
    const QString &password
)
{
    if (!m_storageReady || !m_matrixSessionActive) {
        emit matrixRoomKeysExported(
            path, QStringLiteral("Unlock storage and sign in to Matrix first")
        );
        return;
    }
    if (path.trimmed().isEmpty() || password.isEmpty()) {
        emit matrixRoomKeysExported(
            path, QStringLiteral("Choose an export location and enter a password")
        );
        return;
    }
    emit requestExportMatrixRoomKeys(path, password);
}

void Backend::importMatrixRoomKeys(
    const QString &fileUrl,
    const QString &password
)
{
    if (!m_storageReady || !m_matrixSessionActive) {
        emit matrixRoomKeysImported(
            0, 0, QStringLiteral("Unlock storage and sign in to Matrix first")
        );
        return;
    }
    if (password.isEmpty()) {
        emit matrixRoomKeysImported(
            0, 0, QStringLiteral("Enter the password for this encryption-data file")
        );
        return;
    }

    const QUrl url(fileUrl);
    const QString path = url.isLocalFile() ? url.toLocalFile() : fileUrl;
    if (path.trimmed().isEmpty()) {
        emit matrixRoomKeysImported(
            0, 0, QStringLiteral("The selected encryption-data file has no local path")
        );
        return;
    }
    emit requestImportMatrixRoomKeys(path, password);
}

void Backend::requestRoomTimeline(const QString &roomId)
{
    if (!networkAccessAllowed()) {
        emit matrixTimelineRetrieved(roomId, QString(), QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady) {
        emit matrixTimelineRetrieved(
            roomId,
            QString(),
            QStringLiteral("Encrypted storage is not open")
        );
        return;
    }

    if (roomId.isEmpty()) {
        emit matrixTimelineRetrieved(
            roomId,
            QString(),
            QStringLiteral("Room ID is empty")
        );
        return;
    }

    emit requestFetchRoomTimeline(roomId);
}

// Explicitly purge and reload one room's Matrix SDK event cache.

void Backend::requestRefreshRoomTimeline(const QString &roomId)
{
    if (!networkAccessAllowed()) {
        emit matrixTimelineRetrieved(roomId, QString(), QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady) {
        emit matrixTimelineRetrieved(
            roomId,
            QString(),
            QStringLiteral("Encrypted storage is not open")
        );
        return;
    }

    if (roomId.isEmpty()) {
        emit matrixTimelineRetrieved(
            roomId,
            QString(),
            QStringLiteral("Room ID is empty")
        );
        return;
    }

    emit requestRefreshRoomTimelineWorker(roomId);
}

// Leave a joined Matrix room.
void Backend::leaveMatrixRoom(const QString &roomId)
{
    if (!networkAccessAllowed()) {
        emit matrixRoomLeaveFinished(roomId, QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady) {
        emit matrixRoomLeaveFinished(roomId, QStringLiteral("Encrypted storage is not open"));
        return;
    }

    if (roomId.isEmpty()) {
        emit matrixRoomLeaveFinished(roomId, QStringLiteral("Room ID is empty"));
        return;
    }

    emit requestLeaveMatrixRoom(roomId);
}

// Request another batch of older messages for an existing room timeline.

void Backend::requestOlderRoomTimeline(const QString &roomId)
{
    if (!networkAccessAllowed()) {
        emit matrixOlderTimelineRetrieved(roomId, QString(), QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady) {
        emit matrixOlderTimelineRetrieved(
            roomId,
            QString(),
            QStringLiteral("Encrypted storage is not open")
        );
        return;
    }

    if (roomId.isEmpty()) {
        emit matrixOlderTimelineRetrieved(
            roomId,
            QString(),
            QStringLiteral("Room ID is empty")
        );
        return;
    }

    emit requestPaginateRoomTimeline(roomId);
}


void Backend::markRoomAsRead(const QString &roomId)
{
    if (!networkAccessAllowed())
        return;

    if (!m_storageReady || roomId.isEmpty()) {
        return;
    }

    emit requestMarkRoomAsRead(roomId);
}


void Backend::createDirectChat(const QString &userId, bool encrypted)
{
    if (!networkAccessAllowed()) {
        emit matrixDirectChatCreated(QString(), QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady) {
        emit matrixDirectChatCreated(QString(), QStringLiteral("Unlock encrypted storage first"));
        return;
    }

    if (userId.trimmed().isEmpty()) {
        emit matrixDirectChatCreated(QString(), QStringLiteral("Enter a Matrix username"));
        return;
    }

    emit requestCreateDirectChat(userId.trimmed(), encrypted);
}


void Backend::sendRoomMessage(
    const QString &roomId,
    const QString &message
)
{
    if (!networkAccessAllowed()) {
        emit matrixMessageSent(roomId, QString(), QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady) {
        emit matrixMessageSent(
            roomId,
            QString(),
            QStringLiteral("Encrypted storage is not open")
        );
        return;
    }

    if (roomId.isEmpty()) {
        emit matrixMessageSent(
            roomId,
            QString(),
            QStringLiteral("Room ID is empty")
        );
        return;
    }

    if (message.trimmed().isEmpty()) {
        emit matrixMessageSent(
            roomId,
            QString(),
            QStringLiteral("Message must not be empty")
        );
        return;
    }

    emit requestSendRoomMessage(roomId, message);
}




void Backend::sendRoomAttachment(
    const QString &requestKey,
    const QString &roomId,
    const QString &fileUrl,
    const QString &caption
)
{
    if (!networkAccessAllowed()) {
        emit matrixAttachmentSent(requestKey, roomId, QString(), QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady) {
        emit matrixAttachmentSent(
            requestKey, roomId, QString(),
            QStringLiteral("Encrypted storage is not open")
        );
        return;
    }

    if (requestKey.isEmpty() || roomId.isEmpty() || fileUrl.isEmpty()) {
        emit matrixAttachmentSent(
            requestKey, roomId, QString(),
            QStringLiteral("Attachment request is incomplete")
        );
        return;
    }

    emit requestSendRoomAttachment(
        requestKey,
        roomId,
        fileUrl,
        caption
    );
}



void Backend::declineRtcCall(const QString &roomId, const QString &eventId)
{
    if (!networkAccessAllowed()) {
        emit matrixRtcActionFinished(roomId, QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady || roomId.isEmpty() || eventId.isEmpty()) {
        emit matrixRtcActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID or call event ID is empty")
        );
        return;
    }
    emit requestDeclineRtcCall(roomId, eventId);
}


void Backend::acceptRtcCall(const QString &roomId)
{
    if (!networkAccessAllowed()) {
        emit matrixRtcActionFinished(roomId, QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }
    emit requestAcceptRtcCall(roomId);
}


void Backend::joinRtcRoom(const QString &roomId)
{
    if (!networkAccessAllowed()) {
        emit matrixRtcActionFinished(roomId, QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }
    emit requestJoinRtcRoom(roomId);
}

void Backend::leaveRtcRoom(const QString &roomId)
{
    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }
    emit requestLeaveRtcRoom(roomId);
}


void Backend::startRtcAudio(const QString &roomId)
{
    if (!networkAccessAllowed()) {
        emit matrixRtcAudioActionFinished(roomId, QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcAudioActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }
    emit requestStartRtcAudio(roomId);
}

void Backend::stopRtcAudio(const QString &roomId)
{
    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcAudioActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }
    emit requestStopRtcAudio(roomId);
}

void Backend::setRtcAudioMuted(const QString &roomId, bool muted)
{
    if (!networkAccessAllowed()) {
        emit matrixRtcAudioActionFinished(roomId, QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcAudioActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }
    emit requestSetRtcAudioMuted(roomId, muted);
}

void Backend::startRtcVideo(
    const QString &roomId,
    int width,
    int height
)
{
    if (!networkAccessAllowed()) {
        emit matrixRtcVideoActionFinished(roomId, QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcVideoActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }

    if (width < 2 || height < 2) {
        emit matrixRtcVideoActionFinished(
            roomId,
            QStringLiteral("Invalid video dimensions")
        );
        return;
    }

    m_rtcCameraOutputWidth = width;
    m_rtcCameraOutputHeight = height;
    emit requestStartRtcVideo(roomId, width, height);
}

void Backend::startRtcScreenShare(
    const QString &roomId,
    int width,
    int height,
    bool includeDeviceAudio
)
{
    if (!networkAccessAllowed()) {
        emit matrixRtcScreenShareActionFinished(roomId, QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    qInfo() << "ASTRO_SCREEN_SHARE: backend request received"
            << "storageReady:" << m_storageReady
            << "roomIdEmpty:" << roomId.isEmpty()
            << "size:" << width << "x" << height;
    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcScreenShareActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }

    if (width < 2 || height < 2) {
        emit matrixRtcScreenShareActionFinished(
            roomId, QStringLiteral("Invalid screen-share dimensions")
        );
        return;
    }

    emit requestStartRtcScreenShare(roomId, width, height, includeDeviceAudio);
}

void Backend::stopRtcScreenShare(const QString &roomId)
{
    qInfo() << "ASTRO_SCREEN_SHARE_DIAG: backend stop received"
            << "room:" << roomId;
    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcScreenShareActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }

    emit requestStopRtcScreenShare(roomId);
}


QObject *Backend::rtcCamera() const
{
    return m_nativeRtcCamera && m_nativeRtcCamera->isRunning()
        ? static_cast<QObject *>(m_nativeRtcCamera) : nullptr;
}

void Backend::switchRtcCamera(const QString &roomId)
{
    if (!networkAccessAllowed()) {
        emit matrixRtcVideoActionFinished(roomId, QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady || roomId.isEmpty() ||
        !m_nativeRtcCamera || !m_nativeRtcCamera->isRunning() ||
        m_rtcCameraRoomId != roomId) {
        emit matrixRtcVideoActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Camera is not running for this room")
        );
        return;
    }

    const QList<QCameraInfo> cameras = QCameraInfo::availableCameras();
    if (cameras.size() < 2) {
        emit matrixRtcVideoActionFinished(
            roomId, QStringLiteral("Only one camera is available")
        );
        return;
    }

    QCameraInfo selected;
    for (int i = 0; i < cameras.size(); ++i) {
        if (cameras.at(i).deviceName() == m_nativeRtcCameraDeviceId) {
            selected = cameras.at((i + 1) % cameras.size());
            break;
        }
    }
    if (selected.deviceName().isEmpty() ||
        selected.deviceName() == m_nativeRtcCameraDeviceId) {
        emit matrixRtcVideoActionFinished(
            roomId, QStringLiteral("Could not find another camera device")
        );
        return;
    }

    m_rtcCameraSwitchPending = true;
    startRtcBackgroundCamera(roomId, selected.deviceName());
}

void Backend::startRtcBackgroundCamera(
    const QString &roomId,
    const QString &deviceId
)
{
    if (!networkAccessAllowed()) {
        emit matrixRtcBackgroundCameraActionFinished(
            roomId, false, QString(),
            QStringLiteral("Network access is blocked by the mobile-data policy")
        );
        return;
    }

    if (!m_storageReady || roomId.isEmpty() || !m_nativeRtcCamera) {
        emit matrixRtcBackgroundCameraActionFinished(
            roomId, false, QString(),
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : roomId.isEmpty()
                    ? QStringLiteral("Room ID is empty")
                    : QStringLiteral("Native camera service is unavailable")
        );
        return;
    }

    if (m_nativeRtcCamera->isRunning() &&
        m_rtcCameraRoomId == roomId &&
        (deviceId.isEmpty() || deviceId == m_nativeRtcCameraDeviceId)) {
        emit matrixRtcBackgroundCameraActionFinished(
            roomId, true, m_nativeRtcCameraDeviceId, QString()
        );
        return;
    }

    if (m_nativeRtcCamera->isRunning()) {
        m_nativeRtcCamera->stop();
        m_rtcCameraRoomId.clear();
        m_nativeRtcCameraDeviceId.clear();
        emit rtcCameraChanged();
    }

    const QList<QCameraInfo> cameras = QCameraInfo::availableCameras();
    QCameraInfo selected;
    if (!deviceId.isEmpty()) {
        for (const QCameraInfo &candidate : cameras) {
            if (candidate.deviceName() == deviceId) {
                selected = candidate;
                break;
            }
        }
    } else {
        selected = QCameraInfo::defaultCamera();
    }

    if (selected.deviceName().isEmpty()) {
        const QString error = deviceId.isEmpty()
            ? QStringLiteral("No native camera device is available")
            : QStringLiteral("The requested camera device is unavailable");
        emit matrixRtcBackgroundCameraActionFinished(
            roomId, false, QString(), error
        );
        if (m_rtcCameraSwitchPending) {
            m_rtcCameraSwitchPending = false;
            emit matrixRtcVideoActionFinished(roomId, error);
        }
        return;
    }

    bool cameraIdOk = false;
    const int cameraId = selected.deviceName().toInt(&cameraIdOk);
    if (!cameraIdOk) {
        const QString error = QStringLiteral(
            "AAL camera device ID is not numeric: %1"
        ).arg(selected.deviceName());
        emit matrixRtcBackgroundCameraActionFinished(
            roomId, false, QString(), error
        );
        if (m_rtcCameraSwitchPending) {
            m_rtcCameraSwitchPending = false;
            emit matrixRtcVideoActionFinished(roomId, error);
        }
        return;
    }

    QString error;
    if (!m_nativeRtcCamera->start(
            cameraId,
            selected.orientation(),
            m_rtcCameraOutputWidth,
            m_rtcCameraOutputHeight,
            roomId,
            &error)) {
        qWarning() << "ASTRO_RTC_AAL: native camera start failed:" << error;
        emit matrixRtcBackgroundCameraActionFinished(
            roomId, false, QString(), error
        );
        if (m_rtcCameraSwitchPending) {
            m_rtcCameraSwitchPending = false;
            emit matrixRtcVideoActionFinished(roomId, error);
        }
        return;
    }

    m_rtcCameraRoomId = roomId;
    m_nativeRtcCameraDeviceId = selected.deviceName();
    emit rtcCameraChanged();
    emit matrixRtcBackgroundCameraActionFinished(
        roomId, true, m_nativeRtcCameraDeviceId, QString()
    );
    if (m_rtcCameraSwitchPending) {
        m_rtcCameraSwitchPending = false;
        emit matrixRtcVideoActionFinished(roomId, QString());
    }
}

void Backend::stopRtcBackgroundCamera(const QString &roomId)
{
    if (!m_rtcCameraRoomId.isEmpty() && !roomId.isEmpty() &&
        roomId != m_rtcCameraRoomId)
        return;

    if (m_nativeRtcCamera)
        m_nativeRtcCamera->stop();
    m_rtcCameraRoomId.clear();
    m_nativeRtcCameraDeviceId.clear();
    m_rtcCameraSwitchPending = false;
    emit rtcCameraChanged();
}

QStringList Backend::rtcCameraResolutions()
{
    if (!m_nativeRtcCamera)
        return {};

    int cameraId = -1;
    if (m_nativeRtcCamera->isRunning()) {
        // The running camera's cached list belongs to the actual selected
        // device, including after the user flips between front and rear.
        return m_nativeRtcCamera->supportedPreviewResolutions(-1);
    }

    QCameraInfo selected = QCameraInfo::defaultCamera();
    if (selected.deviceName().isEmpty()) {
        const QList<QCameraInfo> cameras = QCameraInfo::availableCameras();
        if (!cameras.isEmpty())
            selected = cameras.first();
    }
    if (selected.deviceName().isEmpty())
        return {};

    bool ok = false;
    cameraId = selected.deviceName().toInt(&ok);
    if (!ok)
        return {};

    return m_nativeRtcCamera->supportedPreviewResolutions(cameraId);
}

void Backend::stopRtcVideo(const QString &roomId)
{
    if (!m_storageReady || roomId.isEmpty()) {
        emit matrixRtcVideoActionFinished(
            roomId,
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID is empty")
        );
        return;
    }

    emit requestStopRtcVideo(roomId);
}

void Backend::toggleRoomReaction(
    const QString &roomId,
    const QString &eventId,
    const QString &reactionKey
)
{
    if (!networkAccessAllowed()) {
        emit matrixReactionToggled(roomId, eventId, reactionKey, false, QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady) {
        emit matrixReactionToggled(
            roomId, eventId, reactionKey, false,
            QStringLiteral("Encrypted storage is not open")
        );
        return;
    }

    if (roomId.isEmpty() || eventId.isEmpty() || reactionKey.isEmpty()) {
        emit matrixReactionToggled(
            roomId, eventId, reactionKey, false,
            QStringLiteral("Room ID, event ID and reaction key are required")
        );
        return;
    }

    emit requestToggleRoomReaction(roomId, eventId, reactionKey);
}


void Backend::sendRoomReply(
    const QString &roomId,
    const QString &eventId,
    const QString &message
)
{
    if (!networkAccessAllowed()) {
        emit matrixMessageActionFinished(roomId, eventId, QStringLiteral("reply"), QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady || roomId.isEmpty() ||
        eventId.isEmpty() || message.trimmed().isEmpty()) {
        emit matrixMessageActionFinished(
            roomId, eventId, QStringLiteral("reply"),
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID, event ID and message are required")
        );
        return;
    }

    emit requestSendRoomReply(roomId, eventId, message);
}


void Backend::editRoomMessage(
    const QString &roomId,
    const QString &eventId,
    const QString &message
)
{
    if (!networkAccessAllowed()) {
        emit matrixMessageActionFinished(roomId, eventId, QStringLiteral("edit"), QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady || roomId.isEmpty() ||
        eventId.isEmpty() || message.trimmed().isEmpty()) {
        emit matrixMessageActionFinished(
            roomId, eventId, QStringLiteral("edit"),
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID, event ID and message are required")
        );
        return;
    }

    emit requestEditRoomMessage(roomId, eventId, message);
}


void Backend::redactRoomEvent(
    const QString &roomId,
    const QString &eventId
)
{
    if (!networkAccessAllowed()) {
        emit matrixMessageActionFinished(roomId, eventId, QStringLiteral("delete"), QStringLiteral("Network access is blocked by the mobile-data policy"));
        return;
    }

    if (!m_storageReady || roomId.isEmpty() || eventId.isEmpty()) {
        emit matrixMessageActionFinished(
            roomId, eventId, QStringLiteral("delete"),
            !m_storageReady
                ? QStringLiteral("Encrypted storage is not open")
                : QStringLiteral("Room ID and event ID are required")
        );
        return;
    }

    emit requestRedactRoomEvent(roomId, eventId);
}


void Backend::acceptVerificationRequest(
    const QString &userId,
    const QString &flowId
)
{
    if (!networkAccessAllowed()) {
        emit matrixVerificationActionFinished(
            userId, flowId, QStringLiteral("accept"),
            QStringLiteral("Network access is blocked by the mobile-data policy")
        );
        return;
    }

    if (!m_storageReady || userId.isEmpty() || flowId.isEmpty()) {
        emit matrixVerificationActionFinished(
            userId, flowId, QStringLiteral("accept"),
            QStringLiteral("Storage is not ready or verification details are missing")
        );
        return;
    }

    emit requestAcceptVerificationRequest(userId, flowId);
}


void Backend::cancelVerificationRequest(
    const QString &userId,
    const QString &flowId
)
{
    if (!networkAccessAllowed()) {
        emit matrixVerificationActionFinished(
            userId, flowId, QStringLiteral("cancel"),
            QStringLiteral("Network access is blocked by the mobile-data policy")
        );
        return;
    }

    if (!m_storageReady || userId.isEmpty() || flowId.isEmpty()) {
        emit matrixVerificationActionFinished(
            userId, flowId, QStringLiteral("cancel"),
            QStringLiteral("Storage is not ready or verification details are missing")
        );
        return;
    }

    emit requestCancelVerificationRequest(userId, flowId);
}


void Backend::confirmVerification(
    const QString &userId,
    const QString &flowId
)
{
    if (!networkAccessAllowed()) {
        emit matrixVerificationActionFinished(
            userId, flowId, QStringLiteral("confirm"),
            QStringLiteral("Network access is blocked by the mobile-data policy")
        );
        return;
    }

    if (!m_storageReady || userId.isEmpty() || flowId.isEmpty()) {
        emit matrixVerificationActionFinished(
            userId, flowId, QStringLiteral("confirm"),
            QStringLiteral("Storage is not ready or verification details are missing")
        );
        return;
    }

    emit requestConfirmVerification(userId, flowId);
}


void Backend::mismatchVerification(
    const QString &userId,
    const QString &flowId
)
{
    if (!networkAccessAllowed()) {
        emit matrixVerificationActionFinished(
            userId, flowId, QStringLiteral("mismatch"),
            QStringLiteral("Network access is blocked by the mobile-data policy")
        );
        return;
    }

    if (!m_storageReady || userId.isEmpty() || flowId.isEmpty()) {
        emit matrixVerificationActionFinished(
            userId, flowId, QStringLiteral("mismatch"),
            QStringLiteral("Storage is not ready or verification details are missing")
        );
        return;
    }

    emit requestMismatchVerification(userId, flowId);
}


void Backend::logoutMatrix()
{
    if (!networkAccessAllowed()) {
        emit storageStatusChanged(QStringLiteral("Logout requires network access and is blocked by the mobile-data policy"));
        return;
    }

    if (m_storageOperationInProgress) {
        emit storageStatusChanged(
            QStringLiteral(
                "Another operation is already in progress"
            )
        );

        return;
    }

    if (!m_storageReady) {
        emit storageStatusChanged(
            QStringLiteral("Unlock encrypted storage first")
        );

        return;
    }

    m_storageOperationInProgress = true;

    emit storageStatusChanged(
        QStringLiteral("Logging out of Matrix...")
    );

    emit requestLogoutMatrix();
}

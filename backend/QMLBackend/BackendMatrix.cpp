

#include "Backend.h"
#include "NetworkDiagnostics.h"
#include "NativeAalCamera.h"
#include "StorageWorker/StorageWorker.h"
#include "notifications/NotificationManager.h"

#include <QCoreApplication>
#include <QStandardPaths>
#include <QSettings>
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
// Matrix account and session operations
// =============================================================

void Backend::loginMatrix(
    const QString &homeserver,
    const QString &username,
    const QString &password
)
{
    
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
    if (!m_storageReady || !m_matrixSessionActive)
        return;

    emit requestResumeMatrixSync();
}

// =============================================================
// Matrix media and room avatar requests
// =============================================================


void Backend::requestDeviceVerification(const QString &deviceId)
{
    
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
    const QUrl exportUrl(path);
    const QString exportPath = exportUrl.isLocalFile()
        ? exportUrl.toLocalFile()
        : path;

    if (exportPath.trimmed().isEmpty() || password.isEmpty()) {
        emit matrixRoomKeysExported(
            exportPath, QStringLiteral("Choose an export location and enter a password")
        );
        return;
    }
    emit requestExportMatrixRoomKeys(exportPath, password);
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

void Backend::requestRoomMembers(const QString &roomId)
{
    const QString id = roomId.trimmed();
    if (!m_storageReady || !m_matrixSessionActive) {
        emit matrixRoomMembersRetrieved(id, QString(),
            QStringLiteral("Unlock storage and sign in to Matrix first"));
        return;
    }
    if (id.isEmpty()) {
        emit matrixRoomMembersRetrieved(id, QString(), QStringLiteral("Room ID is empty"));
        return;
    }
    emit requestFetchRoomMembers(id);
}

void Backend::requestRoomTimeline(const QString &roomId)
{
    quint64 requestId = ++m_nextTimelineRequestId;
    if (requestId == 0)
        requestId = ++m_nextTimelineRequestId;
    m_timelineRequestIds.insert(roomId, requestId);

    if (!m_storageReady) {
        emit matrixTimelineRetrieved(
            roomId, requestId, QString(),
            QStringLiteral("Encrypted storage is not open")
        );
        return;
    }

    if (roomId.isEmpty()) {
        emit matrixTimelineRetrieved(
            roomId, requestId, QString(),
            QStringLiteral("Room ID is empty")
        );
        return;
    }

    emit requestFetchRoomTimeline(roomId, requestId);
}

void Backend::releaseRoomTimeline(const QString &roomId)
{
    const QString id = roomId.trimmed();
    if (id.isEmpty())
        return;

    // Invalidate any queued initial or pagination response for this room.
    quint64 requestId = ++m_nextTimelineRequestId;
    if (requestId == 0)
        requestId = ++m_nextTimelineRequestId;
    m_timelineRequestIds.insert(id, requestId);

    if (!m_storageReady)
        return;
    emit requestReleaseRoomTimeline(id);
}

// Explicitly purge and reload one room's Matrix SDK event cache.

void Backend::requestRefreshRoomTimeline(const QString &roomId)
{
    
    if (!m_storageReady) {
        emit matrixTimelineRetrieved(
            roomId, 0,
            QString(),
            QStringLiteral("Encrypted storage is not open")
        );
        return;
    }

    if (roomId.isEmpty()) {
        emit matrixTimelineRetrieved(
            roomId, 0,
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

// Invite a Matrix user to a joined room.
void Backend::inviteUserToRoom(const QString &roomId, const QString &userId)
{
    if (!m_storageReady || !m_matrixSessionActive) {
        emit matrixRoomInviteFinished(roomId, userId, QStringLiteral("Unlock storage and sign in to Matrix first"));
        return;
    }
    if (roomId.trimmed().isEmpty() || userId.trimmed().isEmpty()) {
        emit matrixRoomInviteFinished(roomId, userId, QStringLiteral("Enter a Matrix username"));
        return;
    }
    emit requestInviteUserToRoom(roomId.trimmed(), userId.trimmed());
}

bool Backend::roomNotificationsMuted(const QString &roomId) const
{
    const QString id = roomId.trimmed();
    if (id.isEmpty()) return false;

    const QString configPath =
        QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation);
    if (configPath.isEmpty()) return false;

    QDir directory(configPath);
    if (!directory.mkpath(QStringLiteral("."))) return false;

    QSettings settings(
        directory.filePath(QStringLiteral("privacy.ini")),
        QSettings::IniFormat
    );
    return settings.value(
        QStringLiteral("roomNotificationsMuted/") + id, false
    ).toBool();
}

void Backend::setRoomNotificationsMuted(const QString &roomId, bool muted)
{
    const QString id = roomId.trimmed();
    if (!m_storageReady || !m_matrixSessionActive) {
        emit matrixRoomNotificationsMuteFinished(
            id, muted, QStringLiteral("Unlock storage and sign in to Matrix first")
        );
        return;
    }
    if (id.isEmpty()) {
        emit matrixRoomNotificationsMuteFinished(
            id, muted, QStringLiteral("Room ID is empty")
        );
        return;
    }
    emit requestSetRoomNotificationsMuted(id, muted);
}

// Request another batch of older messages for an existing room timeline.

quint64 Backend::requestOlderRoomTimeline(const QString &roomId)
{
    quint64 requestId = ++m_nextTimelineRequestId;
    if (requestId == 0)
        requestId = ++m_nextTimelineRequestId;
    m_timelineRequestIds.insert(roomId, requestId);

    if (!m_storageReady) {
        QTimer::singleShot(0, this, [this, roomId, requestId]() {
            emit matrixOlderTimelineRetrieved(
                roomId, requestId, QString(),
                QStringLiteral("Encrypted storage is not open")
            );
        });
        return requestId;
    }

    if (roomId.isEmpty()) {
        QTimer::singleShot(0, this, [this, roomId, requestId]() {
            emit matrixOlderTimelineRetrieved(
                roomId, requestId, QString(),
                QStringLiteral("Room ID is empty")
            );
        });
        return requestId;
    }

    emit requestPaginateRoomTimeline(roomId, requestId);
    return requestId;
}


void Backend::markRoomAsRead(const QString &roomId)
{
    if (!m_storageReady || roomId.isEmpty()) return;
    emit requestMarkRoomAsRead(roomId, roomSendsReadReceipts(roomId));
}


void Backend::createDirectChat(const QString &userId, bool encrypted)
{
    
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


void Backend::watchRoomTyping(const QString &roomId)
{
    if (m_storageReady) emit requestWatchRoomTyping(roomId);
}

void Backend::setRoomTyping(const QString &roomId, bool typing)
{
    if (m_storageReady && !roomId.isEmpty()) emit requestSetRoomTyping(roomId, typing);
}


void Backend::sendRoomMessage(
    const QString &roomId,
    const QString &message,
    const QStringList &mentionUserIds
)
{
    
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

    emit requestSendRoomMessage(roomId, message, mentionUserIds);
}




void Backend::sendRoomAttachment(
    const QString &requestKey,
    const QString &roomId,
    const QString &fileUrl,
    const QString &caption
)
{
    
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



void Backend::sendRoomVoiceMessage(
    const QString &requestKey,
    const QString &roomId,
    const QString &fileUrl,
    qint64 durationMs
)
{
    if (!m_storageReady) {
        emit matrixAttachmentSent(
            requestKey, roomId, QString(),
            QStringLiteral("Encrypted storage is not open")
        );
        return;
    }

    const QUrl url(fileUrl);
    if (requestKey.isEmpty() || roomId.isEmpty() ||
        !url.isValid() || !url.isLocalFile() ||
        durationMs <= 0 || durationMs > 5 * 60 * 1000) {
        emit matrixAttachmentSent(
            requestKey, roomId, QString(),
            QStringLiteral("Voice message request is invalid")
        );
        return;
    }

    emit requestSendRoomVoiceMessage(
        requestKey, roomId, fileUrl, durationMs
    );
}


void Backend::toggleRoomReaction(
    const QString &roomId,
    const QString &eventId,
    const QString &reactionKey
)
{
    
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
    const QString &message,
    const QStringList &mentionUserIds
)
{
    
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

    emit requestSendRoomReply(roomId, eventId, message, mentionUserIds);
}


void Backend::editRoomMessage(
    const QString &roomId,
    const QString &eventId,
    const QString &message
)
{
    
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


void Backend::createSpace(
    const QString &name,
    const QString &topic,
    const QString &parentSpaceId,
    bool isPublic,
    const QString &avatarUrl
)
{
    if (!m_storageReady || !m_matrixSessionActive) {
        emit matrixSpaceCreated(QString(), QStringLiteral("Unlock storage and sign in to Matrix first"));
        return;
    }
    if (name.trimmed().isEmpty()) {
        emit matrixSpaceCreated(QString(), QStringLiteral("Space name must not be empty"));
        return;
    }
    const QUrl avatarUrlValue(avatarUrl);
    const QString avatarPath = avatarUrlValue.isLocalFile()
        ? avatarUrlValue.toLocalFile() : avatarUrl;
    if (!avatarPath.isEmpty() && !QFileInfo::exists(avatarPath)) {
        emit matrixSpaceCreated(QString(), QStringLiteral("The selected Space avatar could not be found"));
        return;
    }
    emit requestCreateSpace(name.trimmed(), topic.trimmed(), parentSpaceId.trimmed(), isPublic, avatarPath);
}


void Backend::createRoom(
    const QString &name,
    const QString &topic,
    const QString &parentSpaceId,
    bool isPublic,
    const QString &avatarUrl
)
{
    if (!m_storageReady || !m_matrixSessionActive) {
        emit matrixRoomCreated(QString(), QStringLiteral("Unlock storage and sign in to Matrix first"));
        return;
    }
    if (name.trimmed().isEmpty()) {
        emit matrixRoomCreated(QString(), QStringLiteral("Room name must not be empty"));
        return;
    }
    const QUrl avatarUrlValue(avatarUrl);
    const QString avatarPath = avatarUrlValue.isLocalFile()
        ? avatarUrlValue.toLocalFile() : avatarUrl;
    if (!avatarPath.isEmpty() && !QFileInfo::exists(avatarPath)) {
        emit matrixRoomCreated(QString(), QStringLiteral("The selected Room avatar could not be found"));
        return;
    }
    emit requestCreateRoom(name.trimmed(), topic.trimmed(), parentSpaceId.trimmed(), isPublic, avatarPath);
}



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
#include <QTimeZone>
#include <QDateTime>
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
            tr("Unlock encrypted storage first")
        );

        return;
    }

    m_storageOperationInProgress = true;

    emit storageStatusChanged(
        tr("Connecting to Matrix...")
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


void Backend::refreshMatrixAccounts()
{
    if (!m_storageReady) {
        emit matrixAccountsRetrieved(QString(), tr("Unlock encrypted storage first"));
        return;
    }
    emit requestListMatrixAccounts();
}

void Backend::addMatrixAccount(const QString &homeserver, const QString &username, const QString &password)
{
    if (!m_storageReady) { emit storageStatusChanged(tr("Unlock encrypted storage first")); return; }
    if (m_storageOperationInProgress) { emit storageStatusChanged(tr("Another operation is already in progress")); return; }
    QString localId;
    for (const QChar character : username.trimmed()) {
        const ushort value = character.unicode();
        const bool safe = (value >= 'a' && value <= 'z') || (value >= 'A' && value <= 'Z') ||
                          (value >= '0' && value <= '9') || value == '-' || value == '_';
        if (safe) localId.append(character);
        else if (!localId.isEmpty() && !localId.endsWith('_')) localId.append('_');
        if (localId.size() >= 40) break;
    }
    while (localId.endsWith('_')) localId.chop(1);
    if (localId.isEmpty()) localId = QStringLiteral("account");
    const QString id = localId + QStringLiteral("_") + QUuid::createUuid().toString(QUuid::WithoutBraces).remove('-').left(8);
    m_storageOperationInProgress = true;
    emit requestAddMatrixAccount(id, homeserver.trimmed(), username.trimmed(), password, m_onlySendToVerifiedUsers);
}

void Backend::switchMatrixAccount(const QString &accountId)
{
    if (!m_storageReady || m_storageOperationInProgress) return;
    m_storageOperationInProgress = true;
    emit requestSwitchMatrixAccount(accountId);
}

void Backend::reauthenticateMatrixAccount(
    const QString &accountId,
    const QString &password)
{
    if (!m_storageReady) {
        emit matrixAccountReauthenticationFinished(accountId, tr("Unlock encrypted storage first"));
        return;
    }
    if (m_storageOperationInProgress) {
        emit matrixAccountReauthenticationFinished(accountId, tr("Another operation is already in progress"));
        return;
    }
    if (accountId.trimmed().isEmpty() || password.isEmpty()) {
        emit matrixAccountReauthenticationFinished(accountId, tr("Enter your Matrix password"));
        return;
    }
    m_storageOperationInProgress = true;
    emit requestReauthenticateMatrixAccount(accountId, password);
}

void Backend::removeMatrixAccount(const QString &accountId)
{
    if (!m_storageReady || m_storageOperationInProgress) return;
    m_storageOperationInProgress = true;
    emit requestRemoveMatrixAccount(accountId);
}

void Backend::refreshMatrixAccountProfile()
{
    
    if (!m_storageReady) {
        emit matrixAccountProfileRetrieved(
            QString(),
            tr("Unlock encrypted storage to view your Matrix account.")
        );
        return;
    }

    emit requestFetchMatrixAccountProfile();
}


void Backend::refreshMatrixAccountEmails()
{
    if (!m_storageReady) {
        emit matrixAccountEmailsRetrieved(QString(), tr("Unlock encrypted storage first"));
        return;
    }
    emit requestFetchMatrixAccountEmails();
}

void Backend::addMatrixAccountEmail(const QString &email)
{
    const QString cleaned = email.trimmed();
    if (!m_storageReady) {
        emit matrixAccountEmailActionFinished(QStringLiteral("request"), cleaned, tr("Unlock encrypted storage first"));
        return;
    }
    if (cleaned.isEmpty() || cleaned.size() > 254 || !cleaned.contains(QLatin1Char('@'))) {
        emit matrixAccountEmailActionFinished(QStringLiteral("request"), cleaned, tr("Enter a valid email address"));
        return;
    }
    emit requestAddMatrixAccountEmail(cleaned);
}

void Backend::completeMatrixAccountEmail(const QString &password)
{
    if (!m_storageReady) {
        emit matrixAccountEmailActionFinished(QStringLiteral("complete"), QString(), tr("Unlock encrypted storage first"));
        return;
    }
    emit requestCompleteMatrixAccountEmail(password);
}

void Backend::removeMatrixAccountEmail(const QString &email)
{
    const QString cleaned = email.trimmed();
    if (!m_storageReady || cleaned.isEmpty()) {
        emit matrixAccountEmailActionFinished(QStringLiteral("remove"), cleaned,
            !m_storageReady ? tr("Unlock encrypted storage first") : tr("Email address is empty"));
        return;
    }
    emit requestRemoveMatrixAccountEmail(cleaned);
}


void Backend::requestMatrixUserProfile(const QString &userId)
{
    const QString id = userId.trimmed();
    if (id.isEmpty() || !m_storageReady)
        return;
    emit requestFetchMatrixUserProfile(id);
}

QString Backend::systemTimeZoneId() const
{
    return QString::fromUtf8(QTimeZone::systemTimeZoneId());
}

QString Backend::formatTimeInTimeZone(const QString &timeZone) const
{
    const QByteArray zoneId = timeZone.trimmed().toUtf8();
    if (zoneId.isEmpty())
        return QString();

    const QTimeZone zone(zoneId);
    if (!zone.isValid())
        return QString();

    return QDateTime::currentDateTimeUtc()
        .toTimeZone(zone)
        .toString(QStringLiteral("h:mm AP"));
}

void Backend::setMatrixAccountTimeZone(const QString &timeZone)
{
    const QString cleaned = timeZone.trimmed();
    if (!m_storageReady) {
        emit matrixAccountProfileChangeFinished(QStringLiteral("time-zone"),
            tr("Unlock encrypted storage first"));
        return;
    }
    if (!cleaned.isEmpty() &&
            !QTimeZone::isTimeZoneIdAvailable(cleaned.toUtf8())) {
        emit matrixAccountProfileChangeFinished(QStringLiteral("time-zone"),
            tr("Enter a valid IANA time-zone identifier, such as Australia/Sydney."));
        return;
    }
    emit requestSetMatrixAccountTimeZone(cleaned);
}

void Backend::setMatrixAccountDescription(const QString &description)
{
    if (!m_storageReady) {
        emit matrixAccountProfileChangeFinished(QStringLiteral("description"), tr("Unlock encrypted storage first"));
        return;
    }
    if (description.trimmed().size() > 2000) {
        emit matrixAccountProfileChangeFinished(QStringLiteral("description"), tr("Description must be 2000 characters or fewer"));
        return;
    }
    emit requestSetMatrixAccountDescription(description.trimmed());
}

void Backend::setMatrixAccountPronouns(const QString &pronouns)
{
    if (!m_storageReady) {
        emit matrixAccountProfileChangeFinished(QStringLiteral("pronouns"),
            tr("Unlock encrypted storage first"));
        return;
    }
    if (pronouns.trimmed().size() > 255) {
        emit matrixAccountProfileChangeFinished(QStringLiteral("pronouns"),
            tr("Pronouns must be 255 characters or fewer"));
        return;
    }
    emit requestSetMatrixAccountPronouns(pronouns.trimmed());
}

void Backend::setMatrixAccountDisplayName(const QString &displayName)
{
    
    if (!m_storageReady) {
        emit matrixAccountProfileChangeFinished(
            QStringLiteral("display-name"),
            tr("Unlock encrypted storage first")
        );
        return;
    }

    if (displayName.trimmed().isEmpty()) {
        emit matrixAccountProfileChangeFinished(
            QStringLiteral("display-name"),
            tr("Display name must not be empty")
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
            tr("Unlock encrypted storage first")
        );
        return;
    }

    if (fileUrl.trimmed().isEmpty()) {
        emit matrixAccountProfileChangeFinished(
            QStringLiteral("avatar"),
            tr("No profile picture was selected")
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
            tr("Unlock encrypted storage first")
        );
        return;
    }

    emit requestRemoveMatrixAccountAvatar();
}

void Backend::refreshMatrixDevices()
{
    qInfo() << "ASTRO_MATRIX_DEVICE: Backend::refreshMatrixDevices"
            << "storageReady=" << m_storageReady
            << "sessionActive=" << m_matrixSessionActive;

    if (!m_storageReady) {
        qWarning() << "ASTRO_MATRIX_DEVICE: device refresh blocked: storage is not ready";
        emit matrixDevicesRetrieved(
            QString(),
            tr("Encrypted storage is not open")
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
            tr("Unlock encrypted storage first")
        );

        return false;
    }

    m_storageOperationInProgress = true;

    emit storageStatusChanged(
        tr("Retrieving Matrix rooms...")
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
                ? tr("Encrypted storage is not open")
                : tr("Device ID is empty")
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
                ? tr("Encrypted storage is not open")
                : deviceId.isEmpty()
                    ? tr("Device ID is empty")
                    : tr("Device name cannot be empty")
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
                ? tr("Encrypted storage is not open")
                : tr("Device ID is empty")
        );
        return;
    }

    emit requestMatrixDeviceManagementUrl(deviceId);
}


void Backend::logoutAllMatrixDevices()
{
    if (!m_storageReady) {
        emit matrixAllDevicesLogoutFinished(tr("Encrypted storage is not open"));
        return;
    }
    emit requestLogoutAllMatrixDevices();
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
                ? tr("Encrypted storage is not open")
                : deviceId.isEmpty()
                    ? tr("Device ID is empty")
                    : tr("Account password is required")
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
            path, tr("Unlock storage and sign in to Matrix first")
        );
        return;
    }
    const QUrl exportUrl(path);
    const QString exportPath = exportUrl.isLocalFile()
        ? exportUrl.toLocalFile()
        : path;

    if (exportPath.trimmed().isEmpty() || password.isEmpty()) {
        emit matrixRoomKeysExported(
            exportPath, tr("Choose an export location and enter a password")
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
            0, 0, tr("Unlock storage and sign in to Matrix first")
        );
        return;
    }
    if (password.isEmpty()) {
        emit matrixRoomKeysImported(
            0, 0, tr("Enter the password for this encryption-data file")
        );
        return;
    }

    const QUrl url(fileUrl);
    const QString path = url.isLocalFile() ? url.toLocalFile() : fileUrl;
    if (path.trimmed().isEmpty()) {
        emit matrixRoomKeysImported(
            0, 0, tr("The selected encryption-data file has no local path")
        );
        return;
    }
    emit requestImportMatrixRoomKeys(path, password);
}

void Backend::requestRoomMembers(const QString &roomId, const QString &userId)
{
    const QString id = roomId.trimmed();
    if (!m_storageReady || !m_matrixSessionActive) {
        emit matrixRoomMembersRetrieved(id, QString(),
            tr("Unlock storage and sign in to Matrix first"));
        return;
    }
    if (id.isEmpty()) {
        emit matrixRoomMembersRetrieved(id, QString(), tr("Room ID is empty"));
        return;
    }
    emit requestFetchRoomMembers(id, userId.trimmed());
}

void Backend::requestSharedRoomMemberships(const QStringList &roomIds, const QString &userId)
{
    if (!m_storageReady || !m_matrixSessionActive) {
        emit matrixSharedRoomsRetrieved(QString(),
            tr("Unlock storage and sign in to Matrix first"));
        return;
    }
    if (roomIds.isEmpty() || userId.trimmed().isEmpty()) {
        emit matrixSharedRoomsRetrieved(QString(),
            tr("Shared room candidates or user ID are empty"));
        return;
    }
    emit requestFetchSharedRoomMemberships(roomIds, userId.trimmed());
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
            tr("Encrypted storage is not open")
        );
        return;
    }

    if (roomId.isEmpty()) {
        emit matrixTimelineRetrieved(
            roomId, requestId, QString(),
            tr("Room ID is empty")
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
            tr("Encrypted storage is not open")
        );
        return;
    }

    if (roomId.isEmpty()) {
        emit matrixTimelineRetrieved(
            roomId, 0,
            QString(),
            tr("Room ID is empty")
        );
        return;
    }

    emit requestRefreshRoomTimelineWorker(roomId);
}

// Leave a joined Matrix room.
void Backend::leaveMatrixRoom(const QString &roomId)
{
    
    if (!m_storageReady) {
        emit matrixRoomLeaveFinished(roomId, tr("Encrypted storage is not open"));
        return;
    }

    if (roomId.isEmpty()) {
        emit matrixRoomLeaveFinished(roomId, tr("Room ID is empty"));
        return;
    }

    emit requestLeaveMatrixRoom(roomId);
}

// Invite a Matrix user to a joined room.
void Backend::inviteUserToRoom(const QString &roomId, const QString &userId)
{
    if (!m_storageReady || !m_matrixSessionActive) {
        emit matrixRoomInviteFinished(roomId, userId, tr("Unlock storage and sign in to Matrix first"));
        return;
    }
    if (roomId.trimmed().isEmpty() || userId.trimmed().isEmpty()) {
        emit matrixRoomInviteFinished(roomId, userId, tr("Enter a Matrix username"));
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
            id, muted, tr("Unlock storage and sign in to Matrix first")
        );
        return;
    }
    if (id.isEmpty()) {
        emit matrixRoomNotificationsMuteFinished(
            id, muted, tr("Room ID is empty")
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
                tr("Encrypted storage is not open")
            );
        });
        return requestId;
    }

    if (roomId.isEmpty()) {
        QTimer::singleShot(0, this, [this, roomId, requestId]() {
            emit matrixOlderTimelineRetrieved(
                roomId, requestId, QString(),
                tr("Room ID is empty")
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
        emit matrixDirectChatCreated(QString(), tr("Unlock encrypted storage first"));
        return;
    }

    if (userId.trimmed().isEmpty()) {
        emit matrixDirectChatCreated(QString(), tr("Enter a Matrix username"));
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
            tr("Encrypted storage is not open")
        );
        return;
    }

    if (roomId.isEmpty()) {
        emit matrixMessageSent(
            roomId,
            QString(),
            tr("Room ID is empty")
        );
        return;
    }

    if (message.trimmed().isEmpty()) {
        emit matrixMessageSent(
            roomId,
            QString(),
            tr("Message must not be empty")
        );
        return;
    }

    emit requestSendRoomMessage(roomId, message, mentionUserIds);
}




void Backend::createRoomPoll(
    const QString &roomId,
    const QString &question,
    const QStringList &answers,
    int maxSelections,
    bool disclosed
)
{
    if (!m_storageReady) {
        emit matrixPollActionFinished(roomId, QString(), tr("Encrypted storage is not open"));
        return;
    }
    if (roomId.isEmpty()) {
        emit matrixPollActionFinished(roomId, QString(), tr("Room ID is empty"));
        return;
    }
    if (question.trimmed().isEmpty() || answers.size() < 2 || answers.size() > 20 ||
        maxSelections < 1 || maxSelections > answers.size()) {
        emit matrixPollActionFinished(roomId, QString(), tr("Check the poll question, answers and selection limit"));
        return;
    }
    emit requestCreateRoomPoll(roomId, question, answers, maxSelections, disclosed);
}

void Backend::voteRoomPoll(
    const QString &roomId,
    const QString &pollEventId,
    const QStringList &answerIds
)
{
    if (!m_storageReady) {
        emit matrixPollActionFinished(roomId, QString(), tr("Encrypted storage is not open"));
        return;
    }
    if (roomId.isEmpty() || pollEventId.isEmpty() || answerIds.isEmpty()) {
        emit matrixPollActionFinished(roomId, QString(), tr("Select at least one poll answer"));
        return;
    }
    emit requestVoteRoomPoll(roomId, pollEventId, answerIds);
}

void Backend::endRoomPoll(const QString &roomId, const QString &pollEventId)
{
    if (!m_storageReady) {
        emit matrixPollActionFinished(roomId, QString(), tr("Encrypted storage is not open"));
        return;
    }
    if (roomId.isEmpty() || pollEventId.isEmpty()) {
        emit matrixPollActionFinished(roomId, QString(), tr("Poll information is missing"));
        return;
    }
    emit requestEndRoomPoll(roomId, pollEventId);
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
            tr("Encrypted storage is not open")
        );
        return;
    }

    if (requestKey.isEmpty() || roomId.isEmpty() || fileUrl.isEmpty()) {
        emit matrixAttachmentSent(
            requestKey, roomId, QString(),
            tr("Attachment request is incomplete")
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
            tr("Encrypted storage is not open")
        );
        return;
    }

    const QUrl url(fileUrl);
    if (requestKey.isEmpty() || roomId.isEmpty() ||
        !url.isValid() || !url.isLocalFile() ||
        durationMs <= 0 || durationMs > 5 * 60 * 1000) {
        emit matrixAttachmentSent(
            requestKey, roomId, QString(),
            tr("Voice message request is invalid")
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
            tr("Encrypted storage is not open")
        );
        return;
    }

    if (roomId.isEmpty() || eventId.isEmpty() || reactionKey.isEmpty()) {
        emit matrixReactionToggled(
            roomId, eventId, reactionKey, false,
            tr("Room ID, event ID and reaction key are required")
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
                ? tr("Encrypted storage is not open")
                : tr("Room ID, event ID and message are required")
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
                ? tr("Encrypted storage is not open")
                : tr("Room ID, event ID and message are required")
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
                ? tr("Encrypted storage is not open")
                : tr("Room ID and event ID are required")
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
            tr("Storage is not ready or verification details are missing")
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
            tr("Storage is not ready or verification details are missing")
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
            tr("Storage is not ready or verification details are missing")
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
            tr("Storage is not ready or verification details are missing")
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
            tr("Unlock encrypted storage first")
        );

        return;
    }

    m_storageOperationInProgress = true;

    emit storageStatusChanged(
        tr("Logging out of Matrix...")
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
        emit matrixSpaceCreated(QString(), tr("Unlock storage and sign in to Matrix first"));
        return;
    }
    if (name.trimmed().isEmpty()) {
        emit matrixSpaceCreated(QString(), tr("Space name must not be empty"));
        return;
    }
    const QUrl avatarUrlValue(avatarUrl);
    const QString avatarPath = avatarUrlValue.isLocalFile()
        ? avatarUrlValue.toLocalFile() : avatarUrl;
    if (!avatarPath.isEmpty() && !QFileInfo::exists(avatarPath)) {
        emit matrixSpaceCreated(QString(), tr("The selected Space avatar could not be found"));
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
        emit matrixRoomCreated(QString(), tr("Unlock storage and sign in to Matrix first"));
        return;
    }
    if (name.trimmed().isEmpty()) {
        emit matrixRoomCreated(QString(), tr("Room name must not be empty"));
        return;
    }
    const QUrl avatarUrlValue(avatarUrl);
    const QString avatarPath = avatarUrlValue.isLocalFile()
        ? avatarUrlValue.toLocalFile() : avatarUrl;
    if (!avatarPath.isEmpty() && !QFileInfo::exists(avatarPath)) {
        emit matrixRoomCreated(QString(), tr("The selected Room avatar could not be found"));
        return;
    }
    emit requestCreateRoom(name.trimmed(), topic.trimmed(), parentSpaceId.trimmed(), isPublic, avatarPath);
}

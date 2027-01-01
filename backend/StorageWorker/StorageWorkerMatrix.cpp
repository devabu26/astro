
#include "StorageWorker.h"
#include "RustError.h"

#include <QStandardPaths>

#include <QMutexLocker>
#include <thread>
#include <exception>
#include <QDebug>
#include <QAbstractVideoSurface>
#include <QAbstractVideoBuffer>
#include <QVideoFrame>
#include <QCameraInfo>
#include <QCameraViewfinderSettings>
#include <QStringList>
#include <QImage>
#include <QImageReader>
#include <QFileInfo>
#include <QDir>
#include <QTemporaryFile>
#include <QMimeDatabase>
#include <QUrl>
#include <QVideoSurfaceFormat>
#include <QOpenGLContext>
#include <QOffscreenSurface>
#include <QOpenGLFunctions>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <cstring>
#if defined(__aarch64__) || defined(__ARM_NEON)
#include <arm_neon.h>
#endif
#include <algorithm>
#include <cmath>

#include <QByteArray>
#include <QAtomicInt>
#include <QMetaObject>
#include <QThread>
#include <QVector>
#include <QSharedPointer>
#include <limits>
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
#include <unistd.h>
#endif

#include <QDebug>

// =============================================================
// Matrix room and Space retrieval
// =============================================================

void StorageWorker::fetchMatrixRooms()
{
    if (m_matrixRestoreInProgress) {
        emit matrixRoomsFailed(tr("Matrix session is still restoring"));
        return;
    }

    if (!m_matrixClient) {
        emit matrixRoomsFailed(
            tr("No active Matrix session")
        );
        return;
    }

    // Return cached rooms first; Backend schedules network sync afterward.
    char *error = nullptr;

    char *json = astro_matrix_get_cached_rooms_json(
        m_matrixClient,
        &error
    );

    if (!json) {
        QString message =
            tr("Could not retrieve cached Matrix rooms");

        if (error) {
            message = rustErrorToQString(error);
            astro_string_free(error);
        }

        emit matrixRoomsFailed(message);
        return;
    }

    const QString result = QString::fromUtf8(json);
    astro_string_free(json);

    if (error) {
        astro_string_free(error);
    }

    // On the first upgraded launch there may not be an Astro snapshot yet.
    // Seed it from the SDK's local cache so the next launch can display rooms
    // even if the following network sync fails.
    if (!m_storagePath.isEmpty() &&
        !QFileInfo::exists(QDir(m_storagePath).filePath(QStringLiteral("astro-room-cache.bin")))) {
        const QByteArray pathBytes = m_storagePath.toUtf8();
        const QByteArray jsonBytes = result.toUtf8();
        char *cacheError = nullptr;
        if (astro_room_cache_save(
                pathBytes.constData(),
                m_storagePassphrase.constData(),
                jsonBytes.constData(),
                &cacheError) < 0) {
            qWarning() << "ASTRO_STARTUP_CACHE: could not seed room snapshot:"
                       << (cacheError ? rustErrorToQString(cacheError) : QStringLiteral("unknown error"));
        } else {
            qInfo() << "ASTRO_STARTUP_CACHE: seeded encrypted room snapshot from SDK cache";
        }
        if (cacheError)
            astro_string_free(cacheError);
    }

    emit matrixRoomsUpdated(result, false);
}

void StorageWorker::fetchMatrixAccountProfile()
{
    if (!m_matrixClient) {
        emit matrixAccountProfileUpdated(
            QString(),
            tr("No active Matrix session")
        );
        return;
    }

    char *error = nullptr;
    char *json = astro_matrix_get_account_profile_json(
        m_matrixClient,
        &error
    );

    if (!json) {
        const QString message = error
            ? rustErrorToQString(error)
            : tr("Could not retrieve Matrix account profile");

        if (error)
            astro_string_free(error);

        emit matrixAccountProfileUpdated(QString(), message);
        return;
    }

    const QString result = QString::fromUtf8(json);
    astro_string_free(json);

    if (error)
        astro_string_free(error);

    emit matrixAccountProfileUpdated(result, QString());
}

void StorageWorker::fetchMatrixAccountEmails()
{
    if (!m_matrixClient) {
        emit matrixAccountEmailsUpdated(QString(), tr("No active Matrix session"));
        return;
    }
    char *error = nullptr;
    char *json = astro_matrix_get_account_emails_json(m_matrixClient, &error);
    if (!json) {
        const QString message = error ? rustErrorToQString(error)
                                      : tr("Could not retrieve linked email addresses");
        if (error) astro_string_free(error);
        emit matrixAccountEmailsUpdated(QString(), message);
        return;
    }
    const QString result = QString::fromUtf8(json);
    astro_string_free(json);
    if (error) astro_string_free(error);
    emit matrixAccountEmailsUpdated(result, QString());
}

void StorageWorker::requestAddMatrixAccountEmail(const QString &email)
{
    if (!m_matrixClient) {
        emit matrixAccountEmailActionFinished(QStringLiteral("request"), email, tr("No active Matrix session"));
        return;
    }
    const QString cleaned = email.trimmed();
    if (cleaned.isEmpty() || cleaned.size() > 254 || !cleaned.contains(QLatin1Char('@'))) {
        emit matrixAccountEmailActionFinished(QStringLiteral("request"), email, tr("Enter a valid email address"));
        return;
    }
    const QByteArray emailBytes = cleaned.toUtf8();
    char *error = nullptr;
    char *json = astro_matrix_request_account_email_token(m_matrixClient, emailBytes.constData(), &error);
    if (!json) {
        const QString message = error ? rustErrorToQString(error)
                                      : tr("Could not send email verification");
        if (error) astro_string_free(error);
        emit matrixAccountEmailActionFinished(QStringLiteral("request"), cleaned, message);
        return;
    }
    const QJsonDocument document = QJsonDocument::fromJson(QByteArray(json));
    astro_string_free(json);
    if (error) astro_string_free(error);
    if (!document.isObject()) {
        emit matrixAccountEmailActionFinished(QStringLiteral("request"), cleaned,
            tr("The homeserver returned an invalid email verification response"));
        return;
    }
    const QJsonObject object = document.object();
    const QString secret = object.value(QStringLiteral("client_secret")).toString();
    const QString sid = object.value(QStringLiteral("sid")).toString();
    if (!object.value(QStringLiteral("submit_url")).toString().isEmpty()) {
        emit matrixAccountEmailActionFinished(QStringLiteral("request"), cleaned,
            tr("This homeserver requires a separate verification-code submission step that Astro does not support yet."));
        return;
    }
    if (secret.isEmpty() || sid.isEmpty()) {
        emit matrixAccountEmailActionFinished(QStringLiteral("request"), cleaned,
            tr("The homeserver did not return a usable email verification session"));
        return;
    }
    m_pendingContactEmailSecret.fill('\0');
    m_pendingContactEmailSecret = secret.toUtf8();
    m_pendingContactEmailSid = sid;
    m_pendingContactEmailAddress = cleaned;
    emit matrixAccountEmailActionFinished(QStringLiteral("request"), cleaned, QString());
}

void StorageWorker::completeMatrixAccountEmail(const QString &password)
{
    const QString email = m_pendingContactEmailAddress;
    if (!m_matrixClient || m_pendingContactEmailSecret.isEmpty() ||
            m_pendingContactEmailSid.isEmpty() || email.isEmpty()) {
        emit matrixAccountEmailActionFinished(QStringLiteral("complete"), email,
            tr("There is no pending email verification. Request a new verification email."));
        return;
    }
    const QByteArray passwordBytes = password.toUtf8();
    char *error = nullptr;
    const int result = astro_matrix_complete_account_email(
        m_matrixClient,
        m_pendingContactEmailSecret.constData(),
        m_pendingContactEmailSid.toUtf8().constData(),
        passwordBytes.constData(),
        &error
    );
    QString message;
    if (result < 0)
        message = error ? rustErrorToQString(error)
                        : tr("Could not complete email verification");
    if (error) astro_string_free(error);
    if (result > 0) {
        m_pendingContactEmailSecret.fill('\0');
        m_pendingContactEmailSecret.clear();
        m_pendingContactEmailSid.clear();
        m_pendingContactEmailAddress.clear();
        fetchMatrixAccountEmails();
    }
    emit matrixAccountEmailActionFinished(QStringLiteral("complete"), email, message);
}

void StorageWorker::removeMatrixAccountEmail(const QString &email)
{
    if (!m_matrixClient) {
        emit matrixAccountEmailActionFinished(QStringLiteral("remove"), email, tr("No active Matrix session"));
        return;
    }
    const QByteArray emailBytes = email.trimmed().toUtf8();
    char *error = nullptr;
    const int result = astro_matrix_remove_account_email(m_matrixClient, emailBytes.constData(), &error);
    QString message;
    if (result < 0)
        message = error ? rustErrorToQString(error)
                        : tr("Could not remove linked email address");
    if (error) astro_string_free(error);
    if (result > 0) {
        if (m_pendingContactEmailAddress == email.trimmed()) {
            m_pendingContactEmailSecret.fill('\0');
            m_pendingContactEmailSecret.clear();
            m_pendingContactEmailSid.clear();
            m_pendingContactEmailAddress.clear();
        }
        fetchMatrixAccountEmails();
    }
    emit matrixAccountEmailActionFinished(QStringLiteral("remove"), email, message);
}

void StorageWorker::fetchMatrixUserProfile(const QString &userId)
{
    if (!m_matrixClient) {
        emit matrixUserProfileUpdated(userId, QString(), tr("No active Matrix session"));
        return;
    }
    const QByteArray userIdBytes = userId.toUtf8();
    char *error = nullptr;
    char *json = astro_matrix_get_user_profile_json(m_matrixClient, userIdBytes.constData(), &error);
    if (!json) {
        const QString message = error ? rustErrorToQString(error)
                                      : tr("Could not retrieve Matrix user profile");
        if (error) astro_string_free(error);
        emit matrixUserProfileUpdated(userId, QString(), message);
        return;
    }
    const QString result = QString::fromUtf8(json);
    astro_string_free(json);
    if (error) astro_string_free(error);
    emit matrixUserProfileUpdated(userId, result, QString());
}

void StorageWorker::setMatrixAccountDescription(const QString &description)
{
    auto finish = [&](const QString &error) { emit matrixAccountProfileChangeFinished(QStringLiteral("description"), error); };
    if (!m_matrixClient) { finish(tr("No active Matrix session")); return; }
    const QByteArray bytes = description.trimmed().toUtf8();
    char *error = nullptr;
    const int result = astro_matrix_set_account_description(m_matrixClient, bytes.constData(), &error);
    QString message;
    if (result < 0) message = error ? rustErrorToQString(error) : tr("Could not update Matrix description");
    if (error) astro_string_free(error);
    finish(message);
}

void StorageWorker::setMatrixAccountTimeZone(const QString &timeZone)
{
    auto finish = [&](const QString &error) {
        emit matrixAccountProfileChangeFinished(QStringLiteral("time-zone"), error);
    };
    if (!m_matrixClient) {
        finish(tr("No active Matrix session"));
        return;
    }
    const QByteArray timeZoneBytes = timeZone.trimmed().toUtf8();
    char *error = nullptr;
    const int result = astro_matrix_set_account_time_zone(
        m_matrixClient, timeZoneBytes.constData(), &error
    );
    QString message;
    if (result < 0) {
        message = error ? rustErrorToQString(error)
                        : tr("Could not update Matrix time zone");
    }
    if (error) astro_string_free(error);
    finish(message);
}

void StorageWorker::setMatrixAccountPronouns(const QString &pronouns)
{
    auto finish = [&](const QString &error) {
        emit matrixAccountProfileChangeFinished(QStringLiteral("pronouns"), error);
    };
    if (!m_matrixClient) {
        finish(tr("No active Matrix session"));
        return;
    }
    const QByteArray pronounsBytes = pronouns.trimmed().toUtf8();
    char *error = nullptr;
    const int result = astro_matrix_set_account_pronouns(
        m_matrixClient, pronounsBytes.constData(), &error
    );
    QString message;
    if (result < 0) {
        message = error ? rustErrorToQString(error)
                        : tr("Could not update Matrix pronouns");
    }
    if (error) astro_string_free(error);
    finish(message);
}

void StorageWorker::setMatrixAccountDisplayName(const QString &displayName)
{
    auto finish = [&](const QString &error) {
        emit matrixAccountProfileChangeFinished(QStringLiteral("display-name"), error);
    };

    if (!m_matrixClient) {
        finish(tr("No active Matrix session"));
        return;
    }

    const QString cleaned = displayName.trimmed();
    if (cleaned.isEmpty()) {
        finish(tr("Display name must not be empty"));
        return;
    }

    const QByteArray nameBytes = cleaned.toUtf8();
    char *error = nullptr;
    const int result = astro_matrix_set_account_display_name(
        m_matrixClient, nameBytes.constData(), &error
    );

    QString message;
    if (result < 0) {
        message = error ? rustErrorToQString(error)
                        : tr("Could not update Matrix display name");
    }
    if (error)
        astro_string_free(error);

    finish(message);
}

void StorageWorker::uploadMatrixAccountAvatar(const QString &fileUrl)
{
    auto finish = [&](const QString &error) {
        emit matrixAccountProfileChangeFinished(QStringLiteral("avatar"), error);
    };

    if (!m_matrixClient) {
        finish(tr("No active Matrix session"));
        return;
    }

    const QUrl sourceUrl(fileUrl);
    if (!sourceUrl.isValid() || !sourceUrl.isLocalFile()) {
        finish(tr("The selected profile picture is not a local file"));
        return;
    }

    const QFileInfo fileInfo(sourceUrl.toLocalFile());
    constexpr qint64 maximumAvatarSize = 10LL * 1024LL * 1024LL;
    if (!fileInfo.exists() || !fileInfo.isFile() || !fileInfo.isReadable()) {
        finish(tr("Selected profile picture is not readable"));
        return;
    }
    if (fileInfo.size() <= 0 || fileInfo.size() > maximumAvatarSize) {
        finish(tr("Profile picture must be between 1 byte and 10 MiB"));
        return;
    }

    QImage image;
    if (!image.load(fileInfo.absoluteFilePath())) {
        finish(tr("Selected file is not a supported image"));
        return;
    }

    QMimeDatabase mimeDatabase;
    const QMimeType mimeType = mimeDatabase.mimeTypeForFile(
        fileInfo, QMimeDatabase::MatchContent
    );
    const QString contentType = mimeType.isValid()
        ? mimeType.name() : QString();

    if (!contentType.startsWith(QStringLiteral("image/"))) {
        finish(tr("Selected file is not an image"));
        return;
    }

    const QByteArray pathBytes = fileInfo.absoluteFilePath().toUtf8();
    const QByteArray mimeBytes = contentType.toUtf8();
    char *error = nullptr;
    const int result = astro_matrix_upload_account_avatar(
        m_matrixClient, pathBytes.constData(), mimeBytes.constData(), &error
    );

    QString message;
    if (result < 0) {
        message = error ? rustErrorToQString(error)
                        : tr("Could not upload Matrix profile picture");
    }
    if (error)
        astro_string_free(error);

    finish(message);
}

void StorageWorker::removeMatrixAccountAvatar()
{
    if (!m_matrixClient) {
        emit matrixAccountProfileChangeFinished(
            QStringLiteral("remove-avatar"),
            tr("No active Matrix session")
        );
        return;
    }

    char *error = nullptr;
    const int result = astro_matrix_remove_account_avatar(m_matrixClient, &error);

    QString message;
    if (result < 0) {
        message = error ? rustErrorToQString(error)
                        : tr("Could not remove Matrix profile picture");
    }
    if (error)
        astro_string_free(error);

    emit matrixAccountProfileChangeFinished(QStringLiteral("remove-avatar"), message);
}

void StorageWorker::fetchMatrixDevices()
{
    qInfo() << "ASTRO_MATRIX_DEVICE: StorageWorker::fetchMatrixDevices"
            << "hasClient=" << (m_matrixClient != nullptr)
            << "restoreInProgress=" << m_matrixRestoreInProgress;

    if (!m_matrixClient) {
        qWarning() << "ASTRO_MATRIX_DEVICE: device refresh has no active Matrix client";
        emit matrixDevicesUpdated(
            QString(),
            tr("No active Matrix session")
        );
        return;
    }

    char *error = nullptr;

    char *json = astro_matrix_get_devices_json(
        m_matrixClient,
        &error
    );

    if (!json) {
        const QString message = error
            ? rustErrorToQString(error)
            : tr("Could not retrieve registered Matrix devices");

        if (error) {
            astro_string_free(error);
        }

        emit matrixDevicesUpdated(QString(), message);
        return;
    }

    const QString result = QString::fromUtf8(json);
    astro_string_free(json);

    if (error) {
        astro_string_free(error);
    }

    emit matrixDevicesUpdated(result, QString());
}

void StorageWorker::syncMatrixRooms()
{
    if (m_matrixRestoreInProgress) {
        emit matrixRoomsFailed(tr("Matrix session is still restoring"));
        return;
    }

    if (!m_matrixClient) {
        emit matrixRoomsFailed(
            tr("No active Matrix session")
        );
        return;
    }

    // Network sync is deliberately separate from cached room retrieval.
    char *error = nullptr;

    char *json = astro_matrix_get_rooms_json(
        m_matrixClient,
        &error
    );

    if (!json) {
        QString message =
            tr("Could not refresh Matrix rooms");

        if (error) {
            message = rustErrorToQString(error);
            astro_string_free(error);
        }

        emit matrixRoomsFailed(message);
        return;
    }

    const QString result = QString::fromUtf8(json);
    astro_string_free(json);

    if (error) {
        astro_string_free(error);
    }

    // Persist the latest enriched room list separately from the Matrix SDK
    // store. This encrypted snapshot is only used to paint the next startup.
    if (!m_storagePath.isEmpty() && !m_storagePassphrase.isEmpty()) {
        const QByteArray pathBytes = m_storagePath.toUtf8();
        const QByteArray jsonBytes = result.toUtf8();
        char *cacheError = nullptr;
        const int cacheSaved = astro_room_cache_save(
            pathBytes.constData(),
            m_storagePassphrase.constData(),
            jsonBytes.constData(),
            &cacheError
        );
        if (cacheSaved < 0) {
            qWarning() << "ASTRO_STARTUP_CACHE: could not save room snapshot:"
                       << (cacheError ? rustErrorToQString(cacheError) : QStringLiteral("unknown error"));
        } else {
            qInfo() << "ASTRO_STARTUP_CACHE: saved encrypted room snapshot";
        }
        if (cacheError)
            astro_string_free(cacheError);
    }

    emit matrixRoomsUpdated(result, true);
}

void StorageWorker::resumeMatrixSync()
{
    // The cached list may already be visible, but the SDK session is not
    // ready for operations until restore_session has completed.
    if (m_matrixRestoreInProgress)
        return;

    if (!m_matrixClient) {
        emit matrixSyncResumeFinished(
            tr("No active Matrix session")
        );
        return;
    }

    char *error = nullptr;
    const int32_t result = astro_matrix_resume_sync(
        m_matrixClient,
        &error
    );

    QString message;
    if (error) {
        message = rustErrorToQString(error);
        astro_string_free(error);
    }

    if (result == 0 && message.isEmpty()) {
        message = tr("Could not resume Matrix syncing");
    }

    emit matrixSyncResumeFinished(message);
}


// =============================================================
// Room timeline retrieval
// =============================================================

void StorageWorker::fetchRoomMembers(const QString &roomId, const QString &userId)
{
    if (!m_matrixClient || roomId.trimmed().isEmpty()) {
        emit matrixRoomMembersUpdated(roomId, QString(),
            m_matrixClient ? tr("Room ID is empty")
                           : tr("No active Matrix session"));
        return;
    }
    const QByteArray roomIdBytes = roomId.toUtf8();
    const QByteArray userIdBytes = userId.trimmed().toUtf8();
    char *error = nullptr;
    if (!userIdBytes.isEmpty()) {
        const int32_t isMember = astro_matrix_room_has_joined_member(
            m_matrixClient, roomIdBytes.constData(), userIdBytes.constData(), &error);
        if (isMember < 0) {
            const QString message = error ? rustErrorToQString(error)
                                          : tr("Could not check room membership");
            if (error) astro_string_free(error);
            emit matrixRoomMembersUpdated(roomId, QString(), message);
            return;
        }
        if (error) astro_string_free(error);
        const QJsonObject resultObject{{"room_id", roomId},
                                       {"user_id", QString::fromUtf8(userIdBytes)},
                                       {"is_member", isMember == 1}};
        emit matrixRoomMembersUpdated(roomId,
            QString::fromUtf8(QJsonDocument(resultObject).toJson(QJsonDocument::Compact)), QString());
        return;
    }
    // Deliver the local snapshot immediately so the UI can start rendering
    // members while the full list is synchronized in the worker thread.
    char *json = astro_matrix_get_room_members_json(m_matrixClient, roomIdBytes.constData(), &error);
    if (!json) {
        const QString message = error ? rustErrorToQString(error)
                                      : tr("Could not retrieve room members");
        if (error) astro_string_free(error);
        emit matrixRoomMembersUpdated(roomId, QString(), message);
        return;
    }
    const QString cachedResult = QString::fromUtf8(json);
    astro_string_free(json);
    if (error) {
        astro_string_free(error);
        error = nullptr;
    }
    emit matrixRoomMembersUpdated(roomId, cachedResult, QString());

    // This may require a homeserver request for rooms using lazy member
    // loading. Keep it off the UI thread and publish the refreshed snapshot
    // when the SDK has synchronized its local member store.
    json = astro_matrix_sync_room_members_json(m_matrixClient, roomIdBytes.constData(), &error);
    if (!json) {
        const QString message = error ? rustErrorToQString(error)
                                      : tr("Could not synchronize room members");
        if (error) astro_string_free(error);
        emit matrixRoomMembersUpdated(roomId, QString(), message);
        return;
    }
    const QString synchronizedResult = QString::fromUtf8(json);
    astro_string_free(json);
    if (error) astro_string_free(error);
    emit matrixRoomMembersUpdated(roomId, synchronizedResult, QString());
}


void StorageWorker::fetchSharedRoomMemberships(
    const QStringList &roomIds,
    const QString &userId
)
{
    if (!m_matrixClient) {
        emit sharedRoomMembershipsUpdated(QString(),
            tr("No active Matrix session"));
        return;
    }
    if (roomIds.isEmpty() || userId.trimmed().isEmpty()) {
        emit sharedRoomMembershipsUpdated(QString(),
            tr("Shared room candidates or user ID are empty"));
        return;
    }

    QJsonArray roomArray;
    for (const QString &roomId : roomIds) {
        const QString id = roomId.trimmed();
        if (!id.isEmpty())
            roomArray.append(id);
    }
    if (roomArray.isEmpty()) {
        emit sharedRoomMembershipsUpdated(QString(),
            tr("No valid shared room candidates"));
        return;
    }

    const QByteArray roomIdsJson =
        QJsonDocument(roomArray).toJson(QJsonDocument::Compact);
    const QByteArray userIdBytes = userId.trimmed().toUtf8();
    char *error = nullptr;
    char *json = astro_matrix_shared_room_memberships_json(
        m_matrixClient,
        roomIdsJson.constData(),
        userIdBytes.constData(),
        &error
    );
    if (!json) {
        const QString message = error
            ? rustErrorToQString(error)
            : tr("Could not retrieve shared room memberships");
        if (error)
            astro_string_free(error);
        emit sharedRoomMembershipsUpdated(QString(), message);
        return;
    }

    const QString result = QString::fromUtf8(json);
    astro_string_free(json);
    if (error)
        astro_string_free(error);
    emit sharedRoomMembershipsUpdated(result, QString());
}

void StorageWorker::fetchRoomTimeline(const QString &roomId, quint64 requestId)
{
    if (!m_matrixClient) {
        emit matrixTimelineUpdated(
            roomId,
            requestId,
            QString(),
            tr("No active Matrix session")
        );
        return;
    }

    if (roomId.isEmpty()) {
        emit matrixTimelineUpdated(
            roomId,
            requestId,
            QString(),
            tr("Room ID is empty")
        );
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;

    char *json = astro_matrix_get_room_timeline_json(
        m_matrixClient,
        roomIdBytes.constData(),
        &error
    );

    if (!json) {
        QString message =
            tr("Could not retrieve room timeline");

        if (error) {
            message = rustErrorToQString(error);
            astro_string_free(error);
        }

        emit matrixTimelineUpdated(roomId, requestId, QString(), message);
        return;
    }

    const QString result = QString::fromUtf8(json);
    astro_string_free(json);

    if (error) {
        astro_string_free(error);
    }

    // Polling begins once a room timeline has been loaded.
    if (m_timelinePollTimer && !m_timelinePollTimer->isActive()) {
        m_timelinePollTimer->start();
    }

    emit matrixTimelineUpdated(roomId, requestId, result, QString());
}

void StorageWorker::deactivateRoomTimeline(const QString &roomId)
{
    if (!m_matrixClient || roomId.isEmpty())
        return;

    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;
    const int32_t result = astro_matrix_deactivate_room_timeline(
        m_matrixClient,
        roomIdBytes.constData(),
        &error
    );

    if (result != 1) {
        const QString message = error
            ? rustErrorToQString(error)
            : tr("Could not release inactive room timeline");
        qWarning() << "ASTRO: Timeline release failed for" << roomId << message;
    }

    if (error)
        astro_string_free(error);
}

void StorageWorker::refreshRoomTimeline(const QString &roomId)
{
    if (!m_matrixClient) {
        emit matrixTimelineUpdated(
            roomId,
            0,
            QString(),
            tr("No active Matrix session")
        );
        return;
    }

    if (roomId.isEmpty()) {
        emit matrixTimelineUpdated(
            roomId,
            0,
            QString(),
            tr("Room ID is empty")
        );
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;

    char *json = astro_matrix_refresh_room_timeline_json(
        m_matrixClient,
        roomIdBytes.constData(),
        &error
    );

    if (!json) {
        QString message =
            tr("Could not refresh room timeline");

        if (error) {
            message = rustErrorToQString(error);
            astro_string_free(error);
        }

        emit matrixTimelineUpdated(roomId, 0, QString(), message);
        return;
    }

    const QString result = QString::fromUtf8(json);
    astro_string_free(json);

    if (error) {
        astro_string_free(error);
    }

    if (m_timelinePollTimer && !m_timelinePollTimer->isActive()) {
        m_timelinePollTimer->start();
    }

    emit matrixTimelineUpdated(roomId, 0, result, QString());
}

void StorageWorker::leaveMatrixRoom(const QString &roomId)
{
    if (!m_matrixClient) {
        emit matrixRoomLeaveFinished(roomId, tr("No active Matrix session"));
        return;
    }

    if (roomId.isEmpty()) {
        emit matrixRoomLeaveFinished(roomId, tr("Room ID is empty"));
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;
    const int32_t result = astro_matrix_leave_room(
        m_matrixClient,
        roomIdBytes.constData(),
        &error
    );

    QString message;
    if (error) {
        message = rustErrorToQString(error);
        astro_string_free(error);
    }

    if (result == 1) {
        // The normal room-list sync will remove the departed room.
        emit matrixRoomLeaveFinished(roomId, QString());
    } else {
        emit matrixRoomLeaveFinished(
            roomId,
            message.isEmpty() ? tr("Could not leave Matrix room") : message
        );
    }
}

void StorageWorker::inviteUserToRoom(const QString &roomId, const QString &userId)
{
    if (!m_matrixClient) {
        emit matrixRoomInviteFinished(roomId, userId, tr("No active Matrix session"));
        return;
    }
    const QString trimmedUserId = userId.trimmed();
    if (roomId.trimmed().isEmpty() || trimmedUserId.isEmpty()) {
        emit matrixRoomInviteFinished(roomId, userId, tr("Room ID and Matrix username are required"));
        return;
    }
    const QByteArray roomIdBytes = roomId.toUtf8();
    const QByteArray userIdBytes = trimmedUserId.toUtf8();
    char *error = nullptr;
    const int32_t result = astro_matrix_invite_user_to_room(
        m_matrixClient, roomIdBytes.constData(), userIdBytes.constData(), &error
    );
    QString message;
    if (error) {
        message = rustErrorToQString(error);
        astro_string_free(error);
    }
    if (result == 1)
        emit matrixRoomInviteFinished(roomId, trimmedUserId, QString());
    else
        emit matrixRoomInviteFinished(roomId, trimmedUserId,
            message.isEmpty() ? tr("Could not invite Matrix user") : message);
}

void StorageWorker::setRoomNotificationsMuted(const QString &roomId, bool muted)
{
    if (!m_matrixClient) {
        emit matrixRoomNotificationsMuteFinished(
            roomId, muted, tr("No active Matrix session")
        );
        return;
    }
    const QString id = roomId.trimmed();
    if (id.isEmpty()) {
        emit matrixRoomNotificationsMuteFinished(
            roomId, muted, tr("Room ID is empty")
        );
        return;
    }

    const QByteArray roomIdBytes = id.toUtf8();
    char *error = nullptr;
    const int32_t result = astro_matrix_set_room_notifications_muted(
        m_matrixClient, roomIdBytes.constData(), muted ? 1 : 0, &error
    );
    QString message;
    if (error) {
        message = rustErrorToQString(error);
        astro_string_free(error);
    }

    emit matrixRoomNotificationsMuteFinished(
        id, muted,
        result == 1 ? QString()
                    : (message.isEmpty()
                        ? tr("Could not update room notification settings")
                        : message)
    );
}

void StorageWorker::paginateRoomTimeline(const QString &roomId, quint64 requestId)
{
    if (!m_matrixClient) {
        emit matrixOlderTimelineUpdated(
            roomId,
            requestId,
            QString(),
            tr("No active Matrix session")
        );
        return;
    }

    if (roomId.isEmpty()) {
        emit matrixOlderTimelineUpdated(
            roomId,
            requestId,
            QString(),
            tr("Room ID is empty")
        );
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;

    char *json = astro_matrix_paginate_room_timeline_json(
        m_matrixClient,
        roomIdBytes.constData(),
        &error
    );

    if (!json) {
        QString message =
            tr("Could not retrieve older room messages");

        if (error) {
            message = rustErrorToQString(error);
            astro_string_free(error);
        }

        emit matrixOlderTimelineUpdated(roomId, requestId, QString(), message);
        return;
    }

    const QString result = QString::fromUtf8(json);
    astro_string_free(json);

    if (error) {
        astro_string_free(error);
    }

    emit matrixOlderTimelineUpdated(roomId, requestId, result, QString());
}

// =============================================================
// Live Matrix timeline and MatrixRTC membership updates
// =============================================================

void StorageWorker::pollRoomTimelineUpdates()
{
    if (!m_matrixClient) {
        if (m_timelinePollTimer) {
            m_timelinePollTimer->stop();
        }
        return;
    }

    // ---------------------------------------------------------
    // MatrixRTC membership updates
    // ---------------------------------------------------------

    char *rtcError = nullptr;

    char *rtcJson = astro_matrix_poll_rtc_memberships_json(
        m_matrixClient,
        &rtcError
    );

    if (!rtcJson) {
        QString message =
            tr("Could not retrieve MatrixRTC membership updates");

        if (rtcError) {
            message = rustErrorToQString(rtcError);
            astro_string_free(rtcError);
        }

        qWarning() << "ASTRO: MatrixRTC membership polling failed:" << message;
    } else {
        const QString rtcResult = QString::fromUtf8(rtcJson);

        astro_string_free(rtcJson);

        if (rtcError) {
            astro_string_free(rtcError);
        }

        // Avoid emitting an empty update on every timer tick.
        if (rtcResult != QStringLiteral("{\"updates\":[]}")) {
            emit matrixRtcMembershipsUpdated(rtcResult);
        }
    }

    // ---------------------------------------------------------
    // LiveKit audio events
    // ---------------------------------------------------------

    char *rtcAudioError = nullptr;
    char *rtcAudioJson = astro_matrix_poll_rtc_audio_events_json(
        m_matrixClient,
        &rtcAudioError
    );

    if (!rtcAudioJson) {
        QString message =
            tr("Could not retrieve LiveKit audio events");

        if (rtcAudioError) {
            message = rustErrorToQString(rtcAudioError);
            astro_string_free(rtcAudioError);
        }

        qWarning() << "ASTRO: LiveKit audio event polling failed:" << message;
    } else {
        const QString rtcAudioResult = QString::fromUtf8(rtcAudioJson);
        astro_string_free(rtcAudioJson);

        if (rtcAudioError) {
            astro_string_free(rtcAudioError);
        }

        if (rtcAudioResult != QStringLiteral("{\"events\":[]}")) {
            qInfo() << "ASTRO_RTC_JOIN_DIAG: C++ emitting LiveKit events"
                    << "jsonBytes:" << rtcAudioResult.size();
            emit matrixRtcAudioEventsUpdated(rtcAudioResult);
            qInfo() << "ASTRO_RTC_JOIN_DIAG: C++ LiveKit event signal returned";
        }
    }

    // ---------------------------------------------------------
    // Live Matrix timeline updates
    // ---------------------------------------------------------

    char *error = nullptr;

    char *json = astro_matrix_poll_room_timeline_updates_json(
        m_matrixClient,
        &error
    );

    if (!json) {
        QString message =
            tr("Could not retrieve live timeline updates");

        if (error) {
            message = rustErrorToQString(error);
            astro_string_free(error);
        }

        qWarning() << "ASTRO: Live timeline polling failed:" << message;
        return;
    }

    const QString result = QString::fromUtf8(json);
    astro_string_free(json);

    if (error) {
        astro_string_free(error);
    }

    // Suppress empty results rather than emitting them every timer tick.
    if (result != QStringLiteral("{\"updates\":[]}")) {
        emit matrixLiveTimelineUpdated(result);
    }
}



// =============================================================
// Read receipts
// =============================================================

void StorageWorker::markRoomAsRead(const QString &roomId, bool sendPublicReceipt)
{
    if (!m_matrixClient || roomId.isEmpty()) {
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    char *error = nullptr;

    const int result = astro_matrix_mark_room_as_read(
        m_matrixClient,
        roomIdBytes.constData(),
        sendPublicReceipt ? 1 : 0,
        &error
    );

    if (result < 0) {
        QString message = tr("Could not mark room as read");

        if (error) {
            message = rustErrorToQString(error);
            astro_string_free(error);
        }

        qWarning() << "ASTRO: Read receipt failed for"
                   << roomId << ":" << message;
        return;
    }

    if (error) {
        astro_string_free(error);
    }

    if (result == 1) {
        qDebug() << "ASTRO: Read receipt sent for" << roomId;
    }
}

// =============================================================
// Matrix Space creation
// =============================================================

void StorageWorker::createSpace(
    const QString &name,
    const QString &topic,
    const QString &parentSpaceId,
    bool isPublic,
    const QString &avatarUrl
)
{
    if (!m_matrixClient) {
        emit matrixSpaceCreated(QString(), tr("No active Matrix session"));
        return;
    }

    QString avatarPath;
    QTemporaryFile normalizedAvatar;
    if (!avatarUrl.trimmed().isEmpty()) {
        const QUrl url(avatarUrl);
        if (!url.isLocalFile()) {
            emit matrixSpaceCreated(QString(), tr("The selected avatar is not a local image"));
            return;
        }

        const QString sourcePath = url.toLocalFile();
        QImageReader imageReader(sourcePath);
        // Apply EXIF orientation to the actual pixels before upload. Otherwise
        // camera images whose rotation is stored only in metadata can appear
        // sideways in Matrix clients that do not apply the EXIF transform.
        imageReader.setAutoTransform(true);
        const QImage orientedImage = imageReader.read();
        if (orientedImage.isNull()) {
            emit matrixSpaceCreated(
                QString(),
                tr("The selected Space avatar could not be decoded")
            );
            return;
        }

        normalizedAvatar.setFileTemplate(
            QDir::tempPath() + QStringLiteral("/astro-space-avatar-XXXXXX.png")
        );
        if (!normalizedAvatar.open()) {
            emit matrixSpaceCreated(
                QString(),
                tr("Could not prepare the Space avatar for upload")
            );
            return;
        }
        if (!orientedImage.save(&normalizedAvatar, "PNG") ||
            !normalizedAvatar.flush()) {
            emit matrixSpaceCreated(
                QString(),
                tr("Could not normalize the Space avatar image")
            );
            return;
        }

        avatarPath = normalizedAvatar.fileName();
        normalizedAvatar.close();
    }

    const QByteArray nameBytes = name.trimmed().toUtf8();
    const QByteArray topicBytes = topic.trimmed().toUtf8();
    const QByteArray parentBytes = parentSpaceId.trimmed().toUtf8();
    const QByteArray avatarBytes = avatarPath.toUtf8();
    char *error = nullptr;
    char *roomId = astro_matrix_create_space(
        m_matrixClient,
        nameBytes.constData(),
        topicBytes.constData(),
        parentBytes.constData(),
        isPublic ? 1 : 0,
        avatarBytes.constData(),
        &error
    );

    if (!roomId) {
        const QString message = error ? rustErrorToQString(error) : tr("Could not create Space");
        if (error) astro_string_free(error);
        emit matrixSpaceCreated(QString(), message);
        return;
    }

    const QString result = QString::fromUtf8(roomId);
    astro_string_free(roomId);
    if (error) astro_string_free(error);
    emit matrixSpaceCreated(result, QString());
}


void StorageWorker::createRoom(
    const QString &name,
    const QString &topic,
    const QString &parentSpaceId,
    bool isPublic,
    const QString &avatarUrl
)
{
    if (!m_matrixClient) {
        emit matrixRoomCreated(QString(), tr("No active Matrix session"));
        return;
    }

    QString avatarPath;
    QTemporaryFile normalizedAvatar;
    if (!avatarUrl.trimmed().isEmpty()) {
        const QUrl url(avatarUrl);
        if (!url.isLocalFile()) {
            emit matrixRoomCreated(QString(), tr("The selected avatar is not a local image"));
            return;
        }

        const QString sourcePath = url.toLocalFile();
        QImageReader imageReader(sourcePath);
        // Apply EXIF orientation to the actual pixels before upload. Otherwise
        // camera images whose rotation is stored only in metadata can appear
        // sideways in Matrix clients that do not apply the EXIF transform.
        imageReader.setAutoTransform(true);
        const QImage orientedImage = imageReader.read();
        if (orientedImage.isNull()) {
            emit matrixRoomCreated(
                QString(),
                tr("The selected Room avatar could not be decoded")
            );
            return;
        }

        normalizedAvatar.setFileTemplate(
            QDir::tempPath() + QStringLiteral("/astro-space-avatar-XXXXXX.png")
        );
        if (!normalizedAvatar.open()) {
            emit matrixRoomCreated(
                QString(),
                tr("Could not prepare the Room avatar for upload")
            );
            return;
        }
        if (!orientedImage.save(&normalizedAvatar, "PNG") ||
            !normalizedAvatar.flush()) {
            emit matrixRoomCreated(
                QString(),
                tr("Could not normalize the Room avatar image")
            );
            return;
        }

        avatarPath = normalizedAvatar.fileName();
        normalizedAvatar.close();
    }

    const QByteArray nameBytes = name.trimmed().toUtf8();
    const QByteArray topicBytes = topic.trimmed().toUtf8();
    const QByteArray parentBytes = parentSpaceId.trimmed().toUtf8();
    const QByteArray avatarBytes = avatarPath.toUtf8();
    char *error = nullptr;
    char *roomId = astro_matrix_create_room(
        m_matrixClient,
        nameBytes.constData(),
        topicBytes.constData(),
        parentBytes.constData(),
        isPublic ? 1 : 0,
        avatarBytes.constData(),
        &error
    );

    if (!roomId) {
        const QString message = error ? rustErrorToQString(error) : tr("Could not create room");
        if (error) astro_string_free(error);
        emit matrixRoomCreated(QString(), message);
        return;
    }

    const QString result = QString::fromUtf8(roomId);
    astro_string_free(roomId);
    if (error) astro_string_free(error);
    emit matrixRoomCreated(result, QString());
}


// =============================================================
// Matrix message sending and reactions
// =============================================================

void StorageWorker::createDirectChat(
    const QString &userId,
    bool encrypted
)
{
    if (!m_matrixClient) {
        emit matrixDirectChatCreated(QString(), tr("No active Matrix session"));
        return;
    }

    const QString trimmedUserId = userId.trimmed();
    if (trimmedUserId.isEmpty()) {
        emit matrixDirectChatCreated(QString(), tr("Enter a Matrix username"));
        return;
    }

    const QByteArray userIdBytes = trimmedUserId.toUtf8();
    char *error = nullptr;
    char *roomId = astro_matrix_create_direct_chat(
        m_matrixClient,
        userIdBytes.constData(),
        encrypted ? 1 : 0,
        &error
    );

    if (!roomId) {
        QString errorMessage = tr("Could not create direct chat");
        if (error) {
            errorMessage = rustErrorToQString(error);
            astro_string_free(error);
        }
        emit matrixDirectChatCreated(QString(), errorMessage);
        return;
    }

    const QString result = QString::fromUtf8(roomId);
    astro_string_free(roomId);
    if (error)
        astro_string_free(error);

    emit matrixDirectChatCreated(result, QString());
}


void StorageWorker::watchRoomTyping(const QString &roomId)
{
    if (roomId == m_typingRoomId) return;
    if (m_matrixClient && !m_typingRoomId.isEmpty()) {
        setRoomTyping(m_typingRoomId, false);
        const QByteArray oldRoomBytes = m_typingRoomId.toUtf8();
        char *error = nullptr;
        astro_matrix_unsubscribe_room_typing(m_matrixClient, oldRoomBytes.constData(), &error);
        if (error) astro_string_free(error);
    }
    m_typingRoomId.clear();
    m_lastTypingUsers.clear();
    if (m_typingPollTimer) m_typingPollTimer->stop();
    if (roomId.isEmpty() || !m_matrixClient) {
        emit matrixTypingUsersChanged(QString(), QStringList());
        return;
    }
    const QByteArray roomBytes = roomId.toUtf8();
    char *error = nullptr;
    const int result = astro_matrix_subscribe_room_typing(m_matrixClient, roomBytes.constData(), &error);
    if (result < 0) {
        const QString message = error ? rustErrorToQString(error) : tr("Could not subscribe to typing updates");
        if (error) astro_string_free(error);
        qWarning() << "ASTRO_TYPING:" << message;
        emit matrixTypingUsersChanged(roomId, QStringList());
        return;
    }
    if (error) astro_string_free(error);
    m_typingRoomId = roomId;
    if (m_typingPollTimer) m_typingPollTimer->start();
    pollRoomTyping();
}

void StorageWorker::setRoomTyping(const QString &roomId, bool typing)
{
    if (!m_matrixClient || roomId.isEmpty() || roomId != m_typingRoomId) return;
    const QByteArray roomBytes = roomId.toUtf8();
    char *error = nullptr;
    const int result = astro_matrix_set_room_typing(m_matrixClient, roomBytes.constData(), typing ? 1 : 0, &error);
    if (result < 0) {
        const QString message = error ? rustErrorToQString(error) : tr("Could not update typing notice");
        if (error) astro_string_free(error);
        qWarning() << "ASTRO_TYPING:" << message;
        return;
    }
    if (error) astro_string_free(error);
}

void StorageWorker::pollRoomTyping()
{
    if (!m_matrixClient || m_typingRoomId.isEmpty()) return;
    const QByteArray roomBytes = m_typingRoomId.toUtf8();
    char *error = nullptr;
    char *json = astro_matrix_poll_room_typing(m_matrixClient, roomBytes.constData(), &error);
    if (!json) {
        if (error) { qWarning() << "ASTRO_TYPING: poll failed:" << rustErrorToQString(error); astro_string_free(error); }
        return;
    }
    if (error) astro_string_free(error);
    const QJsonDocument document = QJsonDocument::fromJson(QByteArray(json));
    astro_string_free(json);
    if (!document.isArray()) { qWarning() << "ASTRO_TYPING: invalid JSON from Rust"; return; }
    QStringList users;
    const QJsonArray array = document.array();
    users.reserve(array.size());
    for (const QJsonValue &value : array) if (value.isString()) users.append(value.toString());
    if (users != m_lastTypingUsers) {
        m_lastTypingUsers = users;
        emit matrixTypingUsersChanged(m_typingRoomId, users);
    }
}

void StorageWorker::sendRoomMessage(
    const QString &roomId,
    const QString &message,
    const QStringList &mentionUserIds
)
{
    if (!m_matrixClient) {
        emit matrixMessageSent(
            roomId,
            QString(),
            tr("No active Matrix session")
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

    const QByteArray roomIdBytes = roomId.toUtf8();
    const QByteArray messageBytes = message.toUtf8();
    const QByteArray mentionUserIdsJson =
        QJsonDocument(QJsonArray::fromStringList(mentionUserIds)).toJson(QJsonDocument::Compact);

    char *error = nullptr;

    char *eventId = astro_matrix_send_room_message(
        m_matrixClient,
        roomIdBytes.constData(),
        messageBytes.constData(),
        mentionUserIdsJson.constData(),
        &error
    );

    if (!eventId) {
        QString errorMessage =
            tr("Could not send Matrix message");

        if (error) {
            errorMessage = rustErrorToQString(error);
            astro_string_free(error);
        }

        emit matrixMessageSent(roomId, QString(), errorMessage);
        return;
    }

    const QString result = QString::fromUtf8(eventId);
    astro_string_free(eventId);

    if (error) {
        astro_string_free(error);
    }

    emit matrixMessageSent(roomId, result, QString());
}



void StorageWorker::createRoomPoll(
    const QString &roomId,
    const QString &question,
    const QStringList &answers,
    int maxSelections,
    bool disclosed
)
{
    if (!m_matrixClient) {
        emit matrixPollActionFinished(roomId, QString(), tr("No active Matrix session"));
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    const QByteArray questionBytes = question.toUtf8();
    const QByteArray answersJson =
        QJsonDocument(QJsonArray::fromStringList(answers)).toJson(QJsonDocument::Compact);
    char *error = nullptr;
    char *eventId = astro_matrix_create_room_poll(
        m_matrixClient,
        roomIdBytes.constData(),
        questionBytes.constData(),
        answersJson.constData(),
        static_cast<uint32_t>(maxSelections),
        disclosed ? 1 : 0,
        &error
    );

    if (!eventId) {
        const QString message = error
            ? rustErrorToQString(error)
            : tr("Could not create Matrix poll");
        if (error) astro_string_free(error);
        emit matrixPollActionFinished(roomId, QString(), message);
        return;
    }

    const QString result = QString::fromUtf8(eventId);
    astro_string_free(eventId);
    if (error) astro_string_free(error);
    emit matrixPollActionFinished(roomId, result, QString());
}

void StorageWorker::voteRoomPoll(
    const QString &roomId,
    const QString &pollEventId,
    const QStringList &answerIds
)
{
    if (!m_matrixClient) {
        emit matrixPollActionFinished(roomId, QString(), tr("No active Matrix session"));
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    const QByteArray eventIdBytes = pollEventId.toUtf8();
    const QByteArray answersJson =
        QJsonDocument(QJsonArray::fromStringList(answerIds)).toJson(QJsonDocument::Compact);
    char *error = nullptr;
    char *voteEventId = astro_matrix_vote_room_poll(
        m_matrixClient,
        roomIdBytes.constData(),
        eventIdBytes.constData(),
        answersJson.constData(),
        &error
    );

    if (!voteEventId) {
        const QString message = error
            ? rustErrorToQString(error)
            : tr("Could not vote in Matrix poll");
        if (error) astro_string_free(error);
        emit matrixPollActionFinished(roomId, QString(), message);
        return;
    }

    const QString result = QString::fromUtf8(voteEventId);
    astro_string_free(voteEventId);
    if (error) astro_string_free(error);
    emit matrixPollActionFinished(roomId, result, QString());
}

void StorageWorker::endRoomPoll(const QString &roomId, const QString &pollEventId)
{
    if (!m_matrixClient) {
        emit matrixPollActionFinished(roomId, QString(), tr("No active Matrix session"));
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    const QByteArray eventIdBytes = pollEventId.toUtf8();
    char *error = nullptr;
    char *endEventId = astro_matrix_end_room_poll(
        m_matrixClient,
        roomIdBytes.constData(),
        eventIdBytes.constData(),
        &error
    );

    if (!endEventId) {
        const QString message = error
            ? rustErrorToQString(error)
            : tr("Could not end Matrix poll");
        if (error) astro_string_free(error);
        emit matrixPollActionFinished(roomId, QString(), message);
        return;
    }

    const QString result = QString::fromUtf8(endEventId);
    astro_string_free(endEventId);
    if (error) astro_string_free(error);
    emit matrixPollActionFinished(roomId, result, QString());
}























#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH


#else

#endif

#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH


#endif

#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH


#else

#endif












void StorageWorker::toggleRoomReaction(
    const QString &roomId,
    const QString &eventId,
    const QString &reactionKey
)
{
    if (!m_matrixClient) {
        emit matrixReactionToggled(
            roomId, eventId, reactionKey, false,
            tr("No active Matrix session")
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

    const QByteArray roomIdBytes = roomId.toUtf8();
    const QByteArray eventIdBytes = eventId.toUtf8();
    const QByteArray reactionKeyBytes = reactionKey.toUtf8();

    char *error = nullptr;

    const int32_t result = astro_matrix_toggle_room_reaction(
        m_matrixClient,
        roomIdBytes.constData(),
        eventIdBytes.constData(),
        reactionKeyBytes.constData(),
        &error
    );

    QString errorMessage;

    if (error) {
        errorMessage = rustErrorToQString(error);
        astro_string_free(error);
    }

    if (result < 0) {
        if (errorMessage.isEmpty()) {
            errorMessage = tr("Could not toggle Matrix reaction");
        }

        emit matrixReactionToggled(
            roomId, eventId, reactionKey, false, errorMessage
        );
        return;
    }

    emit matrixReactionToggled(
        roomId, eventId, reactionKey, result == 1, QString()
    );
}


// =============================================================
// Matrix reply, edit and redaction
// =============================================================

void StorageWorker::sendRoomReply(
    const QString &roomId,
    const QString &eventId,
    const QString &message,
    const QStringList &mentionUserIds
)
{
    const QString action = QStringLiteral("reply");

    if (!m_matrixClient || roomId.isEmpty() ||
        eventId.isEmpty() || message.trimmed().isEmpty()) {
        emit matrixMessageActionFinished(
            roomId, eventId, action,
            !m_matrixClient
                ? tr("No active Matrix session")
                : tr("Room ID, event ID and message are required")
        );
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    const QByteArray eventIdBytes = eventId.toUtf8();
    const QByteArray messageBytes = message.toUtf8();
    const QByteArray mentionUserIdsJson =
        QJsonDocument(QJsonArray::fromStringList(mentionUserIds)).toJson(QJsonDocument::Compact);

    char *error = nullptr;
    const int32_t result = astro_matrix_send_room_reply(
        m_matrixClient,
        roomIdBytes.constData(),
        eventIdBytes.constData(),
        messageBytes.constData(),
        mentionUserIdsJson.constData(),
        &error
    );

    QString errorMessage;
    if (error) {
        errorMessage = rustErrorToQString(error);
        astro_string_free(error);
    }

    if (result != 1 && errorMessage.isEmpty()) {
        errorMessage = tr("Could not send Matrix reply");
    }

    emit matrixMessageActionFinished(
        roomId, eventId, action, errorMessage
    );
}


void StorageWorker::editRoomMessage(
    const QString &roomId,
    const QString &eventId,
    const QString &message
)
{
    const QString action = QStringLiteral("edit");

    if (!m_matrixClient || roomId.isEmpty() ||
        eventId.isEmpty() || message.trimmed().isEmpty()) {
        emit matrixMessageActionFinished(
            roomId, eventId, action,
            !m_matrixClient
                ? tr("No active Matrix session")
                : tr("Room ID, event ID and message are required")
        );
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    const QByteArray eventIdBytes = eventId.toUtf8();
    const QByteArray messageBytes = message.toUtf8();

    char *error = nullptr;
    const int32_t result = astro_matrix_edit_room_message(
        m_matrixClient,
        roomIdBytes.constData(),
        eventIdBytes.constData(),
        messageBytes.constData(),
        &error
    );

    QString errorMessage;
    if (error) {
        errorMessage = rustErrorToQString(error);
        astro_string_free(error);
    }

    if (result != 1 && errorMessage.isEmpty()) {
        errorMessage = tr("Could not edit Matrix message");
    }

    emit matrixMessageActionFinished(
        roomId, eventId, action, errorMessage
    );
}


void StorageWorker::redactRoomEvent(
    const QString &roomId,
    const QString &eventId
)
{
    const QString action = QStringLiteral("delete");

    if (!m_matrixClient || roomId.isEmpty() || eventId.isEmpty()) {
        emit matrixMessageActionFinished(
            roomId, eventId, action,
            !m_matrixClient
                ? tr("No active Matrix session")
                : tr("Room ID and event ID are required")
        );
        return;
    }

    const QByteArray roomIdBytes = roomId.toUtf8();
    const QByteArray eventIdBytes = eventId.toUtf8();

    char *error = nullptr;
    const int32_t result = astro_matrix_redact_room_event(
        m_matrixClient,
        roomIdBytes.constData(),
        eventIdBytes.constData(),
        &error
    );

    QString errorMessage;
    if (error) {
        errorMessage = rustErrorToQString(error);
        astro_string_free(error);
    }

    if (result != 1 && errorMessage.isEmpty()) {
        errorMessage = tr("Could not delete Matrix message");
    }

    emit matrixMessageActionFinished(
        roomId, eventId, action, errorMessage
    );
}

// Matrix account registry operations.

void StorageWorker::listMatrixAccounts()
{
    if (!m_accountHandler) {
        emit matrixAccountsUpdated(QString(), tr("Account registry is not open"));
        return;
    }
    char *json = nullptr;
    char *error = nullptr;
    const int result = astro_account_handler_list(m_accountHandler, &json, &error);
    if (result != 0 || !json) {
        const QString message = error ? rustErrorToQString(error) : tr("Could not list Matrix accounts");
        if (error) astro_string_free(error);
        emit matrixAccountsUpdated(QString(), message);
        return;
    }
    const QString value = QString::fromUtf8(json);
    astro_string_free(json);
    if (error) astro_string_free(error);
    emit matrixAccountsUpdated(value, QString());
}

void StorageWorker::addMatrixAccount(
    const QString &accountId, const QString &homeserver, const QString &username,
    const QString &password, bool onlySendToVerifiedUsers)
{
    if (!m_accountHandler || m_storagePassphrase.isEmpty()) {
        emit storageFailed(tr("Unlock encrypted storage before adding an account"));
        return;
    }
    const QByteArray id = accountId.toUtf8();
    const QByteArray server = homeserver.toUtf8();
    const QByteArray user = username.toUtf8();
    QByteArray secret = password.toUtf8();
    if (id.isEmpty() || server.isEmpty() || user.isEmpty() || secret.isEmpty()) {
        secret.fill('\0');
        emit storageFailed(tr("Enter an account ID, homeserver, username and password"));
        return;
    }
    const QByteArray root = m_accountsRoot.toUtf8();
    char *error = nullptr;
    const int result = astro_account_handler_login(m_accountHandler, root.constData(), id.constData(),
        m_storagePassphrase.constData(), server.constData(), user.constData(), secret.constData(),
        onlySendToVerifiedUsers ? 1 : 0, &error);
    secret.fill('\0');
    if (result != 0) {
        const QString message = error ? rustErrorToQString(error) : tr("Could not add Matrix account");
        if (error) astro_string_free(error);
        emit storageFailed(message);
        return;
    }
    if (error) astro_string_free(error);
    switchMatrixAccount(accountId);
}

void StorageWorker::reauthenticateMatrixAccount(
    const QString &accountId,
    const QString &password)
{
    if (!m_accountHandler || m_storagePassphrase.isEmpty()) {
        emit matrixAccountReauthenticated(accountId, tr("Unlock encrypted storage before re-authenticating"));
        return;
    }
    if (m_matrixRestoreInProgress || !m_pendingAccountRemovalId.isEmpty()) {
        emit matrixAccountReauthenticated(accountId, tr("Another Matrix account operation is still in progress"));
        return;
    }
    if (accountId != m_activeAccountId) {
        emit matrixAccountReauthenticated(accountId, tr("Switch to this account before re-authenticating it"));
        return;
    }

    const QByteArray id = accountId.toUtf8();
    QByteArray secret = password.toUtf8();
    if (id.isEmpty() || secret.isEmpty()) {
        secret.fill('\0');
        emit matrixAccountReauthenticated(accountId, tr("Enter your Matrix password"));
        return;
    }

    const QByteArray root = m_accountsRoot.toUtf8();
    char *error = nullptr;
    const int result = astro_account_handler_reauthenticate(
        m_accountHandler,
        root.constData(),
        id.constData(),
        m_storagePassphrase.constData(),
        secret.constData(),
        m_onlySendToVerifiedUsers ? 1 : 0,
        &error
    );
    secret.fill('\0');

    if (result != 0) {
        const QString message = error
            ? rustErrorToQString(error)
            : tr("Could not re-authenticate this Matrix account");
        if (error) astro_string_free(error);
        emit matrixAccountReauthenticated(accountId, message);
        return;
    }
    if (error) astro_string_free(error);

    // The Rust handler replaced the manager. The old borrowed client pointer is
    // invalid now; reacquire it before any further Matrix operation.
    m_matrixClient = astro_account_handler_get_client(m_accountHandler, id.constData(), &error);
    if (!m_matrixClient) {
        const QString message = error
            ? rustErrorToQString(error)
            : tr("Re-authentication succeeded but the Matrix client could not be reopened");
        if (error) astro_string_free(error);
        m_matrixSessionActive = false;
        emit matrixAccountReauthenticated(accountId, message);
        listMatrixAccounts();
        return;
    }
    if (error) astro_string_free(error);

    m_matrixSessionActive = true;
    m_storagePath = QDir(m_accountsRoot).filePath(accountId);
    registerPushTokenIfReady();
    if (m_timelinePollTimer) m_timelinePollTimer->start();
    emit matrixAccountReauthenticated(accountId, QString());
    listMatrixAccounts();
    fetchMatrixRooms();
}

void StorageWorker::switchMatrixAccount(const QString &accountId)
{
    if (!m_accountHandler || accountId.trimmed().isEmpty()) {
        emit matrixActiveAccountChanged(accountId, tr("Account registry is not open"));
        return;
    }
    const QByteArray id = accountId.toUtf8();
    char *error = nullptr;
    AstroMatrixClient *client = astro_account_handler_get_client(m_accountHandler, id.constData(), &error);
    if (error) { astro_string_free(error); error = nullptr; }
    if (!client) {
        if (m_matrixRestoreInProgress) {
            emit matrixActiveAccountChanged(accountId, tr("Another account is still restoring"));
            return;
        }
        const QByteArray root = m_accountsRoot.toUtf8();
        const int restoreResult = astro_account_handler_restore(m_accountHandler, root.constData(),
            id.constData(), m_storagePassphrase.constData(), m_onlySendToVerifiedUsers ? 1 : 0, &error);
        if (restoreResult != 1) {
            const QString message = error ? rustErrorToQString(error) : tr("Could not restore the selected Matrix account");
            if (error) astro_string_free(error);
            emit matrixActiveAccountChanged(accountId, message);
            return;
        }
        if (error) astro_string_free(error);
        m_pendingContactEmailSecret.fill('\0');
        m_pendingContactEmailSecret.clear();
        m_pendingContactEmailSid.clear();
        m_pendingContactEmailAddress.clear();
        m_activeAccountId = accountId;
        m_matrixRestoreInProgress = true;
        if (m_matrixRestorePollTimer) m_matrixRestorePollTimer->start();
        return;
    }
    if (astro_account_handler_set_active(m_accountHandler, id.constData(), &error) != 0) {
        const QString message = error ? rustErrorToQString(error) : tr("Could not switch Matrix account");
        if (error) astro_string_free(error);
        emit matrixActiveAccountChanged(accountId, message);
        return;
    }
    if (error) astro_string_free(error);
    m_pendingContactEmailSecret.fill('\0');
    m_pendingContactEmailSecret.clear();
    m_pendingContactEmailSid.clear();
    m_pendingContactEmailAddress.clear();
    if (m_timelinePollTimer) m_timelinePollTimer->stop();
    if (m_rtcAudioPollTimer) m_rtcAudioPollTimer->stop();
    if (m_rtcVideoPollTimer) m_rtcVideoPollTimer->stop();
    if (!m_typingRoomId.isEmpty()) { m_typingRoomId.clear(); }
    m_matrixClient = client;
    m_activeAccountId = accountId;
    m_storagePath = QDir(m_accountsRoot).filePath(accountId);
    m_matrixSessionActive = true;
    if (m_timelinePollTimer) m_timelinePollTimer->start();
    emit matrixActiveAccountChanged(accountId, QString());
    fetchMatrixRooms();
}

void StorageWorker::removeMatrixAccount(const QString &accountId)
{
    if (!m_accountHandler || accountId.trimmed().isEmpty()) {
        emit matrixActiveAccountChanged(accountId, tr("Account registry is not open"));
        return;
    }
    if (m_matrixRestoreInProgress || !m_pendingAccountRemovalId.isEmpty()) {
        emit matrixActiveAccountChanged(accountId, tr("Another account operation is still in progress"));
        return;
    }

    const QByteArray id = accountId.toUtf8();
    char *error = nullptr;
    AstroMatrixClient *client = astro_account_handler_get_client(
        m_accountHandler, id.constData(), &error
    );
    if (error) {
        const QString message = rustErrorToQString(error);
        astro_string_free(error);
        // A missing in-memory manager is expected for saved accounts. Only
        // abort for other registry/FFI errors; unloaded accounts are restored
        // below before attempting the remote logout.
        if (!message.startsWith(QStringLiteral("Account not loaded:"))) {
            emit matrixActiveAccountChanged(accountId, message);
            return;
        }
    }

    // Saved accounts may not have a live SDK manager yet. Restore them first
    // so logout is sent to the homeserver before any local data is removed.
    if (!client) {
        const QByteArray rootBytes = m_accountsRoot.toUtf8();
        const QByteArray passphraseBytes = m_storagePassphrase;
        const int restoreResult = astro_account_handler_restore(
            m_accountHandler,
            rootBytes.constData(),
            id.constData(),
            passphraseBytes.constData(),
            m_onlySendToVerifiedUsers ? 1 : 0,
            &error
        );
        if (restoreResult != 1) {
            const QString message = error ? rustErrorToQString(error)
                : (restoreResult == 0 ? tr("No saved session is available to sign out")
                                      : tr("Could not restore the account before signing out"));
            if (error) astro_string_free(error);
            emit matrixActiveAccountChanged(accountId, message);
            return;
        }
        if (error) astro_string_free(error);
        m_pendingAccountRemovalId = accountId;
        m_matrixRestoreInProgress = true;
        if (m_matrixRestorePollTimer)
            m_matrixRestorePollTimer->start();
        else {
            m_matrixRestoreInProgress = false;
            m_pendingAccountRemovalId.clear();
            emit matrixActiveAccountChanged(accountId, tr("Account restore polling is unavailable"));
        }
        return;
    }

    completeMatrixAccountRemoval(accountId);
}

void StorageWorker::completeMatrixAccountRemoval(const QString &accountId)
{
    if (!m_accountHandler || accountId.isEmpty()) {
        emit matrixActiveAccountChanged(accountId, tr("Account registry is not open"));
        return;
    }

    const bool removingActive = accountId == m_activeAccountId;
    if (removingActive) {
        m_pendingContactEmailSecret.fill('\0');
        m_pendingContactEmailSecret.clear();
        m_pendingContactEmailSid.clear();
        m_pendingContactEmailAddress.clear();
    }
    const QByteArray id = accountId.toUtf8();

    if (removingActive) {
        if (m_timelinePollTimer) m_timelinePollTimer->stop();
        if (m_rtcAudioPollTimer) m_rtcAudioPollTimer->stop();
        if (m_rtcVideoPollTimer) m_rtcVideoPollTimer->stop();
        stopRtcScreenShareCapture();
        stopRtcCamera();
    }

    AstroMatrixClient *client = astro_account_handler_get_client(
        m_accountHandler, id.constData(), nullptr
    );
    if (!client) {
        emit matrixActiveAccountChanged(accountId, tr("Could not access the account session for logout"));
        if (removingActive && m_timelinePollTimer) m_timelinePollTimer->start();
        return;
    }

    // Push relay registrations are device-scoped. Revoke this device's
    // registration for the account before asking Matrix to log it out.
    if (removingActive && !m_pushToken.isEmpty()) {
        char *pushError = nullptr;
        const int pushResult = astro_matrix_unregister_push_token(
            client, m_pushToken.constData(), &pushError
        );
        if (pushError) astro_string_free(pushError);
        if (pushResult != 0)
            qWarning() << "ASTRO: call relay registration could not be revoked during account removal";
    }

    char *logoutError = nullptr;
    const int logoutResult = astro_matrix_logout(client, &logoutError);
    if (logoutResult != 0) {
        const QString message = logoutError ? rustErrorToQString(logoutError)
            : tr("Matrix logout failed; the account and its local data have been retained");
        if (logoutError) astro_string_free(logoutError);
        if (removingActive && m_timelinePollTimer) m_timelinePollTimer->start();
        emit matrixActiveAccountChanged(accountId, message);
        return;
    }
    if (logoutError) astro_string_free(logoutError);

    // Only remove the registry entry after the homeserver accepted logout.
    char *removeError = nullptr;
    const int removeResult = astro_account_handler_remove(
        m_accountHandler, id.constData(), &removeError
    );
    if (removeResult < 0) {
        const QString message = removeError ? rustErrorToQString(removeError)
            : tr("The account was signed out, but Astro could not remove its local registry entry");
        if (removeError) astro_string_free(removeError);
        if (removingActive) {
            m_matrixClient = nullptr;
            m_matrixSessionActive = false;
        }
        emit matrixActiveAccountChanged(accountId, message);
        return;
    }
    if (removeError) astro_string_free(removeError);

    const QString accountPath = QDir(m_accountsRoot).filePath(accountId);
    if (QDir(accountPath).exists() && !QDir(accountPath).removeRecursively())
        qWarning() << "ASTRO_ACCOUNTS: signed out account, but could not delete local data at" << accountPath;

    if (removingActive) {
        m_matrixClient = nullptr; // the removed manager owned the borrowed pointer
        m_matrixSessionActive = false;

        // The legacy Astro room snapshot is currently shared at the app-data
        // root. Clear it before loading another account so rooms from the
        // removed account cannot flash in the newly selected account.
        if (!m_storagePath.isEmpty()) {
            const QByteArray cachePath = m_storagePath.toUtf8();
            char *cacheError = nullptr;
            if (astro_room_cache_delete(cachePath.constData(), &cacheError) < 0)
                qWarning() << "ASTRO_STARTUP_CACHE: could not clear room snapshot after account removal:"
                           << (cacheError ? rustErrorToQString(cacheError) : QStringLiteral("unknown error"));
            if (cacheError) astro_string_free(cacheError);
        }

        char *listJson = nullptr;
        char *listError = nullptr;
        AstroMatrixClient *fallback = nullptr;
        if (astro_account_handler_list(m_accountHandler, &listJson, &listError) == 0 && listJson) {
            const QJsonObject object = QJsonDocument::fromJson(QByteArray(listJson)).object();
            const QStringList loaded = object.value(QStringLiteral("loaded_account_ids")).toVariant().toStringList();
            astro_string_free(listJson);
            if (!loaded.isEmpty()) {
                const QString next = loaded.first();
                const QByteArray nextBytes = next.toUtf8();
                char *selectError = nullptr;
                if (astro_account_handler_set_active(m_accountHandler, nextBytes.constData(), &selectError) == 0)
                    fallback = astro_account_handler_get_active_client(m_accountHandler, &selectError);
                if (selectError) astro_string_free(selectError);
                if (fallback) m_activeAccountId = next;
            }
        }
        if (listError) astro_string_free(listError);
        m_matrixClient = fallback;
        m_matrixSessionActive = fallback != nullptr;
        if (fallback) {
            m_storagePath = QDir(m_accountsRoot).filePath(m_activeAccountId);
            if (m_timelinePollTimer) m_timelinePollTimer->start();
            fetchMatrixRooms();
        } else {
            m_activeAccountId.clear();
            emit matrixRoomsUpdated(QStringLiteral("[]"), true);
        }
    }

    emit matrixActiveAccountChanged(m_activeAccountId, QString());
    listMatrixAccounts();
}

// Matrix account login and logout.


void StorageWorker::loginMatrix(
    const QString &homeserver,
    const QString &username,
    const QString &password,
    bool onlySendToVerifiedUsers
)
{
    if (m_storagePassphrase.isEmpty()) {
        emit storageFailed(
            tr("Encrypted storage is not unlocked")
        );
        return;
    }

    if (!m_accountHandler) {
        emit storageFailed(tr("Encrypted storage account registry is not open"));
        return;
    }
    if (m_matrixClient) {
        emit storageFailed(tr("A Matrix session is already active"));
        return;
    }

    const QByteArray homeserverBytes = homeserver.toUtf8();
    const QByteArray usernameBytes = username.toUtf8();

    QByteArray passwordBytes = password.toUtf8();

    if (homeserverBytes.isEmpty() ||
        usernameBytes.isEmpty() ||
        passwordBytes.isEmpty()) {

        passwordBytes.fill('\0');

        emit storageFailed(
            QStringLiteral(
                "Enter your homeserver, username and password"
            )
        );
        return;
    }

    // Authenticate and register the first account through the registry.
    char *error = nullptr;
    const QByteArray accountsRootBytes = m_accountsRoot.toUtf8();
    const int loginResult = astro_account_handler_login(
        m_accountHandler,
        accountsRootBytes.constData(),
        "primary",
        m_storagePassphrase.constData(),
        homeserverBytes.constData(),
        usernameBytes.constData(),
        passwordBytes.constData(),
        onlySendToVerifiedUsers ? 1 : 0,
        &error
    );

    // The password is no longer needed after the FFI call.
    passwordBytes.fill('\0');

    if (loginResult != 0) {
        QString message =
            tr("Matrix login failed");

        if (error) {
            message = rustErrorToQString(error);
        }

        if (error) {
            astro_string_free(error);
        }

        emit storageFailed(message);
        return;
    }

    if (error) {
        astro_string_free(error);
    }

    char *selectError = nullptr;
    if (astro_account_handler_set_active(m_accountHandler, "primary", &selectError) != 0) {
        const QString message = selectError ? rustErrorToQString(selectError) : tr("Could not select Matrix account");
        if (selectError) astro_string_free(selectError);
        emit storageFailed(message);
        return;
    }
    if (selectError) astro_string_free(selectError);
    m_matrixClient = astro_account_handler_get_active_client(m_accountHandler, &selectError);
    if (!m_matrixClient) {
        const QString message = selectError ? rustErrorToQString(selectError) : tr("Could not access Matrix account");
        if (selectError) astro_string_free(selectError);
        emit storageFailed(message);
        return;
    }
    if (selectError) astro_string_free(selectError);
    m_matrixSessionActive = true;

    registerPushTokenIfReady();

    if (m_timelinePollTimer) {
        m_timelinePollTimer->start();
    }

    emit matrixLoginSucceeded();
}


void StorageWorker::logoutMatrix()
{
    if (!m_typingRoomId.isEmpty()) { setRoomTyping(m_typingRoomId, false); watchRoomTyping(QString()); }
    if (!m_matrixClient) {
        emit storageFailed(
            tr("No Matrix session is active")
        );
        return;
    }

    // Revoke this device's push relay registration while the authenticated
    // Matrix client is still available. Server-side expiry remains a fallback.
    if (!m_pushToken.isEmpty()) {
        char *pushError = nullptr;
        const int pushResult = astro_matrix_unregister_push_token(
            m_matrixClient,
            m_pushToken.constData(),
            &pushError
        );
        if (pushError) {
            astro_string_free(pushError);
        }
        if (pushResult != 0) {
            qWarning() << "ASTRO: call relay registration could not be revoked during logout";
        }
    }

    char *error = nullptr;

    const int result = astro_matrix_logout(
        m_matrixClient,
        &error
    );

    if (result != 0) {
        QString message =
            tr("Matrix logout failed");

        if (error) {
            message = rustErrorToQString(error);
        }

        if (error) {
            astro_string_free(error);
        }

        emit storageFailed(message);
        return;
    }

    if (error) {
        astro_string_free(error);
    }

    m_pendingContactEmailSecret.fill('\0');
    m_pendingContactEmailSecret.clear();
    m_pendingContactEmailSid.clear();
    m_pendingContactEmailAddress.clear();

    // Stop screen capture before releasing the LiveKit client.
    stopRtcScreenShareCapture();

    // Stop polling before releasing the logged-out client.
    if (m_timelinePollTimer) {
        m_timelinePollTimer->stop();
    }

    // The registry owns the client. Remove it only after server logout succeeds.
    char *removeError = nullptr;
    const QByteArray accountIdBytes = m_activeAccountId.toUtf8();
    const int removeResult = astro_account_handler_remove(
        m_accountHandler, accountIdBytes.constData(), &removeError
    );
    if (removeResult < 0) {
        const QString message = removeError ? rustErrorToQString(removeError)
                                            : tr("Could not remove the logged-out account");
        if (removeError) astro_string_free(removeError);
        emit storageFailed(message);
        return;
    }
    if (removeError) astro_string_free(removeError);
    m_matrixClient = nullptr;
    m_matrixSessionActive = false;

    // Do not show a previous account's room list after logout.
    if (!m_storagePath.isEmpty()) {
        const QByteArray pathBytes = m_storagePath.toUtf8();
        char *cacheError = nullptr;
        if (astro_room_cache_delete(pathBytes.constData(), &cacheError) < 0) {
            qWarning() << "ASTRO_STARTUP_CACHE: could not remove room snapshot:"
                       << (cacheError ? rustErrorToQString(cacheError) : QStringLiteral("unknown error"));
        }
        if (cacheError)
            astro_string_free(cacheError);
    }

    emit matrixLogoutSucceeded();
}

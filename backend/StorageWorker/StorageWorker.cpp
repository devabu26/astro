
#include "StorageWorker.h"
#include "RustError.h"
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
#include "PulseAudioScreenShareCapture.h"
#endif

#include <QDir>
#include <QFileInfo>
#include <QStandardPaths>
#include <QThread>
#include <QDebug>
#include <QStringList>
#include <QSettings>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QFile>
#include <algorithm>

namespace {

bool copyDirectoryTree(const QString &sourcePath, const QString &destinationPath)
{
    QDir source(sourcePath);
    if (!source.exists())
        return true;
    if (!QDir().mkpath(destinationPath))
        return false;

    const QFileInfoList entries = source.entryInfoList(
        QDir::NoDotAndDotDot | QDir::AllEntries | QDir::Hidden | QDir::System
    );
    for (const QFileInfo &entry : entries) {
        if (entry.isSymLink())
            return false;
        const QString destination = QDir(destinationPath).filePath(entry.fileName());
        if (entry.isDir()) {
            if (!copyDirectoryTree(entry.absoluteFilePath(), destination))
                return false;
        } else if (entry.isFile()) {
            if (QFileInfo::exists(destination) || !QFile::copy(entry.absoluteFilePath(), destination))
                return false;
        }
    }
    return true;
}

// Copy the legacy single-account session into a staging directory. The old
// files are deliberately retained until the new account has restored.
bool migrateLegacyMatrixSession(const QString &dataPath, const QString &accountsRoot, QString *error, bool *migrated)
{
    if (migrated) *migrated = false;
    const QString legacySession = QDir(dataPath).filePath(QStringLiteral("astro-session.bin"));
    if (!QFileInfo::exists(legacySession))
        return true;

    const QString primaryPath = QDir(accountsRoot).filePath(QStringLiteral("primary"));
    if (QFileInfo::exists(primaryPath) &&
        QFileInfo::exists(QDir(primaryPath).filePath(QStringLiteral("astro-session.bin"))))
        return true;

    // The per-account room-cache migration may have created primaryPath
    // before the legacy Matrix session is copied. Preserve that cache while
    // merging the staged session/store files into the existing directory.

    const QString stagingPath = QDir(accountsRoot).filePath(QStringLiteral(".primary-migration"));
    if (QFileInfo::exists(stagingPath)) {
        *error = QStringLiteral("An earlier account migration staging directory exists; refusing to overwrite it");
        return false;
    }
    if (!QDir().mkpath(stagingPath) ||
        !QFile::copy(legacySession, QDir(stagingPath).filePath(QStringLiteral("astro-session.bin"))) ||
        !copyDirectoryTree(QDir(dataPath).filePath(QStringLiteral("matrix-stores")),
                           QDir(stagingPath).filePath(QStringLiteral("matrix-stores")))) {
        QDir(stagingPath).removeRecursively();
        *error = QStringLiteral("Could not safely copy the existing Matrix session into the primary account");
        return false;
    }

    // Version-2 sessions used SQLite files directly in the old application
    // data directory. Preserve those root-level files as well; exclude Astro's
    // room snapshot because it remains shared at the application data root.
    const QFileInfoList legacyEntries = QDir(dataPath).entryInfoList(
        QDir::Files | QDir::Hidden | QDir::System
    );
    for (const QFileInfo &entry : legacyEntries) {
        if (entry.fileName() == QStringLiteral("astro-session.bin") ||
            entry.fileName() == QStringLiteral("astro-room-cache.bin"))
            continue;
        const QString destination = QDir(stagingPath).filePath(entry.fileName());
        if (entry.isSymLink() || !QFile::copy(entry.absoluteFilePath(), destination)) {
            QDir(stagingPath).removeRecursively();
            *error = QStringLiteral("Could not copy the legacy Matrix store files into the primary account");
            return false;
        }
    }

    if (QFileInfo::exists(primaryPath)) {
        if (!copyDirectoryTree(stagingPath, primaryPath)) {
            QDir(stagingPath).removeRecursively();
            *error = QStringLiteral("Could not merge the legacy Matrix session into the primary account directory");
            return false;
        }
        QDir(stagingPath).removeRecursively();
    } else if (!QDir().rename(stagingPath, primaryPath)) {
        *error = QStringLiteral("Could not finalise the primary account session migration");
        return false;
    }
    if (migrated) *migrated = true;
    qInfo() << "ASTRO_ACCOUNTS: copied legacy Matrix session to primary account; original data retained";
    return true;
}

} // namespace

// =============================================================
// Construction and destruction
// =============================================================

StorageWorker::StorageWorker(QObject *parent)
    : QObject(parent)
{
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    m_rtcScreenShareConversionPool.setMaxThreadCount(1);
    m_rtcScreenShareConversionPool.setExpiryTimeout(1000);
#endif
    // Timeline updates are polled on the worker thread, keeping
    // Matrix SDK operations away from the QML-facing thread.
    m_timelinePollTimer = new QTimer(this);
    m_timelinePollTimer->setInterval(100);

    connect(
        m_timelinePollTimer,
        &QTimer::timeout,
        this,
        &StorageWorker::pollRoomTimelineUpdates
    );

    // Poll the retained ephemeral receiver on this worker thread.
    m_typingPollTimer = new QTimer(this);
    m_typingPollTimer->setInterval(500);
    connect(m_typingPollTimer, &QTimer::timeout, this, &StorageWorker::pollRoomTyping);

    // Remote video is polled independently so timeline polling does not
    // cap incoming video refresh to its slower interval.
    m_rtcVideoPollTimer = new QTimer(this);
    m_rtcVideoPollTimer->setInterval(33);
    connect(
        m_rtcVideoPollTimer,
        &QTimer::timeout,
        this,
        &StorageWorker::pollRtcRemoteVideoFrames
    );

    // Drain decoded remote audio at the WebRTC 10 ms frame cadence.
    m_rtcAudioPollTimer = new QTimer(this);
    m_rtcAudioPollTimer->setInterval(10);
    connect(
        m_rtcAudioPollTimer,
        &QTimer::timeout,
        this,
        &StorageWorker::pollRtcRemoteAudioFrames
    );

    // Diagnose native background camera stalls without changing capture cadence.
    m_rtcBackgroundCameraWatchdogTimer = new QTimer(this);
    m_rtcBackgroundCameraWatchdogTimer->setInterval(5000);
    connect(
        m_rtcBackgroundCameraWatchdogTimer,
        &QTimer::timeout,
        this,
        [this]() {
            const int frameCount = m_rtcNativeGlFrameCount.loadAcquire();
            const int newFrames = frameCount - m_rtcNativeGlWatchdogPreviousCount;
            ++m_rtcNativeGlWatchdogTicks;
            m_rtcNativeGlWatchdogPreviousCount = frameCount;

            qInfo() << "ASTRO_BACKGROUND_CAMERA: native capture watchdog"
                    << "tick:" << m_rtcNativeGlWatchdogTicks
                    << "newGlFrames:" << newFrames
                    << "totalGlFrames:" << frameCount
                    << "camera:" << m_rtcCamera
                    << "status:" << (m_rtcCamera
                        ? static_cast<int>(m_rtcCamera->status()) : -1)
                    << "state:" << (m_rtcCamera
                        ? static_cast<int>(m_rtcCamera->state()) : -1)
                    << "error:" << (m_rtcCamera
                        ? static_cast<int>(m_rtcCamera->error()) : -1)
                    << "errorString:" << (m_rtcCamera
                        ? m_rtcCamera->errorString() : QString())
                    << "workerThread:" << QThread::currentThreadId();

            if (newFrames == 0) {
                qWarning() << "ASTRO_BACKGROUND_CAMERA: watchdog detected no new native GL frames"
                           << "intervalMs:"
                           << m_rtcBackgroundCameraWatchdogTimer->interval()
                           << "cameraActive:" << (m_rtcCamera &&
                               m_rtcCamera->status() == QCamera::ActiveStatus);
            }
        }
    );

    // Poll asynchronous LiveKit screen-share unpublishing without blocking
    // the worker's event loop on network signalling.
    m_rtcScreenShareStopPollTimer = new QTimer(this);
    m_rtcScreenShareStopPollTimer->setInterval(50);
    connect(
        m_rtcScreenShareStopPollTimer,
        &QTimer::timeout,
        this,
        &StorageWorker::pollRtcScreenShareStop
    );

    // Poll Matrix SDK restoration without blocking this worker's event loop.
    m_matrixRestorePollTimer = new QTimer(this);
    m_matrixRestorePollTimer->setInterval(100);
    connect(
        m_matrixRestorePollTimer,
        &QTimer::timeout,
        this,
        &StorageWorker::pollMatrixSessionRestore
    );
}

StorageWorker::~StorageWorker()
{
    if (m_matrixRestorePollTimer)
        m_matrixRestorePollTimer->stop();
    if (m_rtcScreenShareStopPollTimer)
        m_rtcScreenShareStopPollTimer->stop();
    stopRtcScreenShareCapture(QString(), true);
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    // Join any CPU-only conversion before destroying this receiver or closing
    // the Matrix client used by the serialized submission callback.
    m_rtcScreenShareConversionPool.clear();
    m_rtcScreenShareConversionPool.waitForDone();
    m_rtcScreenShareConversionPending.storeRelease(0);
#endif
    if (m_rtcMicrophoneInput) {
        m_rtcMicrophoneInput->stop();
        m_rtcMicrophoneInput->deleteLater();
        m_rtcMicrophoneInput = nullptr;
    }
    m_rtcMicrophoneDevice = nullptr;
    m_rtcMicrophoneBuffer.clear();
    m_rtcMicrophoneRoomId.clear();
    if (m_timelinePollTimer) {
        m_timelinePollTimer->stop();
    }
    if (m_rtcVideoPollTimer) {
        m_rtcVideoPollTimer->stop();
    }
    if (m_rtcAudioPollTimer) {
        m_rtcAudioPollTimer->stop();
    }
    if (m_rtcRemoteAudioOutput) {
        m_rtcRemoteAudioOutput->stop();
        m_rtcRemoteAudioOutput = nullptr;
        m_rtcRemoteAudioDevice = nullptr;
    }

    // Clear retained credentials before releasing the worker.
    m_storagePassphrase.fill('\0');
    m_pushToken.fill('\0');

    m_matrixClient = nullptr; // borrowed from m_accountHandler
    if (m_accountHandler) {
        astro_account_handler_close(m_accountHandler);
        m_accountHandler = nullptr;
    }
}

// =============================================================
// Encrypted storage operations
// =============================================================

void StorageWorker::openStorage(const QString &passphrase, bool onlySendToVerifiedUsers)
{
    if (m_accountHandler || m_matrixClient || m_matrixRestoreInProgress || !m_storagePassphrase.isEmpty()) {
        emit storageFailed(tr("Encrypted storage is already open"));
        return;
    }

    const QString dataPath =
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    if (dataPath.isEmpty()) {
        emit storageFailed(tr("Could not determine the application data directory"));
        return;
    }

    QDir directory;
    if (!directory.mkpath(dataPath)) {
        emit storageFailed(tr("Could not create the application data directory"));
        return;
    }

    QByteArray passphraseBytes = passphrase.toUtf8();
    if (passphraseBytes.isEmpty()) {
        emit storageFailed(tr("The storage passphrase must not be empty"));
        return;
    }

    // Choose the startup account using the preference stored by the
    // Account settings page. "last" follows the registry's active account;
    // "primary" follows the user's designated PRIMARY account.
    m_accountsRoot = QDir(dataPath).filePath(QStringLiteral("accounts"));
    QSettings accountPreferences;
    accountPreferences.beginGroup(QStringLiteral("AstroMatrixAccounts"));
    const QString startupMode = accountPreferences.value(
        QStringLiteral("startupAccountMode"), QStringLiteral("last")
    ).toString();
    const QString preferredPrimaryId = accountPreferences.value(
        QStringLiteral("primaryAccountId")
    ).toString();
    accountPreferences.endGroup();

    QString startupAccountId = QStringLiteral("primary");
    const QString accountIndexPath = QDir(m_accountsRoot).filePath(QStringLiteral("account-index.json"));
    QFile accountIndexFile(accountIndexPath);
    if (accountIndexFile.open(QIODevice::ReadOnly)) {
        const QJsonObject index = QJsonDocument::fromJson(accountIndexFile.readAll()).object();
        const QString lastActiveId = index.value(QStringLiteral("active_account_id")).toString();
        const QJsonArray ids = index.value(QStringLiteral("account_ids")).toArray();
        auto isValidRegisteredId = [&ids](const QString &candidate) {
            const bool valid = !candidate.isEmpty()
                && candidate.size() <= 128
                && std::all_of(candidate.cbegin(), candidate.cend(), [](QChar ch) {
                    return (ch.isLetterOrNumber() && ch.unicode() < 128)
                        || ch == QLatin1Char('-') || ch == QLatin1Char('_');
                });
            return valid && ids.contains(candidate);
        };

        if (startupMode == QStringLiteral("primary")
            && isValidRegisteredId(preferredPrimaryId)) {
            startupAccountId = preferredPrimaryId;
        } else if (isValidRegisteredId(lastActiveId)) {
            startupAccountId = lastActiveId;
        } else if (isValidRegisteredId(preferredPrimaryId)) {
            // If the last-used account was removed, prefer the configured
            // primary account rather than an arbitrary account.
            startupAccountId = preferredPrimaryId;
        } else if (ids.contains(QStringLiteral("primary"))) {
            startupAccountId = QStringLiteral("primary");
        } else if (!ids.isEmpty()) {
            startupAccountId = ids.first().toString();
        }
    }
    const QString startupAccountPath = QDir(m_accountsRoot).filePath(startupAccountId);
    const QByteArray startupCachePathBytes = startupAccountPath.toUtf8();
    const QByteArray startupAccountIdBytes = startupAccountId.toUtf8();
    const QByteArray legacyCachePathBytes = dataPath.toUtf8();
    char *cachedJson = nullptr;
    char *error = nullptr;
    int cacheResult = astro_room_cache_load(
        startupCachePathBytes.constData(),
        passphraseBytes.constData(),
        &cachedJson,
        &error
    );
    const bool loadedLegacyCache = cacheResult == 0
        && startupAccountId == QStringLiteral("primary");
    if (loadedLegacyCache) {
        cacheResult = astro_room_cache_load(
            legacyCachePathBytes.constData(),
            passphraseBytes.constData(),
            &cachedJson,
            &error
        );
    }
    if (cacheResult < 0) {
        qWarning() << "ASTRO_STARTUP_CACHE: could not load room snapshot:"
                   << (error ? rustErrorToQString(error) : QStringLiteral("unknown error"));
        // Do not delete the cache here. A failed decrypt can mean that the
        // user entered the wrong storage passphrase. Wait until the saved
        // Matrix session has independently validated the passphrase before
        // treating this as a damaged, disposable display cache.
    }
    if (error) {
        astro_string_free(error);
        error = nullptr;
    }

    m_storagePassphrase = passphraseBytes;
    m_storagePath = startupAccountPath;
    m_activeAccountId = startupAccountId;
    m_onlySendToVerifiedUsers = onlySendToVerifiedUsers;
    passphraseBytes.fill('\0');

    // A successfully decrypted room snapshot independently verifies the
    // storage passphrase. In that case the UI can open immediately while the
    // Matrix SDK restores its session in the background.
    m_storagePassphraseVerified = (cacheResult == 1);
    m_storageOpenedNotified = false;

    if (cacheResult == 1 && cachedJson) {
        const QString snapshot = QString::fromUtf8(cachedJson);
        astro_string_free(cachedJson);
        qInfo() << "ASTRO_STARTUP_CACHE: loaded encrypted room snapshot for account" << startupAccountId;
        if (loadedLegacyCache) {
            const QByteArray snapshotBytes = snapshot.toUtf8();
            char *migrationError = nullptr;
            const int saved = astro_room_cache_save(
                startupCachePathBytes.constData(),
                m_storagePassphrase.constData(),
                snapshotBytes.constData(),
                &migrationError
            );
            if (saved == 1) {
                char *deleteError = nullptr;
                astro_room_cache_delete(legacyCachePathBytes.constData(), &deleteError);
                if (deleteError) astro_string_free(deleteError);
                qInfo() << "ASTRO_STARTUP_CACHE: migrated legacy room snapshot into primary account";
            } else {
                qWarning() << "ASTRO_STARTUP_CACHE: could not migrate legacy room snapshot:"
                           << (migrationError ? rustErrorToQString(migrationError) : QStringLiteral("unknown error"));
            }
            if (migrationError) astro_string_free(migrationError);
        }
        emit roomCacheLoaded(snapshot);
        emit storageOpened();
        m_storageOpenedNotified = true;
    } else if (cachedJson) {
        astro_string_free(cachedJson);
    } else {
        qInfo() << "ASTRO_STARTUP_CACHE: no saved room snapshot is available";
    }

    // Open the account registry under the same per-account root as room caches.
    if (!QDir().mkpath(m_accountsRoot)) {
        m_storagePassphrase.fill('\0');
        m_storagePassphrase.clear();
        m_storagePath.clear();
        emit storageFailed(tr("Could not create the Matrix accounts directory"));
        return;
    }
    const QByteArray accountsRootBytes = m_accountsRoot.toUtf8();
    error = nullptr;
    m_accountHandler = astro_account_handler_open(accountsRootBytes.constData(), &error);
    if (!m_accountHandler) {
        const QString message = error ? rustErrorToQString(error)
                                      : tr("Could not open the Matrix account registry");
        if (error) astro_string_free(error);
        m_storagePassphrase.fill('\0');
        m_storagePassphrase.clear();
        m_storagePath.clear();
        m_accountsRoot.clear();
        emit storageFailed(message);
        return;
    }
    if (error) astro_string_free(error);

    // Restore the account selected in the persistent registry. Legacy
    // single-account installations continue to fall back to "primary".
    m_matrixRestoreInProgress = true;
    emit sessionRestoreStarted();
    error = nullptr;
    int result = astro_account_handler_restore(
        m_accountHandler,
        accountsRootBytes.constData(),
        startupAccountIdBytes.constData(),
        m_storagePassphrase.constData(),
        onlySendToVerifiedUsers ? 1 : 0,
        &error
    );
    if (result == 0 && startupAccountId == QStringLiteral("primary")) {
        if (error) { astro_string_free(error); error = nullptr; }
        QString migrationError;
        if (!migrateLegacyMatrixSession(dataPath, m_accountsRoot, &migrationError,
                                        &m_legacySessionMigrationPending)) {
            m_matrixRestoreInProgress = false;
            if (cacheResult < 0) {
                m_storagePassphrase.fill('\0');
                m_storagePassphrase.clear();
                m_storagePath.clear();
                if (m_accountHandler) {
                    astro_account_handler_close(m_accountHandler);
                    m_accountHandler = nullptr;
                }
                m_accountsRoot.clear();
            }
            emit storageFailed(migrationError);
            return;
        }
        result = astro_account_handler_restore(
            m_accountHandler,
            accountsRootBytes.constData(),
            startupAccountIdBytes.constData(),
            m_storagePassphrase.constData(),
            onlySendToVerifiedUsers ? 1 : 0,
            &error
        );
    }

    if (result < 0) {
        QString message = error
            ? rustErrorToQString(error)
            : tr("Could not initialise Matrix session restoration");
        if (error)
            astro_string_free(error);
        m_matrixRestoreInProgress = false;
        if (m_storagePassphraseVerified) {
            // The display cache has already authenticated this passphrase.
            // A broken/missing Matrix session should fall back to sign-in,
            // not send the user back through storage unlock.
            if (!m_storageOpenedNotified) {
                emit storageOpened();
                m_storageOpenedNotified = true;
            }
            emit sessionRestored(false);
            emit storageFailed(message);
        } else {
            m_storagePassphrase.fill('\0');
            m_storagePassphrase.clear();
            m_storagePath.clear();
            if (m_accountHandler) {
                astro_account_handler_close(m_accountHandler);
                m_accountHandler = nullptr;
            }
            m_accountsRoot.clear();
            emit storageFailed(message);
        }
        return;
    }

    if (error)
        astro_string_free(error);

    if (result == 0) {
        m_matrixRestoreInProgress = false;
        m_matrixSessionActive = false;

        // With no saved Matrix session, the encrypted room snapshot is the
        // only existing passphrase verifier. If it failed to decrypt, do not
        // mistake a bad passphrase for a fresh, signed-out installation.
        if (cacheResult < 0) {
            m_storagePassphrase.fill('\0');
            m_storagePassphrase.clear();
            m_storagePath.clear();
            if (m_accountHandler) {
                astro_account_handler_close(m_accountHandler);
                m_accountHandler = nullptr;
            }
            m_accountsRoot.clear();
            emit storageFailed(
                QStringLiteral("Could not unlock encrypted Astro storage. "
                               "The storage passphrase may be incorrect.")
            );
            return;
        }

        if (!m_storageOpenedNotified) {
            emit storageOpened();
            m_storageOpenedNotified = true;
        }
        emit sessionRestored(false);
        return;
    }

    m_matrixClient = nullptr; // borrowed pointer is acquired after restore completes
    m_matrixSessionActive = false;
    if (m_matrixRestorePollTimer)
        m_matrixRestorePollTimer->start();
}


void StorageWorker::pollMatrixSessionRestore()
{
    if (!m_matrixRestoreInProgress || !m_accountHandler)
        return;

    const bool removingAccount = !m_pendingAccountRemovalId.isEmpty();
    const QString restoreAccountId = removingAccount ? m_pendingAccountRemovalId : m_activeAccountId;
    const QByteArray accountIdBytes = restoreAccountId.toUtf8();
    char *error = nullptr;
    const int result = astro_account_handler_restore_poll(m_accountHandler, accountIdBytes.constData(), &error);
    if (result == 0) {
        if (error)
            astro_string_free(error);
        return;
    }

    if (m_matrixRestorePollTimer)
        m_matrixRestorePollTimer->stop();
    m_matrixRestoreInProgress = false;

    if (result < 0) {
        QString message = error
            ? rustErrorToQString(error)
            : tr("Could not restore Matrix session");
        if (error)
            astro_string_free(error);

        if (removingAccount) {
            m_pendingAccountRemovalId.clear();
            emit matrixActiveAccountChanged(restoreAccountId,
                tr("Could not restore the saved account to sign out: ") + message);
            return;
        }
        char *removeError = nullptr;
        astro_account_handler_remove(m_accountHandler, accountIdBytes.constData(), &removeError);
        if (removeError) astro_string_free(removeError);
        m_matrixClient = nullptr;
        m_matrixSessionActive = false;
        if (m_storagePassphraseVerified) {
            // Cached data proves the storage key is correct. Keep storage
            // unlocked and let the user sign in again if SDK restore failed.
            emit sessionRestored(false);
            emit storageFailed(tr("Could not restore Matrix session: ") + message);
        } else {
            m_storagePassphrase.fill('\0');
            m_storagePassphrase.clear();
            m_storagePath.clear();
            if (m_accountHandler) {
                astro_account_handler_close(m_accountHandler);
                m_accountHandler = nullptr;
            }
            m_accountsRoot.clear();
            emit storageFailed(tr("Could not restore Matrix session: ") + message);
        }
        return;
    }

    if (error)
        astro_string_free(error);

    if (removingAccount) {
        m_pendingAccountRemovalId.clear();
        completeMatrixAccountRemoval(restoreAccountId);
        return;
    }

    char *selectError = nullptr;
    if (astro_account_handler_set_active(m_accountHandler, accountIdBytes.constData(), &selectError) != 0) {
        const QString message = selectError ? rustErrorToQString(selectError)
                                            : tr("Could not select the restored Matrix account");
        if (selectError) astro_string_free(selectError);
        emit storageFailed(message);
        emit sessionRestored(false);
        return;
    }
    if (selectError) astro_string_free(selectError);
    m_matrixClient = astro_account_handler_get_active_client(m_accountHandler, &selectError);
    if (!m_matrixClient) {
        const QString message = selectError ? rustErrorToQString(selectError)
                                            : tr("Could not access the restored Matrix account");
        if (selectError) astro_string_free(selectError);
        emit storageFailed(message);
        emit sessionRestored(false);
        return;
    }
    if (selectError) astro_string_free(selectError);
    m_matrixSessionActive = true;
    m_storagePath = QDir(m_accountsRoot).filePath(m_activeAccountId);

    // Only retire the legacy session file after the copied account has
    // completed asynchronous restoration successfully. Keep legacy store
    // files as a recovery backup; the new account has its own copy.
    if (m_legacySessionMigrationPending && !m_storagePath.isEmpty()) {
        const QString legacySession = QDir(m_storagePath).filePath(QStringLiteral("astro-session.bin"));
        if (!QFile::remove(legacySession)) {
            qWarning() << "ASTRO_ACCOUNTS: restored primary account but could not remove legacy session file";
        }
        m_legacySessionMigrationPending = false;
    }

    // If no encrypted room snapshot existed, successful SDK restoration is
    // the first proof that the storage passphrase was correct.
    if (!m_storageOpenedNotified) {
        emit storageOpened();
        m_storageOpenedNotified = true;
        m_storagePassphraseVerified = true;
    }
    registerPushTokenIfReady();

    if (m_timelinePollTimer)
        m_timelinePollTimer->start();

    qInfo() << "ASTRO_STARTUP_CACHE: Matrix session restore completed";
    emit sessionRestored(true);
    emit matrixActiveAccountChanged(m_activeAccountId, QString());
    listMatrixAccounts();
}

void StorageWorker::closeStorage()
{
    if (!m_typingRoomId.isEmpty()) { setRoomTyping(m_typingRoomId, false); watchRoomTyping(QString()); }
    if (m_typingPollTimer) m_typingPollTimer->stop();
    if (m_matrixRestorePollTimer)
        m_matrixRestorePollTimer->stop();
    m_matrixRestoreInProgress = false;

    stopRtcScreenShareCapture(QString(), true);
    if (m_rtcMicrophoneInput) {
        m_rtcMicrophoneInput->stop();
        m_rtcMicrophoneInput->deleteLater();
        m_rtcMicrophoneInput = nullptr;
    }
    m_rtcMicrophoneDevice = nullptr;
    m_rtcMicrophoneBuffer.clear();
    m_rtcMicrophoneRoomId.clear();
    stopRtcCamera();
    if (m_timelinePollTimer) {
        m_timelinePollTimer->stop();
    }
    if (m_rtcVideoPollTimer) {
        m_rtcVideoPollTimer->stop();
    }
    if (m_rtcAudioPollTimer) {
        m_rtcAudioPollTimer->stop();
    }
    if (m_rtcRemoteAudioOutput) {
        m_rtcRemoteAudioOutput->stop();
        m_rtcRemoteAudioOutput->deleteLater();
        m_rtcRemoteAudioOutput = nullptr;
        m_rtcRemoteAudioDevice = nullptr;
    }
    m_rtcRemoteAudioPending.clear();
    m_loggedFirstRemoteRtcAudioFrame = false;

    // Clear the retained passphrase before closing the session.
    m_storagePassphrase.fill('\0');
    m_storagePassphrase.clear();
    m_storagePath.clear();
    m_storagePassphraseVerified = false;
    m_storageOpenedNotified = false;
    m_matrixSessionActive = false;
    m_pendingContactEmailSecret.fill('\0');
    m_pendingContactEmailSecret.clear();
    m_pendingContactEmailSid.clear();
    m_pendingContactEmailAddress.clear();

    m_matrixClient = nullptr; // account handler owns all loaded clients
    if (m_accountHandler) {
        astro_account_handler_close(m_accountHandler);
        m_accountHandler = nullptr;
    }
    m_accountsRoot.clear();
    m_activeAccountId = QStringLiteral("primary");

    emit storageClosed();
}

// =============================================================
// Delete all local application data
// =============================================================

void StorageWorker::deleteAllData(const QString &path)
{
    const bool storageWasUnlocked = !m_storagePassphrase.isEmpty();

    // Resolve every Astro-owned persistent location. AppDataLocation contains
    // encrypted storage and Matrix SDK stores; AppConfigLocation contains
    // preferences (theme, privacy, network, camera and Qt Settings); and
    // CacheLocation contains generated application cache files.
    const QString appDataPath =
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    const QString appConfigPath =
        QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation);
    const QString cachePath =
        QStandardPaths::writableLocation(QStandardPaths::CacheLocation);

    // Qt.labs.settings uses the default QSettings file, which may be a
    // per-application file directly inside GenericConfigLocation rather
    // than a file inside AppConfigLocation.
    QSettings defaultSettings;
    const QString defaultSettingsFilePath = defaultSettings.fileName();

    const QString expectedDataPath =
        appDataPath.isEmpty() ? QString() : QDir(appDataPath).canonicalPath();
    const QString requestedDataPath =
        path.isEmpty() ? QString() : QFileInfo(path).canonicalFilePath();

    if (expectedDataPath.isEmpty() ||
        requestedDataPath.isEmpty() ||
        requestedDataPath != expectedDataPath ||
        expectedDataPath == QDir::rootPath()) {
        emit dataDeletionFinished(
            false,
            storageWasUnlocked,
            false,
            false,
            QString(),
            tr("Refused to delete an invalid application data path")
        );
        return;
    }

    // Only delete existing, app-specific directories below their respective
    // standard XDG roots. This prevents a bad QStandardPaths result or a
    // symlink from turning a local reset into deletion of a shared directory.
    auto resolveSafeAppDirectory = [](
        const QString &candidate,
        QStandardPaths::StandardLocation genericLocation,
        QString *resolved
    ) -> bool {
        if (candidate.isEmpty())
            return false;

        const QFileInfo candidateInfo(candidate);
        if (!candidateInfo.exists()) {
            resolved->clear();
            return true;
        }

        if (!candidateInfo.isDir() || candidateInfo.isSymLink())
            return false;

        const QString canonicalCandidate = candidateInfo.canonicalFilePath();
        const QString genericPath =
            QStandardPaths::writableLocation(genericLocation);
        const QString canonicalGeneric =
            genericPath.isEmpty() ? QString() : QDir(genericPath).canonicalPath();

        if (canonicalCandidate.isEmpty() || canonicalGeneric.isEmpty())
            return false;

        const QString requiredPrefix =
            canonicalGeneric + QDir::separator();

        if (canonicalCandidate == canonicalGeneric ||
            !canonicalCandidate.startsWith(requiredPrefix) ||
            canonicalCandidate == QDir::rootPath() ||
            canonicalCandidate == QDir::homePath()) {
            return false;
        }

        *resolved = canonicalCandidate;
        return true;
    };

    QString safeDataPath;
    QString safeConfigPath;
    QString safeCachePath;

    if (!resolveSafeAppDirectory(
            appDataPath, QStandardPaths::GenericDataLocation, &safeDataPath) ||
        !resolveSafeAppDirectory(
            appConfigPath, QStandardPaths::GenericConfigLocation, &safeConfigPath) ||
        !resolveSafeAppDirectory(
            cachePath, QStandardPaths::GenericCacheLocation, &safeCachePath) ||
        safeDataPath != expectedDataPath) {
        emit dataDeletionFinished(
            false,
            storageWasUnlocked,
            false,
            false,
            QString(),
            tr("Refused to delete an unsafe Astro data, config or cache path")
        );
        return;
    }

    QStringList directoriesToDelete;
    directoriesToDelete.append(safeDataPath);
    if (!safeConfigPath.isEmpty() && !directoriesToDelete.contains(safeConfigPath))
        directoriesToDelete.append(safeConfigPath);
    if (!safeCachePath.isEmpty() && !directoriesToDelete.contains(safeCachePath))
        directoriesToDelete.append(safeCachePath);

    // Refuse overlapping targets; each location must be its own app-specific
    // directory so deleting one cannot unexpectedly remove another location.
    for (int i = 0; i < directoriesToDelete.size(); ++i) {
        for (int j = i + 1; j < directoriesToDelete.size(); ++j) {
            const QString firstPrefix =
                directoriesToDelete.at(i) + QDir::separator();
            const QString secondPrefix =
                directoriesToDelete.at(j) + QDir::separator();
            if (directoriesToDelete.at(i) == directoriesToDelete.at(j) ||
                directoriesToDelete.at(i).startsWith(secondPrefix) ||
                directoriesToDelete.at(j).startsWith(firstPrefix)) {
                emit dataDeletionFinished(
                    false,
                    storageWasUnlocked,
                    false,
                    false,
                    QString(),
                    tr("Astro data, config and cache paths overlap")
                );
                return;
            }
        }
    }

    QString settingsFileToDelete;
    if (!defaultSettingsFilePath.isEmpty()) {
        const QFileInfo settingsInfo(defaultSettingsFilePath);
        if (settingsInfo.exists()) {
            const QString genericConfigPath =
                QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
            const QString canonicalGenericConfig =
                genericConfigPath.isEmpty()
                    ? QString() : QDir(genericConfigPath).canonicalPath();
            const QString canonicalSettingsFile =
                settingsInfo.canonicalFilePath();

            if (!settingsInfo.isFile() || settingsInfo.isSymLink() ||
                canonicalGenericConfig.isEmpty() ||
                canonicalSettingsFile.isEmpty() ||
                !canonicalSettingsFile.startsWith(
                    canonicalGenericConfig + QDir::separator())) {
                emit dataDeletionFinished(
                    false,
                    storageWasUnlocked,
                    false,
                    false,
                    QString(),
                    tr("Refused to delete an unsafe Qt settings file")
                );
                return;
            }

            // If Qt's settings file is already inside AppConfigLocation,
            // removing that directory will remove it as part of the same wipe.
            const QString configPrefix =
                safeConfigPath.isEmpty()
                    ? QString()
                    : safeConfigPath + QDir::separator();
            if (safeConfigPath.isEmpty() ||
                (canonicalSettingsFile != safeConfigPath &&
                 !canonicalSettingsFile.startsWith(configPrefix))) {
                settingsFileToDelete = canonicalSettingsFile;
            }
        }
    }

    const bool logoutAttempted = m_matrixSessionActive;

    bool logoutSucceeded = false;
    QString logoutError;

    // Attempt remote logout before removing the local session.
    if (logoutAttempted) {
        if (!m_matrixClient) {
            logoutError = QStringLiteral(
                "The active Matrix client is unavailable"
            );
        } else {
            char *error = nullptr;

            const int result = astro_matrix_logout(
                m_matrixClient,
                &error
            );

            if (result == 0) {
                logoutSucceeded = true;
            } else {
                logoutError = QStringLiteral(
                    "Matrix logout could not be confirmed"
                );

                if (error)
                    logoutError = rustErrorToQString(error);
            }

            if (error)
                astro_string_free(error);
        }
    }

    // Close Rust-side resources before deleting encrypted databases.
    closeStorage();

    QStringList deletionFailures;
    for (const QString &directoryPath : directoriesToDelete) {
        QDir directory(directoryPath);
        if (!directory.removeRecursively())
            deletionFailures.append(directoryPath);
    }

    if (!settingsFileToDelete.isEmpty() &&
        QFileInfo::exists(settingsFileToDelete) &&
        !QFile::remove(settingsFileToDelete)) {
        deletionFailures.append(settingsFileToDelete);
    }

    const bool deleted = deletionFailures.isEmpty();
    const QString deletionError =
        deleted
            ? QString()
            : tr("Could not completely delete Astro local data: %1")
                  .arg(deletionFailures.join(QStringLiteral(", ")));

    emit dataDeletionFinished(
        deleted,
        storageWasUnlocked,
        logoutAttempted,
        logoutSucceeded,
        logoutError,
        deletionError
    );
}


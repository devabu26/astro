
#include "StorageWorker.h"

#include <QDir>
#include <QFileInfo>
#include <QStandardPaths>
#include <QThread>
#include <QDebug>
#include <QStringList>
#include <QSettings>

// =============================================================
// Construction and destruction
// =============================================================

StorageWorker::StorageWorker(QObject *parent)
    : QObject(parent)
{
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
    stopRtcScreenShareCapture();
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

    if (m_matrixClient) {
        astro_matrix_close(m_matrixClient);
        m_matrixClient = nullptr;
    }
}

// =============================================================
// Encrypted storage operations
// =============================================================

void StorageWorker::createStoragePin(const QString &currentPassphrase, const QString &pin)
{
    if (m_storagePassphrase.isEmpty()) {
        emit storagePinEnvelopeReady(QString(), QStringLiteral("Unlock Astro storage before setting a PIN"));
        return;
    }

    QByteArray supplied = currentPassphrase.toUtf8();
    if (supplied != m_storagePassphrase) {
        supplied.fill('\0');
        emit storagePinEnvelopeReady(QString(), QStringLiteral("The current storage passphrase is incorrect"));
        return;
    }
    supplied.fill('\0');

    QByteArray pinBytes = pin.toUtf8();
    char *envelope = nullptr;
    char *error = nullptr;
    const int result = astro_storage_pin_wrap(
        m_storagePassphrase.constData(), pinBytes.constData(), &envelope, &error
    );
    pinBytes.fill('\0');

    QString message;
    const QString encoded = result > 0 && envelope
        ? QString::fromUtf8(envelope) : QString();
    if (result < 0 || !envelope) {
        message = error ? QString::fromUtf8(error)
                        : QStringLiteral("Could not protect the storage passphrase with this PIN");
    }
    if (envelope)
        astro_string_free(envelope);
    if (error)
        astro_string_free(error);
    emit storagePinEnvelopeReady(encoded, message);
}

void StorageWorker::removeStoragePin(const QString &currentPassphrase)
{
    QByteArray supplied = currentPassphrase.toUtf8();
    const bool matches = !m_storagePassphrase.isEmpty() && supplied == m_storagePassphrase;
    supplied.fill('\0');
    emit storagePinRemoved(matches ? QString() :
        QStringLiteral("The current storage passphrase is incorrect"));
}

void StorageWorker::openStorageWithPin(
    const QString &pin,
    const QString &envelope,
    bool onlySendToVerifiedUsers
)
{
    if (m_matrixClient || m_matrixRestoreInProgress || !m_storagePassphrase.isEmpty()) {
        emit storagePinUnlockFailed(QStringLiteral("Encrypted storage is already open"));
        return;
    }

    QByteArray pinBytes = pin.toUtf8();
    QByteArray envelopeBytes = envelope.toUtf8();
    char *recovered = nullptr;
    char *error = nullptr;
    const int result = astro_storage_pin_unwrap(
        pinBytes.constData(), envelopeBytes.constData(), &recovered, &error
    );
    pinBytes.fill('\0');
    envelopeBytes.fill('\0');

    if (result < 0 || !recovered) {
        const QString message = error ? QString::fromUtf8(error)
            : QStringLiteral("Incorrect PIN or damaged PIN credential");
        if (recovered)
            astro_storage_pin_secret_free(recovered);
        if (error)
            astro_string_free(error);
        emit storagePinUnlockFailed(message);
        return;
    }

    QString passphrase = QString::fromUtf8(recovered);
    astro_string_free(recovered);
    if (error)
        astro_string_free(error);

    openStorage(passphrase, onlySendToVerifiedUsers);
    passphrase.fill(QChar(0));
}

void StorageWorker::openStorage(const QString &passphrase, bool onlySendToVerifiedUsers)
{
    if (m_matrixClient || m_matrixRestoreInProgress || !m_storagePassphrase.isEmpty()) {
        emit storageFailed(QStringLiteral("Encrypted storage is already open"));
        return;
    }

    const QString dataPath =
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    if (dataPath.isEmpty()) {
        emit storageFailed(QStringLiteral("Could not determine the application data directory"));
        return;
    }

    QDir directory;
    if (!directory.mkpath(dataPath)) {
        emit storageFailed(QStringLiteral("Could not create the application data directory"));
        return;
    }

    const QByteArray pathBytes = dataPath.toUtf8();
    QByteArray passphraseBytes = passphrase.toUtf8();
    if (passphraseBytes.isEmpty()) {
        emit storageFailed(QStringLiteral("The storage passphrase must not be empty"));
        return;
    }

    // Do not open and immediately close a second set of encrypted SQLite
    // stores here. MatrixClientManager opens the correct persistent store
    // during session restoration (or login). This preflight used to open four
    // SQLite databases in the application data root even for version-3
    // sessions whose actual store lives under matrix-stores/<store_id>, adding
    // avoidable work before the cached room list could be displayed.

    // Load Astro's encrypted display-only room snapshot before Matrix SDK
    // restoration. The snapshot is independent of the SDK's SQLite store.
    char *cachedJson = nullptr;
    char *error = nullptr;
    const int cacheResult = astro_room_cache_load(
        pathBytes.constData(),
        passphraseBytes.constData(),
        &cachedJson,
        &error
    );
    if (cacheResult < 0) {
        qWarning() << "ASTRO_STARTUP_CACHE: could not load room snapshot:"
                   << (error ? QString::fromUtf8(error) : QStringLiteral("unknown error"));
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
    m_storagePath = dataPath;
    passphraseBytes.fill('\0');

    // A successfully decrypted room snapshot independently verifies the
    // storage passphrase. In that case the UI can open immediately while the
    // Matrix SDK restores its session in the background.
    m_storagePassphraseVerified = (cacheResult == 1);
    m_storageOpenedNotified = false;

    if (cacheResult == 1 && cachedJson) {
        const QString snapshot = QString::fromUtf8(cachedJson);
        astro_string_free(cachedJson);
        qInfo() << "ASTRO_STARTUP_CACHE: loaded encrypted room snapshot";
        emit roomCacheLoaded(snapshot);
        emit storageOpened();
        m_storageOpenedNotified = true;
    } else if (cachedJson) {
        astro_string_free(cachedJson);
    } else {
        qInfo() << "ASTRO_STARTUP_CACHE: no saved room snapshot is available";
    }

    // MatrixClientManager remains owned and used by this worker thread.
    // Its restore_session future runs on its own Tokio runtime and is polled
    // below, avoiding an unsafe cross-thread transfer of the Rust manager.
    m_matrixRestoreInProgress = true;
    emit sessionRestoreStarted();

    AstroMatrixClient *client = nullptr;
    error = nullptr;
    const int result = astro_matrix_restore(
        pathBytes.constData(),
        m_storagePassphrase.constData(),
        onlySendToVerifiedUsers ? 1 : 0,
        &client,
        &error
    );

    if (result < 0 || (result == 1 && !client)) {
        QString message = error
            ? QString::fromUtf8(error)
            : QStringLiteral("Could not initialise Matrix session restoration");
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

    m_matrixClient = client;
    m_matrixSessionActive = false;
    if (m_matrixRestorePollTimer)
        m_matrixRestorePollTimer->start();
}

void StorageWorker::setRtcAllowUnverifiedDevices(bool enabled)
{
    astro_matrix_set_rtc_allow_unverified_devices(enabled ? 1 : 0);
    qInfo() << "ASTRO_RTC_E2EE: allow unverified devices" << enabled;
}

void StorageWorker::pollMatrixSessionRestore()
{
    if (!m_matrixRestoreInProgress || !m_matrixClient)
        return;

    char *error = nullptr;
    const int result = astro_matrix_restore_poll(m_matrixClient, &error);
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
            ? QString::fromUtf8(error)
            : QStringLiteral("Could not restore Matrix session");
        if (error)
            astro_string_free(error);

        astro_matrix_close(m_matrixClient);
        m_matrixClient = nullptr;
        m_matrixSessionActive = false;
        if (m_storagePassphraseVerified) {
            // Cached data proves the storage key is correct. Keep storage
            // unlocked and let the user sign in again if SDK restore failed.
            emit sessionRestored(false);
            emit storageFailed(QStringLiteral("Could not restore Matrix session: ") + message);
        } else {
            m_storagePassphrase.fill('\0');
            m_storagePassphrase.clear();
            m_storagePath.clear();
            emit storageFailed(QStringLiteral("Could not restore Matrix session: ") + message);
        }
        return;
    }

    if (error)
        astro_string_free(error);

    m_matrixSessionActive = true;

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
}

void StorageWorker::closeStorage()
{
    if (!m_typingRoomId.isEmpty()) { setRoomTyping(m_typingRoomId, false); watchRoomTyping(QString()); }
    if (m_typingPollTimer) m_typingPollTimer->stop();
    if (m_matrixRestorePollTimer)
        m_matrixRestorePollTimer->stop();
    m_matrixRestoreInProgress = false;

    stopRtcScreenShareCapture();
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

    if (m_matrixClient) {
        astro_matrix_close(m_matrixClient);
        m_matrixClient = nullptr;
    }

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
            QStringLiteral("Refused to delete an invalid application data path")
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
            QStringLiteral("Refused to delete an unsafe Astro data, config or cache path")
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
                    QStringLiteral("Astro data, config and cache paths overlap")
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
                    QStringLiteral("Refused to delete an unsafe Qt settings file")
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
                    logoutError = QString::fromUtf8(error);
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
            : QStringLiteral("Could not completely delete Astro local data: %1")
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

// =============================================================
// Matrix account operations
// =============================================================

void StorageWorker::loginMatrix(
    const QString &homeserver,
    const QString &username,
    const QString &password,
    bool onlySendToVerifiedUsers
)
{
    if (m_storagePassphrase.isEmpty()) {
        emit storageFailed(
            QStringLiteral("Encrypted storage is not unlocked")
        );
        return;
    }

    if (m_matrixClient) {
        emit storageFailed(
            QStringLiteral("A Matrix session is already active")
        );
        return;
    }

    const QString dataPath =
        QStandardPaths::writableLocation(
            QStandardPaths::AppDataLocation
        );

    if (dataPath.isEmpty()) {
        emit storageFailed(
            QStringLiteral(
                "Could not determine the application data directory"
            )
        );
        return;
    }

    const QByteArray pathBytes = dataPath.toUtf8();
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

    // Authenticate through the Rust Matrix backend.
    char *error = nullptr;

    AstroMatrixClient *client = astro_matrix_login(
        pathBytes.constData(),
        m_storagePassphrase.constData(),
        homeserverBytes.constData(),
        usernameBytes.constData(),
        passwordBytes.constData(),
        onlySendToVerifiedUsers ? 1 : 0,
        &error
    );

    // The password is no longer needed after the FFI call.
    passwordBytes.fill('\0');

    if (!client) {
        QString message =
            QStringLiteral("Matrix login failed");

        if (error) {
            message = QString::fromUtf8(error);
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

    m_matrixClient = client;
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
            QStringLiteral("No Matrix session is active")
        );
        return;
    }

    char *error = nullptr;

    const int result = astro_matrix_logout(
        m_matrixClient,
        &error
    );

    if (result != 0) {
        QString message =
            QStringLiteral("Matrix logout failed");

        if (error) {
            message = QString::fromUtf8(error);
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

    // Stop screen capture before releasing the LiveKit client.
    stopRtcScreenShareCapture();

    // Stop polling before releasing the logged-out client.
    if (m_timelinePollTimer) {
        m_timelinePollTimer->stop();
    }

    astro_matrix_close(m_matrixClient);
    m_matrixClient = nullptr;
    m_matrixSessionActive = false;

    // Do not show a previous account's room list after logout.
    if (!m_storagePath.isEmpty()) {
        const QByteArray pathBytes = m_storagePath.toUtf8();
        char *cacheError = nullptr;
        if (astro_room_cache_delete(pathBytes.constData(), &cacheError) < 0) {
            qWarning() << "ASTRO_STARTUP_CACHE: could not remove room snapshot:"
                       << (cacheError ? QString::fromUtf8(cacheError) : QStringLiteral("unknown error"));
        }
        if (cacheError)
            astro_string_free(cacheError);
    }

    emit matrixLogoutSucceeded();
}

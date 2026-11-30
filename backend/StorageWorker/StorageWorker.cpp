
#include "StorageWorker.h"

#include <QDir>
#include <QFileInfo>
#include <QStandardPaths>
#include <QThread>
#include <QDebug>
#include <QStringList>
#include <QSettings>
#include <QMetaObject>
#include <thread>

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
}

StorageWorker::~StorageWorker()
{
    ++m_matrixRestoreGeneration;
    if (m_matrixRestoreThread.joinable())
        m_matrixRestoreThread.join();
    if (m_rtcScreenShareStopPollTimer)
        m_rtcScreenShareStopPollTimer->stop();
    stopRtcScreenShareCapture();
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

    char *error = nullptr;
    AstroStorageManager *storage = astro_storage_open(
        pathBytes.constData(), passphraseBytes.constData(), &error
    );
    if (!storage) {
        QString message = error
            ? QString::fromUtf8(error)
            : QStringLiteral("Could not open encrypted storage");
        if (error)
            astro_string_free(error);
        passphraseBytes.fill('\0');
        emit storageFailed(message);
        return;
    }
    astro_storage_close(storage);

    // Load Astro's encrypted display-only room snapshot before touching the
    // Matrix SDK store. This is intentionally independent of SDK restoration.
    char *cachedJson = nullptr;
    error = nullptr;
    const int cacheResult = astro_room_cache_load(
        pathBytes.constData(),
        passphraseBytes.constData(),
        &cachedJson,
        &error
    );
    if (cacheResult < 0) {
        qWarning() << "ASTRO_STARTUP_CACHE: could not load room snapshot:"
                   << (error ? QString::fromUtf8(error) : QStringLiteral("unknown error"));
    }
    if (error) {
        astro_string_free(error);
        error = nullptr;
    }

    m_storagePassphrase = passphraseBytes;
    m_storagePath = dataPath;
    passphraseBytes.fill('\0');

    emit storageOpened();

    if (cacheResult == 1 && cachedJson) {
        const QString snapshot = QString::fromUtf8(cachedJson);
        astro_string_free(cachedJson);
        qInfo() << "ASTRO_STARTUP_CACHE: loaded encrypted room snapshot";
        emit roomCacheLoaded(snapshot);
    } else if (cachedJson) {
        astro_string_free(cachedJson);
    }

    // Matrix SDK restoration can load a large number of rooms from SQLite.
    // Keep it off this worker's event loop so the cached list can be painted.
    if (m_matrixRestoreThread.joinable())
        m_matrixRestoreThread.join();

    const quint64 generation = ++m_matrixRestoreGeneration;
    m_matrixRestoreInProgress = true;
    emit sessionRestoreStarted();
    const QByteArray restorePath = pathBytes;
    const QByteArray restorePassphrase = m_storagePassphrase;

    m_matrixRestoreThread = std::thread(
        [this, generation, restorePath, restorePassphrase,
         onlySendToVerifiedUsers]() mutable {
            AstroMatrixClient *client = nullptr;
            char *restoreError = nullptr;
            const int result = astro_matrix_restore(
                restorePath.constData(),
                restorePassphrase.constData(),
                onlySendToVerifiedUsers ? 1 : 0,
                &client,
                &restoreError
            );
            const QString errorMessage = restoreError
                ? QString::fromUtf8(restoreError) : QString();
            if (restoreError)
                astro_string_free(restoreError);
            restorePassphrase.fill('\0');

            QMetaObject::invokeMethod(
                this,
                [this, generation, client, result, errorMessage]() {
                    if (generation != m_matrixRestoreGeneration) {
                        if (client)
                            astro_matrix_close(client);
                        return;
                    }

                    if (m_matrixRestoreThread.joinable())
                        m_matrixRestoreThread.join();

                    m_matrixRestoreInProgress = false;
                    if (result < 0) {
                        if (client)
                            astro_matrix_close(client);
                        m_matrixSessionActive = false;
                        emit sessionRestored(false);
                        emit storageFailed(
                            errorMessage.isEmpty()
                                ? QStringLiteral("Could not restore Matrix session")
                                : QStringLiteral("Could not restore Matrix session: ") + errorMessage
                        );
                        return;
                    }

                    m_matrixClient = client;
                    m_matrixSessionActive = (result == 1);
                    registerPushTokenIfReady();

                    if (m_timelinePollTimer) {
                        if (m_matrixSessionActive)
                            m_timelinePollTimer->start();
                        else
                            m_timelinePollTimer->stop();
                    }

                    qInfo() << "ASTRO_STARTUP_CACHE: Matrix restore completed"
                            << "sessionActive:" << m_matrixSessionActive;
                    emit sessionRestored(m_matrixSessionActive);
                },
                Qt::QueuedConnection
            );
        }
    );
}

void StorageWorker::closeStorage()
{
    ++m_matrixRestoreGeneration;
    if (m_matrixRestoreThread.joinable())
        m_matrixRestoreThread.join();
    m_matrixRestoreInProgress = false;

    stopRtcScreenShareCapture();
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



#include "Backend.h"
#include "StorageWorker/StorageWorker.h"
#include "notifications/NotificationManager.h"

#include <QCoreApplication>
#include <QStandardPaths>
#include <QDir>
#include <QFileInfo>
#include <QFile>
#include <QSaveFile>
#include <QSettings>
#include <QDateTime>

#ifdef __linux__
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <linux/fscrypt.h>
#endif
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

// =============================================================
// Startup password policy and fscrypt capability
// =============================================================

bool Backend::automaticStorageUnlockAvailable() const
{
#ifdef __linux__
#ifdef FS_IOC_GET_ENCRYPTION_POLICY_EX
    const QString path =
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    if (path.isEmpty() || !QDir().mkpath(path))
        return false;

    const QByteArray nativePath = QFile::encodeName(path);
    const int fd = ::open(nativePath.constData(), O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (fd < 0)
        return false;

    fscrypt_get_policy_ex_arg policy = {};
    policy.policy_size = sizeof(policy.policy);
    const bool encrypted =
        (::ioctl(fd, FS_IOC_GET_ENCRYPTION_POLICY_EX, &policy) == 0);
    ::close(fd);
    return encrypted;
#else
    return false;
#endif
#else
    return false;
#endif
}

namespace {

QString storageSecuritySettingsFilePath()
{
    const QString configPath =
        QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation);
    if (configPath.isEmpty())
        return QString();

    QDir directory(configPath);
    if (!directory.mkpath(QStringLiteral(".")))
        return QString();

    return directory.filePath(QStringLiteral("privacy.ini"));
}

} // namespace

bool Backend::requireStoragePasswordAtStartup() const
{
    if (!automaticStorageUnlockAvailable())
        return true;

    const QString path = storageSecuritySettingsFilePath();
    if (path.isEmpty())
        return true;

    const QString key = QStringLiteral("storage/requirePasswordAtStartup");
    QSettings settings(path, QSettings::IniFormat);
    if (settings.contains(key))
        return settings.value(key).toBool();

    // Migrate the preference written by earlier builds before this setting
    // was consolidated into privacy.ini. Do not silently reset an enabled
    // password requirement during an app update.
    const QString legacyPath = QDir(
        QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation)
    ).filePath(QStringLiteral("security.ini"));
    if (QFile::exists(legacyPath)) {
        QSettings legacySettings(legacyPath, QSettings::IniFormat);
        if (legacySettings.contains(key))
            return legacySettings.value(key).toBool();
    }

    return false;
}

void Backend::setRequireStoragePasswordAtStartup(bool required)
{
    if (!automaticStorageUnlockAvailable())
        return;

    const QString path = storageSecuritySettingsFilePath();
    if (path.isEmpty()) {
        qWarning() << "ASTRO_STORAGE: Could not locate security settings file";
        emit storageStatusChanged(
            QStringLiteral("Could not locate Astro security settings")
        );
        return;
    }

    QSettings settings(path, QSettings::IniFormat);
    const QString key = QStringLiteral("storage/requirePasswordAtStartup");
    if (requireStoragePasswordAtStartup() == required
        && settings.contains(key))
        return;

    settings.setValue(key, required);
    settings.sync();
    if (settings.status() != QSettings::NoError
        || settings.value(key).toBool() != required) {
        qWarning() << "ASTRO_STORAGE: Could not persist startup password preference:"
                   << "status:" << settings.status()
                   << "path:" << path;
        emit storageStatusChanged(
            QStringLiteral("Could not save the startup password preference")
        );
        return;
    }

    qInfo() << "ASTRO_STORAGE: Startup password preference saved:"
            << required;

    if (required) {
        const QString keyPath = QDir(
            QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
        ).filePath(QStringLiteral("automatic-storage-unlock.key"));
        if (!QFile::remove(keyPath) && QFile::exists(keyPath))
            qWarning() << "ASTRO_STORAGE: Could not remove saved startup key";
    }

    emit requireStoragePasswordAtStartupChanged();
}

bool Backend::tryAutomaticStorageUnlock()
{
    if (!automaticStorageUnlockAvailable()
        || requireStoragePasswordAtStartup()
        || storagePinConfigured()
        || !hasExistingStorage()
        || m_storageReady
        || m_storageOperationInProgress)
        return false;

    const QString keyPath = QDir(
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
    ).filePath(QStringLiteral("automatic-storage-unlock.key"));
    QFile keyFile(keyPath);
    if (!keyFile.open(QIODevice::ReadOnly))
        return false;

    const QByteArray encoded = keyFile.readAll();
    keyFile.close();
    if (encoded.isEmpty() || encoded.size() > 1024 * 1024)
        return false;

    const QString passphrase = QString::fromUtf8(encoded.constData(), encoded.size());
    if (passphrase.isEmpty())
        return false;

    openStorage(passphrase);
    return m_storageOperationInProgress;
}

bool Backend::storagePinConfigured() const
{
    const QString path = QDir(
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
    ).filePath(QStringLiteral("storage-pin.json"));
    return automaticStorageUnlockAvailable() && QFileInfo::exists(path);
}

void Backend::setStoragePin(const QString &currentPassphrase, const QString &pin)
{
    if (!automaticStorageUnlockAvailable() || !m_storageReady || m_storageOperationInProgress) {
        emit storagePinOperationFinished(false,
            QStringLiteral("Unlock Astro storage before changing its PIN"));
        return;
    }
    if (pin.size() < 6 || pin.size() > 64) {
        emit storagePinOperationFinished(false,
            QStringLiteral("PINs must contain at least six digits"));
        return;
    }
    for (const QChar digit : pin) {
        if (!digit.isDigit() || digit.unicode() > 0x7f) {
            emit storagePinOperationFinished(false,
                QStringLiteral("PINs must contain digits only"));
            return;
        }
    }
    QMetaObject::invokeMethod(m_storageWorker, [this, currentPassphrase, pin]() {
        m_storageWorker->createStoragePin(currentPassphrase, pin);
    }, Qt::QueuedConnection);
}

void Backend::removeStoragePin(const QString &currentPassphrase)
{
    if (!automaticStorageUnlockAvailable() || !m_storageReady || m_storageOperationInProgress) {
        emit storagePinOperationFinished(false,
            QStringLiteral("Unlock Astro storage before changing its PIN"));
        return;
    }
    m_pendingStoragePassphrase = currentPassphrase;
    QMetaObject::invokeMethod(m_storageWorker, [this, currentPassphrase]() {
        m_storageWorker->removeStoragePin(currentPassphrase);
    }, Qt::QueuedConnection);
}

void Backend::openStorageWithPin(const QString &pin)
{
    if (!automaticStorageUnlockAvailable() || !hasExistingStorage()
        || !storagePinConfigured() || m_storageReady || m_storageOperationInProgress) {
        emit storageStatusChanged(QStringLiteral("PIN unlock is unavailable"));
        return;
    }

    const QString configPath =
        QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation);
    QSettings settings(QDir(configPath).filePath(QStringLiteral("privacy.ini")),
                       QSettings::IniFormat);
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    const qint64 blockedUntil = settings.value(
        QStringLiteral("storage/pinBlockedUntil"), 0).toLongLong();
    if (blockedUntil > now) {
        emit storageStatusChanged(QStringLiteral("PIN unlock is temporarily locked. Try again later or use your storage password."));
        return;
    }

    QFile file(QDir(
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
    ).filePath(QStringLiteral("storage-pin.json")));
    if (!file.open(QIODevice::ReadOnly)) {
        emit storageStatusChanged(QStringLiteral("No storage PIN is configured"));
        return;
    }
    const QByteArray encoded = file.readAll();
    file.close();
    if (encoded.isEmpty() || encoded.size() > 16 * 1024) {
        emit storageStatusChanged(QStringLiteral("The saved PIN credential is invalid"));
        return;
    }

    m_storageOperationInProgress = true;
    emit storageStatusChanged(QStringLiteral("Unlocking encrypted storage with PIN..."));
    const QString envelope = QString::fromUtf8(encoded);
    QMetaObject::invokeMethod(m_storageWorker,
        [this, pin, envelope]() {
            m_storageWorker->openStorageWithPin(pin, envelope, m_onlySendToVerifiedUsers);
        }, Qt::QueuedConnection);
}

// =============================================================


void Backend::openStorage(const QString &passphrase)
{
    if (m_storageOperationInProgress) {
        emit storageStatusChanged(
            QStringLiteral(
                "A storage operation is already in progress"
            )
        );

        return;
    }

    if (m_storageReady) {
        emit storageStatusChanged(
            QStringLiteral(
                "Encrypted storage is already open"
            )
        );

        return;
    }

    if (passphrase.isEmpty()) {
        emit storageStatusChanged(
            QStringLiteral(
                "Please enter a storage passphrase"
            )
        );

        return;
    }

    m_pendingStoragePassphrase = passphrase;

    m_storageOperationInProgress = true;

    emit storageStatusChanged(
        QStringLiteral("Opening encrypted storage...")
    );

    emit requestOpenStorage(passphrase, m_onlySendToVerifiedUsers);
}

// =============================================================
// Matrix login
// =============================================================


void Backend::closeStorage()
{
    if (m_storageOperationInProgress) {
        emit storageStatusChanged(
            QStringLiteral(
                "A storage operation is already in progress"
            )
        );

        return;
    }

    if (!m_storageReady) {
        emit storageStatusChanged(
            QStringLiteral("Encrypted storage is not open")
        );

        return;
    }

    m_storageOperationInProgress = true;

    emit storageStatusChanged(
        QStringLiteral("Closing encrypted storage...")
    );

    emit requestCloseStorage();
}

// =============================================================
// Delete all Astro application data
// =============================================================


void Backend::deleteAllData()
{
    if (m_storageOperationInProgress) {
        emit storageStatusChanged(
            QStringLiteral("Another operation is already in progress")
        );
        return;
    }

    const QString path = prepareDataDirectory();

    if (path.isEmpty()) {
        emit storageStatusChanged(
            QStringLiteral("Could not determine Astro data directory")
        );
        return;
    }

    m_storageOperationInProgress = true;

    emit storageStatusChanged(
        QStringLiteral("Deleting Astro local data...")
    );

    // Run logout, client cleanup and deletion on the storage thread.
    QMetaObject::invokeMethod(
        m_storageWorker,
        [this, path]()
        {
            m_storageWorker->deleteAllData(path);
        },
        Qt::QueuedConnection
    );
}

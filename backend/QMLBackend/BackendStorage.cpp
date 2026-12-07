

#include "Backend.h"
#include "StorageWorker/StorageWorker.h"
#include "notifications/NotificationManager.h"

#include <QCoreApplication>
#include <QStandardPaths>
#include <QDir>
#include <QFileInfo>
#include <QFile>
#include <QSettings>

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

bool Backend::requireStoragePasswordAtStartup() const
{
    if (!automaticStorageUnlockAvailable())
        return true;

    QSettings settings(QStringLiteral("Astro"), QStringLiteral("astro.madabu"));
    return settings.value(QStringLiteral("Security/requireStoragePasswordAtStartup"), false).toBool();
}

void Backend::setRequireStoragePasswordAtStartup(bool required)
{
    if (!automaticStorageUnlockAvailable())
        return;

    QSettings settings(QStringLiteral("Astro"), QStringLiteral("astro.madabu"));
    const QString key = QStringLiteral("Security/requireStoragePasswordAtStartup");
    if (settings.value(key, false).toBool() == required)
        return;

    settings.setValue(key, required);
    settings.sync();
    emit requireStoragePasswordAtStartupChanged();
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

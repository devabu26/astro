#include "StorageWorker.h"

#include <QByteArray>
#include <QFileInfo>

#include <stdint.h>

void StorageWorker::exportMatrixRoomKeys(
    const QString &path,
    const QString &password
)
{
    if (!m_matrixClient || path.trimmed().isEmpty() || password.isEmpty()) {
        emit matrixRoomKeysExported(
            path,
            !m_matrixClient
                ? QStringLiteral("No active Matrix session")
                : QStringLiteral("An export location and password are required")
        );
        return;
    }

    const QByteArray pathBytes = path.toUtf8();
    QByteArray passwordBytes = password.toUtf8();
    char *error = nullptr;
    const int32_t result = astro_matrix_export_room_keys(
        m_matrixClient, pathBytes.constData(), passwordBytes.constData(), &error
    );
    passwordBytes.fill('\0');

    QString message;
    if (result != 1) {
        message = error
            ? QString::fromUtf8(error)
            : QStringLiteral("Could not export Matrix room keys");
    }
    if (error)
        astro_string_free(error);

    emit matrixRoomKeysExported(path, message);
}

void StorageWorker::importMatrixRoomKeys(
    const QString &path,
    const QString &password
)
{
    if (!m_matrixClient || path.trimmed().isEmpty() || password.isEmpty()) {
        emit matrixRoomKeysImported(
            0, 0,
            !m_matrixClient
                ? QStringLiteral("No active Matrix session")
                : QStringLiteral("An import file and password are required")
        );
        return;
    }

    const QFileInfo fileInfo(path);
    if (!fileInfo.exists() || !fileInfo.isFile() || !fileInfo.isReadable()) {
        emit matrixRoomKeysImported(
            0, 0, QStringLiteral("The selected encryption-data file cannot be read")
        );
        return;
    }

    const QByteArray pathBytes = path.toUtf8();
    QByteArray passwordBytes = password.toUtf8();
    uint64_t imported = 0;
    uint64_t total = 0;
    char *error = nullptr;
    const int32_t result = astro_matrix_import_room_keys(
        m_matrixClient, pathBytes.constData(), passwordBytes.constData(),
        &imported, &total, &error
    );
    passwordBytes.fill('\0');

    QString message;
    if (result != 1) {
        message = error
            ? QString::fromUtf8(error)
            : QStringLiteral("Could not import Matrix room keys");
    }
    if (error)
        astro_string_free(error);

    emit matrixRoomKeysImported(
        static_cast<quint64>(imported),
        static_cast<quint64>(total),
        message
    );
}

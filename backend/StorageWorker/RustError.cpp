#include "RustError.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QJsonDocument>
#include <QJsonObject>

namespace {

QString translatedRustError(const QString &code, const QString &detail)
{
    // Keep this mapping deliberately small. Stable codes are added here as
    // Rust operations migrate; unknown codes retain their diagnostic detail.
    if (code == QStringLiteral("rust.legacy"))
        return detail;

    if (code == QStringLiteral("matrix.session_missing")) {
        return QCoreApplication::translate(
            "RustErrors", "No active Matrix session"
        );
    }

    if (code == QStringLiteral("matrix.room_not_found")) {
        return QCoreApplication::translate(
            "RustErrors", "The requested room could not be found: %1"
        ).arg(detail);
    }

    if (code == QStringLiteral("storage.path_required")) {
        return QCoreApplication::translate(
            "RustErrors", "A storage location is required"
        );
    }

    if (code == QStringLiteral("storage.passphrase_required")) {
        return QCoreApplication::translate(
            "RustErrors", "A storage passphrase is required"
        );
    }

    if (code == QStringLiteral("storage.credentials_required")) {
        return QCoreApplication::translate(
            "RustErrors", "A storage location and passphrase are required"
        );
    }

    if (code == QStringLiteral("storage.open_failed")) {
        return detail.isEmpty()
            ? QCoreApplication::translate("RustErrors", "Could not open encrypted storage")
            : QCoreApplication::translate(
                "RustErrors", "Could not open encrypted storage: %1"
            ).arg(detail);
    }

    if (code == QStringLiteral("auth.login_fields_required")) {
        return QCoreApplication::translate(
            "RustErrors", "Complete all login fields"
        );
    }

    if (code == QStringLiteral("auth.login_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Matrix sign-in failed: %1"
        ).arg(detail);
    }

    if (code == QStringLiteral("session.restore_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Could not restore the Matrix session: %1"
        ).arg(detail);
    }

    if (code == QStringLiteral("session.store_missing")) {
        return QCoreApplication::translate(
            "RustErrors", "The Matrix store for this session is missing"
        );
    }

    if (code == QStringLiteral("session.invalid_passphrase_or_damaged_file")) {
        return QCoreApplication::translate(
            "RustErrors", "The storage passphrase is incorrect or the saved session is damaged"
        );
    }

    if (code == QStringLiteral("session.decrypt_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Could not decrypt the saved Matrix session"
        );
    }

    if (code == QStringLiteral("keys.export_credentials_required")) {
        return QCoreApplication::translate(
            "RustErrors", "An export file location and password are required"
        );
    }

    if (code == QStringLiteral("keys.import_credentials_required")) {
        return QCoreApplication::translate(
            "RustErrors", "An import file location and password are required"
        );
    }

    if (code == QStringLiteral("keys.export_failed")) {
        return detail.isEmpty()
            ? QCoreApplication::translate("RustErrors", "Could not export Matrix room keys")
            : QCoreApplication::translate(
                "RustErrors", "Could not export Matrix room keys: %1"
            ).arg(detail);
    }

    if (code == QStringLiteral("keys.import_failed")) {
        return detail.isEmpty()
            ? QCoreApplication::translate("RustErrors", "Could not import Matrix room keys")
            : QCoreApplication::translate(
                "RustErrors", "Could not import Matrix room keys: %1"
            ).arg(detail);
    }

    if (code == QStringLiteral("media.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Media operation failed: %1"
        ).arg(detail);
    }

    if (code == QStringLiteral("rooms.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Room operation failed: %1"
        ).arg(detail);
    }

    if (code == QStringLiteral("messaging.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Messaging operation failed: %1"
        ).arg(detail);
    }

    if (code == QStringLiteral("rtc.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Call operation failed: %1"
        ).arg(detail);
    }

    if (code == QStringLiteral("devices.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Device management failed: %1"
        ).arg(detail);
    }

    if (code == QStringLiteral("verification.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Device verification failed: %1"
        ).arg(detail);
    }

    if (code == QStringLiteral("account.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Account operation failed: %1"
        ).arg(detail);
    }

    if (code == QStringLiteral("push.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Push notification operation failed: %1"
        ).arg(detail);
    }

    if (code == QStringLiteral("room_cache.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Room cache operation failed: %1"
        ).arg(detail);
    }

    if (!detail.isEmpty())
        return detail;

    return QCoreApplication::translate(
        "RustErrors", "An unexpected error occurred"
    );
}

} // namespace

QString rustErrorToQString(const char *error, const QString &fallback)
{
    if (!error || !*error)
        return fallback;

    const QByteArray bytes(error);
    QJsonParseError parseError;
    const QJsonDocument document = QJsonDocument::fromJson(bytes, &parseError);

    // Backward compatibility for any producer that still returns plain text.
    if (parseError.error != QJsonParseError::NoError ||
        !document.isObject()) {
        return QString::fromUtf8(error);
    }

    const QJsonObject object = document.object();
    const QString code = object.value(QStringLiteral("code")).toString();
    const QString detail = object.value(QStringLiteral("detail")).toString();

    if (code.isEmpty())
        return detail.isEmpty() ? fallback : detail;

    const QString translated = translatedRustError(code, detail);
    return translated.isEmpty() ? fallback : translated;
}

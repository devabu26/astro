#include "RustError.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QDebug>
#include <QJsonDocument>
#include <QJsonObject>

namespace {

QString translatedRustError(const QString &code, const QString &detail)
{
    // Keep every stable Rust FFI code mapped to Qt Linguist source text.
    // Unknown codes retain their diagnostic detail as a compatibility fallback.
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
        return QCoreApplication::translate("RustErrors", "Could not open encrypted storage");
    }

    if (code == QStringLiteral("auth.login_fields_required")) {
        return QCoreApplication::translate(
            "RustErrors", "Complete all login fields"
        );
    }

    if (code == QStringLiteral("auth.login_failed")) {
        return QCoreApplication::translate("RustErrors", "Matrix sign-in failed");
    }

    if (code == QStringLiteral("session.restore_failed")) {
        return QCoreApplication::translate("RustErrors", "Could not restore the Matrix session");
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
        return QCoreApplication::translate("RustErrors", "Could not export Matrix room keys");
    }

    if (code == QStringLiteral("keys.import_failed")) {
        return QCoreApplication::translate("RustErrors", "Could not import Matrix room keys");
    }

    if (code == QStringLiteral("matrix.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Could not complete the Matrix operation"
        );
    }

    if (code == QStringLiteral("media.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Could not complete the media operation"
        );
    }

    if (code == QStringLiteral("rooms.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Could not complete the room operation"
        );
    }

    if (code == QStringLiteral("messaging.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Could not complete the messaging operation"
        );
    }

    if (code == QStringLiteral("rtc.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Could not complete the call operation"
        );
    }

    if (code == QStringLiteral("devices.operation_failed")) {
        // Device-management failures need their server/UIAA detail: the generic
        // message concealed whether the homeserver rejected authentication,
        // lacks a supported UIAA stage, or failed the request for another reason.
        return detail.isEmpty()
            ? QCoreApplication::translate(
                "RustErrors", "Could not complete the device management operation"
            )
            : detail;
    }

    if (code == QStringLiteral("verification.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Could not complete device verification"
        );
    }

    if (code == QStringLiteral("account.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Could not complete the account operation"
        );
    }

    if (code == QStringLiteral("push.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Could not complete the push notification operation"
        );
    }

    if (code == QStringLiteral("session.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Could not complete the session operation"
        );
    }

    if (code == QStringLiteral("room_cache.operation_failed")) {
        return QCoreApplication::translate(
            "RustErrors", "Could not complete the room cache operation"
        );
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

    // Keep the translated UI message concise, but retain the SDK diagnostic
    // in the device journal so Matrix send/decryption failures can be traced.
    if (!code.isEmpty() && !detail.isEmpty()) {
        qWarning().noquote() << "ASTRO_RUST_ERROR:" << code << detail;
    }

    if (code.isEmpty())
        return detail.isEmpty() ? fallback : detail;

    const QString translated = translatedRustError(code, detail);
    return translated.isEmpty() ? fallback : translated;
}

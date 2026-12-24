#include "RustError.h"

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
            "RustErrors", "The requested room could not be found"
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

    const QByteArray bytes = QByteArray::fromRawData(
        error, static_cast<int>(qstrlen(error))
    );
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

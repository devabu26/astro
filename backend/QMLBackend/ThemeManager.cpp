#include "ThemeManager.h"

#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QTextStream>
#include <QUrl>
#include <QDebug>


namespace {

QVariantMap defaultThemeValues()
{
    return {
        {"text.primary", "#F4F6F8"},
        {"text.secondary", "#A8B7C5"},
        {"text.font_family", "Ubuntu"},
        {"text.body_size", 1.8},
        {"text.small_size", 1.3},
        {"text.heading_size", 2.8},
        {"background.page", "#101820"},
        {"background.surface", "#1B2935"},
        {"background.surface_raised", "#223342"},
        {"header.background", "#1B2935"},
        {"header.text", "#F4F6F8"},
        {"header.icon", "#F4F6F8"}
    };
}

} // namespace

ThemeManager::ThemeManager(QObject *parent)
    : QObject(parent)
{
    setDefaults();
}

void ThemeManager::setDefaults()
{
    m_values = defaultThemeValues();
    m_themeName = QStringLiteral("Astro Dark");
}

QVariantMap ThemeManager::values() const
{
    return m_values;
}

QString ThemeManager::themeName() const
{
    return m_themeName;
}

QVariant ThemeManager::value(
    const QString &key,
    const QVariant &fallback
) const
{
    return m_values.value(key, fallback);
}

QString ThemeManager::lastError() const
{
    return m_lastError;
}

bool ThemeManager::loadTheme(const QUrl &url)
{
    const QString path = url.isLocalFile() ? url.toLocalFile() : QString();
    if (path.isEmpty()) {
        m_lastError = QStringLiteral("Theme path must be a local file.");
        return false;
    }

    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        m_lastError = QStringLiteral("Could not open theme file: %1")
                          .arg(file.errorString());
        return false;
    }

    QVariantMap candidate = defaultThemeValues();
    QString section;
    QString candidateName;
    QTextStream stream(&file);
    stream.setCodec("UTF-8");

    const QRegularExpression colourPattern(
        QStringLiteral("^#[0-9A-Fa-f]{6}$")
    );

    while (!stream.atEnd()) {
        QString line = stream.readLine().trimmed();
        if (line.isEmpty() || line.startsWith('#') ||
            line.startsWith(';'))
            continue;

        if (line.startsWith('[') && line.endsWith(']')) {
            section = line.mid(1, line.length() - 2).trimmed();
            continue;
        }

        const int equals = line.indexOf('=');
        if (equals <= 0)
            continue;

        const QString key = line.left(equals).trimmed();
        const QString raw = line.mid(equals + 1).trimmed();
        const QString fullKey = section + QLatin1Char('.') + key;

        if (fullKey == QStringLiteral("theme.name")) {
            if (!raw.isEmpty() && raw.length() <= 80)
                candidateName = raw;
            continue;
        }

        if (fullKey == QStringLiteral("text.primary") ||
            fullKey == QStringLiteral("text.secondary") ||
            fullKey == QStringLiteral("background.page") ||
            fullKey == QStringLiteral("background.surface") ||
            fullKey == QStringLiteral("background.surface_raised") ||
            fullKey == QStringLiteral("header.background") ||
            fullKey == QStringLiteral("header.text") ||
            fullKey == QStringLiteral("header.icon")) {
            if (colourPattern.match(raw).hasMatch())
                candidate.insert(fullKey, raw.toUpper());
            continue;
        }

        if (fullKey == QStringLiteral("text.font_family")) {
            if (!raw.isEmpty() && raw.length() <= 64 &&
                !raw.contains(QRegularExpression(QStringLiteral("[\\x00-\\x1F]"))))
                candidate.insert(fullKey, raw);
            continue;
        }

        if (fullKey == QStringLiteral("text.body_size") ||
            fullKey == QStringLiteral("text.small_size") ||
            fullKey == QStringLiteral("text.heading_size")) {
            bool ok = false;
            const double size = raw.toDouble(&ok);
            if (ok && size >= 0.8 && size <= 5.0)
                candidate.insert(fullKey, size);
            continue;
        }
    }

    if (candidateName.isEmpty())
        candidateName = QFileInfo(path).completeBaseName();

    // Apply only after the complete file has been read. A malformed or
    // incomplete file cannot leave the live palette half-updated.
    m_values = candidate;
    m_themeName = candidateName;
    m_lastError.clear();
    emit themeChanged();
    return true;
}

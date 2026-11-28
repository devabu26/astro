#include "ThemeManager.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QSettings>
#include <QTextStream>
#include <QUrl>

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

const QString kDefaultThemeId = QStringLiteral("astro-dark");
const QString kSettingsKey = QStringLiteral("appearance/selectedTheme");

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
    m_themeId = kDefaultThemeId;
}

QVariantMap ThemeManager::values() const
{
    return m_values;
}

QString ThemeManager::themeName() const
{
    return m_themeName;
}

QString ThemeManager::themeId() const
{
    return m_themeId;
}

QStringList ThemeManager::availableThemeNames() const
{
    return m_themeNames;
}

QStringList ThemeManager::availableThemeIds() const
{
    return m_themeIds;
}

int ThemeManager::selectedThemeIndex() const
{
    return m_themeIds.indexOf(m_themeId);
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

void ThemeManager::setThemeDirectory(const QUrl &url)
{
    const QString path = url.isLocalFile() ? url.toLocalFile() : QString();
    if (path.isEmpty()) {
        m_lastError = QStringLiteral("Theme directory must be a local directory.");
        return;
    }

    m_themeDirectory = QDir::cleanPath(path);
    discoverThemes();

    QSettings settings(QStringLiteral("Astro"), QStringLiteral("Astro"));
    const QString savedId = settings.value(kSettingsKey, kDefaultThemeId).toString();
    const QString desiredId = m_themeIds.contains(savedId)
        ? savedId
        : (m_themeIds.contains(kDefaultThemeId) ? kDefaultThemeId
                                                : (m_themeIds.isEmpty() ? QString() : m_themeIds.first()));

    if (!desiredId.isEmpty()) {
        if (!selectTheme(desiredId)) {
            setDefaults();
            emit themeChanged();
        }
    } else {
        setDefaults();
        emit themeChanged();
    }
}

void ThemeManager::discoverThemes()
{
    m_themeIds.clear();
    m_themeNames.clear();

    QDir directory(m_themeDirectory);
    const QFileInfoList files = directory.entryInfoList(
        QStringList() << QStringLiteral("*.txt"),
        QDir::Files | QDir::Readable,
        QDir::Name
    );

    for (const QFileInfo &fileInfo : files) {
        const QString id = fileInfo.completeBaseName();
        static const QRegularExpression safeId(
            QStringLiteral("^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$")
        );
        if (!safeId.match(id).hasMatch())
            continue;

        QFile file(fileInfo.absoluteFilePath());
        if (!file.open(QIODevice::ReadOnly | QIODevice::Text))
            continue;

        QString section;
        QString name;
        QTextStream stream(&file);
        stream.setCodec("UTF-8");
        while (!stream.atEnd()) {
            const QString line = stream.readLine().trimmed();
            if (line.startsWith('[') && line.endsWith(']')) {
                section = line.mid(1, line.length() - 2).trimmed();
                continue;
            }
            if (section != QStringLiteral("theme"))
                continue;
            const int equals = line.indexOf('=');
            if (equals <= 0 || line.left(equals).trimmed() != QStringLiteral("name"))
                continue;
            name = line.mid(equals + 1).trimmed();
            break;
        }

        if (name.isEmpty() || name.length() > 80)
            name = id;
        m_themeIds.append(id);
        m_themeNames.append(name);
    }

    emit themesChanged();
}

bool ThemeManager::selectTheme(const QString &id)
{
    if (!m_themeIds.contains(id)) {
        m_lastError = QStringLiteral("The selected theme is not available.");
        return false;
    }

    const QString path = QDir(m_themeDirectory).filePath(id + QStringLiteral(".txt"));
    if (!loadTheme(QUrl::fromLocalFile(path)))
        return false;

    m_themeId = id;
    QSettings settings(QStringLiteral("Astro"), QStringLiteral("Astro"));
    settings.setValue(kSettingsKey, m_themeId);
    settings.sync();

    if (settings.status() != QSettings::NoError) {
        m_lastError = QStringLiteral("The theme was applied, but its selection could not be saved.");
        emit themeChanged();
        return false;
    }

    emit themeChanged();
    return true;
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
    const QRegularExpression controlPattern(
        QStringLiteral("[\\x00-\\x1F]")
    );

    while (!stream.atEnd()) {
        const QString line = stream.readLine().trimmed();
        if (line.isEmpty() || line.startsWith('#') || line.startsWith(';'))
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
            if (!raw.isEmpty() && raw.length() <= 80 && !controlPattern.match(raw).hasMatch())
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
            if (!raw.isEmpty() && raw.length() <= 64 && !controlPattern.match(raw).hasMatch())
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

    m_values = candidate;
    m_themeName = candidateName;
    m_lastError.clear();
    emit themeChanged();
    return true;
}

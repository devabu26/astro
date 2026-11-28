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
        // Typography
        {"theme.style", "dark"},
        {"text.primary", "#F4F6F8"},
        {"text.secondary", "#A8B7C5"},
        {"text.font_family", "Ubuntu"},
        {"text.heading_font_family", "Ubuntu"},
        {"text.body_size", 1.8},
        {"text.small_size", 1.3},
        {"text.heading_size", 2.8},
        {"text.message_size", 1.8},
        {"text.username_size", 1.5},
        {"text.timestamp_size", 1.3},
        {"text.line_spacing", 1.0},

        // Surfaces and headers
        {"background.page", "#101820"},
        {"background.surface", "#1B2935"},
        {"background.surface_raised", "#223342"},
        {"header.background", "#1B2935"},
        {"header.text", "#F4F6F8"},
        {"header.icon", "#F4F6F8"},

        // General component colours and geometry
        {"components.accent", "#A78BFA"},
        {"components.accent_text", "#FFFFFF"},
        {"components.border", "#30414E"},
        {"components.success", "#4CAF80"},
        {"components.warning", "#E5AE55"},
        {"components.error", "#D96B75"},
        {"components.selection", "#477FA0"},
        {"components.corner_radius", 1.5},
        {"components.message_corner_radius", 1.5},
        {"components.button_corner_radius", 1.0},
        {"components.panel_opacity", 1.0},
        {"components.border_width", 0.0},
        {"components.divider_width", 0.5},
        {"components.message_spacing", 1.0},
        {"components.panel_spacing", 1.0},

        // Chat
        {"chat.message_sent", "#263B4D"},
        {"chat.message_received", "#1B2935"},
        {"chat.message_sent_text", "#F4F6F8"},
        {"chat.message_received_text", "#F4F6F8"},
        {"chat.composer_background", "#1B2935"},
        {"chat.composer_text", "#F4F6F8"},
        {"chat.link", "#A78BFA"},
        {"chat.reply_background", "#223342"},
        {"chat.quote_background", "#223342"},
        {"chat.code_background", "#101820"},
        {"chat.code_text", "#E6EDF3"},
        {"chat.reaction_background", "#354957"},
        {"chat.reaction_selected", "#315F78"},
        {"chat.edited_text", "#A8B7C5"},
        {"chat.deleted_text", "#D96B75"},
        {"chat.encrypted_indicator", "#A9D6ED"},
        {"chat.notification_background", "#223342"},

        // Navigation
        {"navigation.background", "#101820"},
        {"navigation.text", "#A8B7C5"},
        {"navigation.selected_background", "#223342"},
        {"navigation.selected_text", "#F4F6F8"},
        {"navigation.unread_indicator", "#A78BFA"},
        {"navigation.mention_indicator", "#D96B75"},
        {"navigation.avatar_background", "#526575"},
        {"navigation.separator", "#30414E"},

        // Avatar geometry: circle, rounded, or square
        {"avatars.radius", "circle"}
    };
}

const QString kDefaultThemeId = QStringLiteral("astro-dark");
const QString kSettingsKey = QStringLiteral("appearance/selectedTheme");

bool isColourKey(const QString &key)
{
    return key.startsWith(QStringLiteral("text.")) &&
               (key == QStringLiteral("text.primary") ||
                key == QStringLiteral("text.secondary")) ||
           key.startsWith(QStringLiteral("background.")) ||
           key.startsWith(QStringLiteral("header.")) ||
           key.startsWith(QStringLiteral("components.")) &&
               (key == QStringLiteral("components.accent") ||
                key == QStringLiteral("components.accent_text") ||
                key == QStringLiteral("components.border") ||
                key == QStringLiteral("components.success") ||
                key == QStringLiteral("components.warning") ||
                key == QStringLiteral("components.error") ||
                key == QStringLiteral("components.selection")) ||
           key.startsWith(QStringLiteral("chat.")) &&
               key != QStringLiteral("chat.message_spacing") &&
               key != QStringLiteral("chat.panel_spacing") ||
           key.startsWith(QStringLiteral("navigation."));
}

bool isNumericKey(const QString &key)
{
    return key == QStringLiteral("text.body_size") ||
           key == QStringLiteral("text.small_size") ||
           key == QStringLiteral("text.heading_size") ||
           key == QStringLiteral("text.message_size") ||
           key == QStringLiteral("text.username_size") ||
           key == QStringLiteral("text.timestamp_size") ||
           key == QStringLiteral("text.line_spacing") ||
           key == QStringLiteral("components.corner_radius") ||
           key == QStringLiteral("components.message_corner_radius") ||
           key == QStringLiteral("components.button_corner_radius") ||
           key == QStringLiteral("components.panel_opacity") ||
           key == QStringLiteral("components.border_width") ||
           key == QStringLiteral("components.divider_width") ||
           key == QStringLiteral("components.message_spacing") ||
           key == QStringLiteral("components.panel_spacing");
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
    m_themeId = kDefaultThemeId;
}

QVariantMap ThemeManager::values() const { return m_values; }
QString ThemeManager::themeName() const { return m_themeName; }
QString ThemeManager::themeId() const { return m_themeId; }
QStringList ThemeManager::availableThemeNames() const { return m_themeNames; }
QStringList ThemeManager::availableThemeIds() const { return m_themeIds; }
int ThemeManager::selectedThemeIndex() const { return m_themeIds.indexOf(m_themeId); }

QVariant ThemeManager::value(const QString &key, const QVariant &fallback) const
{
    return m_values.value(key, fallback);
}

QString ThemeManager::lastError() const { return m_lastError; }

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

    if (desiredId.isEmpty() || !selectTheme(desiredId)) {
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

    static const QRegularExpression safeId(
        QStringLiteral("^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$")
    );

    for (const QFileInfo &fileInfo : files) {
        const QString id = fileInfo.completeBaseName();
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
            const int equals = line.indexOf('=');
            if (section == QStringLiteral("theme") && equals > 0 &&
                line.left(equals).trimmed() == QStringLiteral("name")) {
                name = line.mid(equals + 1).trimmed();
                break;
            }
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
        m_lastError = QStringLiteral("Could not open theme file: %1").arg(file.errorString());
        return false;
    }

    QVariantMap candidate = defaultThemeValues();
    QString section;
    QString candidateName;
    QTextStream stream(&file);
    stream.setCodec("UTF-8");

    static const QRegularExpression colourPattern(QStringLiteral("^#[0-9A-Fa-f]{6}$"));
    static const QRegularExpression controlPattern(QStringLiteral("[\\x00-\\x1F]"));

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

        // Unknown keys are ignored. Existing theme files remain valid because
        // every supported setting starts with a built-in fallback value.
        if (!candidate.contains(fullKey))
            continue;

        if (isColourKey(fullKey)) {
            if (colourPattern.match(raw).hasMatch())
                candidate.insert(fullKey, raw.toUpper());
            continue;
        }

        if (isNumericKey(fullKey)) {
            bool ok = false;
            const double number = raw.toDouble(&ok);
            double minimum = 0.0;
            double maximum = 10.0;

            if (fullKey.startsWith(QStringLiteral("text."))) {
                minimum = fullKey == QStringLiteral("text.line_spacing") ? 0.5 : 0.8;
                maximum = fullKey == QStringLiteral("text.line_spacing") ? 3.0 : 5.0;
            } else if (fullKey == QStringLiteral("components.panel_opacity")) {
                minimum = 0.0;
                maximum = 1.0;
            } else if (fullKey == QStringLiteral("components.border_width") ||
                       fullKey == QStringLiteral("components.divider_width")) {
                minimum = 0.0;
                maximum = 4.0;
            } else {
                minimum = 0.0;
                maximum = 8.0;
            }

            if (ok && number >= minimum && number <= maximum)
                candidate.insert(fullKey, number);
            continue;
        }

        if (fullKey == QStringLiteral("avatars.radius")) {
            if (raw == QStringLiteral("circle") ||
                raw == QStringLiteral("rounded") ||
                raw == QStringLiteral("square"))
                candidate.insert(fullKey, raw);
            continue;
        }

        if (fullKey == QStringLiteral("theme.style")) {
            if (raw == QStringLiteral("dark") ||
                raw == QStringLiteral("light") ||
                raw == QStringLiteral("custom"))
                candidate.insert(fullKey, raw);
            continue;
        }

        if (!raw.isEmpty() && raw.length() <= 64 && !controlPattern.match(raw).hasMatch())
            candidate.insert(fullKey, raw);
    }

    if (candidateName.isEmpty())
        candidateName = QFileInfo(path).completeBaseName();

    m_values = candidate;
    m_themeName = candidateName;
    m_lastError.clear();
    emit themeChanged();
    return true;
}

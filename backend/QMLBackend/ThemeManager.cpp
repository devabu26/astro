#include "ThemeManager.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QStandardPaths>
#include <QDebug>
#include <QRegularExpression>
#include <QSettings>
#include <QSaveFile>
#include <QTextStream>
#include <QRandomGenerator>
#include <QUrl>
#include <QDate>
#include <QFont>
#include <QFontDatabase>
#include <QStringList>
#include <QGuiApplication>

namespace {

void registerBundledFont(const QString &resourcePath)
{
    QFile fontResource(resourcePath);
    if (!fontResource.open(QIODevice::ReadOnly)) {
        qWarning() << "ASTRO_THEME: cannot open bundled font:" << resourcePath;
        return;
    }

    const QByteArray fontData = QByteArray::fromBase64(fontResource.readAll());
    if (fontData.isEmpty()) {
        qWarning() << "ASTRO_THEME: bundled font is empty or invalid:" << resourcePath;
        return;
    }

    const int fontId = QFontDatabase::addApplicationFontFromData(fontData);
    if (fontId < 0) {
        qWarning() << "ASTRO_THEME: Qt could not register bundled font:" << resourcePath;
        return;
    }

    qInfo() << "ASTRO_THEME: registered bundled font" << resourcePath
            << QFontDatabase::applicationFontFamilies(fontId);
}

void registerBundledFonts()
{
    static const bool registered = []() {
        const QStringList resources = {
            QStringLiteral(":/fonts/tinos/Tinos-Regular.ttf.b64"),
            QStringLiteral(":/fonts/tinos/Tinos-Bold.ttf.b64"),
            QStringLiteral(":/fonts/tinos/Tinos-Italic.ttf.b64"),
            QStringLiteral(":/fonts/tinos/Tinos-BoldItalic.ttf.b64"),
            QStringLiteral(":/fonts/pixelify-sans/PixelifySans-wght.ttf.b64"),
            QStringLiteral(":/fonts/grenze-gotisch/GrenzeGotisch-Regular.ttf.b64"),
            QStringLiteral(":/fonts/mountains-of-christmas/MountainsofChristmas-Regular.ttf.b64"),
            QStringLiteral(":/fonts/mountains-of-christmas/MountainsofChristmas-Bold.ttf.b64")
        };
        for (const QString &resource : resources)
            registerBundledFont(resource);
        return true;
    }();
    Q_UNUSED(registered);
}

bool isDecember()
{
    return QDate::currentDate().month() == 12;
}

QVariantMap defaultThemeValues()
{
    return {
        // Typography
        {"theme.style", "dark"},
        {"text.primary", "#F4F6F8"},
        {"text.secondary", "#A8B7C5"},
        {"text.font_family", "Ubuntu"},
        {"emoji.font_family", ""},
        {"text.heading_font_family", "Ubuntu"},
        {"text.body_size", 1.8},
        {"text.small_size", 1.3},
        {"text.heading_size", 2.8},
        {"text.message_size", 1.8},
        {"text.username_size", 1.5},
        {"text.timestamp_size", 1.3},
        {"text.line_spacing", 1.0},

        // Desktop and wide-layout scrollbars
        {"scrollbar.track", "#26FFFFFF"},
        {"scrollbar.thumb", "#D0D0D0"},
        {"scrollbar.thumb_hover", "#FFFFFF"},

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
        {"chat.mention", "#D96B75"},
        {"chat.username_colours", QVariantList{
            QStringLiteral("#A78BFA"), QStringLiteral("#55B8E8"),
            QStringLiteral("#70D69B"), QStringLiteral("#E5AE55"),
            QStringLiteral("#E58B91"), QStringLiteral("#83D9A5")
        }},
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
        {"navigation.avatar_room_background", "#526575"},
        {"navigation.avatar_space_background", "#7766B5"},
        {"navigation.avatar_dm_background", "#3D8D8A"},
        {"navigation.separator", "#30414E"},

        // Avatar geometry: circle, rounded, or square
        {"avatars.radius", "circle"},

        // Shared overlays and transient UI
        {"overlay.scrim", "#99000000"},
        {"overlay.media_scrim", "#E6101720"},
        {"overlay.control_surface", "#BB263744"},
        {"overlay.control_text", "#FFFFFF"},
        {"overlay.control_icon", "#FFFFFF"},
        {"overlay.control_disabled", "#657580"},
        {"overlay.progress_track", "#657580"},
        {"overlay.progress_fill", "#55B8E8"},

        // Calls and MatrixRTC
        {"call.banner_background", "#263B4A"},
        {"call.banner_border", "#4E819E"},
        {"call.banner_text", "#FFFFFF"},
        {"call.banner_secondary_text", "#D5E5EE"},
        {"call.participant_background", "#1B2935"},
        {"call.participant_border", "#354B5B"},
        {"call.participant_text", "#FFFFFF"},
        {"call.participant_secondary_text", "#C5D3DC"},
        {"call.action_background", "#426B8A"},
        {"call.action_active", "#31516A"},
        {"call.action_success", "#315D48"},
        {"call.action_danger", "#854653"},
        {"call.status_success", "#70D69B"},
        {"call.status_warning", "#E5B96F"},
        {"call.status_error", "#FF8585"},

        // Device verification
        {"verification.panel_background", "#1B2935"},
        {"verification.panel_border", "#405361"},
        {"verification.primary_text", "#FFFFFF"},
        {"verification.secondary_text", "#B8C7D3"},
        {"verification.identity", "#80B9E8"},
        {"verification.muted", "#9AABBA"},
        {"verification.danger_background", "#703B43"},
        {"verification.success_background", "#287A55"},
        {"verification.success_text", "#70D69B"},
        {"verification.warning_text", "#E59A9A"},
        {"verification.error_text", "#FF8585"},

        // Notifications and loading
        {"notification.background", "#303B46"},
        {"notification.border", "#536574"},
        {"notification.title", "#FFFFFF"},
        {"notification.body", "#B9CBD8"},
        {"notification.highlight", "#F0F3F5"},
        {"notification.secondary", "#A9BAC7"},
        {"loading.spinner", "#80B9E8"},
        {"loading.label", "#9AABBA"},
        {"loading.animation_glow", "#397D88"},
        {"loading.animation_core", "#8CCAE6"},
        {"loading.leaves", "none"},

        // Account and settings actions
        {"account.primary_action", "#A78BFA"},
        {"account.primary_action_text", "#FFFFFF"},
        {"account.secondary_action", "#385267"},
        {"account.secondary_action_text", "#FFFFFF"},
        {"account.danger_action", "#D96B75"},
        {"account.danger_action_text", "#FFFFFF"},
        {"account.muted_text", "#91A4B5"},
        {"account.success_text", "#9BD6B0"},
        {"account.error_text", "#FF8585"},
        {"settings.card_border", "#344653"},
        {"settings.card_background", "#192630"},
        {"settings.button_primary", "#8069C4"},
        {"settings.button_secondary", "#385267"},
        {"settings.button_success", "#286B65"},
        {"settings.button_danger", "#854653"},
        {"settings.button_cancel", "#344451"},
        {"settings.status_success", "#70D69B"},
        {"settings.status_warning", "#E5B96F"},
        {"settings.status_error", "#FF8585"},
        {"settings.status_info", "#8ECBFF"},
        {"settings.dialog_text", "#C4CED6"},
        {"settings.dialog_border", "#596A78"},
        {"settings.category_selected", "#14212B"},
        {"settings.category_hover", "#30304A"},
        {"settings.category_active", "#493D70"},

        // Document viewer
        {"document.primary_text", "#F4F6F8"},
        {"document.secondary_text", "#A8B7C5"},
        {"document.error_text", "#E58B91"},
        {"document.link", "#B9A6FF"},

        // Video rendering and playback controls
        {"media.background", "#080D12"},
        {"media.control_background", "#BB263744"},
        {"media.control_text", "#FFFFFF"},
        {"media.caption_text", "#FFFFFF"},
        {"media.caption_background", "#DD101820"},
        {"media.accent", "#55B8E8"},
        {"media.accent_secondary", "#D6AAFF"},
        {"media.progress_track", "#657580"},
        {"media.progress_fill", "#55B8E8"},
        {"media.audio_waveform_played", "#4A9EFF"},
        {"media.audio_waveform_unplayed", "#747B86"},
        {"media.button_background", "#245B78"},
        {"media.button_text", "#FFFFFF"},
        {"media.annotation", "#245B78"},
        {"media.annotation_text", "#FFFFFF"},

        // Login and general status feedback
        {"login.primary_text", "#F4F6F8"},
        {"login.secondary_text", "#A8B7C5"},
        {"login.accent", "#A78BFA"},
        {"login.error", "#FF8585"},
        {"login.success", "#9BD6B0"},
        {"login.surface", "#1B2935"},
        {"login.animation", "none"},
        {"login.logo_fade", "off"},
        {"login.accent_secondary", "#80B9E8"},
        {"login.logo_colour", "#80B9E8"},
        {"login.welcome_text", "#F4F6F8"},
        {"login.success_muted", "#75C995"},
        {"login.error_muted", "#E57373"},
        {"login.dialog_scrim", "#99000000"},
        {"login.dialog_border", "#E57373"},
        {"login.input_background", "#101820"},
        {"login.muted", "#91A4B5"},
        {"login.info", "#C4CED6"},

        // Call controls and live status
        {"call.surface", "#182630"},
        {"call.surface_raised", "#172530"},
        {"call.surface_alt", "#263B4A"},
        {"call.border", "#8DA5B5"},
        {"call.accent", "#B9D8F2"},
        {"call.success", "#52C78A"},
        {"call.success_bright", "#8DE0AD"},
        {"call.muted", "#71808C"},
        {"call.muted_text", "#A9BAC6"},
        {"call.video_surface", "#101820"},
        {"call.video_surface_alt", "#263F52"},
        {"call.video_text", "#D8E7F1"},
        {"call.video_border", "#65D69B"},
        {"call.danger", "#FFAAA5"},
        {"call.danger_muted", "#853F43"},
        {"call.disabled_surface", "#58636D"},
        {"call.control_active", "#52718A"},
        {"call.control_idle", "#40596D"},
        {"call.overlay", "#80000000"},
        {"call.action_joined", "#294C43"},
        {"call.action_idle", "#263B4A"},
        {"call.action_disabled", "#58636D"},

        // Chat and room controls
        {"chat.menu_background", "#263744"},
        {"chat.menu_border", "#526575"},
        {"chat.menu_hover", "#40566A"},
        {"chat.menu_text", "#F4F6F8"},
        {"chat.menu_muted", "#B4C4D1"},
        {"chat.menu_separator", "#344B5C"},
        {"chat.control_background", "#344B5C"},
        {"chat.control_hover", "#40596B"},
        {"chat.control_pressed", "#526E82"},
        {"chat.control_border", "#587184"},
        {"chat.control_muted", "#91A4B2"},
        {"chat.control_active", "#245B78"},
        {"chat.room_space", "#5265A4"},
        {"chat.room_direct", "#398875"},
        {"chat.room_group", "#A16B9B"},
        {"chat.status_online", "#35C759"},
        {"chat.status_offline", "#FF354F"},
        {"chat.call_joined_indicator", "#FF354F"},
        {"chat.call_ongoing_indicator", "#35C759"},
        {"chat.status_mention", "#C94F58"},
        {"chat.status_unread", "#526D85"},
        {"chat.swipe_success", "#28A047"},
        {"chat.swipe_error", "#A34F55"},
        {"chat.swipe_error_background", "#803D43"},
        {"chat.reply_accent", "#83D9A5"},
        {"chat.encryption_accent", "#A9D6ED"},

        // Optional full-height theme side banners
        {"side_banners.display", "none"},
        {"side_banners.primary", "#38234F"},
        {"side_banners.secondary", "#B58A32"},
        {"side_banners.width", 3.2},
        {"side_banners.stripe_height", 1.2},

        // Optional global click/tap particle effects
        {"interaction.click_particles", "none"},

        // Emoji and reaction picker
        {"emoji.panel_background", "#1E303D"},
        {"emoji.panel_border", "#587184"},
        {"emoji.primary_text", "#FFFFFF"},
        {"emoji.secondary_text", "#A9BAC6"},
        {"emoji.surface", "#263744"},
        {"emoji.muted_text", "#91A5B3"},
        {"emoji.selected_background", "#315F78"},
        {"emoji.hover_background", "#526E82"}
    };
}

const QString kDefaultThemeId = QStringLiteral("astro-dark");
const QString kSettingsKey = QStringLiteral("appearance/selectedTheme");

QString themeSettingsFilePath()
{
    const QString configPath =
        QStandardPaths::writableLocation(QStandardPaths::AppConfigLocation);
    if (configPath.isEmpty())
        return QString();

    QDir directory(configPath);
    if (!directory.mkpath(QStringLiteral(".")))
        return QString();

    return directory.filePath(QStringLiteral("appearance.ini"));
}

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
           key.startsWith(QStringLiteral("navigation.")) ||
           key.startsWith(QStringLiteral("scrollbar.")) ||
           key.startsWith(QStringLiteral("overlay.")) ||
           key.startsWith(QStringLiteral("call.")) ||
           key.startsWith(QStringLiteral("verification.")) ||
           key.startsWith(QStringLiteral("notification.")) ||
           (key.startsWith(QStringLiteral("loading.")) &&
            key != QStringLiteral("loading.leaves")) ||
           key.startsWith(QStringLiteral("account.")) ||
           key.startsWith(QStringLiteral("settings.")) ||
           key.startsWith(QStringLiteral("document.")) ||
           key.startsWith(QStringLiteral("media.")) ||
           (key.startsWith(QStringLiteral("login.")) &&
            key != QStringLiteral("login.animation") &&
            key != QStringLiteral("login.logo_fade")) ||
           key == QStringLiteral("side_banners.primary") ||
           key == QStringLiteral("side_banners.secondary") ||
           (key.startsWith(QStringLiteral("emoji.")) &&
            key != QStringLiteral("emoji.font_family"));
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
           key == QStringLiteral("components.panel_spacing") ||
           key == QStringLiteral("side_banners.width") ||
           key == QStringLiteral("side_banners.stripe_height");
}

} // namespace

ThemeManager::ThemeManager(QObject *parent)
    : QObject(parent)
{
    // Register bundled theme fonts before applying any theme family names.
    registerBundledFonts();
    setDefaults();
}

void ThemeManager::updateLauncherIcon()
{
    QByteArray artwork;
#ifdef ASTRO_PLATFORM_UBUNTU_TOUCH
    // The theme files and launcher artwork live inside the versioned Click
    // package. Copy the selected artwork into a writable per-user location;
    // never modify the read-only package or ship an external symlink.
    const QString packageRoot = QDir(m_themeDirectory).absoluteFilePath(
        QStringLiteral("../..")
    );
    // Keep the OpenStore artwork stable year-round. The launcher alone
    // receives the seasonal artwork during December, regardless of the
    // currently selected in-app theme.
    const QString artworkName = isDecember()
        ? QStringLiteral("xmas.svg")
        : QStringLiteral("logo.svg");
    const QString sourcePath = QDir(packageRoot).filePath(
        QStringLiteral("assets/") + artworkName
    );
    QFile source(sourcePath);
    if (!source.open(QIODevice::ReadOnly)) {
        qWarning() << "ASTRO_THEME: cannot read launcher artwork:" << sourcePath
                   << source.errorString();
        return;
    }
    artwork = source.readAll();

    const QString dataPath = QDir::home().filePath(
        QStringLiteral(".local/share/astro.madabu")
    );
    QDir iconDirectory(dataPath);
    if (!iconDirectory.mkpath(QStringLiteral("."))) {
        qWarning() << "ASTRO_THEME: cannot create launcher icon directory:" << dataPath;
        return;
    }

    const QString iconPath = iconDirectory.filePath(QStringLiteral("launcher-icon.svg"));
    QSaveFile iconFile(iconPath);
    if (!iconFile.open(QIODevice::WriteOnly) ||
        iconFile.write(artwork) != artwork.size() ||
        !iconFile.commit()) {
        qWarning() << "ASTRO_THEME: cannot update launcher icon:"
                   << iconPath << iconFile.errorString();
        iconFile.cancelWriting();
        return;
    }

    // A Click desktop hook is installed under a versioned desktop-file ID.
    // Put a same-ID override in the user's applications directory so its
    // Icon can point at the writable artwork. The packaged desktop file stays
    // standards-compliant and click-review never sees an absolute home path.
    const QString version = QFileInfo(packageRoot).fileName();
    const QString packagedDesktopPath = QDir(packageRoot).filePath(
        QStringLiteral("astro.desktop")
    );
    QFile packagedDesktop(packagedDesktopPath);
    if (version.isEmpty() || !packagedDesktop.open(QIODevice::ReadOnly)) {
        qWarning() << "ASTRO_THEME: cannot read packaged desktop entry:"
                   << packagedDesktopPath << packagedDesktop.errorString();
        return;
    }

    QByteArray desktopData = packagedDesktop.readAll();
    packagedDesktop.close();
    const QByteArray iconEntry = QByteArray("Icon=") + iconPath.toUtf8();
    const QRegularExpression iconLine(
        QStringLiteral("^Icon=.*$"),
        QRegularExpression::MultilineOption
    );
    QString desktopText = QString::fromUtf8(desktopData);
    if (!iconLine.match(desktopText).hasMatch()) {
        qWarning() << "ASTRO_THEME: desktop entry has no Icon key:"
                   << packagedDesktopPath;
        return;
    }
    desktopText.replace(iconLine, QString::fromUtf8(iconEntry));

    const QString applicationsPath = QDir::home().filePath(
        QStringLiteral(".local/share/applications")
    );
    QDir applicationsDirectory(applicationsPath);
    if (!applicationsDirectory.mkpath(QStringLiteral("."))) {
        qWarning() << "ASTRO_THEME: cannot create user applications directory:"
                   << applicationsPath;
        return;
    }

    const QString desktopOverridePath = applicationsDirectory.filePath(
        QStringLiteral("astro.madabu_astro_%1.desktop").arg(version)
    );
    QSaveFile desktopOverride(desktopOverridePath);
    const QByteArray updatedDesktop = desktopText.toUtf8();
    if (!desktopOverride.open(QIODevice::WriteOnly) ||
        desktopOverride.write(updatedDesktop) != updatedDesktop.size() ||
        !desktopOverride.commit()) {
        qWarning() << "ASTRO_THEME: cannot update launcher desktop entry:"
                   << desktopOverridePath << desktopOverride.errorString();
        desktopOverride.cancelWriting();
        return;
    }
    QFile::setPermissions(desktopOverridePath,
                          QFile::ReadOwner | QFile::WriteOwner |
                          QFile::ReadGroup | QFile::ReadOther);

    qInfo() << "ASTRO_THEME: updated Ubuntu Touch launcher icon for theme"
            << m_themeId << "at" << iconPath
            << "using desktop override" << desktopOverridePath;
#else
    // Native Linux desktops resolve Icon=astro through the hicolor theme.
    // Install a per-user icon override in the standard XDG icon hierarchy.
    // Match Ubuntu Touch: seasonal launcher artwork is calendar-based,
    // not tied to the selected application theme.
    const QString artworkName = isDecember()
        ? QStringLiteral("../xmas.svg")
        : QStringLiteral("../logo.svg");
    const QString sourcePath = QDir(m_themeDirectory).filePath(artworkName);
    QFile source(sourcePath);
    if (!source.open(QIODevice::ReadOnly)) {
        qWarning() << "ASTRO_THEME: cannot read launcher artwork:" << sourcePath
                   << source.errorString();
        return;
    }
    artwork = source.readAll();

    const QString iconPath = QDir(
        QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
    ).filePath(QStringLiteral("icons/hicolor/scalable/apps/astro.svg"));
    QDir iconDirectory = QFileInfo(iconPath).dir();
    if (!iconDirectory.mkpath(QStringLiteral("."))) {
        qWarning() << "ASTRO_THEME: cannot create user icon directory:"
                   << iconDirectory.absolutePath();
        return;
    }

    QSaveFile iconFile(iconPath);
    if (!iconFile.open(QIODevice::WriteOnly) ||
        iconFile.write(artwork) != artwork.size() ||
        !iconFile.commit()) {
        qWarning() << "ASTRO_THEME: cannot update desktop launcher icon:"
                   << iconPath << iconFile.errorString();
        iconFile.cancelWriting();
        return;
    }
    qInfo() << "ASTRO_THEME: updated desktop launcher icon for theme"
            << m_themeId << "at" << iconPath;
#endif
}

void ThemeManager::setDefaults()
{
    m_values = defaultThemeValues();

    // Keep the Qt application default in sync when falling back to defaults.
    QFont applicationFont = QGuiApplication::font();
    applicationFont.setFamily(
        m_values.value(QStringLiteral("text.font_family")).toString()
    );
    QGuiApplication::setFont(applicationFont);

    m_themeName = QStringLiteral("Astro Dark");
    m_themeId = kDefaultThemeId;
    m_randomThemeEnabled = false;
}

QVariantMap ThemeManager::values() const { return m_values; }
QString ThemeManager::themeName() const { return m_themeName; }
QString ThemeManager::themeId() const { return m_themeId; }
bool ThemeManager::randomThemeEnabled() const { return m_randomThemeEnabled; }
QStringList ThemeManager::availableThemeNames() const
{
    if (isDecember()) return m_themeNames;
    QStringList names;
    for (int i = 0; i < m_themeIds.size(); ++i)
        if (m_themeIds.at(i) != QStringLiteral("christmas")) names.append(m_themeNames.at(i));
    return names;
}
QStringList ThemeManager::availableThemeIds() const
{
    if (isDecember()) return m_themeIds;
    QStringList ids = m_themeIds;
    ids.removeAll(QStringLiteral("christmas"));
    return ids;
}
int ThemeManager::selectedThemeIndex() const
{
    return availableThemeIds().indexOf(m_randomThemeEnabled ? QStringLiteral("random") : m_themeId);
}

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

    const QString settingsPath = themeSettingsFilePath();
    QString savedId = kDefaultThemeId;
    if (settingsPath.isEmpty()) {
        qWarning() << "ASTRO_THEME: cannot resolve writable app config path";
    } else {
        QSettings settings(settingsPath, QSettings::IniFormat);
        savedId = settings.value(kSettingsKey, kDefaultThemeId).toString();
        if (settings.status() != QSettings::NoError) {
            qWarning() << "ASTRO_THEME: could not read saved theme"
                       << "path:" << settingsPath
                       << "status:" << static_cast<int>(settings.status());
            savedId = kDefaultThemeId;
        }
    }
    const QStringList selectableIds = availableThemeIds();
    const QString desiredId = selectableIds.contains(savedId)
        ? savedId
        : (selectableIds.contains(kDefaultThemeId) ? kDefaultThemeId
                                                    : (selectableIds.isEmpty() ? QString() : selectableIds.first()));

    if (desiredId.isEmpty() || !selectTheme(desiredId)) {
        setDefaults();
        updateLauncherIcon();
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
        if (!safeId.match(id).hasMatch() || id == QStringLiteral("random"))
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

    // Random Theme is a persistent selection mode, not a theme file.
    m_themeIds.append(QStringLiteral("random"));
    m_themeNames.append(QStringLiteral("Random Theme"));

    emit themesChanged();
}

bool ThemeManager::selectTheme(const QString &id)
{
    const bool randomSelection = id == QStringLiteral("random");
    if (id == QStringLiteral("christmas") && !isDecember()) {
        m_lastError = QStringLiteral("The Christmas theme is only available in December.");
        return false;
    }
    if (!m_themeIds.contains(id)) {
        m_lastError = QStringLiteral("The selected theme is not available.");
        return false;
    }

    QString actualThemeId = id;
    if (randomSelection) {
        QStringList choices = availableThemeIds();
        choices.removeAll(QStringLiteral("random"));
        if (choices.isEmpty()) {
            m_lastError = QStringLiteral("No themes are available for random selection.");
            return false;
        }

        const int choice = QRandomGenerator::global()->bounded(choices.size());
        actualThemeId = choices.at(choice);
    }

    const QString path = QDir(m_themeDirectory).filePath(
        actualThemeId + QStringLiteral(".txt")
    );
    if (!loadTheme(QUrl::fromLocalFile(path)))
        return false;

    m_themeId = actualThemeId;
    m_randomThemeEnabled = randomSelection;
    updateLauncherIcon();

    const QString settingsPath = themeSettingsFilePath();
    if (settingsPath.isEmpty()) {
        m_lastError = QStringLiteral("The theme was applied, but the app config directory is unavailable.");
        qWarning() << "ASTRO_THEME: cannot resolve writable app config path";
        emit themeChanged();
        return false;
    }

    QSettings settings(settingsPath, QSettings::IniFormat);
    settings.setValue(
        kSettingsKey,
        randomSelection ? QStringLiteral("random") : actualThemeId
    );
    settings.sync();

    if (settings.status() != QSettings::NoError) {
        m_lastError = QStringLiteral("The theme was applied, but its selection could not be saved.");
        qWarning() << "ASTRO_THEME: failed to persist selected theme"
                   << (randomSelection ? QStringLiteral("random") : actualThemeId)
                   << "path:" << settingsPath
                   << "status:" << static_cast<int>(settings.status());
        emit themeChanged();
        return false;
    }

    qInfo() << "ASTRO_THEME: applied theme" << actualThemeId
            << (randomSelection ? "(random mode)" : "(fixed selection)")
            << "and persisted selection"
            << (randomSelection ? QStringLiteral("random") : actualThemeId)
            << "path:" << settingsPath;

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

    if (QFileInfo(path).completeBaseName() == QStringLiteral("christmas") && !isDecember()) {
        m_lastError = QStringLiteral("The Christmas theme is only available in December.");
        return false;
    }

    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        m_lastError = QStringLiteral("Could not open theme file: %1").arg(file.errorString());
        return false;
    }

    QVariantMap candidate = defaultThemeValues();
    bool hasScrollbarTrack = false;
    bool hasScrollbarThumb = false;
    bool hasScrollbarThumbHover = false;
    QString section;
    QString candidateName;
    QTextStream stream(&file);
    stream.setCodec("UTF-8");

    static const QRegularExpression colourPattern(QStringLiteral("^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$"));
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

        if (fullKey == QStringLiteral("chat.username_colours")) {
            QString listText = raw;
            if (listText.startsWith('[') && listText.endsWith(']'))
                listText = listText.mid(1, listText.length() - 2).trimmed();

            const QStringList entries = listText.split(
                QRegularExpression(QStringLiteral("[,;]"))
            );
            QVariantList colours;
            bool valid = !entries.isEmpty() && entries.size() <= 32;
            for (const QString &entry : entries) {
                const QString colour = entry.trimmed();
                if (!colourPattern.match(colour).hasMatch()) {
                    valid = false;
                    break;
                }
                const QString normalised = colour.toUpper();
                if (!colours.contains(normalised))
                    colours.append(normalised);
            }
            if (valid && !colours.isEmpty())
                candidate.insert(fullKey, colours);
            continue;
        }

        if (isColourKey(fullKey)) {
            if (colourPattern.match(raw).hasMatch()) {
                candidate.insert(fullKey, raw.toUpper());
                if (fullKey == QStringLiteral("scrollbar.track"))
                    hasScrollbarTrack = true;
                else if (fullKey == QStringLiteral("scrollbar.thumb"))
                    hasScrollbarThumb = true;
                else if (fullKey == QStringLiteral("scrollbar.thumb_hover"))
                    hasScrollbarThumbHover = true;
            }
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

        if (fullKey == QStringLiteral("login.logo_fade")) {
            if (raw == QStringLiteral("off") ||
                raw == QStringLiteral("pulse"))
                candidate.insert(fullKey, raw);
            continue;
        }

        if (fullKey == QStringLiteral("interaction.click_particles")) {
            if (raw == QStringLiteral("none") ||
                raw == QStringLiteral("sakura"))
                candidate.insert(fullKey, raw);
            continue;
        }

        if (fullKey == QStringLiteral("side_banners.display")) {
            if (raw == QStringLiteral("all-rooms") ||
                raw == QStringLiteral("login-page") ||
                raw == QStringLiteral("none"))
                candidate.insert(fullKey, raw);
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

        if (fullKey == QStringLiteral("emoji.font_family")) {
            // Resolve the legacy unqualified bundled font name to avoid
            // collisions with system fonts sharing the same family name.
            candidate.insert(
                fullKey,
                raw == QStringLiteral("Noto Color Emoji")
                    ? QStringLiteral("Noto Color Emoji [GOOG]")
                    : raw
            );
            continue;
        }

        if (!raw.isEmpty() && raw.length() <= 64 && !controlPattern.match(raw).hasMatch())
            candidate.insert(fullKey, raw);
    }

    if (candidateName.isEmpty())
        candidateName = QFileInfo(path).completeBaseName();

    // Existing light themes predate scrollbar colours. Give them a dark
    // thumb by default while allowing explicit theme values to take priority.
    if (candidate.value(QStringLiteral("theme.style")).toString() ==
        QStringLiteral("light")) {
        if (!hasScrollbarTrack)
            candidate.insert(QStringLiteral("scrollbar.track"), QStringLiteral("#16000000"));
        if (!hasScrollbarThumb)
            candidate.insert(QStringLiteral("scrollbar.thumb"), QStringLiteral("#667785"));
        if (!hasScrollbarThumbHover)
            candidate.insert(QStringLiteral("scrollbar.thumb_hover"), QStringLiteral("#263746"));
    }

    m_values = candidate;

    // Apply the theme's body font as the application default as well as
    // through QML theme bindings. This reaches Qt Quick Controls and any
    // text elements that inherit the application font.
    QFont applicationFont = QGuiApplication::font();
    applicationFont.setFamily(
        candidate.value(QStringLiteral("text.font_family")).toString()
    );
    QGuiApplication::setFont(applicationFont);

    m_themeName = candidateName;
    m_lastError.clear();
    emit themeChanged();
    return true;
}

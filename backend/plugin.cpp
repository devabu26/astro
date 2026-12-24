#include "plugin.h"
#include "Backend.h"
#include "RtcVideoItem.h"
#include "RtcCameraVideoFilter.h"
#include "ThemeManager.h"
#include "TranslationManager.h"
#include "GlobalClickMonitor.h"
#include "RenderLifecycleMonitor.h"

#include <QtQml/qqml.h>
#include <QtCore/QtGlobal>
#include <QFontDatabase>
#include <QFile>
#include <QDebug>

namespace {

void registerBundledTinosFonts()
{
    const QStringList styles = {
        QStringLiteral("Tinos-Regular"),
        QStringLiteral("Tinos-Bold"),
        QStringLiteral("Tinos-Italic"),
        QStringLiteral("Tinos-BoldItalic")
    };

    for (const QString &style : styles) {
        const QString resourcePath =
            QStringLiteral(":/fonts/tinos/") + style + QStringLiteral(".ttf.b64");
        QFile source(resourcePath);
        if (!source.open(QIODevice::ReadOnly)) {
            qWarning() << "ASTRO_FONTS: bundled Tinos resource is missing"
                       << resourcePath << source.errorString();
            continue;
        }

        const QByteArray fontData = QByteArray::fromBase64(source.readAll());
        if (fontData.isEmpty()) {
            qWarning() << "ASTRO_FONTS: bundled Tinos font is empty" << style;
            continue;
        }

        const int fontId = QFontDatabase::addApplicationFontFromData(fontData);
        if (fontId < 0) {
            qWarning() << "ASTRO_FONTS: Qt could not register" << style;
            continue;
        }

        qInfo() << "ASTRO_FONTS: registered bundled font"
                << style << QFontDatabase::applicationFontFamilies(fontId);
    }
}


void registerBundledGrenzeGotischFont()
{
    const QString resourcePath =
        QStringLiteral(":/fonts/grenze-gotisch/GrenzeGotisch-Regular.ttf.b64");
    QFile source(resourcePath);
    if (!source.open(QIODevice::ReadOnly)) {
        qWarning() << "ASTRO_FONTS: bundled Grenze Gotisch resource is missing"
                   << resourcePath << source.errorString();
        return;
    }

    const QByteArray fontData = QByteArray::fromBase64(source.readAll());
    if (fontData.isEmpty()) {
        qWarning() << "ASTRO_FONTS: bundled Grenze Gotisch font is empty";
        return;
    }

    const int fontId = QFontDatabase::addApplicationFontFromData(fontData);
    if (fontId < 0) {
        qWarning() << "ASTRO_FONTS: Qt could not register Grenze Gotisch";
        return;
    }

    qInfo() << "ASTRO_FONTS: registered bundled Grenze Gotisch"
            << QFontDatabase::applicationFontFamilies(fontId);
}

void registerBundledPixelifySansFont()
{
    const QString resourcePath =
        QStringLiteral(":/fonts/pixelify-sans/PixelifySans-wght.ttf.b64");
    QFile source(resourcePath);
    if (!source.open(QIODevice::ReadOnly)) {
        qWarning() << "ASTRO_FONTS: bundled Pixelify Sans resource is missing"
                   << resourcePath << source.errorString();
        return;
    }

    const QByteArray fontData = QByteArray::fromBase64(source.readAll());
    if (fontData.isEmpty()) {
        qWarning() << "ASTRO_FONTS: bundled Pixelify Sans font is empty";
        return;
    }

    const int fontId = QFontDatabase::addApplicationFontFromData(fontData);
    if (fontId < 0) {
        qWarning() << "ASTRO_FONTS: Qt could not register Pixelify Sans";
        return;
    }

    qInfo() << "ASTRO_FONTS: registered bundled Pixelify Sans"
            << QFontDatabase::applicationFontFamilies(fontId);
}


void registerBundledMountainsOfChristmasFonts()
{
    const QStringList styles = {QStringLiteral("MountainsofChristmas-Regular"), QStringLiteral("MountainsofChristmas-Bold")};
    for (const QString &style : styles) {
        const QString path = QStringLiteral(":/fonts/mountains-of-christmas/") + style + QStringLiteral(".ttf.b64");
        QFile source(path);
        if (!source.open(QIODevice::ReadOnly)) { qWarning() << "ASTRO_FONTS: missing" << path; continue; }
        // These bundled .b64-named resources contain raw TTF bytes, not Base64 text.
        const QByteArray data = source.readAll();
        const int fontId = data.isEmpty() ? -1 : QFontDatabase::addApplicationFontFromData(data);
        if (fontId < 0) qWarning() << "ASTRO_FONTS: could not register" << style;
        else qInfo() << "ASTRO_FONTS: registered Mountains of Christmas" << style << QFontDatabase::applicationFontFamilies(fontId);
    }
}

void registerBundledNotoColorEmojiFont()
{
    const QString resourcePath =
        QStringLiteral(":/fonts/noto-color-emoji/NotoColorEmoji.ttf");
    QFile source(resourcePath);
    if (!source.open(QIODevice::ReadOnly)) {
        qWarning() << "ASTRO_FONTS: bundled Noto Color Emoji resource is missing"
                   << resourcePath << source.errorString();
        return;
    }

    const QByteArray fontData = source.readAll();
    if (fontData.isEmpty()) {
        qWarning() << "ASTRO_FONTS: bundled Noto Color Emoji font is empty";
        return;
    }

    const int fontId = QFontDatabase::addApplicationFontFromData(fontData);
    if (fontId < 0) {
        qWarning() << "ASTRO_FONTS: Qt could not register Noto Color Emoji";
        return;
    }

    qInfo() << "ASTRO_FONTS: registered bundled Noto Color Emoji"
            << QFontDatabase::applicationFontFamilies(fontId);
}

} // namespace


void AstroBackendPlugin::registerTypes(const char *uri)
{
    Q_ASSERT(QLatin1String(uri) == QLatin1String("Astro.Backend"));

    registerBundledTinosFonts();
    registerBundledPixelifySansFont();
    registerBundledGrenzeGotischFont();
    registerBundledMountainsOfChristmasFonts();
    registerBundledNotoColorEmojiFont();

    qmlRegisterType<GlobalClickMonitor>(
        uri,
        1,
        0,
        "GlobalClickMonitor"
    );

    qmlRegisterType<RenderLifecycleMonitor>(
        uri,
        1,
        0,
        "RenderLifecycleMonitor"
    );

    qmlRegisterType<ThemeManager>(
        uri,
        1,
        0,
        "ThemeManager"
    );

    qmlRegisterType<TranslationManager>(
        uri,
        1,
        0,
        "TranslationManager"
    );

    qmlRegisterType<Backend>(
        uri,
        1,
        0,
        "Backend"
    );

    qmlRegisterType<RtcVideoItem>(
        uri,
        1,
        0,
        "RtcVideoItem"
    );

    qmlRegisterType<RtcCameraVideoFilter>(
        uri,
        1,
        0,
        "RtcCameraVideoFilter"
    );
}
#include "plugin.h"
#include "Backend.h"
#include "RtcVideoItem.h"
#include "RtcCameraVideoFilter.h"
#include "ThemeManager.h"
#include "GlobalClickMonitor.h"

#include <QtQml/qqml.h>
#include <QtCore/QtGlobal>
#include <QFontDatabase>
#include <QFile>
#include <QDebug>

#include <execinfo.h>
#include <malloc.h>
#include <signal.h>
#include <unistd.h>

namespace {

volatile sig_atomic_t g_nativeCrashHandlerActive = 0;

// Best-effort diagnostic only: backtrace() is not guaranteed async-signal-safe,
// but preloading the unwinder at startup makes it more useful for allocator
// aborts. The handler avoids Qt and heap-owning C++ objects.
void astroNativeCrashSignalHandler(int signalNumber)
{
    if (g_nativeCrashHandlerActive) {
        ::_exit(128 + signalNumber);
    }
    g_nativeCrashHandlerActive = 1;

    static const char heading[] =
        "\\nASTRO_NATIVE_CRASH: fatal signal; native backtrace follows\\n";
    (void)::write(STDERR_FILENO, heading, sizeof(heading) - 1);

    void *frames[64];
    const int frameCount = ::backtrace(frames, 64);
    if (frameCount > 0) {
        ::backtrace_symbols_fd(frames, frameCount, STDERR_FILENO);
    }

    static const char ending[] =
        "ASTRO_NATIVE_CRASH: re-raising original signal\\n";
    (void)::write(STDERR_FILENO, ending, sizeof(ending) - 1);

    // The current signal is blocked while its handler runs. Restore the default
    // disposition, unblock it, and re-raise so normal termination/core-dump
    // handling remains available when process limits and filesystem permit it.
    (void)::signal(signalNumber, SIG_DFL);
    sigset_t unblockSet;
    (void)::sigemptyset(&unblockSet);
    (void)::sigaddset(&unblockSet, signalNumber);
    (void)::sigprocmask(SIG_UNBLOCK, &unblockSet, nullptr);
    (void)::raise(signalNumber);
    ::_exit(128 + signalNumber);
}

void installNativeCrashDiagnostics()
{
    // Add allocator perturbation for this diagnostic build. This fills newly
    // allocated/freed blocks with patterns that make stale/uninitialised reads
    // easier to expose. M_CHECK_ACTION requests glibc's strongest response
    // when its consistency checks detect corruption.
    const int perturbResult = ::mallopt(M_PERTURB, 0xA5);
    const int checkResult = ::mallopt(M_CHECK_ACTION, 3);
    qInfo() << "[AstroMallocDiag] allocator diagnostics configured"
            << "perturb=" << perturbResult
            << "checkAction=" << checkResult;

    // Resolve the unwinder before a possible heap-corruption signal.
    void *warmupFrames[2];
    (void)::backtrace(warmupFrames, 2);

    struct sigaction action {};
    action.sa_handler = astroNativeCrashSignalHandler;
    (void)::sigemptyset(&action.sa_mask);
    action.sa_flags = SA_RESETHAND;

    const int fatalSignals[] = {SIGABRT, SIGSEGV, SIGBUS, SIGILL};
    for (const int signalNumber : fatalSignals) {
        if (::sigaction(signalNumber, &action, nullptr) != 0) {
            qWarning() << "[AstroCrashDiag] could not install handler for signal"
                       << signalNumber;
        }
    }

    qInfo() << "[AstroCrashDiag] native fatal-signal diagnostics installed";
}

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

    installNativeCrashDiagnostics();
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

    qmlRegisterType<ThemeManager>(
        uri,
        1,
        0,
        "ThemeManager"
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
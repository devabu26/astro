#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QUrl>
#include <QQmlContext>

#include "DesktopUnits.h"

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    QCoreApplication::setApplicationName(QStringLiteral("Astro"));
    QCoreApplication::setOrganizationName(QStringLiteral("Astro"));

    // Set the native desktop window icon as well as the .desktop launcher
    // icon. The installed scalable icon lives in the standard hicolor theme.
    const QString iconPath = QDir::cleanPath(
        QCoreApplication::applicationDirPath()
        + QStringLiteral("/../@CMAKE_INSTALL_DATADIR@/icons/hicolor/scalable/apps/astro.svg")
    );
    app.setWindowIcon(QIcon::fromTheme(QStringLiteral("astro"), QIcon(iconPath)));

    const QString appDir = QCoreApplication::applicationDirPath();
    const QString qmlDir = QDir::cleanPath(
        appDir + QStringLiteral("/../@CMAKE_INSTALL_DATADIR@/astro/qml")
    );
    const QString qtImportDir = QDir::cleanPath(
        appDir + QStringLiteral("/../@CMAKE_INSTALL_LIBDIR@/qt5/qml")
    );

    QQmlApplicationEngine engine;
    engine.addImportPath(qtImportDir);
    engine.addImportPath(QDir::cleanPath(
        appDir + QStringLiteral("/../@CMAKE_INSTALL_DATADIR@/astro/qml/desktop-compat")
    ));

    DesktopUnits desktopUnits;
    engine.rootContext()->setContextProperty(QStringLiteral("units"), &desktopUnits);
    engine.rootContext()->setContextProperty(QStringLiteral("astroDesktopBuild"), true);

    const QString mainQml = qmlDir + QStringLiteral("/Main.qml");
    if (!QFileInfo::exists(mainQml)) {
        qCritical() << "Astro: QML entry point not found:" << mainQml;
        return 1;
    }

    engine.load(QUrl::fromLocalFile(mainQml));
    if (engine.rootObjects().isEmpty()) {
        qCritical() << "Astro: could not load the application interface";
        return 1;
    }

    return app.exec();
}

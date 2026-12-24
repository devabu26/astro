#include "TranslationManager.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QLocale>
#include <QQmlEngine>
#include <QUrl>
#include <QDebug>
#include <QVariantMap>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>

TranslationManager::TranslationManager(QObject *parent)
    : QObject(parent)
{
}

TranslationManager::~TranslationManager()
{
    if (m_translatorInstalled && QCoreApplication::instance())
        QCoreApplication::removeTranslator(&m_translator);
}

QString TranslationManager::activeLanguage() const
{
    return m_activeLanguage;
}

QVariantList TranslationManager::languageOptions() const
{
    return m_languageOptions;
}

void TranslationManager::rebuildLanguageOptions(
    const QString &translationsDirectory)
{
    QVariantMap progressByLanguage;
    QFile progressFile(QDir(translationsDirectory).filePath(
        QStringLiteral("translation-progress.json")));
    if (progressFile.open(QIODevice::ReadOnly)) {
        const QJsonDocument progressDocument =
            QJsonDocument::fromJson(progressFile.readAll());
        if (progressDocument.isObject()) {
            const QJsonObject progressObject = progressDocument.object();
            for (auto it = progressObject.constBegin();
                 it != progressObject.constEnd(); ++it) {
                const QJsonObject entry = it.value().toObject();
                progressByLanguage.insert(it.key(), QVariantMap{
                    {QStringLiteral("percent"), entry.value(QStringLiteral("percent")).toInt()},
                    {QStringLiteral("translated"), entry.value(QStringLiteral("translated")).toInt()},
                    {QStringLiteral("total"), entry.value(QStringLiteral("total")).toInt()}
                });
            }
        }
    }

    QVariantList options;

    QVariantMap systemOption;
    systemOption.insert(QStringLiteral("code"), QString());
    systemOption.insert(QStringLiteral("label"), tr("System default"));
    systemOption.insert(QStringLiteral("percent"), -1);
    options.append(systemOption);

    QVariantMap englishOption;
    englishOption.insert(QStringLiteral("code"), QStringLiteral("en_AU"));
    englishOption.insert(QStringLiteral("label"), tr("English (Australian)"));
    englishOption.insert(QStringLiteral("percent"), 100);
    options.append(englishOption);

    const QDir directory(translationsDirectory);
    const QStringList catalogues = directory.entryList(
        QStringList() << QStringLiteral("qml_*.qm"),
        QDir::Files,
        QDir::Name
    );

    for (const QString &fileName : catalogues) {
        QString code = fileName;
        code.remove(QStringLiteral("qml_"));
        code.chop(3); // .qm
        if (code.isEmpty() || code == QStringLiteral("en")
            || code == QStringLiteral("en_AU"))
            continue;

        const QLocale locale(code);
        if (locale.language() == QLocale::C)
            continue;

        QVariantMap option;
        option.insert(QStringLiteral("code"), code);

        QString label = locale.nativeLanguageName();
        if (label.isEmpty())
            label = code;
        if (!label.isEmpty())
            label[0] = label.at(0).toUpper();
        if (locale.country() != QLocale::AnyCountry) {
            const QString country = QLocale::countryToString(locale.country());
            if (!country.isEmpty())
                label += QStringLiteral(" (") + country + QLatin1Char(')');
        }
        const int percent = qBound(
            0,
            progressByLanguage.value(code).toMap()
                .value(QStringLiteral("percent"), 0).toInt(),
            100
        );
        option.insert(QStringLiteral("percent"), percent);
        option.insert(QStringLiteral("label"), label);
        options.append(option);
    }

    m_languageOptions = options;
    emit languageOptionsChanged();
}

bool TranslationManager::setLanguage(
    const QString &language,
    const QString &translationsDirectory)
{
    QString directory = QUrl(translationsDirectory).toLocalFile();
    if (directory.isEmpty())
        directory = translationsDirectory;
    directory = QDir::cleanPath(directory);

    const QLocale locale = language.isEmpty()
        ? QLocale::system()
        : QLocale(language);

    // Resolve the catalogue before touching the active translator. Comparing
    // the resolved catalogue, rather than the requested setting, means
    // "System default" and "English" are equivalent on an English device.
    QString cataloguePath;
    const QString localeName = locale.name();
    if (locale.language() == QLocale::English) {
        // Load the explicit English catalogue instead of relying solely on
        // source strings. This makes an English selection take precedence
        // over any other installed translator (including a system-locale
        // translator) and ensures switching from another language restores
        // the English text consistently.
        const QString englishCatalogue = QDir(directory).filePath(
            QStringLiteral("qml_en.qm")
        );
        if (QFileInfo::exists(englishCatalogue))
            cataloguePath = QFileInfo(englishCatalogue).absoluteFilePath();
    } else {
        const QString specificCatalogue = QDir(directory).filePath(
            QStringLiteral("qml_") + localeName + QStringLiteral(".qm")
        );

        if (QFileInfo::exists(specificCatalogue)) {
            cataloguePath = QFileInfo(specificCatalogue).absoluteFilePath();
        } else if (localeName.contains(QLatin1Char('_'))) {
            const QString languageCode = localeName.section(
                QLatin1Char('_'), 0, 0
            );
            const QString fallbackCatalogue = QDir(directory).filePath(
                QStringLiteral("qml_") + languageCode + QStringLiteral(".qm")
            );
            if (QFileInfo::exists(fallbackCatalogue))
                cataloguePath = QFileInfo(fallbackCatalogue).absoluteFilePath();
        }
    }

    bool loaded = false;
    bool translationStateChanged = false;

    // Keep the current translator installed when the effective catalogue is
    // unchanged. In particular, do not retranslate the entire QML engine
    // when switching between System default and Australian English, which use source English.
    if (cataloguePath == m_activeCatalogue && m_translatorInstalled) {
        loaded = true;
    } else if (cataloguePath != m_activeCatalogue) {
        const bool hadTranslator = m_translatorInstalled;
        if (hadTranslator) {
            QCoreApplication::removeTranslator(&m_translator);
            m_translatorInstalled = false;
        }
        m_activeCatalogue.clear();

        if (!cataloguePath.isEmpty() && QCoreApplication::instance()
            && m_translator.load(cataloguePath)) {
            QCoreApplication::installTranslator(&m_translator);
            m_translatorInstalled = true;
            m_activeCatalogue = cataloguePath;
            loaded = true;
        }

        // A failed catalogue load does not count as a translation change
        // unless it caused an existing translator to be removed.
        translationStateChanged = hadTranslator || m_translatorInstalled;
    }

    const QString requestedLanguage = language.isEmpty()
        ? QStringLiteral("system")
        : language;
    const bool requestedLanguageChanged =
        m_activeLanguage != requestedLanguage;
    m_activeLanguage = requestedLanguage;

    // Rebuild the dropdown model only when its translated labels may have
    // changed, or when it has not yet been populated. Re-emitting
    // languageOptionsChanged for a simple preference change (for example
    // System -> English) can reset OptionSelector while it handles a click.
    if (translationStateChanged || m_languageOptions.isEmpty())
        rebuildLanguageOptions(directory);

    if (translationStateChanged) {
        if (QQmlEngine *engine = qmlEngine(this))
            engine->retranslate();
    }

    if (requestedLanguageChanged)
        emit languageChanged();

    qInfo() << "ASTRO_I18N: requested language" << m_activeLanguage
            << "resolved locale" << locale.name()
            << "catalogue loaded" << loaded
            << "translation state changed" << translationStateChanged
            << "directory" << directory;

    return language.isEmpty()
        || locale.language() == QLocale::English
        || loaded;
}

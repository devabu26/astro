# Translating Astro

Astro uses two translation systems:

- **Qt Linguist (`.ts` / `.qm`)** for QML interface text.
- **gettext (`.po` / `.mo`)** for desktop-entry metadata and existing gettext strings.

The English UI text is the source language. New user-visible QML strings should be wrapped in `qsTr()` (or `qsTranslate()` when an explicit context is needed). Do not wrap protocol values, identifiers, filenames, user-generated content, debug output, or other data that must remain unchanged.

## Extracting QML strings

Install the Qt 5 Linguist tools, then run:

```sh
cmake --build build --target update-qml-translations
```

This updates `translations/qml_en.ts` with strings marked for translation. Review the catalogue before committing it. Keep source locations and translator comments where they help explain context.

## Adding a language

1. Copy `translations/qml_en.ts` to `translations/qml_<locale>.ts`, using a Qt locale name such as `qml_es.ts` or `qml_pt_BR.ts`.
2. Set the catalogue's `language` attribute to that locale.
3. Translate each `<translation>` entry while preserving placeholders such as `%1`, `%2`, and rich-text markup.
4. Commit the `.ts` file. CMake compiles all `translations/qml_*.ts` files into `.qm` files and installs them beside the QML application.

For example, after creating `translations/qml_es.ts`, Qt Linguist can be used to edit it:

```sh
linguist translations/qml_es.ts
```

## Runtime selection

Qt loads the matching QML catalogue for the system locale before the first screen is created. On Ubuntu Touch this uses qmlscene's standard `qml/i18n/qml_<locale>.qm` lookup; the desktop launcher installs a `QTranslator` before loading `Main.qml`. If no matching catalogue exists, Qt displays the original English source text.

The in-app language preference is not yet wired to the translator. Until the language manager and restart/retranslation flow are implemented, the system locale is the active language. Do not present the existing stored language setting as a working language selector.

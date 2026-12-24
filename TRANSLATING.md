# Translating Astro

Astro uses two translation systems:

- **Qt Linguist (`.ts` / `.qm`)** for QML interface text and C++ backend messages.
- **gettext (`.po` / `.mo`)** for desktop-entry metadata and existing gettext strings.

The English UI text is the source language. New user-visible QML strings should use `qsTranslate()` with a stable, intentional context. Do not use a component filename as the long-term context for strings in reusable or extracted pages. Keep the context tied to the feature or page that owns the wording, so moving QML between files does not invalidate translations. For example, General settings strings use `qsTranslate("SettingsPage", "...")` even though their implementation lives in `GeneralSettingsPage.qml`. New user-visible C++ strings in `QObject`-derived classes should use `tr()`. Do not translate protocol values, identifiers, filenames, user-generated content, debug output, or other data that must remain unchanged.

## Extracting QML and C++ strings

Install the Qt 5 Linguist tools, then run the Qt 5 Linguist extractor from the repository root:

```sh
lupdate -recursive qml \
    backend/QMLBackend/*.cpp \
    backend/StorageWorker/*.cpp \
    backend/notifications/*.cpp \
    -locations relative -ts translations/qml_*.ts
```

On Fedora, the executable may be named `lupdate-qt5`; use that name if `lupdate` is not available. The Qt 5 Linguist tools can be installed with `sudo dnf install qt5-linguist`.

Alternatively, after configuring a CMake build directory, run:

```sh
cmake --build <build-directory> --target update-translations
```

The existing `update-qml-translations` target remains available as an alias. The build runs extraction against every `translations/qml_*.ts` catalogue, adding new entries to each language while preserving matching translations. New entries in non-English catalogues are marked unfinished for translators to complete. Review the updated catalogues before committing them. Keep source locations and translator comments where they help explain context.

## Stable QML translation contexts

All user-visible QML and JavaScript strings must use `qsTranslate()` with an explicit context. Do not introduce new `qsTr()` calls.

- Choose a context that identifies the feature or component owning the wording.
- Treat the context as a stable translation identifier, not as a disposable implementation detail.
- Once a context is used in a released catalogue, keep it unchanged when moving code between files, extracting components, or renaming files.
- When extracting a section from an existing page, retain the original page context unless the extracted component is intended to own a separate translation context.
- Keep the source text unchanged when moving it. If wording genuinely changes, update the source entry and review translations normally.

The existing QML sources now use explicit contexts throughout. The General settings page deliberately retains the `SettingsPage` context after extraction, so existing translations remain associated with the same entries.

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

Astro starts in the system locale by default. The General settings page offers **System default** and English, plus every locale for which a `qml_<locale>.qm` catalogue is packaged. The selected override is persisted in the existing General preferences; selecting System default clears the override and follows the device locale again.

The runtime `TranslationManager` loads the selected catalogue and asks the QML engine to retranslate existing bindings, so changing language does not require an application restart. If no catalogue exists for the selected locale, Astro safely falls back to the original English source strings.

Only strings marked with `qsTr()` or `qsTranslate()` are extracted. The language selector and catalogue pipeline are in place, but the wider QML interface still needs its user-visible strings migrated before translations can cover the whole application.


## Rust errors and the Qt translation boundary

Rust does not maintain a separate translation catalogue. It returns errors through the FFI as a JSON envelope:

```json
{
  "code": "matrix.room_not_found",
  "detail": "Optional technical diagnostic"
}
```

- `code` is a stable, language-independent identifier. Use lowercase, namespaced identifiers such as `matrix.room_not_found` or `storage.invalid_passphrase`; never use translated text as an identifier.
- `detail` is optional technical context. Do not rely on it as the user-facing message.
- Rust FFI code should use `set_error_with_code(error_out, code, detail)` or a domain-specific classifier. All Rust FFI error-producing call sites now use stable codes; no Rust FFI call site emits `rust.legacy`.
- Matrix FFI boundaries preserve the established `No active Matrix session` and `Matrix room not found: ...` classifications. Other operation failures are assigned stable domain codes for media, rooms, messaging, MatrixRTC, devices, verification, account, push notifications, room cache, and session operations.
- Domain-level C++ messages are translated without displaying raw SDK diagnostics. Technical detail remains in the FFI envelope for diagnostics and must not become a user-facing translation string.
- Storage open errors use `set_storage_error()`; known missing-input cases have dedicated `storage.*` codes, while SDK open failures use `storage.open_failed` and retain their diagnostic as detail. Do not label an SDK failure as an incorrect passphrase unless the underlying API can distinguish that condition reliably.
- Login validation uses `auth.login_fields_required`; authentication failures use `auth.login_failed` with the diagnostic retained as detail.
- Session restore distinguishes missing credentials, a missing Matrix store, an incorrect passphrase or damaged session file, and session decryption/restore failures. Do not collapse these into a generic storage-open error.
- Room-key transfer validation and failures use `keys.export_*` and `keys.import_*` codes. A missing Matrix session retains the shared `matrix.session_missing` classification.
- C++ StorageWorker code should pass FFI errors through `rustErrorToQString()`. Every stable code must have user-facing wording in `RustError.cpp` using `QCoreApplication::translate("RustErrors", "...")`.
- `update-translations` extracts `RustErrors` strings from `backend/StorageWorker/RustError.cpp` into the same `translations/qml_en.ts` catalogue used by QML.
- Keep Matrix event types, identifiers, protocol values, debug logs, and raw SDK diagnostics out of the translation catalogue.

The C++ helper accepts structured envelopes and legacy plain-text errors for compatibility with older producers. Current Rust FFI call sites emit structured envelopes. Unknown codes preserve their diagnostic detail as a safe fallback. Runtime language changes are handled by the same Qt Linguist catalogue as QML and the rest of C++.

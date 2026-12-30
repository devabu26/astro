cmake_minimum_required(VERSION 3.5.0)
project(astro VERSION 1.6.0 LANGUAGES C CXX)

# Automatically create moc files
# Clickable supplies ARCH_RUST for Ubuntu Touch cross-builds. Native desktop
# builds deliberately avoid the Mir client development dependency.
# Clickable may expose ARCH_RUST to both device and desktop commands.
# Only select the Ubuntu Touch build when CMake is actually targeting ARM64;
# native x86_64 desktop builds must use the host ONNX Runtime archive.
if(CMAKE_C_COMPILER MATCHES "aarch64"
   OR (DEFINED ENV{ARCH_RUST} AND NOT "$ENV{ARCH_RUST}" STREQUAL ""
       AND (CMAKE_CROSSCOMPILING OR CMAKE_SYSTEM_PROCESSOR MATCHES "^(aarch64|arm64)$")))
    set(ASTRO_PLATFORM_UBUNTU_TOUCH ON)
    find_package(PkgConfig REQUIRED)
    pkg_check_modules(MIR1CLIENT REQUIRED mir1client)
    pkg_check_modules(PULSEAUDIO REQUIRED libpulse)
else()
    set(ASTRO_PLATFORM_UBUNTU_TOUCH OFF)
endif()

# The NSFW classifier currently samples animated GIFs only.
find_package(PkgConfig REQUIRED)
pkg_check_modules(POPPLER REQUIRED IMPORTED_TARGET poppler-qt5)

if(ASTRO_PLATFORM_UBUNTU_TOUCH)
    link_directories(${MIR1CLIENT_LIBRARY_DIRS} ${PULSEAUDIO_LIBRARY_DIRS})
endif()
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)

set(DESKTOP_FILE_NAME ${PROJECT_NAME}.desktop)

# Expose the selected platform to QML components.
if(ASTRO_PLATFORM_UBUNTU_TOUCH)
    set(ASTRO_DESKTOP_BUILD false)
else()
    set(ASTRO_DESKTOP_BUILD true)
endif()

if(ASTRO_PLATFORM_UBUNTU_TOUCH)
    execute_process(
        COMMAND dpkg-architecture -qDEB_HOST_MULTIARCH
        OUTPUT_VARIABLE ARCH_TRIPLET
        OUTPUT_STRIP_TRAILING_WHITESPACE
    )
    set(QT_IMPORTS_DIR "lib/${ARCH_TRIPLET}")
    set(DATA_DIR "/")
    configure_file(manifest.json.in ${CMAKE_CURRENT_BINARY_DIR}/manifest.json)
else()
    include(GNUInstallDirs)
    set(QT_IMPORTS_DIR "${CMAKE_INSTALL_LIBDIR}/qt5/qml")
    set(DATA_DIR "${CMAKE_INSTALL_DATADIR}/astro/")
endif()

# Dependency and toolchain metadata shown in About > Developer Information.
file(STRINGS "${CMAKE_CURRENT_SOURCE_DIR}/backend/astro-core/Cargo.toml" ASTRO_CARGO_PACKAGE_LINE REGEX "^version = ")
file(STRINGS "${CMAKE_CURRENT_SOURCE_DIR}/backend/astro-core/Cargo.toml" ASTRO_MATRIX_SDK_LINE REGEX "^matrix-sdk = ")
file(STRINGS "${CMAKE_CURRENT_SOURCE_DIR}/backend/astro-core/Cargo.toml" ASTRO_LIVEKIT_LINE REGEX "^livekit = ")
file(STRINGS "${CMAKE_CURRENT_SOURCE_DIR}/backend/astro-core/Cargo.toml" ASTRO_LIVEKIT_SIGNALING_LINE REGEX "^livekit-signaling = ")
string(REGEX MATCH "\"([^\"]+)\"" _ "${ASTRO_CARGO_PACKAGE_LINE}")
set(ASTRO_RUST_BACKEND_VERSION "${CMAKE_MATCH_1}")
string(REGEX MATCH "matrix-sdk-([0-9]+[.][0-9]+[.][0-9]+)" _ "${ASTRO_MATRIX_SDK_LINE}")
set(ASTRO_MATRIX_SDK_VERSION "${CMAKE_MATCH_1}")
string(REGEX MATCH "([0-9]+[.][0-9]+[.][0-9]+)" _ "${ASTRO_LIVEKIT_LINE}")
set(ASTRO_LIVEKIT_VERSION "${CMAKE_MATCH_1}")
string(REGEX MATCH "([0-9]+[.][0-9]+[.][0-9]+)" _ "${ASTRO_LIVEKIT_SIGNALING_LINE}")
set(ASTRO_LIVEKIT_SIGNALING_VERSION "${CMAKE_MATCH_1}")
if(NOT ASTRO_MATRIX_SDK_VERSION OR NOT ASTRO_LIVEKIT_VERSION OR NOT ASTRO_LIVEKIT_SIGNALING_VERSION)
    message(FATAL_ERROR "Could not derive dependency versions for Developer Information")
endif()
execute_process(COMMAND git rev-parse --short=12 HEAD WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}" OUTPUT_VARIABLE ASTRO_GIT_COMMIT OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
if(NOT ASTRO_GIT_COMMIT)
    set(ASTRO_GIT_COMMIT "unavailable")
endif()
execute_process(COMMAND rustc --version OUTPUT_VARIABLE ASTRO_RUSTC_VERSION OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
if(NOT ASTRO_RUSTC_VERSION)
    set(ASTRO_RUSTC_VERSION "unavailable")
endif()
if(NOT CMAKE_BUILD_TYPE)
    set(ASTRO_BUILD_TYPE "Unspecified")
else()
    set(ASTRO_BUILD_TYPE "${CMAKE_BUILD_TYPE}")
endif()
set(ASTRO_CXX_COMPILER "${CMAKE_CXX_COMPILER_ID} ${CMAKE_CXX_COMPILER_VERSION}")

# Generate QML-readable application version information.
file(MAKE_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/generated-qml")

configure_file(
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/BuildInfo.js.in"
    "${CMAKE_CURRENT_BINARY_DIR}/generated-qml/BuildInfo.js"
    @ONLY
)

install(
    FILES "${CMAKE_CURRENT_BINARY_DIR}/generated-qml/BuildInfo.js"
    DESTINATION "${DATA_DIR}qml"
)
if(ASTRO_PLATFORM_UBUNTU_TOUCH)
    install(FILES ${CMAKE_CURRENT_BINARY_DIR}/manifest.json DESTINATION ${CMAKE_INSTALL_PREFIX})
    install(FILES ${PROJECT_NAME}.apparmor DESTINATION ${DATA_DIR})

    # Ubuntu Touch push notification helper
    install(PROGRAMS backend/notifications/pushexec DESTINATION ${DATA_DIR})
    install(FILES backend/notifications/push.json DESTINATION ${DATA_DIR})
    install(FILES backend/notifications/push-apparmor.json DESTINATION ${DATA_DIR})
    install(FILES content-hub.json DESTINATION ${DATA_DIR})

    # Translations and the Lomiri desktop launcher are part of the Clickable package.
    file(GLOB_RECURSE I18N_SRC_FILES RELATIVE ${CMAKE_CURRENT_SOURCE_DIR}/po qml/*.qml qml/*.js)
    list(APPEND I18N_SRC_FILES ${DESKTOP_FILE_NAME}.in.h)

    find_program(INTLTOOL_MERGE intltool-merge)
    find_program(INTLTOOL_EXTRACT intltool-extract)
    if(NOT INTLTOOL_MERGE OR NOT INTLTOOL_EXTRACT)
        message(FATAL_ERROR "The Ubuntu Touch build requires intltool")
    endif()

    add_custom_target(${DESKTOP_FILE_NAME} ALL
        COMMENT "Merging translations into ${DESKTOP_FILE_NAME}..."
        COMMAND LC_ALL=C ${INTLTOOL_MERGE} -d -u ${CMAKE_SOURCE_DIR}/po ${CMAKE_SOURCE_DIR}/${DESKTOP_FILE_NAME}.in ${DESKTOP_FILE_NAME}
        COMMAND sed -i 's/${PROJECT_NAME}-//g' ${CMAKE_CURRENT_BINARY_DIR}/${DESKTOP_FILE_NAME}
    )
    install(FILES ${CMAKE_CURRENT_BINARY_DIR}/${DESKTOP_FILE_NAME} DESTINATION ${DATA_DIR})
    add_subdirectory(po)
else()
    configure_file(
        "${CMAKE_CURRENT_SOURCE_DIR}/astro-linux.desktop.in"
        "${CMAKE_CURRENT_BINARY_DIR}/${DESKTOP_FILE_NAME}"
        @ONLY
    )
    install(FILES ${CMAKE_CURRENT_BINARY_DIR}/${DESKTOP_FILE_NAME}
        DESTINATION "${CMAKE_INSTALL_DATADIR}/applications")
endif()

# The bundled fonts are compiled into AstroBackend through Qt resources.
# Keep their licence and attribution files in assets, but do not install a
# second copy of the font binaries alongside the embedded resources.
install(DIRECTORY assets DESTINATION ${DATA_DIR}
    PATTERN "*.ttf.b64" EXCLUDE
    PATTERN "NotoColorEmoji.ttf" EXCLUDE
)

# ONNX Runtime is bundled from Microsoft's official CPU release. Select the
# target architecture (Ubuntu Touch Click builds use ARCH_RUST=aarch64...).
set(ASTRO_ORT_VERSION "1.32.0")
if(ASTRO_PLATFORM_UBUNTU_TOUCH)
    set(ASTRO_ORT_ARCH "aarch64")
    set(ASTRO_ORT_SHA256 "81a46251dd90da4122f4b9ceb4433f836fbc79ee1eddffca7c09033af81a1939")
elseif(CMAKE_SYSTEM_PROCESSOR MATCHES "^(aarch64|arm64)$")
    set(ASTRO_ORT_ARCH "aarch64")
    set(ASTRO_ORT_SHA256 "81a46251dd90da4122f4b9ceb4433f836fbc79ee1eddffca7c09033af81a1939")
elseif(CMAKE_SYSTEM_PROCESSOR MATCHES "^(x86_64|amd64|AMD64)$")
    set(ASTRO_ORT_ARCH "x64")
    set(ASTRO_ORT_SHA256 "bb169b7e374731730d2ae406fb39de7be4b315f413a9132efe896261c31bb503")
else()
    message(FATAL_ERROR "No pinned ONNX Runtime CPU archive for ${CMAKE_SYSTEM_PROCESSOR}")
endif()
set(ASTRO_ORT_ARCHIVE "${CMAKE_CURRENT_BINARY_DIR}/onnxruntime-${ASTRO_ORT_ARCH}-${ASTRO_ORT_VERSION}.tgz")
set(ASTRO_ORT_ROOT "${CMAKE_CURRENT_BINARY_DIR}/onnxruntime-linux-${ASTRO_ORT_ARCH}-${ASTRO_ORT_VERSION}")
set(ASTRO_ORT_URL
    "https://github.com/microsoft/onnxruntime/releases/download/v${ASTRO_ORT_VERSION}/onnxruntime-linux-${ASTRO_ORT_ARCH}-${ASTRO_ORT_VERSION}.tgz")
if(NOT EXISTS "${ASTRO_ORT_ARCHIVE}")
    file(DOWNLOAD "${ASTRO_ORT_URL}" "${ASTRO_ORT_ARCHIVE}"
        EXPECTED_HASH "SHA256=${ASTRO_ORT_SHA256}"
        TLS_VERIFY ON SHOW_PROGRESS STATUS ASTRO_ORT_DOWNLOAD_STATUS)
    list(GET ASTRO_ORT_DOWNLOAD_STATUS 0 ASTRO_ORT_DOWNLOAD_CODE)
    if(NOT ASTRO_ORT_DOWNLOAD_CODE EQUAL 0)
        list(GET ASTRO_ORT_DOWNLOAD_STATUS 1 ASTRO_ORT_DOWNLOAD_MESSAGE)
        message(FATAL_ERROR "Could not download pinned ONNX Runtime: ${ASTRO_ORT_DOWNLOAD_MESSAGE}")
    endif()
else()
    file(SHA256 "${ASTRO_ORT_ARCHIVE}" ASTRO_ORT_ARCHIVE_SHA256)
    if(NOT ASTRO_ORT_ARCHIVE_SHA256 STREQUAL ASTRO_ORT_SHA256)
        message(FATAL_ERROR "ONNX Runtime archive checksum mismatch")
    endif()
endif()
if(NOT EXISTS "${ASTRO_ORT_ROOT}/include/onnxruntime_cxx_api.h")
    file(MAKE_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/onnxruntime-extract")
    execute_process(COMMAND ${CMAKE_COMMAND} -E tar xzf "${ASTRO_ORT_ARCHIVE}"
        WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/onnxruntime-extract"
        RESULT_VARIABLE ASTRO_ORT_EXTRACT_RESULT)
    if(NOT ASTRO_ORT_EXTRACT_RESULT EQUAL 0)
        message(FATAL_ERROR "Could not extract ONNX Runtime archive")
    endif()
    set(ASTRO_ORT_ROOT "${CMAKE_CURRENT_BINARY_DIR}/onnxruntime-extract/onnxruntime-linux-${ASTRO_ORT_ARCH}-${ASTRO_ORT_VERSION}")
endif()
set(ASTRO_ORT_LIBRARY "${ASTRO_ORT_ROOT}/lib/libonnxruntime.so.${ASTRO_ORT_VERSION}")
if(NOT EXISTS "${ASTRO_ORT_LIBRARY}")
    message(FATAL_ERROR "ONNX Runtime shared library was not found at ${ASTRO_ORT_LIBRARY}")
endif()

# Yahoo OpenNSFW ONNX model. Fetch the immutable upstream model release at
# configure time and verify its published SHA-256 before it can enter a Click.
# The binary is installed as an application asset; no first-run network access
# or per-user model download is required.
set(ASTRO_NSFW_MODEL_DIR "${CMAKE_CURRENT_BINARY_DIR}/nsfw-model")
set(ASTRO_NSFW_MODEL_FILE "${ASTRO_NSFW_MODEL_DIR}/open-nsfw.onnx")
set(ASTRO_NSFW_MODEL_URL
    "https://github.com/gawryco/opennsfw-onnx/releases/download/model-v1/open-nsfw.onnx")
set(ASTRO_NSFW_MODEL_SHA256
    "864bb37bf8863564b87eb330ab8c785a79a773f4e7c43cb96db52ed8611305fa")
file(MAKE_DIRECTORY "${ASTRO_NSFW_MODEL_DIR}")
if(EXISTS "${ASTRO_NSFW_MODEL_FILE}")
    file(SHA256 "${ASTRO_NSFW_MODEL_FILE}" ASTRO_NSFW_MODEL_ACTUAL_SHA256)
else()
    file(DOWNLOAD "${ASTRO_NSFW_MODEL_URL}" "${ASTRO_NSFW_MODEL_FILE}"
        EXPECTED_HASH "SHA256=${ASTRO_NSFW_MODEL_SHA256}"
        TLS_VERIFY ON
        SHOW_PROGRESS
        STATUS ASTRO_NSFW_MODEL_DOWNLOAD_STATUS
    )
    list(GET ASTRO_NSFW_MODEL_DOWNLOAD_STATUS 0 ASTRO_NSFW_MODEL_DOWNLOAD_CODE)
    if(NOT ASTRO_NSFW_MODEL_DOWNLOAD_CODE EQUAL 0)
        list(GET ASTRO_NSFW_MODEL_DOWNLOAD_STATUS 1 ASTRO_NSFW_MODEL_DOWNLOAD_MESSAGE)
        message(FATAL_ERROR "Could not download the pinned OpenNSFW model: ${ASTRO_NSFW_MODEL_DOWNLOAD_MESSAGE}")
    endif()
    set(ASTRO_NSFW_MODEL_ACTUAL_SHA256 "${ASTRO_NSFW_MODEL_SHA256}")
endif()
if(NOT ASTRO_NSFW_MODEL_ACTUAL_SHA256 STREQUAL ASTRO_NSFW_MODEL_SHA256)
    message(FATAL_ERROR
        "OpenNSFW model checksum mismatch: expected ${ASTRO_NSFW_MODEL_SHA256}, got ${ASTRO_NSFW_MODEL_ACTUAL_SHA256}")
endif()
install(FILES "${ASTRO_NSFW_MODEL_FILE}"
    DESTINATION "${DATA_DIR}assets/models")
install(DIRECTORY qml DESTINATION ${DATA_DIR})
install(FILES README.md LICENSE THIRD_PARTY_NOTICES.md SUPPORT.md DESTINATION ${DATA_DIR})

# Make source files visible in qtcreator
file(GLOB_RECURSE PROJECT_SRC_FILES
    RELATIVE ${CMAKE_CURRENT_SOURCE_DIR}
    qml/*.qml
    qml/*.js
    src/*
    *.json
    *.json.in
    *.apparmor
    *.desktop.in
)

add_custom_target(${PROJECT_NAME}_FILES ALL SOURCES ${PROJECT_SRC_FILES})


# Astro C++ QML backend
find_package(Qt5 5.12 REQUIRED COMPONENTS Core Gui Qml Quick DBus Multimedia Network)

# Qt Linguist handles QML and C++ runtime strings independently of the
# existing gettext catalogue used for desktop-entry metadata.
find_package(Qt5LinguistTools REQUIRED)
# Pick up translation catalogues when they are added to the repository.
# CONFIGURE_DEPENDS makes CMake reconfigure when the catalogue set changes.
file(GLOB ASTRO_QML_TS_FILES CONFIGURE_DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/translations/qml_*.ts")
if(ASTRO_QML_TS_FILES)
    qt5_add_translation(ASTRO_QML_QM_FILES ${ASTRO_QML_TS_FILES})

    # Derive completion percentages from the same TS catalogues used to
    # compile the runtime QM files. Keep the metadata beside those catalogues.
    find_package(Python3 REQUIRED COMPONENTS Interpreter)
    set(ASTRO_TRANSLATION_PROGRESS_DIR "${CMAKE_CURRENT_BINARY_DIR}/generated-qml/i18n")
    set(ASTRO_TRANSLATION_PROGRESS_FILE
        "${ASTRO_TRANSLATION_PROGRESS_DIR}/translation-progress.json")
    add_custom_command(
        OUTPUT "${ASTRO_TRANSLATION_PROGRESS_FILE}"
        COMMAND ${CMAKE_COMMAND} -E make_directory "${ASTRO_TRANSLATION_PROGRESS_DIR}"
        COMMAND ${Python3_EXECUTABLE}
            "${CMAKE_CURRENT_SOURCE_DIR}/tools/generate_translation_progress.py"
            --directory "${CMAKE_CURRENT_SOURCE_DIR}/translations"
            --output "${ASTRO_TRANSLATION_PROGRESS_FILE}"
        DEPENDS ${ASTRO_QML_TS_FILES}
            "${CMAKE_CURRENT_SOURCE_DIR}/tools/generate_translation_progress.py"
        COMMENT "Generating Qt translation completion metadata"
        VERBATIM
    )
    add_custom_target(astro_translation_progress ALL
        DEPENDS "${ASTRO_TRANSLATION_PROGRESS_FILE}")
    if(ASTRO_PLATFORM_UBUNTU_TOUCH)
        install(FILES "${ASTRO_TRANSLATION_PROGRESS_FILE}"
            DESTINATION "${DATA_DIR}qml/i18n")
    else()
        install(FILES "${ASTRO_TRANSLATION_PROGRESS_FILE}"
            DESTINATION "${CMAKE_INSTALL_DATADIR}/astro/qml/i18n")
    endif()

    # qt5_add_translation() creates build rules, but install(FILES) alone does
    # not guarantee those outputs are built by Clickable's install target.
    # Make the catalogues an explicit build dependency of AstroBackend so
    # they exist before CMake starts installing the Click package.
    add_custom_target(astro_qm_translations ALL
        DEPENDS ${ASTRO_QML_QM_FILES})
    if(TARGET update-qml-translations)
        add_dependencies(astro_qm_translations update-qml-translations)
    endif()

    if(ASTRO_PLATFORM_UBUNTU_TOUCH)
        set(ASTRO_QML_TRANSLATION_INSTALL_DIR "${DATA_DIR}qml/i18n")
    else()
        set(ASTRO_QML_TRANSLATION_INSTALL_DIR
            "${CMAKE_INSTALL_DATADIR}/astro/qml/i18n")
    endif()
    install(FILES ${ASTRO_QML_QM_FILES}
        DESTINATION "${ASTRO_QML_TRANSLATION_INSTALL_DIR}")
endif()

# Keep implicit QML translation contexts out of the codebase. This check
# runs on every build, even when Qt Linguist's lupdate executable is absent.
add_custom_target(check-qml-translation-contexts ALL
    COMMAND "${CMAKE_COMMAND}"
        -P "${CMAKE_CURRENT_SOURCE_DIR}/tools/check_qml_translation_contexts.cmake"
    WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
    COMMENT "Checking for implicit QML translation contexts")

# Refresh the source catalogue after adding qsTranslate() in QML or tr() in C++.
find_program(ASTRO_LUPDATE_EXECUTABLE NAMES lupdate lupdate-qt5)
if(ASTRO_LUPDATE_EXECUTABLE AND ASTRO_QML_TS_FILES)
    file(GLOB_RECURSE ASTRO_QML_TRANSLATION_SOURCES CONFIGURE_DEPENDS
        "${CMAKE_CURRENT_SOURCE_DIR}/qml/*.qml"
        "${CMAKE_CURRENT_SOURCE_DIR}/qml/*.js")
    file(GLOB_RECURSE ASTRO_CPP_TRANSLATION_SOURCES CONFIGURE_DEPENDS
        "${CMAKE_CURRENT_SOURCE_DIR}/backend/QMLBackend/*.cpp"
        "${CMAKE_CURRENT_SOURCE_DIR}/backend/StorageWorker/*.cpp"
        "${CMAKE_CURRENT_SOURCE_DIR}/backend/notifications/*.cpp")
    # Refresh every Qt Linguist catalogue on each build before compiling
    # the QM files. lupdate adds new source entries to each locale while
    # preserving existing translations that still match their context/source.
    add_custom_target(update-qml-translations ALL
        COMMAND "${ASTRO_LUPDATE_EXECUTABLE}"
            ${ASTRO_QML_TRANSLATION_SOURCES}
            ${ASTRO_CPP_TRANSLATION_SOURCES}
            -recursive
            -locations relative
            -ts ${ASTRO_QML_TS_FILES}
        WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
        COMMENT "Refreshing Qt translation catalogues")
    # The progress metadata must be generated after lupdate has populated any
    # newly added catalogue (notably the source-English qml_en.ts seed).
    if(TARGET astro_translation_progress)
        add_dependencies(astro_translation_progress update-qml-translations)
    endif()
    add_custom_target(update-translations DEPENDS update-qml-translations)
    add_dependencies(update-qml-translations check-qml-translation-contexts)
endif()

if(ASTRO_PLATFORM_UBUNTU_TOUCH)
    # Keep all Mir client calls in a short-lived child process. QtUbuntu's
    # application process only receives raw frames over the helper's pipe.
    add_executable(astro-screenshare-helper
        backend/StorageWorker/ScreenShareCaptureHelper.cpp
    )
    target_include_directories(astro-screenshare-helper PRIVATE ${MIR1CLIENT_INCLUDE_DIRS})
    target_link_libraries(astro-screenshare-helper PRIVATE Qt5::Core ${MIR1CLIENT_LIBRARIES})
    install(TARGETS astro-screenshare-helper RUNTIME DESTINATION ${DATA_DIR})
endif()
add_library(AstroBackend MODULE
    backend/QMLBackend/Backend.cpp
    backend/QMLBackend/NetworkDiagnostics.cpp
    backend/QMLBackend/NetworkDiagnostics.h
    backend/QMLBackend/ThemeManager.cpp
    backend/QMLBackend/TranslationManager.cpp
    backend/QMLBackend/GlobalClickMonitor.cpp
    backend/QMLBackend/RenderLifecycleMonitor.cpp
    backend/QMLBackend/RenderLifecycleMonitor.h
    backend/QMLBackend/GlobalClickMonitor.h
    backend/QMLBackend/ThemeManager.h
    backend/QMLBackend/TranslationManager.h
    backend/QMLBackend/BackendConnections.cpp
    backend/QMLBackend/BackendSecretService.cpp
    backend/QMLBackend/BackendStorage.cpp
    backend/QMLBackend/BackendMatrix.cpp
    backend/QMLBackend/BackendNotifications.cpp
    backend/QMLBackend/BackendMedia.cpp
    backend/QMLBackend/GifNsfwClassifier.cpp
    backend/QMLBackend/GifNsfwClassifier.h
    backend/QMLBackend/BackendRtc.cpp
    backend/QMLBackend/RtcVideoItem.cpp
    backend/QMLBackend/RtcVideoItem.h
    backend/QMLBackend/RtcCameraVideoFilter.cpp
    backend/QMLBackend/NativeAalCamera.cpp
    backend/QMLBackend/NativeAalCamera.h
    backend/QMLBackend/RtcCameraVideoFilter.h
    backend/QMLBackend/Backend.h
    backend/notifications/NotificationManager.cpp
    backend/notifications/NotificationManager.h
    backend/StorageWorker/StorageWorker.cpp
    backend/StorageWorker/StorageWorker.h
    backend/StorageWorker/RustError.cpp
    backend/StorageWorker/RustError.h
    backend/StorageWorker/StorageWorkerNotifications.cpp
    backend/StorageWorker/StorageWorkerMatrix.cpp
    backend/StorageWorker/StorageWorkerRtc.cpp
    backend/StorageWorker/StorageWorkerDevices.cpp
    backend/StorageWorker/StorageWorkerKeys.cpp
    backend/StorageWorker/StorageWorkerMedia.cpp
    backend/astro_core_ffi.h
    backend/plugin.cpp
    backend/plugin.h
    assets/fonts/tinos.qrc
    assets/fonts/pixelify-sans.qrc
    assets/fonts/grenze-gotisch.qrc
    assets/fonts/mountains-of-christmas.qrc
    assets/fonts/noto-color-emoji.qrc
)

# Ensure generated Qt Linguist catalogues exist before the install step.
if(TARGET astro_qm_translations)
    add_dependencies(AstroBackend astro_qm_translations)
endif()
if(TARGET astro_translation_progress)
    add_dependencies(AstroBackend astro_translation_progress)
endif()

if(ASTRO_PLATFORM_UBUNTU_TOUCH)
    target_sources(AstroBackend PRIVATE
        backend/StorageWorker/PulseAudioScreenShareCapture.cpp
        backend/StorageWorker/PulseAudioScreenShareCapture.h
    )
endif()

target_include_directories(AstroBackend PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/backend
    ${CMAKE_CURRENT_SOURCE_DIR}/backend/QMLBackend
)

# Link the bundled ONNX Runtime CPU library. Keep it beside the plugin and
# resolve it relative to the plugin at runtime on both Click and desktop.
target_include_directories(AstroBackend PRIVATE "${ASTRO_ORT_ROOT}/include")
target_link_libraries(AstroBackend PRIVATE "${ASTRO_ORT_LIBRARY}")
if(NOT ASTRO_PLATFORM_UBUNTU_TOUCH)
    target_compile_definitions(AstroBackend PRIVATE
        ASTRO_NSFW_MODEL_INSTALL_PATH="${CMAKE_INSTALL_PREFIX}/${DATA_DIR}assets/models/open-nsfw.onnx")
endif()
set_target_properties(AstroBackend PROPERTIES
    BUILD_RPATH "${ASTRO_ORT_ROOT}/lib"
    INSTALL_RPATH "$ORIGIN"
)
# Use the legacy DT_RPATH so the plugin's bundled ONNX Runtime library
# can be resolved relative to AstroBackend on Ubuntu Touch.
set_property(TARGET AstroBackend APPEND_STRING PROPERTY
    LINK_FLAGS " -Wl,--disable-new-dtags"
)
# The ELF SONAME is libonnxruntime.so.1, which is the name recorded
# in AstroBackend's DT_NEEDED entry. Install the payload once under that
# loader name; installing both the versioned filename and SONAME would put
# two full copies of the same large shared library in every Click package.
install(FILES "${ASTRO_ORT_LIBRARY}"
    DESTINATION "${QT_IMPORTS_DIR}/Astro/Backend"
    RENAME "libonnxruntime.so.1")
# Official Linux archives may include the shared-provider support library.
# Ship it beside ONNX Runtime when present so dynamically loaded EP support
# resolves locally without relying on a system-wide library path.
set(ASTRO_ORT_SHARED_PROVIDERS
    "${ASTRO_ORT_ROOT}/lib/libonnxruntime_providers_shared.so")
if(EXISTS "${ASTRO_ORT_SHARED_PROVIDERS}")
    install(FILES "${ASTRO_ORT_SHARED_PROVIDERS}"
        DESTINATION "${QT_IMPORTS_DIR}/Astro/Backend")
endif()

if(ASTRO_PLATFORM_UBUNTU_TOUCH)
    target_include_directories(AstroBackend PRIVATE ${MIR1CLIENT_INCLUDE_DIRS} ${PULSEAUDIO_INCLUDE_DIRS})
    target_compile_definitions(AstroBackend PRIVATE ASTRO_PLATFORM_UBUNTU_TOUCH)
endif()

# Poppler Qt5 and its core library are not guaranteed to exist on the
# Ubuntu Touch runtime image. Bundle both SONAMEs beside AstroBackend.
if(ASTRO_PLATFORM_UBUNTU_TOUCH)
    foreach(ASTRO_POPPLER_COMPONENT poppler-qt5 poppler)
        find_library(ASTRO_POPPLER_${ASTRO_POPPLER_COMPONENT}_LIBRARY
            NAMES ${ASTRO_POPPLER_COMPONENT}
            HINTS ${POPPLER_LIBRARY_DIRS})
        if(NOT ASTRO_POPPLER_${ASTRO_POPPLER_COMPONENT}_LIBRARY)
            message(FATAL_ERROR "Could not locate Poppler runtime library: ${ASTRO_POPPLER_COMPONENT}")
        endif()
        execute_process(
            COMMAND ${CMAKE_READELF} -d "${ASTRO_POPPLER_${ASTRO_POPPLER_COMPONENT}_LIBRARY}"
            OUTPUT_VARIABLE ASTRO_POPPLER_DYNAMIC_SECTION
            RESULT_VARIABLE ASTRO_POPPLER_READELF_RESULT)
        if(NOT ASTRO_POPPLER_READELF_RESULT EQUAL 0 OR
           NOT ASTRO_POPPLER_DYNAMIC_SECTION MATCHES "SONAME.*\\[(lib${ASTRO_POPPLER_COMPONENT}\\.so\\.[^]]+)\\]")
            message(FATAL_ERROR "Could not determine Poppler SONAME for ${ASTRO_POPPLER_COMPONENT}")
        endif()
        set(ASTRO_POPPLER_SONAME "${CMAKE_MATCH_1}")
        install(FILES "${ASTRO_POPPLER_${ASTRO_POPPLER_COMPONENT}_LIBRARY}"
            DESTINATION "${QT_IMPORTS_DIR}/Astro/Backend"
            RENAME "${ASTRO_POPPLER_SONAME}")
    endforeach()
endif()

target_link_libraries(AstroBackend
    PRIVATE
        Qt5::Core
        Qt5::Qml
        Qt5::Quick
        Qt5::DBus
        Qt5::Gui
        Qt5::Multimedia
        Qt5::Network
        PkgConfig::POPPLER
)

if(ASTRO_PLATFORM_UBUNTU_TOUCH)
    target_link_libraries(AstroBackend PRIVATE ${MIR1CLIENT_LIBRARIES} ${PULSEAUDIO_LIBRARIES})
    target_compile_options(AstroBackend PRIVATE ${PULSEAUDIO_CFLAGS_OTHER})
endif()

install(
    TARGETS AstroBackend
    LIBRARY DESTINATION ${QT_IMPORTS_DIR}/Astro/Backend
)

install(
    FILES backend/qmldir
    DESTINATION ${QT_IMPORTS_DIR}/Astro/Backend
)

if(NOT ASTRO_PLATFORM_UBUNTU_TOUCH)
    find_package(Qt5 5.12 REQUIRED COMPONENTS QuickControls2)
    configure_file(
        "${CMAKE_CURRENT_SOURCE_DIR}/desktop/main.cpp"
        "${CMAKE_CURRENT_BINARY_DIR}/desktop-main.cpp"
        @ONLY
    )
    add_executable(astro
        "${CMAKE_CURRENT_BINARY_DIR}/desktop-main.cpp"
        desktop/DesktopUnits.h
    )
    target_include_directories(astro PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/desktop"
    )
    target_link_libraries(astro PRIVATE
        Qt5::Core
        Qt5::Gui
        Qt5::Qml
        Qt5::Quick
        Qt5::QuickControls2
    )
    install(TARGETS astro RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
    install(DIRECTORY qml/desktop-compat/Lomiri DESTINATION "${CMAKE_INSTALL_DATADIR}/astro/qml/desktop-compat")
    install(FILES assets/logo.svg
        DESTINATION "${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps"
        RENAME astro.svg)
endif()
# Build the Astro Rust core as a static library. Clickable supplies the
# cross-compilation target; native desktop builds use the host architecture.
if(CMAKE_C_COMPILER MATCHES "aarch64")
    set(RUST_TARGET "aarch64-unknown-linux-gnu")
elseif(DEFINED ENV{ARCH_RUST} AND NOT "$ENV{ARCH_RUST}" STREQUAL "")
    set(RUST_TARGET "$ENV{ARCH_RUST}")
else()
    set(RUST_TARGET "${CMAKE_SYSTEM_PROCESSOR}-unknown-linux-gnu")
endif()

if(NOT RUST_TARGET)
    message(FATAL_ERROR "Could not determine the Rust compilation target")
endif()

find_program(CARGO_EXECUTABLE cargo)

if(NOT CARGO_EXECUTABLE)
    message(FATAL_ERROR "Cargo was not found; install the Rust toolchain and Cargo")
endif()

if(ASTRO_PLATFORM_UBUNTU_TOUCH)
    set(ASTRO_ARM64_CLANG_WRAPPER
        "${CMAKE_CURRENT_BINARY_DIR}/astro-clang++-arm64")

    file(WRITE "${ASTRO_ARM64_CLANG_WRAPPER}"
        "#!/bin/sh\n"
        "exec /usr/bin/clang++-23 --target=aarch64-linux-gnu --gcc-toolchain=/usr -fuse-ld=lld \"$@\"\n"
    )
    execute_process(
        COMMAND chmod +x "${ASTRO_ARM64_CLANG_WRAPPER}"
        RESULT_VARIABLE ASTRO_WRAPPER_CHMOD_RESULT
    )
    if(NOT ASTRO_WRAPPER_CHMOD_RESULT EQUAL 0)
        message(FATAL_ERROR "Could not make the ARM64 Clang wrapper executable")
    endif()

    set(RUST_BUILD_ENV
        "HOST_CC=x86_64-linux-gnu-gcc"
        "CXX=/usr/bin/clang++-23"
        "CXX_x86_64_unknown_linux_gnu=/usr/bin/clang++-23"
        "CXX_aarch64_unknown_linux_gnu=${ASTRO_ARM64_CLANG_WRAPPER}"
    )
else()
    # webrtc-sys bundles Chromium's WebRTC build and requires Clang 21+
    # because its hermetic libc++ ABI is not compatible with GCC.
    find_program(ASTRO_HOST_CLANGXX
        NAMES clang++-23 clang++-22 clang++-21 clang++)
    if(NOT ASTRO_HOST_CLANGXX)
        message(FATAL_ERROR
            "Native desktop builds require Clang 21 or later for webrtc-sys. "
            "Install clang++-21 (or newer) and reconfigure.")
    endif()
    execute_process(
        COMMAND "${ASTRO_HOST_CLANGXX}" --version
        OUTPUT_VARIABLE ASTRO_HOST_CLANGXX_VERSION_OUTPUT
        ERROR_VARIABLE ASTRO_HOST_CLANGXX_VERSION_ERROR
        RESULT_VARIABLE ASTRO_HOST_CLANGXX_VERSION_RESULT)
    if(NOT ASTRO_HOST_CLANGXX_VERSION_RESULT EQUAL 0 OR
       NOT ASTRO_HOST_CLANGXX_VERSION_OUTPUT MATCHES "clang version ([0-9]+)")
        message(FATAL_ERROR
            "Could not determine the version of ${ASTRO_HOST_CLANGXX}: "
            "${ASTRO_HOST_CLANGXX_VERSION_ERROR}")
    endif()
    set(ASTRO_HOST_CLANGXX_VERSION "${CMAKE_MATCH_1}")
    if(ASTRO_HOST_CLANGXX_VERSION LESS 21)
        message(FATAL_ERROR
            "Native desktop builds require Clang 21 or later for webrtc-sys; "
            "found Clang ${ASTRO_HOST_CLANGXX_VERSION} at ${ASTRO_HOST_CLANGXX}.")
    endif()
    set(RUST_BUILD_ENV
        "CC=${CMAKE_C_COMPILER}"
        "CXX=${ASTRO_HOST_CLANGXX}"
    )
endif()

set(RUST_TARGET_DIR "${CMAKE_CURRENT_BINARY_DIR}/cargo-target")
set(RUST_STATIC_LIBRARY
    "${RUST_TARGET_DIR}/${RUST_TARGET}/release/libastro_core.a"
)

add_custom_command(
    OUTPUT "${RUST_STATIC_LIBRARY}"

    COMMAND ${CMAKE_COMMAND} -E env
        "CARGO_TARGET_DIR=${RUST_TARGET_DIR}"
        "CARGO_HOME=${CMAKE_CURRENT_BINARY_DIR}/cargo-home"
        ${RUST_BUILD_ENV}
        "${CARGO_EXECUTABLE}" build
        --manifest-path "${CMAKE_SOURCE_DIR}/backend/astro-core/Cargo.toml"
        --target "${RUST_TARGET}"
        --release
        --locked
    DEPENDS
        backend/astro-core/Cargo.toml
        backend/astro-core/Cargo.lock
        # Track every Rust library source file so changes to nested modules
        # (especially the C FFI and Matrix session modules) rebuild the
        # static library before the C++ backend links against it.
        backend/astro-core/src/lib.rs
        backend/astro-core/src/ffi.rs
        backend/astro-core/src/ffi/account.rs
        backend/astro-core/src/ffi/devices.rs
        backend/astro-core/src/ffi/media.rs
        backend/astro-core/src/ffi/messaging.rs
        backend/astro-core/src/ffi/push.rs
        backend/astro-core/src/ffi/rooms.rs
        backend/astro-core/src/ffi/rtc.rs
        backend/astro-core/src/ffi/session.rs
        backend/astro-core/src/ffi/storage.rs
        backend/astro-core/src/ffi/utility.rs
        backend/astro-core/src/ffi/key_export.rs
        backend/astro-core/src/ffi/verification.rs
        backend/astro-core/src/matrix_client.rs
        backend/astro-core/src/matrix_client/account.rs
        backend/astro-core/src/matrix_client/account_handler.rs
        backend/astro-core/src/matrix_client/devices.rs
        backend/astro-core/src/matrix_client/messaging.rs
        backend/astro-core/src/matrix_client/rtc.rs
        backend/astro-core/src/matrix_client/session.rs
        backend/astro-core/src/matrix_client/sync.rs
        backend/astro-core/src/matrix_client/verification.rs
        backend/astro-core/src/matrix_client/key_export.rs
        backend/astro-core/src/media.rs
        backend/astro-core/src/notifications.rs
        backend/astro-core/src/rtc_e2ee.rs
        backend/astro-core/src/session_storage.rs
        backend/astro-core/src/storage.rs


    WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}/backend/astro-core"
    COMMENT "Building Astro Rust core for ${RUST_TARGET}"
    VERBATIM
)

add_custom_target(astro_rust_build ALL
    DEPENDS "${RUST_STATIC_LIBRARY}"
)
# Link the Rust core into the Qt backend plugin.
add_dependencies(AstroBackend astro_rust_build)

target_link_libraries(AstroBackend
    PRIVATE
        "${RUST_STATIC_LIBRARY}"
)


# Native Linux packages. Build a DEB on Debian/Ubuntu with:
#   cpack -G DEB
# Build an RPM on Fedora/openSUSE with:
#   cpack -G RPM
# CPack installs the executable, desktop entry, QML resources and hicolor
# application icon using the standard system paths, so desktop environments
# can discover Astro immediately after package installation.
if(NOT ASTRO_PLATFORM_UBUNTU_TOUCH)
    set(CPACK_PACKAGE_NAME "astro")
    set(CPACK_PACKAGE_VENDOR "Astro")
    set(CPACK_PACKAGE_DESCRIPTION_SUMMARY "A native Matrix client")
    set(CPACK_PACKAGE_DESCRIPTION
        "Astro is a native Matrix client with messaging, media and real-time calls.")
    set(CPACK_PACKAGE_HOMEPAGE_URL "https://github.com/devabu26/astro")
    set(CPACK_PACKAGE_VERSION ${PROJECT_VERSION})
    set(CPACK_PACKAGE_CONTACT "Astro Project")
    set(CPACK_PACKAGE_FILE_NAME "${CPACK_PACKAGE_NAME}-${PROJECT_VERSION}-${CMAKE_SYSTEM_PROCESSOR}")
    set(CPACK_GENERATOR "DEB")

    # Discover linked shared-library dependencies for Debian-family packages.
    set(CPACK_DEBIAN_PACKAGE_MAINTAINER "Astro Project")
    set(CPACK_DEBIAN_PACKAGE_SECTION "net")
    set(CPACK_DEBIAN_PACKAGE_PRIORITY "optional")
    set(CPACK_DEBIAN_PACKAGE_SHLIBDEPS ON)

    # Let RPM's dependency generator record linked shared-library requirements.
    set(CPACK_RPM_PACKAGE_LICENSE "GPL-3.0-or-later")
    set(CPACK_RPM_PACKAGE_AUTOREQ ON)
    set(CPACK_RPM_PACKAGE_AUTOPROV ON)

    include(CPack)
endif()

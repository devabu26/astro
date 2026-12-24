# Reject implicit QML translation contexts so moving or extracting components
# cannot silently change the context used by Qt Linguist.
file(GLOB_RECURSE ASTRO_QML_SOURCE_FILES
    "${CMAKE_CURRENT_LIST_DIR}/../qml/*.qml"
    "${CMAKE_CURRENT_LIST_DIR}/../qml/*.js")

set(ASTRO_QML_CONTEXT_VIOLATIONS "")
foreach(ASTRO_QML_SOURCE IN LISTS ASTRO_QML_SOURCE_FILES)
    file(STRINGS "${ASTRO_QML_SOURCE}" ASTRO_QML_SOURCE_LINES
        REGEX "(^|[^A-Za-z0-9_])qsTr[ \t]*\\(")
    if(ASTRO_QML_SOURCE_LINES)
        list(APPEND ASTRO_QML_CONTEXT_VIOLATIONS
            "${ASTRO_QML_SOURCE}: ${ASTRO_QML_SOURCE_LINES}")
    endif()
endforeach()

if(ASTRO_QML_CONTEXT_VIOLATIONS)
    string(REPLACE ";" "\n" ASTRO_QML_CONTEXT_ERROR "${ASTRO_QML_CONTEXT_VIOLATIONS}")
    message(FATAL_ERROR
        "Implicit qsTr() calls are not allowed in Astro QML. "
        "Use qsTranslate() with a stable explicit context instead:\n"
        "${ASTRO_QML_CONTEXT_ERROR}")
endif()

message(STATUS "QML translation contexts verified")

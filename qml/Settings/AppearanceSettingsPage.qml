import QtQuick 2.7
import Lomiri.Components 1.3

Item {
    id: root

    property var themeManager
    readonly property color pageBackground:
        themeManager ? themeManager.value("background.page", "#101820") : "#101820"
    readonly property color panelBackground:
        themeManager ? themeManager.value("background.surface", "#1B2935") : "#1B2935"
    readonly property color mainText:
        themeManager ? themeManager.value("text.primary", "#F4F6F8") : "#F4F6F8"
    readonly property color mutedText:
        themeManager ? themeManager.value("text.secondary", "#A8B7C5") : "#A8B7C5"
    readonly property string fontFamily:
        themeManager ? themeManager.value("text.font_family", "Ubuntu") : "Ubuntu"
    readonly property real bodySize:
        themeManager ? themeManager.value("text.body_size", 1.8) : 1.8
    readonly property real headingSize:
        themeManager ? themeManager.value("text.heading_size", 2.8) : 2.8
    readonly property color accentColor:
        themeManager ? themeManager.value("components.accent", "#A78BFA") : "#A78BFA"
    readonly property string avatarShape:
        themeManager ? themeManager.value("avatars.radius", "circle") : "circle"

    // The page is hosted by a Loader inside the settings Flickable. Expose
    // the content height so the Loader reserves space for the whole page.
    implicitHeight: contentColumn.implicitHeight
    height: contentColumn.implicitHeight

    Column {
        id: contentColumn
        width: root.width
        spacing: units.gu(2)

        Text {
            width: parent.width
            text: "Theme"
            color: root.mainText
            font.family: root.fontFamily
            font.bold: true
            font.pixelSize: units.gu(2)
        }

        OptionSelector {
            id: themeSelector
            width: parent.width
            text: "Choose theme"
            model: root.themeManager ? root.themeManager.availableThemeNames : []
            selectedIndex: root.themeManager ? root.themeManager.selectedThemeIndex : -1
            containerHeight: itemHeight * 5

            onDelegateClicked: {
                if (!root.themeManager || index < 0
                    || index >= root.themeManager.availableThemeIds.length)
                    return

                var themeId = root.themeManager.availableThemeIds[index]
                if (!root.themeManager.selectTheme(themeId))
                    console.warn("ASTRO_THEME: Could not select theme:",
                                 root.themeManager.lastError())
            }
        }

        Text {
            width: parent.width
            visible: !root.themeManager
                     || root.themeManager.availableThemeNames.length === 0
            text: "No themes were found."
            color: root.mutedText
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.4)
        }

        Rectangle {
            width: parent.width
            height: units.gu(9)
            radius: units.gu(root.themeManager ? root.themeManager.value("components.corner_radius", 1.5) : 1.5)
            color: root.panelBackground

            Column {
                anchors.fill: parent
                anchors.margins: units.gu(1.5)
                spacing: units.gu(0.5)

                Text {
                    text: "Active theme"
                    color: root.mutedText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(1.3)
                }

                Text {
                    text: root.themeManager ? root.themeManager.themeName : "Astro Dark"
                    color: root.mainText
                    font.family: root.fontFamily
                    font.bold: true
                    font.pixelSize: units.gu(2)
                }
            }
        }

        Text {
            width: parent.width
            text: "Typography preview"
            color: root.mainText
            font.family: root.fontFamily
            font.bold: true
            font.pixelSize: units.gu(root.headingSize)
        }

        Rectangle {
            width: parent.width
            height: previewColumn.implicitHeight + units.gu(3)
            radius: units.gu(1.5)
            color: root.panelBackground

            Column {
                id: previewColumn
                anchors.fill: parent
                anchors.margins: units.gu(1.5)
                spacing: units.gu(0.8)

                Text {
                    text: "The quick brown fox jumps over the lazy dog."
                    color: root.mainText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.bodySize)
                    wrapMode: Text.WordWrap
                }

                Text {
                    text: "Secondary text preview"
                    color: root.mutedText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(1.3)
                }
            }
        }

        Text {
            width: parent.width
            text: "Text font: " + root.fontFamily
                  + "\nBody size: " + root.bodySize + " gu"
                  + "\nHeading size: " + root.headingSize + " gu"
            color: root.mutedText
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.4)
            wrapMode: Text.WordWrap
        }

        Text {
            width: parent.width
            text: "Themes control colours, typography, chat surfaces, navigation, component geometry and avatar shape. Theme files are bundled as UTF-8 text definitions."
            color: root.mutedText
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.4)
            wrapMode: Text.WordWrap
        }

        Rectangle {
            width: parent.width
            height: units.gu(5)
            radius: units.gu(1)
            color: root.themeManager ? root.themeManager.value("header.background", "#1B2935") : "#1B2935"

            Text {
                anchors.centerIn: parent
                text: "Astro header preview"
                color: root.themeManager ? root.themeManager.value("header.text", "#F4F6F8") : "#F4F6F8"
                font.family: root.fontFamily
                font.pixelSize: units.gu(root.bodySize)
                font.bold: true
            }
        }
    }
}

import QtQuick 2.7
import Lomiri.Components 1.3

Flickable {
    id: root

    property var searchManager

    contentWidth: width
    contentHeight: contentColumn.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    // Boolean state
    property bool sideBannerMenuOpen: false
    property bool themeMenuOpen: false

    // Real-valued state
    readonly property real bodySize:
        themeManager ? themeManager.values["text.body_size"] : 1.8
    readonly property real headingSize:
        themeManager ? themeManager.values["text.heading_size"] : 2.8

    // String state
    readonly property string avatarShape:
        themeManager ? themeManager.values["avatars.radius"] : "circle"
    readonly property string fontFamily:
        themeManager ? themeManager.values["text.font_family"] : "Ubuntu"
    readonly property string themeHeadingFontFamily: themeManager ? (themeManager.values["text.heading_font_family"] || themeManager.values["text.font_family"]) : "Ubuntu"

    // Colour values
    readonly property color accentColor:
        themeManager ? themeManager.values["components.accent"] : "#A78BFA"
    readonly property color mainText:
        themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color mutedText:
        themeManager ? themeManager.values["text.secondary"] : "#A8B7C5"
    readonly property color pageBackground:
        themeManager ? themeManager.values["background.page"] : "#101820"
    readonly property color panelBackground:
        themeManager ? themeManager.values["background.surface"] : "#1B2935"

    // Object references
    property var loginAnimationPreferences
    property var sideBannerPreferences
    property var themeManager


    Column {
        id: contentColumn
        width: root.width
        spacing: units.gu(2)

        Text {
            width: parent.width
            text: qsTranslate("AppearanceSettingsPage", "Theme")
            color: root.mainText
            font.family: root.themeHeadingFontFamily
            font.bold: true
            font.pixelSize: units.gu(2)
        }

        SearchableSetting {
            width: parent.width
            searchManager: root.searchManager
            registerDefinition: false
            settingId: "appearance.theme"
            Item {
            id: themeSelector
            width: parent.width
            height: themeSelectorColumn.implicitHeight

            Column {
                id: themeSelectorColumn
                width: parent.width
                spacing: units.gu(0.5)

                Rectangle {
                    width: parent.width
                    height: units.gu(6)
                    radius: units.gu(1)
                    color: root.panelBackground
                    border.color: root.themeManager
                                  ? root.themeManager.values["components.border"]
                                  : "#D5DEE5"
                    border.width: units.gu(0.1)

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: units.gu(1.5)
                        anchors.rightMargin: units.gu(1.5)
                        Text {
                            width: parent.width - units.gu(3)
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.themeManager
                                  ? (root.themeManager.randomThemeEnabled
                                     ? "Random Theme" : root.themeManager.themeName)
                                  : "Choose theme"
                            color: root.mainText
                            font.family: root.fontFamily
                            font.pixelSize: units.gu(1.7)
                            elide: Text.ElideRight
                        }
                        Text {
                            font.family: root.fontFamily
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.themeMenuOpen ? "▴" : "▾"
                            color: root.mainText
                            font.pixelSize: units.gu(2)
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.themeMenuOpen = !root.themeMenuOpen
                    }
                }

                ListView {
                    id: themeOptions
                    width: parent.width
                    height: root.themeMenuOpen
                            ? Math.min(contentHeight, units.gu(30)) : 0
                    visible: root.themeMenuOpen
                    clip: true
                    model: root.themeManager
                           ? root.themeManager.availableThemeNames : []
                    delegate: Rectangle {
                        width: themeOptions.width
                        height: units.gu(5)
                        color: index === (root.themeManager
                               ? root.themeManager.selectedThemeIndex : -1)
                               ? (root.themeManager
                                  ? root.themeManager.values["settings.category_selected"]
                                  : "#E7EFF4")
                               : root.panelBackground
                        Text {
                            anchors.fill: parent
                            anchors.leftMargin: units.gu(1.5)
                            verticalAlignment: Text.AlignVCenter
                            text: modelData
                            color: root.mainText
                            font.family: root.fontFamily
                            font.pixelSize: units.gu(1.6)
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                if (!root.themeManager ||
                                    index < 0 ||
                                    index >= root.themeManager.availableThemeIds.length)
                                    return
                                var themeId = root.themeManager.availableThemeIds[index]
                                if (root.themeManager.selectTheme(themeId))
                                    root.themeMenuOpen = false
                                else
                                    console.warn("ASTRO_THEME: Could not select theme:",
                                                 root.themeManager.lastError())
                            }
                        }
                    }
                }
            }
        
            }
        }

        Text {
            width: parent.width
            visible: !root.themeManager
                     || root.themeManager.availableThemeNames.length === 0
            text: qsTranslate("AppearanceSettingsPage", "No themes were found.")
            color: root.mutedText
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.4)
        }

        Rectangle {
            width: parent.width
            height: units.gu(9)
            radius: units.gu(root.themeManager ? root.themeManager.values["components.corner_radius"] : 1.5)
            color: root.panelBackground

            Column {
                anchors.fill: parent
                anchors.margins: units.gu(1.5)
                spacing: units.gu(0.5)

                Text {
                    text: qsTranslate("AppearanceSettingsPage", "Active theme")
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

        SearchableSetting {
            width: parent.width
            searchManager: root.searchManager
            registerDefinition: false
            settingId: "appearance.loginAnimations"
            Rectangle {
            width: parent.width
            height: units.gu(9)
            radius: units.gu(root.themeManager ? root.themeManager.values["components.corner_radius"] : 1.5)
            color: root.panelBackground

            Row {
                anchors.fill: parent
                anchors.margins: units.gu(1.5)
                spacing: units.gu(1)

                Column {
                    width: parent.width - units.gu(9)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: units.gu(0.4)

                    Text {
                        width: parent.width
                        text: qsTranslate("AppearanceSettingsPage", "Login-page animations")
                        color: root.mainText
                        font.family: root.fontFamily
                        font.bold: true
                        font.pixelSize: units.gu(1.7)
                        wrapMode: Text.WordWrap
                    }

                    Text {
                        width: parent.width
                        text: qsTranslate("AppearanceSettingsPage", "Show decorative theme animations on the storage and Matrix login screens.")
                        color: root.mutedText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(1.3)
                        wrapMode: Text.WordWrap
                    }
                }

                Rectangle {
                    width: units.gu(5.5)
                    height: units.gu(3)
                    radius: height / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: root.loginAnimationPreferences
                           && root.loginAnimationPreferences.loginAnimationsEnabled
                           ? root.accentColor : root.mutedText

                    Rectangle {
                        width: units.gu(2.4)
                        height: width
                        radius: width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        x: root.loginAnimationPreferences
                           && root.loginAnimationPreferences.loginAnimationsEnabled
                           ? parent.width - width - units.gu(0.3)
                           : units.gu(0.3)
                        color: root.panelBackground
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (root.loginAnimationPreferences) {
                                root.loginAnimationPreferences.loginAnimationsEnabled =
                                    !root.loginAnimationPreferences.loginAnimationsEnabled
                            }
                        }
                    }
                }
            }
        
            }
        }


        Column {
            width: parent.width
            spacing: units.gu(0.6)

            Rectangle {
                width: parent.width
                height: units.gu(5.5)
                radius: units.gu(1)
                color: root.panelBackground
                border.color: root.themeManager
                              ? root.themeManager.values["components.border"] : root.mutedText
                border.width: units.gu(0.08)

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: units.gu(1.5)
                    anchors.rightMargin: units.gu(1.5)
                    spacing: units.gu(1)

                    SearchableSetting {
                        width: parent.width
                        searchManager: root.searchManager
                        registerDefinition: false
                        settingId: "appearance.sideDecorations"
                        Column {
                        width: parent.width - units.gu(4)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: units.gu(0.2)
                        Text {
                            text: qsTranslate("AppearanceSettingsPage", "Side decorations")
                            color: root.mainText
                            font.family: root.themeHeadingFontFamily
                            font.bold: true
                            font.pixelSize: units.gu(1.8)
                        }
                        Text {
                            text: qsTranslate("AppearanceSettingsPage", "Display, design and appearance")
                            color: root.mutedText
                            font.family: root.fontFamily
                            font.pixelSize: units.gu(1.2)
                        }
                    
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.sideBannerMenuOpen ? "▴" : "▾"
                        color: root.mainText
                        font.pixelSize: units.gu(2)
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.sideBannerMenuOpen = !root.sideBannerMenuOpen
                }
            }

            Rectangle {
                id: sideBannerPanel
                width: parent.width
                height: root.sideBannerMenuOpen
                        ? bannerControls.implicitHeight + units.gu(3) : 0
                visible: root.sideBannerMenuOpen
                clip: true
                radius: units.gu(1.5)
                color: root.panelBackground

                Column {
                    id: bannerControls
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: units.gu(1.2)
                    spacing: units.gu(1)

                    Text {
                        text: qsTranslate("AppearanceSettingsPage", "Display")
                        color: root.mainText
                        font.family: root.fontFamily
                        font.bold: true
                        font.pixelSize: units.gu(1.5)
                    }
                    SearchableSetting {
                        searchManager: root.searchManager
                        registerDefinition: false
                        settingId: "appearance.decorationDisplay"
                    beforeReveal: function() { root.sideBannerMenuOpen = true }
                        width: parent.width
                        Flow {
                        width: parent.width
                        spacing: units.gu(0.5)
                        Repeater {
                            model: [{label:"Theme default",value:"theme"},{label:"All rooms",value:"all-rooms"},{label:"Login only",value:"login-page"},{label:"Off",value:"none"}]
                            delegate: Rectangle {
                                property bool selected: root.sideBannerPreferences && root.sideBannerPreferences.sideBannerDisplay === modelData.value
                                width: displayLabel.implicitWidth + units.gu(1.8)
                                height: units.gu(3.5)
                                radius: units.gu(0.8)
                                color: selected ? root.accentColor : root.pageBackground
                                border.color: selected ? root.accentColor : root.mutedText
                                Text {
                                    id: displayLabel
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: parent.selected ? root.pageBackground : root.mainText
                                    font.family: root.fontFamily
                                    font.pixelSize: units.gu(1.25)
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: if (root.sideBannerPreferences) root.sideBannerPreferences.sideBannerDisplay = modelData.value
                                }
                            }
                        }
                    
                        }
                    }

                    Text {
                        text: qsTranslate("AppearanceSettingsPage", "Design")
                        color: root.mainText
                        font.family: root.fontFamily
                        font.bold: true
                        font.pixelSize: units.gu(1.5)
                    }
                    SearchableSetting {
                        searchManager: root.searchManager
                        registerDefinition: false
                        settingId: "appearance.decorationDesign"
                    beforeReveal: function() { root.sideBannerMenuOpen = true }
                        width: parent.width
                        Flow {
                        width: parent.width
                        spacing: units.gu(0.5)
                        Repeater {
                            model: [{label:"Theme",value:"theme"},{label:"Minimal",value:"minimal"},{label:"Art Deco",value:"deco"},{label:"Gothic",value:"gothic"},{label:"Stained glass",value:"glass"},{label:"Botanical",value:"botanical"},{label:"Circuit",value:"circuit"},{label:"Stripes",value:"stripes"}]
                            delegate: Rectangle {
                                property bool selected: root.sideBannerPreferences && root.sideBannerPreferences.sideBannerStyle === modelData.value
                                width: designLabel.implicitWidth + units.gu(1.8)
                                height: units.gu(3.5)
                                radius: units.gu(0.8)
                                color: selected ? root.accentColor : root.pageBackground
                                border.color: selected ? root.accentColor : root.mutedText
                                Text {
                                    id: designLabel
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: parent.selected ? root.pageBackground : root.mainText
                                    font.family: root.fontFamily
                                    font.pixelSize: units.gu(1.25)
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: if (root.sideBannerPreferences) root.sideBannerPreferences.sideBannerStyle = modelData.value
                                }
                            }
                        }
                    
                        }
                    }

                    Text {
                        text: qsTranslate("AppearanceSettingsPage", "Pattern density")
                        color: root.mainText
                        font.family: root.fontFamily
                        font.bold: true
                        font.pixelSize: units.gu(1.5)
                    }
                    SearchableSetting {
                        searchManager: root.searchManager
                        registerDefinition: false
                        settingId: "appearance.patternDensity"
                    beforeReveal: function() { root.sideBannerMenuOpen = true }
                        width: parent.width
                        Flow {
                        width: parent.width
                        spacing: units.gu(0.5)
                        Repeater {
                            model: [{label:"Sparse",value:"sparse"},{label:"Normal",value:"normal"},{label:"Dense",value:"dense"}]
                            delegate: Rectangle {
                                property bool selected: root.sideBannerPreferences && root.sideBannerPreferences.sideBannerDensity === modelData.value
                                width: densityLabel.implicitWidth + units.gu(1.8)
                                height: units.gu(3.5)
                                radius: units.gu(0.8)
                                color: selected ? root.accentColor : root.pageBackground
                                border.color: selected ? root.accentColor : root.mutedText
                                Text {
                                    id: densityLabel
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: parent.selected ? root.pageBackground : root.mainText
                                    font.family: root.fontFamily
                                    font.pixelSize: units.gu(1.25)
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: if (root.sideBannerPreferences) root.sideBannerPreferences.sideBannerDensity = modelData.value
                                }
                            }
                        }
                    
                        }
                    }

                    Text {
                        text: qsTranslate("AppearanceSettingsPage", "Width: ") + (root.sideBannerPreferences ? Number(root.sideBannerPreferences.sideBannerWidth).toFixed(1) : "2.4") + " gu"
                        color: root.mainText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(1.4)
                    }
                    SearchableSetting {
                        searchManager: root.searchManager
                        registerDefinition: false
                        settingId: "appearance.decorationWidth"
                    beforeReveal: function() { root.sideBannerMenuOpen = true }
                        width: parent.width
                        Slider {
                        width: parent.width
                        minimumValue: 1.2
                        maximumValue: 5.0
                        value: root.sideBannerPreferences ? root.sideBannerPreferences.sideBannerWidth : 2.4
                        onValueChanged: if (root.sideBannerPreferences) root.sideBannerPreferences.sideBannerWidth = value
                    
                        }
                    }

                    Text {
                        text: qsTranslate("AppearanceSettingsPage", "Opacity: ") + (root.sideBannerPreferences ? Math.round(root.sideBannerPreferences.sideBannerOpacity * 100) : 82) + "%"
                        color: root.mainText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(1.4)
                    }
                    SearchableSetting {
                        searchManager: root.searchManager
                        registerDefinition: false
                        settingId: "appearance.decorationOpacity"
                    beforeReveal: function() { root.sideBannerMenuOpen = true }
                        width: parent.width
                        Slider {
                        width: parent.width
                        minimumValue: 0.15
                        maximumValue: 1.0
                        value: root.sideBannerPreferences ? root.sideBannerPreferences.sideBannerOpacity : 0.82
                        onValueChanged: if (root.sideBannerPreferences) root.sideBannerPreferences.sideBannerOpacity = value
                    
                        }
                    }

                    Text {
                        width: parent.width
                        text: qsTranslate("AppearanceSettingsPage", "Theme default uses botanical decoration for Romana and cathedral tracery for Gothic. Other themes use a restrained minimal frame.")
                        color: root.mutedText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(1.25)
                        wrapMode: Text.WordWrap
                    }
                }
            }
        }

        Text {
            width: parent.width
            text: qsTranslate("AppearanceSettingsPage", "Typography preview")
            color: root.mainText
            font.family: root.themeHeadingFontFamily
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
                    text: qsTranslate("AppearanceSettingsPage", "The quick brown fox jumps over the lazy dog.")
                    color: root.mainText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(root.bodySize)
                    wrapMode: Text.WordWrap
                }

                Text {
                    text: qsTranslate("AppearanceSettingsPage", "Secondary text preview")
                    color: root.mutedText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(1.3)
                }
            }
        }

        Text {
            width: parent.width
            text: qsTranslate("AppearanceSettingsPage", "Text font: ") + root.fontFamily
                  + "\nBody size: " + root.bodySize + " gu"
                  + "\nHeading size: " + root.headingSize + " gu"
            color: root.mutedText
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.4)
            wrapMode: Text.WordWrap
        }

        Text {
            width: parent.width
            text: qsTranslate("AppearanceSettingsPage", "Themes control colours, typography, chat surfaces, navigation, component geometry and avatar shape. Theme files are bundled as UTF-8 text definitions.")
            color: root.mutedText
            font.family: root.fontFamily
            font.pixelSize: units.gu(1.4)
            wrapMode: Text.WordWrap
        }

        Rectangle {
            width: parent.width
            height: units.gu(5)
            radius: units.gu(1)
            color: root.themeManager ? root.themeManager.values["header.background"] : "#1B2935"

            Text {
                anchors.centerIn: parent
                text: qsTranslate("AppearanceSettingsPage", "Astro header preview")
                color: root.themeManager ? root.themeManager.values["header.text"] : "#F4F6F8"
                font.family: root.fontFamily
                font.pixelSize: units.gu(root.bodySize)
                font.bold: true
            }
        }
    }
}

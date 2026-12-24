
import QtQuick 2.7
import Lomiri.Components 1.3
import QtQuick.Layouts 1.3
import "../Components"

Item {
    id: root

    signal backRequested()

    // Boolean state
    property bool wideLayout: width >= units.gu(90)

    // Real-valued state
    readonly property real bodyTextSize: themeManager ? themeManager.values["text.body_size"] : 1.8
    readonly property real headingTextSize: themeManager ? themeManager.values["text.heading_size"] : 2.8
    readonly property real smallTextSize: themeManager ? themeManager.values["text.small_size"] : 1.3

    // String state
    property string selectedCategory: ""
    readonly property string themeFont: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"
    readonly property string themeHeadingFontFamily: themeManager ? (themeManager.values["text.heading_font_family"] || themeManager.values["text.font_family"]) : "Ubuntu"

    // Colour values
    readonly property color accentColor: themeManager ? themeManager.values["components.accent"] : "#a78bfa"
    readonly property color headerIcon: themeManager ? themeManager.values["header.icon"] : "#F4F6F8"
    readonly property color headerText: themeManager ? themeManager.values["header.text"] : "#F4F6F8"
    readonly property color pageColor: themeManager ? themeManager.values["background.page"] : "#101820"
    readonly property color panelColor: themeManager ? themeManager.values["header.background"] : "#1B2935"
    readonly property color primaryText: themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color raisedColor: themeManager ? themeManager.values["background.surface_raised"] : "#223342"
    readonly property color secondaryText: themeManager ? themeManager.values["text.secondary"] : "#A8B7C5"

    // Object and collection references
    property var audioPreferences
    property var chatPreferences
    property var backend
    property var generalPreferences
    property var loginAnimationPreferences
    property var mediaPreferences
    property var notificationPreferences
    property var themeManager
    property var translationManager
    property var categories: [

        { name: "General", displayName: qsTr("General"), subtitle: qsTr("Language and accessibility"), symbol: "⚙" },
        { name: "Account", displayName: qsTr("Account"), subtitle: qsTr("Matrix identity and sign-in"), symbol: "♙" },
        { name: "Appearance", displayName: qsTr("Appearance"), subtitle: qsTr("Themes, colours and chat layout"), symbol: "◐" },
        { name: "Notifications", displayName: qsTr("Notifications"), subtitle: qsTr("Messages, alerts and sounds"), symbol: "♢" },
        { name: "Privacy & Security", displayName: qsTr("Privacy & Security"), subtitle: qsTr("Encryption and account security"), symbol: "◆" },
        { name: "Chats & Rooms", displayName: qsTr("Chats & Rooms"), subtitle: qsTr("Messages and room behaviour"), symbol: "▤" },
        { name: "Calls", displayName: qsTr("Calls"), subtitle: qsTr("Audio, video and screen sharing"), symbol: "🕽" },
        { name: "Network Diagnostics", displayName: qsTr("Network Diagnostics"), subtitle: qsTr("Connection status and bearer information"), symbol: "⌁" },
        { name: "Media & Storage", displayName: qsTr("Media & Storage"), subtitle: qsTr("Images, stickers, downloads and cache"), symbol: "▧" },
        { name: "About Astro", displayName: qsTr("About Astro"), subtitle: qsTr("Version and project information"), symbol: "ⓘ" }
    ]

    property string pendingSearchSettingId: ""
    property string settingsSearchText: ""
    property var settingsSearchResults: []

    SettingsSearchManager {
        id: settingsSearchManager

        // Refresh an active query whenever a lazy settings page registers
        // additional definitions. Without this, results can remain stale.
        onEntriesChanged: root.updateSettingsSearch()
        onLiveTargetsChanged: Qt.callLater(root.revealPendingSearchTarget)
    }

    // Each category has a lightweight discovery host, independent of its visual Loader.
    SettingsPageDiscovery {
        id: generalSettingsDiscovery
        width: 0
        height: 0
        searchManager: settingsSearchManager
        pageKey: "General"
        definitionsComponent: generalSettingsDefinitionsComponent
        discoveryActive: true
    }

    SettingsPageDiscovery {
        id: accountSettingsDiscovery
        width: 0
        height: 0
        searchManager: settingsSearchManager
        pageKey: "Account"
        definitionsComponent: accountSettingsDefinitionsComponent
        discoveryActive: true
    }

    SettingsPageDiscovery {
        id: appearanceSettingsDiscovery
        width: 0
        height: 0
        searchManager: settingsSearchManager
        pageKey: "Appearance"
        definitionsComponent: appearanceSettingsDefinitionsComponent
        discoveryActive: true
    }

    SettingsPageDiscovery {
        id: notificationsSettingsDiscovery
        width: 0
        height: 0
        searchManager: settingsSearchManager
        pageKey: "Notifications"
        definitionsComponent: notificationsSettingsDefinitionsComponent
        discoveryActive: true
    }

    SettingsPageDiscovery {
        id: securitySettingsDiscovery
        width: 0
        height: 0
        searchManager: settingsSearchManager
        pageKey: "Privacy & Security"
        definitionsComponent: securitySettingsDefinitionsComponent
        discoveryActive: true
    }

    SettingsPageDiscovery {
        id: chatsSettingsDiscovery
        width: 0
        height: 0
        searchManager: settingsSearchManager
        pageKey: "Chats & Rooms"
        definitionsComponent: chatsSettingsDefinitionsComponent
        discoveryActive: true
    }

    SettingsPageDiscovery {
        id: callsSettingsDiscovery
        width: 0
        height: 0
        searchManager: settingsSearchManager
        pageKey: "Calls"
        definitionsComponent: callsSettingsDefinitionsComponent
        discoveryActive: true
    }

    SettingsPageDiscovery {
        id: mediaSettingsDiscovery
        width: 0
        height: 0
        searchManager: settingsSearchManager
        pageKey: "Media & Storage"
        definitionsComponent: mediaSettingsDefinitionsComponent
        discoveryActive: true
    }

    function updateSettingsSearch() {
        settingsSearchResults = settingsSearchManager.search(settingsSearchText)
    }

    function revealPendingSearchTarget() {
        if (pendingSearchSettingId === "")
            return

        var target = settingsSearchManager.targetFor(pendingSearchSettingId)
        if (!target || !target.reveal)
            return

        target.reveal()
        pendingSearchSettingId = ""
    }

    function openSearchResult(entry) {
        settingsSearchText = ""
        settingsSearchResults = []
        settingsSearchManager.clearHighlights()
        pendingSearchSettingId = entry.id
        selectCategory(entry.category, true)

        // Existing pages reveal immediately; lazy pages reveal when their
        // target registers with SettingsSearchManager.
        Qt.callLater(root.revealPendingSearchTarget)
    }

    function selectCategory(name, preservePendingSearch) {
        // A pending target is only valid for the category selected by the
        // search result. Manual navigation invalidates it so a delayed lazy
        // registration cannot resurrect an old blue highlight.
        if (preservePendingSearch !== true)
            pendingSearchSettingId = ""
        settingsSearchManager.clearHighlights()
        if (selectedCategory !== name)
            selectedCategory = name
    }

    function categorySubtitle(name) {
        for (var i = 0; i < categories.length; ++i) {
            if (categories[i].name === name)
                return categories[i].subtitle
        }
        return ""
    }

    function categoryTitle(name) {
        for (var i = 0; i < categories.length; ++i) {
            if (categories[i].name === name)
                return categories[i].displayName
        }
        return name
    }

    Component.onCompleted: {
        updateSettingsSearch()
        if (wideLayout)
            selectedCategory = "General"
    }

    onWidthChanged: {
        if (wideLayout && selectedCategory === "")
            selectedCategory = "General"
    }



    Rectangle {
        anchors.fill: parent
        color: root.pageColor
    }

    Column {
        anchors.fill: parent
        spacing: 0

        // Header
        Rectangle {
            id: header
            width: parent.width
            height: units.gu(14)
            color: root.panelColor

            Row {
                anchors.fill: parent
                anchors.leftMargin: units.gu(2)
                anchors.rightMargin: units.gu(2)
                spacing: units.gu(2)

                Rectangle {
                    width: units.gu(5)
                    height: units.gu(5)
                    radius: units.gu(2.5)
                    color: backMouse.pressed
                           ? root.raisedColor : "transparent"
                    anchors.verticalCenter: parent.verticalCenter
                    // Keep the settings exit affordance available in wide
                    // layouts as well as the compact category-detail view.
                    visible: true

                    Text {

                        font.family: root.themeFont
                        anchors.centerIn: parent
                        text: "‹"
                        color: root.headerIcon
                        font.pixelSize: units.gu(3.2 * root.bodyTextSize / 1.8)
                    }

                    MouseArea {
                        id: backMouse
                        anchors.fill: parent

                        onClicked: {
                            if (root.selectedCategory === "About Astro"
                                    && aboutSettingsLoader.item
                                    && aboutSettingsLoader.item.goBack()) {
                                return
                            }

                            if (!root.wideLayout
                                    && root.selectedCategory !== "") {
                                root.selectedCategory = ""
                            } else {
                                root.backRequested()
                            }
                        }
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: units.gu(0.2)
                    width: Math.max(units.gu(13), parent.width * 0.36)

                    Text {

                        font.family: root.themeHeadingFontFamily
                        text: root.selectedCategory === ""
                              || root.wideLayout
                              ? qsTr("Settings") : root.categoryTitle(root.selectedCategory)
                        color: root.primaryText
                        font.pixelSize: units.gu(root.headingTextSize)
                        font.bold: true
                    }

                    Text {

                        font.family: root.themeFont
                        visible: root.selectedCategory !== ""
                                 && !root.wideLayout
                        text: root.categorySubtitle(
                                  root.selectedCategory)
                        color: root.secondaryText
                        font.pixelSize: units.gu(root.smallTextSize)
                    }
                }

                ThemedTextField {
                    id: settingsSearchField
                    themeManager: root.themeManager
                    width: Math.max(units.gu(18), parent.width - units.gu(27))
                    anchors.verticalCenter: parent.verticalCenter
                    placeholderText: qsTr("Search all settings…")
                    text: root.settingsSearchText
                    onTextChanged: {
                        root.settingsSearchText = text
                        root.updateSettingsSearch()
                    }
                }
            }
        }

        // Adaptive navigation and detail area
        Row {
            width: parent.width
            height: parent.height - header.height
            // Search is a dedicated page state: don't leave the category
            // navigation or the selected settings page visible underneath.
            visible: root.settingsSearchText.trim().length === 0
            spacing: 0

            // Category navigation
            Rectangle {
                id: navigationPanel

                width: root.wideLayout
                       ? Math.min(units.gu(34), parent.width * 0.34)
                       : parent.width

                height: parent.height
                color: root.wideLayout
                       ? (root.themeManager ? root.themeManager.values["settings.category_selected"] : "#14212B") : root.pageColor

                visible: root.wideLayout
                         || root.selectedCategory === ""

                Flickable {
                    anchors.fill: parent
                    anchors.margins: units.gu(2)
                    contentWidth: width
                    // Column.height is not automatically its full content
                    // height. Use implicitHeight so every category remains
                    // reachable on shorter screens and with larger theme fonts.
                    contentHeight: categoryColumn.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Column {
                        id: categoryColumn
                        width: parent.width
                        spacing: units.gu(1)

                        Text {

                            font.family: root.themeFont
                            text: qsTr("YOUR PREFERENCES")
                            color: root.accentColor
                            font.pixelSize: units.gu(1.35 * root.bodyTextSize / 1.8)
                            font.bold: true
                            leftPadding: units.gu(1)
                            bottomPadding: units.gu(0.5)
                        }

                        Repeater {
                            model: root.categories

                            delegate: Rectangle {
                                width: categoryColumn.width
                                height: units.gu(8)
                                radius: units.gu(1.5)

                                color: root.selectedCategory === modelData.name
                                       ? (root.themeManager ? root.themeManager.values["settings.category_hover"] : "#30304A")
                                       : (categoryMouse.pressed
                                          ? root.raisedColor
                                          : "transparent")

                                border.width:
                                    root.selectedCategory === modelData.name
                                    ? 1 : 0

                                border.color: root.accentColor

                                Row {
                                    anchors.fill: parent
                                    anchors.leftMargin: units.gu(1.5)
                                    anchors.rightMargin: units.gu(1)
                                    spacing: units.gu(1.5)

                                    Rectangle {
                                        width: units.gu(5)
                                        height: units.gu(5)
                                        radius: units.gu(1.4)

                                        color:
                                            root.selectedCategory === modelData.name
                                            ? (root.themeManager ? root.themeManager.values["settings.category_active"] : "#493D70") : root.raisedColor

                                        anchors.verticalCenter: parent.verticalCenter

                                        Text {

                                            font.family: root.themeFont
                                            anchors.centerIn: parent
                                            text: modelData.symbol
                                            color: root.accentColor
                                            font.pixelSize: units.gu(2.3 * root.bodyTextSize / 1.8)
                                        }
                                    }

                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - units.gu(9)
                                        spacing: units.gu(0.3)

                                        Text {

                                            font.family: root.themeFont
                                            width: parent.width
                                            text: modelData.displayName
                                            color: root.primaryText
                                            font.pixelSize: units.gu(root.bodyTextSize)
                                            font.bold:
                                                root.selectedCategory === modelData.name
                                            elide: Text.ElideRight
                                        }

                                        Text {

                                            font.family: root.themeFont
                                            width: parent.width
                                            text: modelData.subtitle
                                            color: root.secondaryText
                                            font.pixelSize: units.gu(root.smallTextSize)
                                            elide: Text.ElideRight
                                        }
                                    }
                                }

                                MouseArea {
                                    id: categoryMouse
                                    anchors.fill: parent
                                    onClicked:
                                        root.selectCategory(modelData.name)
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    visible: root.wideLayout
                    width: 1
                    height: parent.height
                    anchors.right: parent.right
                    color: root.raisedColor
                }
            }

            // Detail panel
            Item {
                id: detailPanel

                width: root.wideLayout
                       ? parent.width - navigationPanel.width
                       : parent.width

                height: parent.height
                visible: root.wideLayout
                         || root.selectedCategory !== ""

                Item {
                    id: detailViewport
                    anchors.fill: parent
                    anchors.margins: units.gu(2)
                    clip: true

                    Column {
                        id: detailColumn
                        width: parent.width
                        spacing: units.gu(2)

                        Text {

                            font.family: root.themeFont
                            text: root.categoryTitle(root.selectedCategory)
                            color: root.primaryText
                            font.pixelSize: units.gu(root.headingTextSize)
                            font.bold: true
                            visible: root.selectedCategory !== ""
                                     && root.selectedCategory !== "About Astro"
                            height: visible ? implicitHeight : 0
                        }

                        Text {

                            font.family: root.themeFont
                            text: root.categorySubtitle(
                                      root.selectedCategory)
                            color: root.secondaryText
                            font.pixelSize: units.gu(root.bodyTextSize)
                            visible: root.selectedCategory !== ""
                                     && root.selectedCategory !== "About Astro"
                        }

                        // GENERAL
                        Column {
                            width: parent.width
                            spacing: units.gu(1)
                            visible: root.selectedCategory === "General"
                            height: visible ? implicitHeight : 0

                            SearchableSetting {
                                width: parent.width
                                searchManager: settingsSearchManager
                                registerDefinition: false
                                settingId: "general.language"

                                Rectangle {
                                    width: parent.width
                                    height: languageColumn.implicitHeight + units.gu(3)
                                    radius: units.gu(root.themeManager
                                        ? root.themeManager.values["components.corner_radius"] : 1.5)
                                    color: root.themeManager
                                        ? root.themeManager.values["background.surface"] : "#1B2935"
                                    border.color: root.themeManager
                                        ? root.themeManager.values["components.border"] : "#30414E"
                                    border.width: units.gu(0.1)

                                    Column {
                                        id: languageColumn
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: units.gu(1.5)
                                        spacing: units.gu(1)

                                        Column {
                                            width: parent.width
                                            spacing: units.gu(0.3)

                                            Text {
                                                text: qsTr("Language")
                                                color: root.primaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(root.bodyTextSize)
                                                font.bold: true
                                            }

                                            Text {
                                                width: parent.width
                                                text: qsTr("Choose the language used by Astro, or follow your device language.")
                                                color: root.secondaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(root.smallTextSize)
                                                wrapMode: Text.WordWrap
                                            }
                                        }

                                        Flow {
                                            width: parent.width
                                            spacing: units.gu(0.6)

                                            Repeater {
                                                model: root.translationManager
                                                    ? root.translationManager.languageOptions : []

                                                delegate: Rectangle {
                                                    property bool selected:
                                                        root.generalPreferences
                                                        && root.generalPreferences.language === modelData.code

                                                    width: languageOptionText.implicitWidth + units.gu(2.5)
                                                    height: units.gu(4)
                                                    radius: units.gu(0.8)
                                                    color: selected ? root.accentColor
                                                        : (root.themeManager
                                                           ? root.themeManager.values["background.surface_raised"]
                                                           : "#263B4D")
                                                    border.color: selected ? root.accentColor
                                                        : (root.themeManager
                                                           ? root.themeManager.values["components.border"]
                                                           : "#30414E")

                                                    Text {
                                                        id: languageOptionText
                                                        anchors.centerIn: parent
                                                        text: modelData.label
                                                        color: selected ? "#FFFFFF" : root.primaryText
                                                        font.family: root.themeFont
                                                        font.pixelSize: units.gu(root.smallTextSize)
                                                    }

                                                    MouseArea {
                                                        anchors.fill: parent
                                                        onClicked: {
                                                            if (root.generalPreferences)
                                                                root.generalPreferences.language = modelData.code
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Text {
                                            width: parent.width
                                            text: root.generalPreferences
                                                && root.generalPreferences.language !== ""
                                                ? "Astro uses your selected language."
                                                : "Astro follows the language configured on your device."
                                            color: root.secondaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(root.smallTextSize)
                                            wrapMode: Text.WordWrap
                                        }
                                    }
                                }
                            }

                            SearchableSetting {
                                width: parent.width
                                searchManager: settingsSearchManager
                                registerDefinition: false
                                settingId: "general.dateFormat"

                                Rectangle {
                                    width: parent.width
                                    height: dateFormatColumn.implicitHeight + units.gu(3)
                                    radius: units.gu(root.themeManager
                                        ? root.themeManager.values["components.corner_radius"] : 1.5)
                                    color: root.themeManager
                                        ? root.themeManager.values["background.surface"] : "#1B2935"
                                    border.color: root.themeManager
                                        ? root.themeManager.values["components.border"] : "#30414E"
                                    border.width: units.gu(0.1)

                                    Column {
                                        id: dateFormatColumn
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: units.gu(1.5)
                                        spacing: units.gu(1)

                                        Column {
                                            width: parent.width
                                            spacing: units.gu(0.3)
                                            Text {
                                                text: qsTr("Date format")
                                                color: root.primaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(root.bodyTextSize)
                                                font.bold: true
                                            }
                                            Text {
                                                text: qsTr("Choose how dates appear in conversation timelines.")
                                                color: root.secondaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(root.smallTextSize)
                                                wrapMode: Text.WordWrap
                                                width: parent.width
                                            }
                                        }

                                        Flow {
                                            width: parent.width
                                            spacing: units.gu(0.6)
                                            Repeater {
                                                model: [
                                                    { label: qsTr("System"), value: "locale" },
                                                    { label: "DD/MM/YYYY", value: "dd/MM/yyyy" },
                                                    { label: "MM/DD/YYYY", value: "MM/dd/yyyy" },
                                                    { label: "YYYY-MM-DD", value: "yyyy-MM-dd" },
                                                    { label: "D MMM YYYY", value: "d MMM yyyy" },
                                                    { label: qsTr("Custom"), value: "custom" }
                                                ]
                                                delegate: Rectangle {
                                                    property bool selected: root.generalPreferences &&
                                                        root.generalPreferences.dateFormat === modelData.value
                                                    width: dateFormatOptionText.implicitWidth + units.gu(2)
                                                    height: units.gu(4)
                                                    radius: units.gu(0.8)
                                                    color: selected ? root.accentColor :
                                                        (root.themeManager ? root.themeManager.values["background.surface_raised"] : "#263B4D")
                                                    border.color: selected ? root.accentColor :
                                                        (root.themeManager ? root.themeManager.values["components.border"] : "#30414E")
                                                    Text {
                                                        id: dateFormatOptionText
                                                        anchors.centerIn: parent
                                                        text: modelData.label
                                                        color: selected ? "#FFFFFF" : root.primaryText
                                                        font.family: root.themeFont
                                                        font.pixelSize: units.gu(root.smallTextSize)
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        onClicked: if (root.generalPreferences)
                                                            root.generalPreferences.dateFormat = modelData.value
                                                    }
                                                }
                                            }
                                        }

                                        ThemedTextField {
                                            width: parent.width
                                            visible: root.generalPreferences &&
                                                root.generalPreferences.dateFormat === "custom"
                                            themeManager: root.themeManager
                                            placeholderText: qsTr("Custom format, e.g. d MMM yyyy")
                                            text: root.generalPreferences
                                                ? root.generalPreferences.customDateFormat : "d MMM yyyy"
                                            onTextChanged: if (root.generalPreferences)
                                                root.generalPreferences.customDateFormat = text
                                        }

                                        Text {
                                            width: parent.width
                                            visible: root.generalPreferences &&
                                                root.generalPreferences.dateFormat === "custom"
                                            text: qsTr("Preview: ") + Qt.formatDate(new Date(2026, 11, 22),
                                                root.generalPreferences
                                                    ? (root.generalPreferences.customDateFormat || "d MMM yyyy")
                                                    : "d MMM yyyy")
                                            color: root.secondaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(root.smallTextSize)
                                        }
                                    }
                                }
                            }

                            SearchableSetting {
                                width: parent.width
                                searchManager: settingsSearchManager
                                registerDefinition: false
                                settingId: "general.clockFormat"

                                Rectangle {
                                    width: parent.width
                                    height: clockFormatColumn.implicitHeight + units.gu(3)
                                    radius: units.gu(root.themeManager
                                        ? root.themeManager.values["components.corner_radius"] : 1.5)
                                    color: root.themeManager
                                        ? root.themeManager.values["background.surface"] : "#1B2935"
                                    border.color: root.themeManager
                                        ? root.themeManager.values["components.border"] : "#30414E"
                                    border.width: units.gu(0.1)

                                    Column {
                                        id: clockFormatColumn
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: units.gu(1.5)
                                        spacing: units.gu(1)

                                        Column {
                                            width: parent.width
                                            spacing: units.gu(0.3)
                                            Text {
                                                text: qsTr("Clock format")
                                                color: root.primaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(root.bodyTextSize)
                                                font.bold: true
                                            }
                                            Text {
                                                text: qsTr("Choose between a 12-hour or 24-hour clock.")
                                                color: root.secondaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(root.smallTextSize)
                                                wrapMode: Text.WordWrap
                                                width: parent.width
                                            }
                                        }

                                        Flow {
                                            width: parent.width
                                            spacing: units.gu(0.6)
                                            Repeater {
                                                model: [
                                                    { label: "12-hour (AM/PM)", value: "12h" },
                                                    { label: "24-hour", value: "24h" }
                                                ]
                                                delegate: Rectangle {
                                                    property bool selected: root.generalPreferences &&
                                                        root.generalPreferences.timeFormat === modelData.value
                                                    width: clockFormatOptionText.implicitWidth + units.gu(2)
                                                    height: units.gu(4)
                                                    radius: units.gu(0.8)
                                                    color: selected ? root.accentColor :
                                                        (root.themeManager ? root.themeManager.values["background.surface_raised"] : "#263B4D")
                                                    border.color: selected ? root.accentColor :
                                                        (root.themeManager ? root.themeManager.values["components.border"] : "#30414E")
                                                    Text {
                                                        id: clockFormatOptionText
                                                        anchors.centerIn: parent
                                                        text: modelData.label
                                                        color: selected ? "#FFFFFF" : root.primaryText
                                                        font.family: root.themeFont
                                                        font.pixelSize: units.gu(root.smallTextSize)
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        onClicked: if (root.generalPreferences)
                                                            root.generalPreferences.timeFormat = modelData.value
                                                    }
                                                }
                                            }
                                        }

                                        Text {
                                            text: qsTr("Preview: ") + (root.generalPreferences &&
                                                root.generalPreferences.timeFormat === "12h"
                                                ? Qt.formatTime(new Date(2026, 11, 22, 13, 5), "h:mm AP")
                                                : Qt.formatTime(new Date(2026, 11, 22, 13, 5), "HH:mm"))
                                            color: root.secondaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(root.smallTextSize)
                                        }
                                    }
                                }
                            }
                        }

                        // ACCOUNT
                        Loader {
                            id: accountSettingsLoader
                            width: parent.width
                            height: active ? (root.selectedCategory === "About Astro"
                                ? detailViewport.height
                                : Math.max(units.gu(10), detailViewport.height - units.gu(9))) : 0
                            active: root.selectedCategory === "Account"
                            source: Qt.resolvedUrl("AccountSettingsPage.qml")

                            onLoaded: {
                                if (item) {
                                    item.backend = root.backend
                                    item.searchManager = settingsSearchManager
                                }
                                item.themeManager = root.themeManager
                            }
                        }

                        // APPEARANCE
                        Loader {
                            width: parent.width
                            height: active ? (root.selectedCategory === "About Astro"
                                ? detailViewport.height
                                : Math.max(units.gu(10), detailViewport.height - units.gu(9))) : 0
                            active: root.selectedCategory === "Appearance"
                            sourceComponent: appearanceSettingsComponent
                        }

                        // NOTIFICATIONS
                        Loader {
                            id: notificationSettingsLoader
                            width: parent.width
                            height: active ? (root.selectedCategory === "About Astro"
                                ? detailViewport.height
                                : Math.max(units.gu(10), detailViewport.height - units.gu(9))) : 0
                            active: root.selectedCategory === "Notifications"
                            sourceComponent: notificationSettingsComponent
                        }

                        // PRIVACY AND SECURITY
                        Loader {
                            width: parent.width
                            height: active ? (root.selectedCategory === "About Astro"
                                ? detailViewport.height
                                : Math.max(units.gu(10), detailViewport.height - units.gu(9))) : 0
                            active: root.selectedCategory === "Privacy & Security"
                            sourceComponent: securitySettingsComponent
                        }



                        // CHATS AND ROOMS
                        Flickable {
                            width: parent.width
                            height: visible ? (root.selectedCategory === "About Astro"
                                ? detailViewport.height
                                : Math.max(units.gu(10), detailViewport.height - units.gu(9))) : 0
                            contentWidth: width
                            contentHeight: chatRoomsContent.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            visible: root.selectedCategory === "Chats & Rooms"

                            Column {
                                id: chatRoomsContent
                                width: parent.width
                                spacing: units.gu(1.5)

                                Text {
                                    width: parent.width
                                    text: qsTr("MESSAGING")
                                    color: root.accentColor
                                    font.family: root.themeFont
                                    font.pixelSize: units.gu(1.35 * root.bodyTextSize / 1.8)
                                    font.bold: true
                                }

                                Repeater {
                                    model: [
                                        {
                                            key: "sendReadReceiptsEnabled",
                                            title: qsTr("Read receipts"),
                                            description: qsTr("Let other people know when you have read their messages. This applies alongside any per-room read-receipt preference."),
                                            fallback: true
                                        },
                                        {
                                            key: "typingIndicatorsEnabled",
                                            title: qsTr("Typing indicators"),
                                            description: qsTr("Send typing notifications while you write, and show typing activity from other room members."),
                                            fallback: true
                                        },
                                        {
                                            key: "groupConsecutiveMessages",
                                            title: qsTr("Group consecutive messages"),
                                            description: qsTr("Group consecutive messages from the same person to make conversations easier to scan."),
                                            fallback: true
                                        },
                                    ]

                                    delegate: SearchableSetting {
                                        width: chatRoomsContent.width
                                        searchManager: settingsSearchManager
                                        registerDefinition: false
                                        settingId: "chats." + (modelData.key === "sendReadReceiptsEnabled" ? "readReceipts" : modelData.key === "typingIndicatorsEnabled" ? "typingIndicators" : "groupMessages")
                                        Rectangle {
                                        width: chatRoomsContent.width
                                        height: chatOptionContent.implicitHeight + units.gu(3)
                                        radius: units.gu(1.5)
                                        color: root.panelColor
                                        border.width: units.dp(1)
                                        border.color: root.themeManager
                                            ? root.themeManager.values["settings.card_border"] : "#344653"

                                        Column {
                                            id: chatOptionContent
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: units.gu(1.5)
                                            spacing: units.gu(0.6)

                                            Row {
                                                width: parent.width
                                                spacing: units.gu(1)

                                                Column {
                                                    width: parent.width - chatOptionSwitch.width - units.gu(1)
                                                    spacing: units.gu(0.3)

                                                    Text {
                                                        width: parent.width
                                                        text: modelData.title
                                                        color: root.primaryText
                                                        font.family: root.themeFont
                                                        font.pixelSize: units.gu(1.8 * root.bodyTextSize / 1.8)
                                                        font.bold: true
                                                        wrapMode: Text.WordWrap
                                                    }

                                                    Text {
                                                        width: parent.width
                                                        text: modelData.description
                                                        color: root.secondaryText
                                                        font.family: root.themeFont
                                                        font.pixelSize: units.gu(1.5 * root.bodyTextSize / 1.8)
                                                        wrapMode: Text.WordWrap
                                                    }
                                                }

                                                Switch {
                                                    id: chatOptionSwitch
                                                    checked: root.chatPreferences
                                                        ? root.chatPreferences[modelData.key]
                                                        : modelData.fallback

                                                    onCheckedChanged: {
                                                        if (root.chatPreferences &&
                                                            root.chatPreferences[modelData.key] !== checked)
                                                            root.chatPreferences[modelData.key] = checked
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    }
                                }

                                SearchableSetting {
                                    width: parent.width
                                    searchManager: settingsSearchManager
                                    registerDefinition: false
                                    settingId: "chats.messageAvatars"
                                    Rectangle {
                                    width: chatRoomsContent.width
                                    height: avatarModeColumn.implicitHeight + units.gu(3)
                                    radius: units.gu(1.5)
                                    color: root.panelColor
                                    border.width: units.dp(1)
                                    border.color: root.themeManager
                                        ? root.themeManager.values["settings.card_border"] : "#344653"

                                    Column {
                                        id: avatarModeColumn
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: units.gu(1.5)
                                        spacing: units.gu(0.8)

                                        Text {
                                            width: parent.width
                                            text: qsTr("Message avatars")
                                            color: root.primaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(1.8 * root.bodyTextSize / 1.8)
                                            font.bold: true
                                        }
                                        Text {
                                            width: parent.width
                                            text: qsTr("Choose when sender profile pictures appear in the conversation.")
                                            color: root.secondaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(1.5 * root.bodyTextSize / 1.8)
                                            wrapMode: Text.WordWrap
                                        }
                                        Rectangle {
                                            width: parent.width
                                            height: units.gu(5)
                                            radius: units.gu(0.9)
                                            color: root.themeManager
                                                ? root.themeManager.values["background.surface_raised"] : "#263744"
                                            border.color: avatarModeMenu.visible
                                                ? root.accentColor
                                                : (root.themeManager
                                                   ? root.themeManager.values["settings.card_border"] : "#526575")
                                            Text {
                                                anchors.left: parent.left
                                                anchors.leftMargin: units.gu(1.3)
                                                anchors.right: avatarModeChevron.left
                                                anchors.rightMargin: units.gu(1)
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: !root.chatPreferences ||
                                                    root.chatPreferences.messageAvatarDisplayMode === "default"
                                                    ? "Default"
                                                    : root.chatPreferences.messageAvatarDisplayMode === "all"
                                                      ? "All — show every message" : "None"
                                                color: root.primaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(1.6 * root.bodyTextSize / 1.8)
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                id: avatarModeChevron
                                                anchors.right: parent.right
                                                anchors.rightMargin: units.gu(1.3)
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: avatarModeMenu.visible ? "⌃" : "⌄"
                                                color: root.secondaryText
                                                font.pixelSize: units.gu(2.2)
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                onClicked: avatarModeMenu.visible = !avatarModeMenu.visible
                                            }
                                        }
                                        Column {
                                            id: avatarModeMenu
                                            width: parent.width
                                            visible: false
                                            spacing: units.gu(0.3)
                                            Repeater {
                                                model: [
                                                    { value: "default", label: "Default", detail: "Show an avatar at the start of each sender's message group." },
                                                    { value: "all", label: "All", detail: "Show an avatar beside every message." },
                                                    { value: "none", label: "None", detail: "Hide message avatars." }
                                                ]
                                                delegate: Rectangle {
                                                    width: avatarModeMenu.width
                                                    height: units.gu(5.2)
                                                    radius: units.gu(0.7)
                                                    color: root.chatPreferences &&
                                                        root.chatPreferences.messageAvatarDisplayMode === modelData.value
                                                        ? (root.themeManager
                                                           ? root.themeManager.values["background.surface_raised"] : "#263744")
                                                        : "transparent"
                                                    Column {
                                                        anchors.left: parent.left
                                                        anchors.right: parent.right
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        anchors.leftMargin: units.gu(1)
                                                        anchors.rightMargin: units.gu(1)
                                                        spacing: units.gu(0.1)
                                                        Text {
                                                            width: parent.width
                                                            text: modelData.label
                                                            color: root.primaryText
                                                            font.family: root.themeFont
                                                            font.bold: true
                                                            font.pixelSize: units.gu(1.55 * root.bodyTextSize / 1.8)
                                                        }
                                                        Text {
                                                            width: parent.width
                                                            text: modelData.detail
                                                            color: root.secondaryText
                                                            font.family: root.themeFont
                                                            font.pixelSize: units.gu(1.25 * root.bodyTextSize / 1.8)
                                                            elide: Text.ElideRight
                                                        }
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        onClicked: {
                                                            if (root.chatPreferences)
                                                                root.chatPreferences.messageAvatarDisplayMode = modelData.value
                                                            avatarModeMenu.visible = false
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                
                                    }
                                }
                            }
                        }

                        // NETWORK DIAGNOSTICS
                        Loader {
                            width: parent.width
                            height: active ? Math.max(units.gu(10), detailViewport.height - units.gu(9)) : 0
                            active: root.selectedCategory === "Network Diagnostics"
                            sourceComponent: networkDiagnosticsComponent
                        }

                        // CALLS
                        Flickable {
                            id: callsSettingsFlickable
                            width: parent.width
                            height: visible ? (root.selectedCategory === "About Astro"
                                ? detailViewport.height
                                : Math.max(units.gu(10), detailViewport.height - units.gu(9))) : 0
                            contentWidth: width
                            contentHeight: callsContent.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            visible: root.selectedCategory === "Calls"

                            Column {
                                id: callsContent
                                width: parent.width
                                spacing: units.gu(1.5)

                                Text {
                                    width: parent.width
                                    text: qsTr("MICROPHONE")
                                    color: root.accentColor
                                    font.family: root.themeFont
                                    font.pixelSize: units.gu(1.35 * root.bodyTextSize / 1.8)
                                    font.bold: true
                                }
                                SearchableSetting {
                                    width: parent.width
                                    searchManager: settingsSearchManager
                                    registerDefinition: false
                                    settingId: "calls.microphone"

                                    Rectangle {
                                    width: parent.width
                                    height: microphoneGainColumn.implicitHeight + units.gu(3)
                                    radius: units.gu(1.5)
                                    color: root.panelColor
                                    border.color: root.themeManager ? root.themeManager.values["components.border"] : "#30414E"
                                    border.width: units.gu(0.1)
                                    Column {
                                        id: microphoneGainColumn
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: units.gu(1.5)
                                        spacing: units.gu(1)
                                        Text {
                                            width: parent.width
                                            text: qsTr("Microphone source")
                                            color: root.primaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(1.6 * root.bodyTextSize / 1.8)
                                        }
                                        OptionSelector {
                                            id: microphoneSourceSelector
                                            width: parent.width
                                            model: root.backend ? root.backend.rtcMicrophoneDevices() : ["Default (system microphone)"]
                                            selectedIndex: {
                                                if (!root.backend) return 0
                                                var selectedDevice = root.backend.rtcMicrophoneDevice()
                                                var index = model.indexOf(selectedDevice)
                                                return index > 0 ? index : 0
                                            }
                                            onSelectedIndexChanged: {
                                                if (root.backend && selectedIndex >= 0)
                                                    root.backend.setRtcMicrophoneDevice(selectedIndex === 0 ? "" : model[selectedIndex])
                                            }
                                        }
                                        Text {
                                            width: parent.width
                                            text: qsTr("Default uses the microphone selected by Ubuntu Touch. A changed source is used the next time you join a call.")
                                            color: root.secondaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(1.25 * root.bodyTextSize / 1.8)
                                            wrapMode: Text.WordWrap
                                        }
                                        Row {
                                            width: parent.width
                                            Text {
                                                width: parent.width - units.gu(8)
                                                text: qsTr("Outgoing microphone volume")
                                                color: root.primaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(1.7 * root.bodyTextSize / 1.8)
                                            }
                                            Text {
                                                width: units.gu(8)
                                                horizontalAlignment: Text.AlignRight
                                                text: Number(microphoneGainSlider.value).toFixed(2) + "×"
                                                color: root.accentColor
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(1.7 * root.bodyTextSize / 1.8)
                                                font.bold: true
                                            }
                                        }
                                        Slider {
                                            id: microphoneGainSlider
                                            width: parent.width
                                            minimumValue: 0.0
                                            maximumValue: 1.5
                                            stepSize: 0.05
                                            value: root.backend ? root.backend.rtcMicrophoneGain() : 1.0
                                            // Apply each drag update immediately instead of waiting
                                            // for the user to release the slider thumb.
                                            live: true
                                            // Lomiri's default value bubble rounds to an integer.
                                            // Keep the displayed gain precise and show its multiplier.
                                            function formatValue(v) {
                                                return Number(v).toFixed(2) + "×"
                                            }
                                            onValueChanged: if (root.backend) root.backend.setRtcMicrophoneGain(value)
                                        }
                                        Row {
                                            width: parent.width
                                            Text {
                                                width: parent.width / 2
                                                text: qsTr("0 · Silent")
                                                color: root.secondaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(1.2 * root.bodyTextSize / 1.8)
                                            }
                                            Text {
                                                width: parent.width / 2
                                                horizontalAlignment: Text.AlignRight
                                                text: qsTr("1.5 · Boost")
                                                color: root.secondaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(1.2 * root.bodyTextSize / 1.8)
                                            }
                                        }
                                        Text {
                                            width: parent.width
                                            text: qsTr("1.00× is the normal microphone level. Boost can make your voice louder, but may also increase background noise or cause clipping.")
                                            color: root.secondaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(1.3 * root.bodyTextSize / 1.8)
                                            wrapMode: Text.WordWrap
                                        }
                                    }
                                    }
                                }

                                CallAudioProcessingSettingsPage {
                                    width: parent.width
                                    themeManager: root.themeManager
                                    audioPreferences: root.audioPreferences
                                    searchManager: settingsSearchManager
                                }
                            }
                        }

                        // MEDIA AND STORAGE
                        Loader {
                            id: mediaSettingsLoader
                            width: parent.width
                            height: active
                                ? Math.max(units.gu(10), detailViewport.height - units.gu(9))
                                : 0
                            active: root.selectedCategory === "Media & Storage"
                            sourceComponent: mediaSettingsComponent
                        }

                        // ABOUT ASTRO
                        Loader {
                            id: aboutSettingsLoader
                            width: parent.width
                            height: active ? (root.selectedCategory === "About Astro"
                                ? detailViewport.height
                                : Math.max(units.gu(10), detailViewport.height - units.gu(9))) : 0
                            active: root.selectedCategory === "About Astro"
                            sourceComponent: aboutSettingsComponent

                        }

                        Item {
                            width: 1
                            height: units.gu(3)
                        }
                    }
                }
            }
        }
    }


        Component {
        id: mediaSettingsComponent

        MediaSettingsPage {
            anchors.fill: parent
            themeManager: root.themeManager
            mediaPreferences: root.mediaPreferences
            searchManager: settingsSearchManager
        }
    }

    Component {
        id: aboutSettingsComponent

        AboutSettingsPage {
            themeManager: root.themeManager
            width: parent.width
            wideLayout: root.wideLayout
        }
    }


    Component {
        id: appearanceSettingsComponent

        AppearanceSettingsPage {
            width: parent.width
            themeManager: root.themeManager
            loginAnimationPreferences: root.loginAnimationPreferences
            sideBannerPreferences: root.loginAnimationPreferences
            searchManager: settingsSearchManager
        }
    }

Component {
        id: notificationSettingsComponent

        NotificationSettingsPage {
            themeManager: root.themeManager
            width: parent.width
            backend: root.backend
            notificationPreferences: root.notificationPreferences
            searchManager: settingsSearchManager
        }
    }

    Component {
        id: securitySettingsComponent

        SecuritySettingsPage {
            themeManager: root.themeManager
            width: parent.width
            backend: root.backend
            searchManager: settingsSearchManager
        }
    }

    // Declarative setting definitions stay alive while category pages are unloaded.
    // Visual page wrappers use only the stable ID to register their live target.
    Component {
        id: generalSettingsDefinitionsComponent

        Item {
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "general.language"
                            title: qsTr("Language")
                            description: qsTr("Choose the language used by Astro.")
                            keywords: "language locale translation localization"
                            category: "General"
                            pageKey: "General"
                            sectionId: "Language"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "general.dateFormat"
                            title: qsTr("Date format")
                            description: qsTr("Choose a preset or enter a custom date format for conversation timelines.")
                            keywords: "date format custom dd mm yyyy locale"
                            category: "General"
                            pageKey: "General"
                            sectionId: "Date and time"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "general.clockFormat"
                            title: qsTr("Clock format")
                            description: qsTr("Choose a 12-hour or 24-hour clock for message timestamps.")
                            keywords: "time clock 12 hour 24 hour am pm"
                            category: "General"
                            pageKey: "General"
                            sectionId: "Date and time"
                        }
        }
    }

    Component {
        id: accountSettingsDefinitionsComponent

        Item {
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "account.displayName"
                            title: qsTr("Display name")
                            description: qsTr("Change the Matrix display name shown to other people.")
                            keywords: "profile name identity matrix"
                            category: "Account"
                            pageKey: "Account"
                            sectionId: "Profile"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "account.profilePicture"
                            title: qsTr("Profile picture")
                            description: qsTr("Change the profile picture associated with your Matrix account.")
                            keywords: "avatar photo image upload"
                            category: "Account"
                            pageKey: "Account"
                            sectionId: "Profile"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "account.logout"
                            title: qsTr("Log out of Matrix")
                            description: qsTr("Sign out of the active Matrix account.")
                            keywords: "sign out session logout"
                            category: "Account"
                            pageKey: "Account"
                            sectionId: "Session"
                        }
        }
    }

    Component {
        id: appearanceSettingsDefinitionsComponent

        Item {
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "appearance.theme"
                            title: qsTr("Theme")
                            description: qsTr("Choose the visual theme used throughout Astro.")
                            keywords: "colour color palette dark light theme"
                            category: "Appearance"
                            pageKey: "Appearance"
                            sectionId: "Theme"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "appearance.loginAnimations"
                            title: qsTr("Login-page animations")
                            description: qsTr("Show decorative theme animations on the storage and Matrix login screens.")
                            keywords: "motion animation login background"
                            category: "Appearance"
                            pageKey: "Appearance"
                            sectionId: "Login-page animations"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "appearance.sideDecorations"
                            title: qsTr("Side decorations")
                            description: qsTr("Configure decorative side banners, their design and visibility.")
                            keywords: "decoration banner side display design"
                            category: "Appearance"
                            pageKey: "Appearance"
                            sectionId: "Side decorations"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "appearance.patternDensity"
                            title: qsTr("Pattern density")
                            description: qsTr("Adjust the density of decorative patterns.")
                            keywords: "pattern density decoration"
                            category: "Appearance"
                            pageKey: "Appearance"
                            sectionId: "Side decorations"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "appearance.decorationWidth"
                            title: qsTr("Decoration width")
                            description: qsTr("Adjust the width of side decorations.")
                            keywords: "width banner decoration"
                            category: "Appearance"
                            pageKey: "Appearance"
                            sectionId: "Side decorations"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "appearance.decorationOpacity"
                            title: qsTr("Decoration opacity")
                            description: qsTr("Adjust the opacity of side decorations.")
                            keywords: "opacity transparency banner"
                            category: "Appearance"
                            pageKey: "Appearance"
                            sectionId: "Side decorations"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "appearance.decorationDisplay"
                            title: qsTr("Decoration display")
                            description: qsTr("Choose where side decorations are shown.")
                            keywords: "side banner display theme default all rooms login off"
                            category: "Appearance"
                            pageKey: "Appearance"
                            sectionId: "Side decorations"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "appearance.decorationDesign"
                            title: qsTr("Decoration design")
                            description: qsTr("Choose the visual style used for side decorations.")
                            keywords: "side banner design style botanical gothic deco circuit stripes"
                            category: "Appearance"
                            pageKey: "Appearance"
                            sectionId: "Side decorations"
                        }
        }
    }

    Component {
        id: notificationsSettingsDefinitionsComponent

        Item {
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "notifications.push"
                            title: qsTr("Push notifications")
                            description: qsTr("Allow the Matrix server to send notifications through the Ubuntu push service.")
                            keywords: "push background closed alerts"
                            category: "Notifications"
                            pageKey: "Notifications"
                            sectionId: "Push notifications"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "notifications.banners"
                            title: qsTr("Banner notifications")
                            description: qsTr("Show notification banners inside Astro while you are using the app.")
                            keywords: "banner in-app alerts"
                            category: "Notifications"
                            pageKey: "Notifications"
                            sectionId: "Banner notifications"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "notifications.callerName"
                            title: qsTr("Show caller name")
                            description: qsTr("Include the verified caller's Matrix display name in incoming-call push notifications.")
                            keywords: "caller name incoming call privacy"
                            category: "Notifications"
                            pageKey: "Notifications"
                            sectionId: "Incoming calls"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "notifications.privacy"
                            title: qsTr("Notification privacy")
                            description: qsTr("Choose how much information Astro includes in message notifications and previews.")
                            keywords: "privacy message preview lock screen"
                            category: "Notifications"
                            pageKey: "Notifications"
                            sectionId: "Notification privacy"
                        }
        }
    }

    Component {
        id: securitySettingsDefinitionsComponent

        Item {
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "security.backgroundActivity"
                            title: qsTr("Allow Astro to run in the background")
                            description: qsTr("Allow background activity so Astro can receive notifications and maintain services.")
                            keywords: "background battery activity"
                            category: "Privacy & Security"
                            pageKey: "Privacy & Security"
                            sectionId: "Background activity"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "security.encryptedStorage"
                            title: qsTr("Encrypted Astro storage")
                            description: qsTr("Lock your local storage to secure your Astro data.")
                            keywords: "encrypted vault storage local data"
                            category: "Privacy & Security"
                            pageKey: "Privacy & Security"
                            sectionId: "Astro storage"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "security.requirePassword"
                            title: qsTr("Require password at startup")
                            description: qsTr("Require your storage password when Astro starts.")
                            keywords: "password startup unlock authentication"
                            category: "Privacy & Security"
                            pageKey: "Privacy & Security"
                            sectionId: "Astro storage"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "security.lock"
                            title: qsTr("Lock Astro")
                            description: qsTr("Lock the local Astro storage now.")
                            keywords: "lock vault secure"
                            category: "Privacy & Security"
                            pageKey: "Privacy & Security"
                            sectionId: "Astro storage"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "security.roomKeyTransfer"
                            title: qsTr("Room encryption keys")
                            description: qsTr("Import or export password-protected Matrix room keys.")
                            keywords: "room keys encryption import export backup"
                            category: "Privacy & Security"
                            pageKey: "Privacy & Security"
                            sectionId: "Encryption"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "security.verifiedOnly"
                            title: qsTr("Only send to verified users")
                            description: qsTr("In encrypted rooms, share decryption keys only with devices trusted through verification.")
                            keywords: "verified trusted cross-signed devices encryption"
                            category: "Privacy & Security"
                            pageKey: "Privacy & Security"
                            sectionId: "Encrypted rooms"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "security.unverifiedCalls"
                            title: qsTr("Allow calls with unverified devices")
                            description: qsTr("Allow encrypted calls to exchange media keys with devices that are not cross-signed by their owner.")
                            keywords: "unverified devices calls media keys trust"
                            category: "Privacy & Security"
                            pageKey: "Privacy & Security"
                            sectionId: "Encrypted calls"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "security.registeredDevices"
                            title: qsTr("Registered devices")
                            description: qsTr("Review and manage devices registered to your Matrix account.")
                            keywords: "sessions devices rename revoke sign out"
                            category: "Privacy & Security"
                            pageKey: "Privacy & Security"
                            sectionId: "Registered devices"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "security.deleteAll"
                            title: qsTr("Delete Everything")
                            description: qsTr("Permanently delete encrypted Astro storage, your Matrix session and local Matrix data.")
                            keywords: "delete erase remove reset wipe"
                            category: "Privacy & Security"
                            pageKey: "Privacy & Security"
                            sectionId: "Delete data"
                        }
        }
    }

    Component {
        id: chatsSettingsDefinitionsComponent

        Item {
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "chats.messageAvatars"
                            title: qsTr("Message avatars")
                            description: qsTr("Show avatars alongside messages in chats.")
                            keywords: "avatar sender profile image messages"
                            category: "Chats & Rooms"
                            pageKey: "Chats & Rooms"
                            sectionId: "Messages"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "chats.readReceipts"
                            title: qsTr("Read receipts")
                            description: qsTr("Let other people know when you have read their messages.")
                            keywords: "read receipts seen message"
                            category: "Chats & Rooms"
                            pageKey: "Chats & Rooms"
                            sectionId: "Messaging"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "chats.typingIndicators"
                            title: qsTr("Typing indicators")
                            description: qsTr("Send typing notifications and show typing activity from other room members.")
                            keywords: "typing notifications activity"
                            category: "Chats & Rooms"
                            pageKey: "Chats & Rooms"
                            sectionId: "Messaging"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "chats.groupMessages"
                            title: qsTr("Group consecutive messages")
                            description: qsTr("Group consecutive messages from the same person.")
                            keywords: "message grouping conversation layout"
                            category: "Chats & Rooms"
                            pageKey: "Chats & Rooms"
                            sectionId: "Messaging"
                        }
        }
    }

    Component {
        id: callsSettingsDefinitionsComponent

        Item {
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "calls.microphone"
                            title: qsTr("Microphone source and volume")
                            description: qsTr("Choose the microphone input and adjust outgoing microphone level.")
                            keywords: "input device source gain volume sensitivity boost"
                            category: "Calls"
                            pageKey: "Calls"
                            sectionId: "Microphone"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "calls.audio.echoCancellationEnabled"
                            title: qsTr("Echo cancellation")
                            description: qsTr("Reduces the sound of other participants coming back through your microphone.")
                            keywords: "audio call microphone processing enhancement echo"
                            category: "Calls"
                            pageKey: "Calls"
                            sectionId: "Audio processing"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "calls.audio.noiseSuppressionEnabled"
                            title: qsTr("Noise suppression")
                            description: qsTr("Reduces background noise such as fans, traffic and room noise.")
                            keywords: "audio call microphone processing enhancement noise"
                            category: "Calls"
                            pageKey: "Calls"
                            sectionId: "Audio processing"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "calls.audio.highPassFilterEnabled"
                            title: qsTr("High-pass filter")
                            description: qsTr("Reduces low-frequency rumble, handling noise and microphone vibration.")
                            keywords: "audio call microphone processing enhancement filter"
                            category: "Calls"
                            pageKey: "Calls"
                            sectionId: "Audio processing"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "calls.audio.automaticMicrophoneGainEnabled"
                            title: qsTr("Automatic microphone gain")
                            description: qsTr("Automatically adjusts microphone sensitivity as your speaking volume changes.")
                            keywords: "audio call microphone processing enhancement volume gain"
                            category: "Calls"
                            pageKey: "Calls"
                            sectionId: "Audio processing"
                        }
        }
    }

    Component {
        id: mediaSettingsDefinitionsComponent

        Item {
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "media.linkPreviews"
                            title: qsTr("Show link previews")
                            description: qsTr("Automatically show webpage titles, descriptions and images for links shared in chats.")
                            keywords: "webpage preview URL images description"
                            category: "Media & Storage"
                            pageKey: "Media & Storage"
                            sectionId: "Link previews"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "media.gifSupport"
                            title: qsTr("Enable GIF support")
                            description: qsTr("Show the GIF finder in chats and allow searching and sending animated GIFs.")
                            keywords: "animated images gif search send"
                            category: "Media & Storage"
                            pageKey: "Media & Storage"
                            sectionId: "GIF support"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "media.gifOptions"
                            title: qsTr("GIF options")
                            description: qsTr("Configure GIF search behaviour and related options.")
                            keywords: "gif preferences options"
                            category: "Media & Storage"
                            pageKey: "Media & Storage"
                            sectionId: "GIF options"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "media.gifSources"
                            title: qsTr("GIF sources")
                            description: qsTr("Choose which services appear in combined GIF searches.")
                            keywords: "providers services sources search"
                            category: "Media & Storage"
                            pageKey: "Media & Storage"
                            sectionId: "GIF sources"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "media.mastodonInstances"
                            title: qsTr("Additional Fediverse instances")
                            description: qsTr("Search public GIF hashtags on extra Mastodon-compatible servers.")
                            keywords: "fediverse mastodon instances servers domains"
                            category: "Media & Storage"
                            pageKey: "Media & Storage"
                            sectionId: "GIF sources"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "media.threadiverseInstances"
                            title: qsTr("Additional Lemmy and PieFed instances")
                            description: qsTr("Add public instances to include them in GIF searches and Popular GIFs.")
                            keywords: "lemmy piefed threadiverse instances"
                            category: "Media & Storage"
                            pageKey: "Media & Storage"
                            sectionId: "GIF sources"
                        }
            SearchableSetting {
                            searchManager: settingsSearchManager
                            settingId: "media.communities"
                            title: qsTr("Fediverse communities")
                            description: qsTr("Choose communities used for GIF discovery.")
                            keywords: "fediverse communities hashtags"
                            category: "Media & Storage"
                            pageKey: "Media & Storage"
                            sectionId: "GIF sources"
                        }
        }
    }
    Component {
        id: callAudioProcessingComponent

        CallAudioProcessingSettingsPage {
            width: parent.width
            themeManager: root.themeManager
            audioPreferences: root.audioPreferences
            searchManager: settingsSearchManager
        }
    }

    Component {
        id: networkDiagnosticsComponent

        NetworkDiagnosticsPage {
            themeManager: root.themeManager
            width: parent.width
            backend: root.backend
        }
    }

    Rectangle {
        id: settingsSearchPanel
        visible: root.settingsSearchText.trim().length > 0
        z: 1000
        // Occupy the complete content area while searching. The header
        // remains available for editing or clearing the query.
        x: 0
        y: header.height
        width: root.width
        height: Math.max(0, root.height - header.height)
        radius: 0
        color: root.raisedColor
        border.color: root.themeManager
                      ? root.themeManager.values["settings.card_border"] : "#405464"
        border.width: 1
        clip: true

        Column {
            id: searchResultsColumn
            anchors.fill: parent
            anchors.margins: units.gu(1)
            spacing: units.gu(0.5)

            Text {
                width: parent.width
                height: units.gu(3)
                verticalAlignment: Text.AlignVCenter
                text: (root.settingsSearchResults.length > 0
                       ? "SETTINGS RESULTS" : "NO MATCHING SETTINGS")
                      + " · " + settingsSearchManager.entries.length + " INDEXED"
                color: root.secondaryText
                font.family: root.themeFont
                font.pixelSize: units.gu(1.25)
                font.bold: true
                leftPadding: units.gu(0.5)
            }

            ListView {
                id: searchResultsList
                width: parent.width
                height: Math.max(0, parent.height - units.gu(4))
                visible: root.settingsSearchResults.length > 0
                clip: true
                model: root.settingsSearchResults
                spacing: units.gu(0.5)
                boundsBehavior: Flickable.StopAtBounds

                delegate: Rectangle {
                    width: searchResultsList.width
                    height: units.gu(7)
                    radius: units.gu(1)
                    color: searchResultMouse.pressed ? root.panelColor : "transparent"

                    Column {
                        anchors.fill: parent
                        anchors.leftMargin: units.gu(1)
                        anchors.rightMargin: units.gu(1)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: units.gu(0.2)

                        Text {
                            width: parent.width
                            text: modelData.title
                            color: root.primaryText
                            font.family: root.themeFont
                            font.pixelSize: units.gu(root.bodyTextSize)
                            font.bold: true
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            text: modelData.category + " · " + modelData.description
                            color: root.secondaryText
                            font.family: root.themeFont
                            font.pixelSize: units.gu(root.smallTextSize)
                            elide: Text.ElideRight
                        }
                    }

                    MouseArea {
                        id: searchResultMouse
                        anchors.fill: parent
                        onClicked: root.openSearchResult(modelData)
                    }
                }
            }

            Text {
                width: parent.width
                visible: root.settingsSearchResults.length === 0
                height: visible ? Math.max(units.gu(4), implicitHeight + units.gu(1)) : 0
                text: settingsSearchManager.entries.length === 0
                      ? "No settings have been registered yet. Open a settings section, then search again."
                      : "No settings match this search. Try a different keyword."
                color: root.secondaryText
                font.family: root.themeFont
                font.pixelSize: units.gu(root.smallTextSize)
                wrapMode: Text.WordWrap
                leftPadding: units.gu(0.5)
                verticalAlignment: Text.AlignVCenter
            }
        }
    }

}

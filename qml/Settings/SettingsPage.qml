
import QtQuick 2.7
import Lomiri.Components 1.3
import QtQuick.Layouts 1.3

Item {
    id: root

    property var backend
    property var themeManager
    property var notificationPreferences
    property var loginAnimationPreferences
    property var generalPreferences
    property var mediaPreferences
    signal backRequested()

    property string selectedCategory: ""
    property bool wideLayout: width >= units.gu(90)
    property bool gifOptionsExpanded: false

    readonly property color pageColor: themeManager ? themeManager.values["background.page"] : "#101820"
    readonly property color panelColor: themeManager ? themeManager.values["header.background"] : "#1B2935"
    readonly property color raisedColor: themeManager ? themeManager.values["background.surface_raised"] : "#223342"
    readonly property color accentColor: themeManager ? themeManager.values["components.accent"] : "#a78bfa"
    readonly property color primaryText: themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color headerText: themeManager ? themeManager.values["header.text"] : "#F4F6F8"
    readonly property color headerIcon: themeManager ? themeManager.values["header.icon"] : "#F4F6F8"
    readonly property color secondaryText: themeManager ? themeManager.values["text.secondary"] : "#A8B7C5"
    readonly property string themeFont: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"
    readonly property string themeHeadingFontFamily: themeManager ? (themeManager.values["text.heading_font_family"] || themeManager.values["text.font_family"]) : "Ubuntu"
    readonly property real bodyTextSize: themeManager ? themeManager.values["text.body_size"] : 1.8
    readonly property real smallTextSize: themeManager ? themeManager.values["text.small_size"] : 1.3
    readonly property real headingTextSize: themeManager ? themeManager.values["text.heading_size"] : 2.8

    property var categories: [
        { name: "General", subtitle: "Language and accessibility", symbol: "⚙" },
        { name: "Account", subtitle: "Matrix identity and sign-in", symbol: "♙" },
        { name: "Appearance", subtitle: "Themes, colours and chat layout", symbol: "◐" },
        { name: "Notifications", subtitle: "Messages, alerts and sounds", symbol: "♢" },
        { name: "Privacy & Security", subtitle: "Encryption and account security", symbol: "◆" },
        { name: "Chats & Rooms", subtitle: "Messages and room behaviour", symbol: "▤" },
        { name: "Calls", subtitle: "Audio, video and screen sharing", symbol: "🕽" },
        { name: "Network Diagnostics", subtitle: "Connection status and bearer information", symbol: "⌁" },
        { name: "Media & Storage", subtitle: "Images, stickers, downloads and cache", symbol: "▧" },
        { name: "About Astro", subtitle: "Version and project information", symbol: "ⓘ" }
    ]

    function selectCategory(name) {
        if (selectedCategory !== name)
            selectedCategory = name
    }

    function customFediverseInstances() {
        if (!mediaPreferences)
            return []
        try {
            var values = JSON.parse(
                String(mediaPreferences.gifFediverseCustomInstancesJson || "[]")
            )
            return values instanceof Array ? values : []
        } catch (e) {
            return []
        }
    }

    function addCustomFediverseInstance(value) {
        if (!mediaPreferences)
            return false
        var host = String(value || "").trim().toLowerCase()
        host = host.replace(/^https?:\/\//, "").replace(/\/$/, "")
        if (!/^[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?$/.test(host) ||
                host.indexOf(".") < 0 || host.indexOf("..") >= 0) {
            customFediverseInstanceError = "Enter a valid instance domain, e.g. example.social."
            return false
        }
        var values = customFediverseInstances()
        if (["mastodon.social", "mastodon.online", "fosstodon.org"].indexOf(host) >= 0 ||
                values.indexOf(host) >= 0) {
            customFediverseInstanceError = "That instance is already included."
            return false
        }
        if (values.length >= 8) {
            customFediverseInstanceError = "You can add up to 8 custom instances."
            return false
        }
        values.push(host)
        mediaPreferences.gifFediverseCustomInstancesJson = JSON.stringify(values)
        customFediverseInstanceError = ""
        return true
    }

    function removeCustomFediverseInstance(index) {
        if (!mediaPreferences)
            return
        var values = customFediverseInstances()
        if (index < 0 || index >= values.length)
            return
        values.splice(index, 1)
        mediaPreferences.gifFediverseCustomInstancesJson = JSON.stringify(values)
    }

    property string customFediverseInstanceError: ""

    function customThreadiverseInstances(kind) {
        if (!mediaPreferences)
            return []
        var key = kind === "piefed"
                ? "gifPieFedCustomInstancesJson"
                : "gifLemmyCustomInstancesJson"
        try {
            var values = JSON.parse(String(mediaPreferences[key] || "[]"))
            return values instanceof Array ? values : []
        } catch (e) {
            return []
        }
    }

    function addCustomThreadiverseInstance(kind, value) {
        if (!mediaPreferences)
            return false
        var host = String(value || "").trim().toLowerCase()
        host = host.replace(/^https?:\/\//, "").replace(/\/$/, "")
        if (!/^[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?$/.test(host) ||
                host.indexOf(".") < 0 || host.indexOf("..") >= 0) {
            customThreadiverseInstanceError = "Enter a valid instance domain, e.g. example.org."
            return false
        }
        var values = customThreadiverseInstances(kind)
        var defaults = kind === "piefed"
                ? ["piefed.social", "piefed.zip", "piefed.ca", "piefed.blahaj.zone", "piefed.world"]
                : ["lemmy.world", "sh.itjust.works", "programming.dev", "lemmy.zip", "feddit.org"]
        if (defaults.indexOf(host) >= 0 || values.indexOf(host) >= 0) {
            customThreadiverseInstanceError = "That instance is already included."
            return false
        }
        if (values.length >= 8) {
            customThreadiverseInstanceError = "You can add up to 8 custom instances of each type."
            return false
        }
        values.push(host)
        var key = kind === "piefed"
                ? "gifPieFedCustomInstancesJson"
                : "gifLemmyCustomInstancesJson"
        mediaPreferences[key] = JSON.stringify(values)
        customThreadiverseInstanceError = ""
        return true
    }

    function removeCustomThreadiverseInstance(kind, index) {
        if (!mediaPreferences)
            return
        var values = customThreadiverseInstances(kind)
        if (index < 0 || index >= values.length)
            return
        values.splice(index, 1)
        var key = kind === "piefed"
                ? "gifPieFedCustomInstancesJson"
                : "gifLemmyCustomInstancesJson"
        mediaPreferences[key] = JSON.stringify(values)
    }

    property string customThreadiverseInstanceError: ""

    function categorySubtitle(name) {
        for (var i = 0; i < categories.length; ++i) {
            if (categories[i].name === name)
                return categories[i].subtitle
        }
        return ""
    }

    Component.onCompleted: {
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
            height: units.gu(8)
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

                    Text {

                        font.family: root.themeHeadingFontFamily
                        text: root.selectedCategory === ""
                              || root.wideLayout
                              ? "Settings" : root.selectedCategory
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
            }
        }

        // Adaptive navigation and detail area
        Row {
            width: parent.width
            height: parent.height - header.height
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
                            text: "YOUR PREFERENCES"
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
                                            text: modelData.name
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
                            text: root.selectedCategory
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

                            Rectangle {
                                width: parent.width
                                height: units.gu(8)
                                radius: units.gu(root.themeManager
                                    ? root.themeManager.values["components.corner_radius"] : 1.5)
                                color: root.themeManager
                                    ? root.themeManager.values["background.surface"] : "#1B2935"
                                border.color: root.themeManager
                                    ? root.themeManager.values["components.border"] : "#30414E"
                                border.width: units.gu(0.1)

                                Row {
                                    anchors.fill: parent
                                    anchors.margins: units.gu(1.5)
                                    spacing: units.gu(1)

                                    Column {
                                        width: parent.width - units.gu(13)
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: units.gu(0.3)

                                        Text {
                                            text: "Language"
                                            color: root.primaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(root.bodyTextSize)
                                            font.bold: true
                                        }

                                        Text {
                                            text: "Choose the language used by Astro."
                                            color: root.secondaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(root.smallTextSize)
                                            wrapMode: Text.WordWrap
                                        }
                                    }

                                    Rectangle {
                                        width: units.gu(11)
                                        height: units.gu(4)
                                        radius: units.gu(1)
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: root.themeManager
                                            ? root.themeManager.values["settings.category_selected"] : "#263B4D"
                                        border.color: root.accentColor
                                        border.width: units.gu(0.2)

                                        Text {
                                            anchors.centerIn: parent
                                            text: "English"
                                            color: root.primaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(root.bodyTextSize)
                                            font.bold: true
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            onClicked: {
                                                if (root.generalPreferences)
                                                    root.generalPreferences.language = "en"
                                            }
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
                                if (item)
                                    item.backend = root.backend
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
                                spacing: units.gu(1)

                            Text {

                                font.family: root.themeFont
                                width: parent.width
                                text: "Chat and room preferences will be added here when the functionality is implemented."
                                color: root.secondaryText
                                font.pixelSize: units.gu(1.6 * root.bodyTextSize / 1.8)
                                wrapMode: Text.WordWrap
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
                                    text: "MICROPHONE"
                                    color: root.accentColor
                                    font.family: root.themeFont
                                    font.pixelSize: units.gu(1.35 * root.bodyTextSize / 1.8)
                                    font.bold: true
                                }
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
                                            text: "Microphone source"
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
                                            text: "Default uses the microphone selected by Ubuntu Touch. A changed source is used the next time you join a call."
                                            color: root.secondaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(1.25 * root.bodyTextSize / 1.8)
                                            wrapMode: Text.WordWrap
                                        }
                                        Row {
                                            width: parent.width
                                            Text {
                                                width: parent.width - units.gu(8)
                                                text: "Outgoing microphone volume"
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
                                                text: "0 · Silent"
                                                color: root.secondaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(1.2 * root.bodyTextSize / 1.8)
                                            }
                                            Text {
                                                width: parent.width / 2
                                                horizontalAlignment: Text.AlignRight
                                                text: "1.5 · Boost"
                                                color: root.secondaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(1.2 * root.bodyTextSize / 1.8)
                                            }
                                        }
                                        Text {
                                            width: parent.width
                                            text: "1.00× is the normal microphone level. Boost can make your voice louder, but may also increase background noise or cause clipping."
                                            color: root.secondaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(1.3 * root.bodyTextSize / 1.8)
                                            wrapMode: Text.WordWrap
                                        }
                                    }
                                }
                            }
                        }

                        // MEDIA AND STORAGE
                        Flickable {
                            width: parent.width
                            height: visible ? (root.selectedCategory === "About Astro"
                                ? detailViewport.height
                                : Math.max(units.gu(10), detailViewport.height - units.gu(9))) : 0
                            contentWidth: width
                            contentHeight: mediaContent.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            visible: root.selectedCategory === "Media & Storage"

                            Column {
                                id: mediaContent
                                width: parent.width
                                spacing: units.gu(1.2)

                                Text {
                                    width: parent.width
                                    text: "GIF SUPPORT"
                                    color: root.accentColor
                                    font.family: root.themeFont
                                    font.pixelSize: units.gu(1.35 * root.bodyTextSize / 1.8)
                                    font.bold: true
                                }

                                Rectangle {
                                    width: parent.width
                                    height: units.gu(8)
                                    radius: units.gu(1.2)
                                    color: root.themeManager
                                        ? root.themeManager.values["background.surface"] : "#1B2935"
                                    border.color: root.themeManager
                                        ? root.themeManager.values["components.border"] : "#30414E"
                                    border.width: units.gu(0.1)

                                    Row {
                                        anchors.fill: parent
                                        anchors.margins: units.gu(1.5)
                                        spacing: units.gu(1)

                                        Column {
                                            width: parent.width - units.gu(9)
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: units.gu(0.3)

                                            Text {
                                                width: parent.width
                                                text: "Enable GIF support"
                                                color: root.primaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(root.bodyTextSize)
                                                font.bold: true
                                            }
                                            Text {
                                                width: parent.width
                                                text: "Show the GIF finder in chats and allow searching and sending animated GIFs."
                                                color: root.secondaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(root.smallTextSize)
                                                wrapMode: Text.WordWrap
                                            }
                                        }

                                        Rectangle {
                                            width: units.gu(5)
                                            height: units.gu(3)
                                            radius: units.gu(1.5)
                                            anchors.verticalCenter: parent.verticalCenter
                                            color: root.mediaPreferences && root.mediaPreferences.gifSupportEnabled
                                                ? root.accentColor : root.raisedColor

                                            Rectangle {
                                                width: units.gu(2.2)
                                                height: units.gu(2.2)
                                                radius: width / 2
                                                anchors.verticalCenter: parent.verticalCenter
                                                x: root.mediaPreferences && root.mediaPreferences.gifSupportEnabled
                                                    ? parent.width - width - units.gu(0.4) : units.gu(0.4)
                                                color: "#FFFFFF"
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                onClicked: {
                                                    if (root.mediaPreferences)
                                                        root.mediaPreferences.gifSupportEnabled =
                                                            !root.mediaPreferences.gifSupportEnabled
                                                }
                                            }
                                        }
                                    }
                                }

                                // Keep the enable switch visible on its own. All
                                // provider and instance controls live in this disclosure.
                                Rectangle {
                                    width: mediaContent.width
                                    height: units.gu(6)
                                    radius: units.gu(1)
                                    color: root.themeManager
                                        ? root.themeManager.values["background.surface"] : "#1B2935"
                                    border.color: root.themeManager
                                        ? root.themeManager.values["components.border"] : "#30414E"
                                    border.width: units.gu(0.1)
                                    visible: root.mediaPreferences && root.mediaPreferences.gifSupportEnabled
                                    Row {
                                        anchors.fill: parent
                                        anchors.margins: units.gu(1.2)
                                        spacing: units.gu(1)
                                        Text {
                                            width: parent.width - units.gu(4)
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "GIF options"
                                            color: root.primaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(root.bodyTextSize)
                                            font.bold: true
                                        }
                                        Text {
                                            width: units.gu(3)
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.gifOptionsExpanded ? "▴" : "▾"
                                            color: root.accentColor
                                            font.pixelSize: units.gu(2.4)
                                            horizontalAlignment: Text.AlignHCenter
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: root.gifOptionsExpanded = !root.gifOptionsExpanded
                                    }
                                }

                                Column {
                                    id: gifOptionsContent
                                    width: mediaContent.width
                                    spacing: units.gu(1)
                                    height: root.mediaPreferences && root.mediaPreferences.gifSupportEnabled &&
                                            root.gifOptionsExpanded ? childrenRect.height : 0
                                    visible: height > 0
                                    clip: true

                                Text {
                                    width: parent.width
                                    visible: root.mediaPreferences && root.mediaPreferences.gifSupportEnabled
                                    text: "GIF SOURCES"
                                    color: root.accentColor
                                    font.family: root.themeFont
                                    font.pixelSize: units.gu(1.35 * root.bodyTextSize / 1.8)
                                    font.bold: true
                                }

                                Text {
                                    width: parent.width
                                    visible: root.mediaPreferences && root.mediaPreferences.gifSupportEnabled
                                    text: "Choose which services appear in combined GIF searches. All are enabled by default."
                                    color: root.secondaryText
                                    font.family: root.themeFont
                                    font.pixelSize: units.gu(1.35 * root.bodyTextSize / 1.8)
                                    wrapMode: Text.WordWrap
                                }

                                Repeater {
                                    model: [
                                        { key: "gifWikimediaEnabled", name: "Wikimedia Commons", detail: "Openly licensed media from Wikimedia Commons." },
                                        { key: "gifOpenverseEnabled", name: "Openverse", detail: "Searches openly licensed images and GIFs." },
                                        { key: "gifCitiesEnabled", name: "GifCities", detail: "Archived GeoCities GIFs; reuse rights may vary." },
                                        { key: "gifFediverseEnabled", name: "Fediverse (Mastodon, Lemmy, PieFed)", detail: "Public GIF posts from Mastodon, Lemmy and PieFed instances." },
                                        { key: "gifFediverseNsfwEnabled", name: "Provide NSFW GIFs", detail: "Include Fediverse posts marked sensitive or carrying a content warning. Disabled by default." }
                                    ]
                                    delegate: Rectangle {
                                        width: mediaContent.width
                                        height: root.mediaPreferences && root.mediaPreferences.gifSupportEnabled &&
                                                (modelData.key !== "gifFediverseNsfwEnabled" || root.mediaPreferences.gifFediverseEnabled)
                                                ? units.gu(7) : 0
                                        visible: root.mediaPreferences && root.mediaPreferences.gifSupportEnabled &&
                                                 (modelData.key !== "gifFediverseNsfwEnabled" || root.mediaPreferences.gifFediverseEnabled)
                                        radius: units.gu(1)
                                        color: root.themeManager
                                            ? root.themeManager.values["background.surface"] : "#1B2935"
                                        border.color: root.themeManager
                                            ? root.themeManager.values["components.border"] : "#30414E"
                                        border.width: units.gu(0.1)

                                        Row {
                                            anchors.fill: parent
                                            anchors.margins: units.gu(1.2)
                                            spacing: units.gu(1)

                                            Column {
                                                width: parent.width - units.gu(8)
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: units.gu(0.2)
                                                Text {
                                                    width: parent.width
                                                    text: modelData.name
                                                    color: root.primaryText
                                                    font.family: root.themeFont
                                                    font.pixelSize: units.gu(root.bodyTextSize)
                                                    font.bold: true
                                                }
                                                Text {
                                                    width: parent.width
                                                    text: modelData.detail
                                                    color: root.secondaryText
                                                    font.family: root.themeFont
                                                    font.pixelSize: units.gu(root.smallTextSize)
                                                    wrapMode: Text.WordWrap
                                                }
                                            }

                                            Rectangle {
                                                width: units.gu(4)
                                                height: units.gu(4)
                                                radius: units.gu(0.7)
                                                anchors.verticalCenter: parent.verticalCenter
                                                color: root.mediaPreferences && root.mediaPreferences[modelData.key]
                                                    ? root.accentColor : "transparent"
                                                border.width: units.gu(0.2)
                                                border.color: root.mediaPreferences && root.mediaPreferences[modelData.key]
                                                    ? root.accentColor : root.secondaryText
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: "✓"
                                                    color: "#FFFFFF"
                                                    font.pixelSize: units.gu(2.5)
                                                    visible: root.mediaPreferences && root.mediaPreferences[modelData.key]
                                                }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    onClicked: {
                                                        if (root.mediaPreferences)
                                                            root.mediaPreferences[modelData.key] =
                                                                !root.mediaPreferences[modelData.key]
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // User-managed Mastodon-compatible search instances.
                                Rectangle {
                                    width: mediaContent.width
                                    height: root.mediaPreferences &&
                                            root.mediaPreferences.gifSupportEnabled &&
                                            root.mediaPreferences.gifFediverseEnabled
                                            ? mastodonInstancesContent.implicitHeight + units.gu(3.2) : 0
                                    visible: height > 0
                                    radius: units.gu(1)
                                    color: root.themeManager
                                        ? root.themeManager.values["background.surface"] : "#1B2935"
                                    border.color: root.themeManager
                                        ? root.themeManager.values["components.border"] : "#30414E"
                                    border.width: units.gu(0.1)

                                    Column {
                                        id: mastodonInstancesContent
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: units.gu(1.6)
                                        height: implicitHeight
                                        spacing: units.gu(0.9)

                                        Text {
                                            width: parent.width
                                            text: "Additional Fediverse instances"
                                            color: root.primaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(root.bodyTextSize)
                                            font.bold: true
                                        }
                                        Text {
                                            width: parent.width
                                            text: "Search public GIF hashtags on extra Mastodon-compatible servers. Enter a domain only; each added server increases the number of requests."
                                            color: root.secondaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(root.smallTextSize)
                                            wrapMode: Text.WordWrap
                                        }
                                        Row {
                                            width: parent.width
                                            height: units.gu(4.5)
                                            spacing: units.gu(0.8)
                                            Rectangle {
                                                width: parent.width - addFediverseInstanceButton.width - units.gu(0.8)
                                                height: parent.height
                                                radius: units.gu(0.7)
                                                color: root.raisedColor
                                                TextInput {
                                                    id: customFediverseInstanceInput
                                                    anchors.fill: parent
                                                    anchors.margins: units.gu(0.8)
                                                    verticalAlignment: TextInput.AlignVCenter
                                                    color: root.primaryText
                                                    font.family: root.themeFont
                                                    font.pixelSize: units.gu(root.bodyTextSize)
                                                    clip: true
                                                    selectByMouse: true
                                                    inputMethodHints: Qt.ImhUrlCharactersOnly
                                                    onAccepted: {
                                                        if (root.addCustomFediverseInstance(text))
                                                            text = ""
                                                    }
                                                    Text {
                                                        anchors.fill: parent
                                                        verticalAlignment: Text.AlignVCenter
                                                        text: "e.g. mastodon.example"
                                                        color: root.secondaryText
                                                        font.pixelSize: units.gu(root.smallTextSize)
                                                        visible: customFediverseInstanceInput.text.length === 0
                                                    }
                                                }
                                            }
                                            Rectangle {
                                                id: addFediverseInstanceButton
                                                width: units.gu(7)
                                                height: parent.height
                                                radius: units.gu(0.7)
                                                color: root.accentColor
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: "Add"
                                                    color: "#FFFFFF"
                                                    font.family: root.themeFont
                                                    font.pixelSize: units.gu(root.bodyTextSize)
                                                    font.bold: true
                                                }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    onClicked: {
                                                        if (root.addCustomFediverseInstance(customFediverseInstanceInput.text))
                                                            customFediverseInstanceInput.text = ""
                                                    }
                                                }
                                            }
                                        }
                                        Text {
                                            width: parent.width
                                            text: root.customFediverseInstanceError
                                            color: "#E7A0A0"
                                            font.pixelSize: units.gu(root.smallTextSize)
                                            visible: text !== ""
                                            wrapMode: Text.WordWrap
                                        }
                                        Repeater {
                                            model: root.customFediverseInstances()
                                            delegate: Row {
                                                width: parent.width
                                                height: units.gu(3.5)
                                                spacing: units.gu(1)
                                                Text {
                                                    width: parent.width - units.gu(5)
                                                    height: parent.height
                                                    text: modelData
                                                    color: root.primaryText
                                                    font.family: root.themeFont
                                                    font.pixelSize: units.gu(root.bodyTextSize)
                                                    verticalAlignment: Text.AlignVCenter
                                                }
                                                Text {
                                                    width: units.gu(4)
                                                    height: parent.height
                                                    text: "Remove"
                                                    color: root.accentColor
                                                    font.pixelSize: units.gu(root.smallTextSize)
                                                    horizontalAlignment: Text.AlignRight
                                                    verticalAlignment: Text.AlignVCenter
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        onClicked: root.removeCustomFediverseInstance(index)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // User-managed Lemmy and PieFed search instances.
                                Rectangle {
                                    width: mediaContent.width
                                    height: root.mediaPreferences &&
                                            root.mediaPreferences.gifSupportEnabled &&
                                            root.mediaPreferences.gifFediverseEnabled
                                            ? threadiverseInstancesContent.implicitHeight + units.gu(3.2) : 0
                                    visible: height > 0
                                    radius: units.gu(1)
                                    color: root.themeManager
                                        ? root.themeManager.values["background.surface"] : "#1B2935"
                                    border.color: root.themeManager
                                        ? root.themeManager.values["components.border"] : "#30414E"
                                    border.width: units.gu(0.1)

                                    Column {
                                        id: threadiverseInstancesContent
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: units.gu(1.6)
                                        height: implicitHeight
                                        spacing: units.gu(0.9)

                                        Text {
                                            width: parent.width
                                            text: "Additional Lemmy and PieFed instances"
                                            color: root.primaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(root.bodyTextSize)
                                            font.bold: true
                                        }
                                        Text {
                                            width: parent.width
                                            text: "Add public instances to include them in GIF searches and Popular GIFs. Enter a domain only; each instance adds requests."
                                            color: root.secondaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(root.smallTextSize)
                                            wrapMode: Text.WordWrap
                                        }
                                        Text {
                                            width: parent.width
                                            text: "Lemmy"
                                            color: root.primaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(root.bodyTextSize)
                                            font.bold: true
                                        }
                                        Row {
                                            width: parent.width
                                            height: units.gu(4.5)
                                            spacing: units.gu(0.8)
                                            Rectangle {
                                                width: parent.width - addLemmyInstanceButton.width - units.gu(0.8)
                                                height: parent.height
                                                radius: units.gu(0.7)
                                                color: root.raisedColor
                                                TextInput {
                                                    id: customLemmyInstanceInput
                                                    anchors.fill: parent
                                                    anchors.margins: units.gu(0.8)
                                                    verticalAlignment: TextInput.AlignVCenter
                                                    color: root.primaryText
                                                    font.family: root.themeFont
                                                    font.pixelSize: units.gu(root.bodyTextSize)
                                                    clip: true
                                                    selectByMouse: true
                                                    inputMethodHints: Qt.ImhUrlCharactersOnly
                                                    onAccepted: {
                                                        if (root.addCustomThreadiverseInstance("lemmy", text))
                                                            text = ""
                                                    }
                                                    Text {
                                                        anchors.fill: parent
                                                        verticalAlignment: Text.AlignVCenter
                                                        text: "e.g. lemmy.example.org"
                                                        color: root.secondaryText
                                                        font.pixelSize: units.gu(root.smallTextSize)
                                                        visible: customLemmyInstanceInput.text.length === 0
                                                    }
                                                }
                                            }
                                            Rectangle {
                                                id: addLemmyInstanceButton
                                                width: units.gu(7)
                                                height: parent.height
                                                radius: units.gu(0.7)
                                                color: root.accentColor
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: "Add"
                                                    color: "#FFFFFF"
                                                    font.family: root.themeFont
                                                    font.pixelSize: units.gu(root.bodyTextSize)
                                                    font.bold: true
                                                }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    onClicked: {
                                                        if (root.addCustomThreadiverseInstance("lemmy", customLemmyInstanceInput.text))
                                                            customLemmyInstanceInput.text = ""
                                                    }
                                                }
                                            }
                                        }
                                        Repeater {
                                            model: root.customThreadiverseInstances("lemmy")
                                            delegate: Row {
                                                width: parent.width
                                                height: units.gu(3.5)
                                                spacing: units.gu(1)
                                                Text {
                                                    width: parent.width - units.gu(5)
                                                    height: parent.height
                                                    text: modelData
                                                    color: root.primaryText
                                                    font.family: root.themeFont
                                                    font.pixelSize: units.gu(root.bodyTextSize)
                                                    verticalAlignment: Text.AlignVCenter
                                                }
                                                Text {
                                                    width: units.gu(4)
                                                    height: parent.height
                                                    text: "Remove"
                                                    color: root.accentColor
                                                    font.pixelSize: units.gu(root.smallTextSize)
                                                    horizontalAlignment: Text.AlignRight
                                                    verticalAlignment: Text.AlignVCenter
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        onClicked: root.removeCustomThreadiverseInstance("lemmy", index)
                                                    }
                                                }
                                            }
                                        }
                                        Text {
                                            width: parent.width
                                            text: "PieFed"
                                            color: root.primaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(root.bodyTextSize)
                                            font.bold: true
                                        }
                                        Row {
                                            width: parent.width
                                            height: units.gu(4.5)
                                            spacing: units.gu(0.8)
                                            Rectangle {
                                                width: parent.width - addPieFedInstanceButton.width - units.gu(0.8)
                                                height: parent.height
                                                radius: units.gu(0.7)
                                                color: root.raisedColor
                                                TextInput {
                                                    id: customPieFedInstanceInput
                                                    anchors.fill: parent
                                                    anchors.margins: units.gu(0.8)
                                                    verticalAlignment: TextInput.AlignVCenter
                                                    color: root.primaryText
                                                    font.family: root.themeFont
                                                    font.pixelSize: units.gu(root.bodyTextSize)
                                                    clip: true
                                                    selectByMouse: true
                                                    inputMethodHints: Qt.ImhUrlCharactersOnly
                                                    onAccepted: {
                                                        if (root.addCustomThreadiverseInstance("piefed", text))
                                                            text = ""
                                                    }
                                                    Text {
                                                        anchors.fill: parent
                                                        verticalAlignment: Text.AlignVCenter
                                                        text: "e.g. piefed.example.org"
                                                        color: root.secondaryText
                                                        font.pixelSize: units.gu(root.smallTextSize)
                                                        visible: customPieFedInstanceInput.text.length === 0
                                                    }
                                                }
                                            }
                                            Rectangle {
                                                id: addPieFedInstanceButton
                                                width: units.gu(7)
                                                height: parent.height
                                                radius: units.gu(0.7)
                                                color: root.accentColor
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: "Add"
                                                    color: "#FFFFFF"
                                                    font.family: root.themeFont
                                                    font.pixelSize: units.gu(root.bodyTextSize)
                                                    font.bold: true
                                                }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    onClicked: {
                                                        if (root.addCustomThreadiverseInstance("piefed", customPieFedInstanceInput.text))
                                                            customPieFedInstanceInput.text = ""
                                                    }
                                                }
                                            }
                                        }
                                        Repeater {
                                            model: root.customThreadiverseInstances("piefed")
                                            delegate: Row {
                                                width: parent.width
                                                height: units.gu(3.5)
                                                spacing: units.gu(1)
                                                Text {
                                                    width: parent.width - units.gu(5)
                                                    height: parent.height
                                                    text: modelData
                                                    color: root.primaryText
                                                    font.family: root.themeFont
                                                    font.pixelSize: units.gu(root.bodyTextSize)
                                                    verticalAlignment: Text.AlignVCenter
                                                }
                                                Text {
                                                    width: units.gu(4)
                                                    height: parent.height
                                                    text: "Remove"
                                                    color: root.accentColor
                                                    font.pixelSize: units.gu(root.smallTextSize)
                                                    horizontalAlignment: Text.AlignRight
                                                    verticalAlignment: Text.AlignVCenter
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        onClicked: root.removeCustomThreadiverseInstance("piefed", index)
                                                    }
                                                }
                                            }
                                        }
                                        Text {
                                            width: parent.width
                                            text: root.customThreadiverseInstanceError
                                            color: "#E7A0A0"
                                            font.pixelSize: units.gu(root.smallTextSize)
                                            visible: text !== ""
                                            wrapMode: Text.WordWrap
                                        }
                                    }
                                }

                                // Collapsible community filters keep the GIF
                                // source list compact while exposing per-community
                                // controls for Lemmy and PieFed discovery.
                                Rectangle {
                                    width: mediaContent.width
                                    height: root.mediaPreferences &&
                                            root.mediaPreferences.gifSupportEnabled &&
                                            root.mediaPreferences.gifFediverseEnabled
                                            ? units.gu(6) : 0
                                    visible: height > 0
                                    radius: units.gu(1)
                                    color: root.themeManager
                                        ? root.themeManager.values["background.surface"] : "#1B2935"
                                    border.color: root.themeManager
                                        ? root.themeManager.values["components.border"] : "#30414E"
                                    border.width: units.gu(0.1)

                                    Row {
                                        anchors.fill: parent
                                        anchors.margins: units.gu(1.2)
                                        spacing: units.gu(1)
                                        Column {
                                            width: parent.width - units.gu(5)
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: units.gu(0.2)
                                            Text {
                                                width: parent.width
                                                text: "Fediverse communities"
                                                color: root.primaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(root.bodyTextSize)
                                                font.bold: true
                                            }
                                            Text {
                                                width: parent.width
                                                text: "Choose which Lemmy and PieFed communities to search."
                                                color: root.secondaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(root.smallTextSize)
                                                wrapMode: Text.WordWrap
                                            }
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: units.gu(3)
                                            text: root.mediaPreferences &&
                                                  root.mediaPreferences.gifFediverseCommunityOptionsExpanded
                                                  ? "▴" : "▾"
                                            color: root.accentColor
                                            font.pixelSize: units.gu(2.4)
                                            horizontalAlignment: Text.AlignHCenter
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: {
                                            if (root.mediaPreferences)
                                                root.mediaPreferences.gifFediverseCommunityOptionsExpanded =
                                                    !root.mediaPreferences.gifFediverseCommunityOptionsExpanded
                                        }
                                    }
                                }

                                Repeater {
                                    model: [
                                        { key: "gifFediverseReactionGifsEnabled", name: "Reaction GIFs", detail: "!reactiongifs — reaction images and loops." },
                                        { key: "gifFediverseGifsEnabled", name: "GIF communities", detail: "!gifs — general animated GIF posts." },
                                        { key: "gifFediverseMemesEnabled", name: "Memes", detail: "!memes — meme images and GIFs." },
                                        { key: "gifFediverseShitpostsEnabled", name: "Shitposts", detail: "!lemmyshitpost — humorous and reaction content." },
                                        { key: "gifFediverseMicroblogMemesEnabled", name: "Microblog Memes", detail: "!microblogmemes — memes and short-form internet humour." },
                                        { key: "gifFediverseFunnyEnabled", name: "Funny", detail: "!funny — broader humorous posts and GIFs." },
                                        { key: "gifFediverseProgrammerHumorEnabled", name: "Programmer Humour", detail: "!programmerhumor — programming jokes and developer memes." },
                                        { key: "gifFediversePeopleTwitterEnabled", name: "People Twitter", detail: "!peopletwitter — funny social-media posts and reactions." },
                                        { key: "gifFediverse196Enabled", name: "196", detail: "!196 — internet culture and meme posts." },
                                        { key: "gifFediverseMildlyInfuriatingEnabled", name: "Mildly Infuriating", detail: "!mildlyinfuriating — relatable frustrations and humour." },
                                        { key: "gifFediverseLinuxMemesEnabled", name: "Linux Memes", detail: "!linuxmemes — Linux and open-source humour." },
                                        { key: "gifFediverseTenforwardEnabled", name: "Ten Forward", detail: "!tenforward — science-fiction and pop-culture humour." },
                                        { key: "gifFediverseGreentextEnabled", name: "Greentext", detail: "!greentext — greentext stories and memes." }
                                    ]
                                    delegate: Rectangle {
                                        width: mediaContent.width
                                        height: root.mediaPreferences &&
                                                root.mediaPreferences.gifSupportEnabled &&
                                                root.mediaPreferences.gifFediverseEnabled &&
                                                root.mediaPreferences.gifFediverseCommunityOptionsExpanded
                                                ? units.gu(6.5) : 0
                                        visible: height > 0
                                        radius: units.gu(1)
                                        color: root.themeManager
                                            ? root.themeManager.values["background.surface"] : "#1B2935"
                                        border.color: root.themeManager
                                            ? root.themeManager.values["components.border"] : "#30414E"
                                        border.width: units.gu(0.1)
                                        Row {
                                            anchors.fill: parent
                                            anchors.margins: units.gu(1.2)
                                            spacing: units.gu(1)
                                            Column {
                                                width: parent.width - units.gu(8)
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: units.gu(0.2)
                                                Text {
                                                    width: parent.width
                                                    text: modelData.name
                                                    color: root.primaryText
                                                    font.family: root.themeFont
                                                    font.pixelSize: units.gu(root.bodyTextSize)
                                                    font.bold: true
                                                }
                                                Text {
                                                    width: parent.width
                                                    text: modelData.detail
                                                    color: root.secondaryText
                                                    font.family: root.themeFont
                                                    font.pixelSize: units.gu(root.smallTextSize)
                                                    wrapMode: Text.WordWrap
                                                }
                                            }
                                            Rectangle {
                                                width: units.gu(4)
                                                height: units.gu(4)
                                                radius: units.gu(0.7)
                                                anchors.verticalCenter: parent.verticalCenter
                                                color: root.mediaPreferences &&
                                                       root.mediaPreferences[modelData.key]
                                                       ? root.accentColor : "transparent"
                                                border.width: units.gu(0.2)
                                                border.color: root.mediaPreferences &&
                                                              root.mediaPreferences[modelData.key]
                                                              ? root.accentColor : root.secondaryText
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: "✓"
                                                    color: "#FFFFFF"
                                                    font.pixelSize: units.gu(2.5)
                                                    visible: root.mediaPreferences &&
                                                             root.mediaPreferences[modelData.key]
                                                }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    onClicked: {
                                                        if (root.mediaPreferences)
                                                            root.mediaPreferences[modelData.key] =
                                                                !root.mediaPreferences[modelData.key]
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                Text {
                                    width: parent.width
                                    visible: root.mediaPreferences && root.mediaPreferences.gifSupportEnabled &&
                                        !root.mediaPreferences.gifWikimediaEnabled &&
                                        !root.mediaPreferences.gifOpenverseEnabled &&
                                        !root.mediaPreferences.gifCitiesEnabled
                                    text: "Enable at least one GIF source to search for GIFs."
                                    color: root.themeManager
                                        ? root.themeManager.values["components.warning"] : "#E7B45A"
                                    font.family: root.themeFont
                                    font.pixelSize: units.gu(root.smallTextSize)
                                    wrapMode: Text.WordWrap
                                }
                                }
                            }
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
        }
    }

Component {
        id: notificationSettingsComponent

        NotificationSettingsPage {
            themeManager: root.themeManager
            width: parent.width
            backend: root.backend
            notificationPreferences: root.notificationPreferences
        }
    }

    Component {
        id: securitySettingsComponent

        SecuritySettingsPage {
            themeManager: root.themeManager
            width: parent.width
            backend: root.backend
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

}

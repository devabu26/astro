import QtQuick 2.7
import Lomiri.Components 1.3
import QtQuick.Layouts 1.3

Item {
    id: root

    property var searchManager

    // Boolean state
    property bool gifOptionsExpanded: false

    // Real-valued state
    readonly property real bodyTextSize: themeManager ? themeManager.values["text.body_size"] : 1.8
    readonly property real smallTextSize: themeManager ? themeManager.values["text.small_size"] : 1.3

    // String state
    property string customFediverseInstanceError: ""
    readonly property string themeFont: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"

    // Colour values
    readonly property color accentColor: themeManager ? themeManager.values["components.accent"] : "#a78bfa"
    readonly property color primaryText: themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color raisedColor: themeManager ? themeManager.values["background.surface_raised"] : "#223342"
    readonly property color secondaryText: themeManager ? themeManager.values["text.secondary"] : "#A8B7C5"

    // Object references
    property var mediaPreferences
    property var themeManager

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

    Flickable {
        anchors.fill: parent
                    contentWidth: width
                    contentHeight: mediaContent.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds


                    Column {
                        id: mediaContent
                        width: parent.width
                        spacing: units.gu(1.2)

                        Text {
                            width: parent.width
                            text: "LINK PREVIEWS"
                            color: root.accentColor
                            font.family: root.themeFont
                            font.pixelSize: units.gu(1.35 * root.bodyTextSize / 1.8)
                            font.bold: true
                        }

                        SearchableSetting {
                            width: parent.width
                            searchManager: root.searchManager
                            registerDefinition: false
                            settingId: "media.linkPreviews"
                            title: "Show link previews"
                            description: "Automatically show webpage titles, descriptions and images for links shared in chats."
                            keywords: "link previews webpage URL images description"
                            category: "Media & Storage"
                            pageKey: "Media & Storage"
                            sectionId: "Link previews"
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
                                        text: "Show link previews"
                                        color: root.primaryText
                                        font.family: root.themeFont
                                        font.pixelSize: units.gu(root.bodyTextSize)
                                        font.bold: true
                                    }
                                    Text {
                                        width: parent.width
                                        text: "Automatically show webpage titles, descriptions and images for links shared in chats."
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
                                    color: root.mediaPreferences && root.mediaPreferences.linkPreviewsEnabled
                                        ? root.accentColor : root.raisedColor

                                    Rectangle {
                                        width: units.gu(2.2)
                                        height: units.gu(2.2)
                                        radius: width / 2
                                        anchors.verticalCenter: parent.verticalCenter
                                        x: root.mediaPreferences && root.mediaPreferences.linkPreviewsEnabled
                                            ? parent.width - width - units.gu(0.4) : units.gu(0.4)
                                        color: "#FFFFFF"
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: {
                                            if (root.mediaPreferences)
                                                root.mediaPreferences.linkPreviewsEnabled =
                                                    !root.mediaPreferences.linkPreviewsEnabled
                                        }
                                    }
                                }
                            }
                        
                            }
                        }

                        Text {
                            width: parent.width
                            text: "GIF SUPPORT"
                            color: root.accentColor
                            font.family: root.themeFont
                            font.pixelSize: units.gu(1.35 * root.bodyTextSize / 1.8)
                            font.bold: true
                        }

                        SearchableSetting {
                            width: parent.width
                            searchManager: root.searchManager
                            registerDefinition: false
                            settingId: "media.gifSupport"
                            title: "Enable GIF support"
                            description: "Show the GIF finder in chats and allow searching and sending animated GIFs."
                            keywords: "GIF animated search finder send"
                            category: "Media & Storage"
                            pageKey: "Media & Storage"
                            sectionId: "GIF support"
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
                        }

                        // Keep the enable switch visible on its own. All
                        // provider and instance controls live in this disclosure.
                        SearchableSetting {
                            width: parent.width
                            searchManager: root.searchManager
                            registerDefinition: false
                            settingId: "media.gifOptions"
                            title: "GIF options"
                            description: "Configure GIF search behaviour and related options."
                            keywords: "GIF preferences options search behaviour"
                            category: "Media & Storage"
                            pageKey: "Media & Storage"
                            sectionId: "GIF options"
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

                        SearchableSetting {
                            width: parent.width
                            searchManager: root.searchManager
                            registerDefinition: false
                            settingId: "media.gifSources"
                            title: "GIF sources"
                            description: "Choose which services appear in combined GIF searches."
                            keywords: "GIF sources services providers search"
                            category: "Media & Storage"
                            pageKey: "Media & Storage"
                            sectionId: "GIF sources"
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

                            SearchableSetting {
                                width: parent.width
                                searchManager: root.searchManager
                                registerDefinition: false
                                settingId: "media.mastodonInstances"
                                title: "Additional Fediverse instances"
                                description: "Search public GIF hashtags on extra Mastodon-compatible servers."
                                keywords: "Fediverse Mastodon instances servers domains"
                                category: "Media & Storage"
                                pageKey: "Media & Storage"
                                sectionId: "GIF sources"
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

                            SearchableSetting {
                                width: parent.width
                                searchManager: root.searchManager
                                registerDefinition: false
                                settingId: "media.threadiverseInstances"
                                title: "Additional Lemmy and PieFed instances"
                                description: "Add public instances to include them in GIF searches and Popular GIFs."
                                keywords: "Lemmy PieFed Threadiverse instances servers"
                                category: "Media & Storage"
                                pageKey: "Media & Storage"
                                sectionId: "GIF sources"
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


}

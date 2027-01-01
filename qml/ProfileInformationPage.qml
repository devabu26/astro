import QtQuick 2.15
import QtGraphicalEffects 1.0
import Lomiri.Components 1.3
import "Components"
import "Components/Rooms"

Item {
    id: root
    property string userId: ""
    property string userName: ""
    property string avatarUrl: ""
    property string avatarMediaSourceJson: ""
    property string userPronouns: ""
    property string userDescription: ""
    property string userTimeZone: ""
    property string userLocalTime: ""
    property bool avatarViewerOpen: false
    property var backend
    property var roomCandidates: []
    property bool conversationRequestActive: false
    property bool isOwnProfile: false
    property string conversationError: ""
    property bool matrixIdCopied: false
    property var themeManager
    signal backRequested()
    signal conversationRoomRequested(string roomId)
    signal sharedRoomInformationRequested(string roomId)

    readonly property string fontFamily: themeManager
        ? themeManager.values["text.font_family"] : "Ubuntu"
    readonly property real textScale: themeManager
        ? themeManager.values["text.body_size"] / 1.8 : 1.0
    readonly property color primaryText: themeManager
        ? themeManager.values["text.primary"] : "white"
    readonly property color secondaryText: themeManager
        ? themeManager.values["text.secondary"] : "#AAB7C2"
    readonly property color surface: themeManager
        ? themeManager.values["background.surface_raised"] : "#223342"
    readonly property color pageColor: themeManager
        ? themeManager.values["background.page"] : "#101820"
    readonly property color cardBorder: themeManager
        ? themeManager.values["components.border"] : "#30414E"
    readonly property color accentColour: themeManager
        ? themeManager.values["components.accent"] : "#65B9D6"

    property bool startCallAfterDirectChat: false
    signal callRoomRequested(string roomId, string roomName, bool startWithVideo)
    signal editProfileRequested()

    function refreshUserLocalTime() {
        if (!root.backend || !root.userTimeZone) {
            root.userLocalTime = ""
            return
        }
        root.userLocalTime = root.backend.formatTimeInTimeZone(root.userTimeZone)
    }

    Timer {
        interval: 30000
        repeat: true
        running: root.userTimeZone.length > 0
        onTriggered: root.refreshUserLocalTime()
    }

    function copyMatrixId() {
        if (root.backend && root.backend.copyTextToClipboard(root.userId)) {
            root.matrixIdCopied = true
            matrixIdCopiedTimer.restart()
        } else {
            root.matrixIdCopied = false
        }
    }

    Timer {
        id: matrixIdCopiedTimer
        interval: 1800
        repeat: false
        onTriggered: root.matrixIdCopied = false
    }

    function startConversation(startCall, startWithVideo) {
        if (root.conversationRequestActive)
            return
        if (!root.backend) {
            root.conversationError = qsTranslate(
                "ProfileInformationPage", "Matrix backend is unavailable"
            )
            return
        }

        root.conversationError = ""
        root.startCallAfterDirectChat = startCall === true
        root.conversationRequestActive = true
        root.backend.createDirectChat(root.userId, true)
    }

    Component.onCompleted: {
        if (root.backend && root.userId)
            root.backend.requestMatrixUserProfile(root.userId)
    }

    onUserIdChanged: {
        root.startCallAfterDirectChat = false
        root.conversationRequestActive = false
        root.userPronouns = ""
        root.userDescription = ""
        root.userTimeZone = ""
        root.userLocalTime = ""
        if (root.backend && root.userId)
            root.backend.requestMatrixUserProfile(root.userId)
    }

    Connections {
        target: root.backend

        onMatrixUserProfileRetrieved: {
            if (userId !== root.userId)
                return
            try {
                var profile = JSON.parse(json || "{}")
                root.userPronouns = (profile.pronouns || "").trim()
                root.userDescription = (profile.description || "").trim()
                root.userTimeZone = (profile.time_zone || "").trim()
                root.refreshUserLocalTime()
            } catch (e) {
                root.userPronouns = ""
                root.userDescription = ""
                root.userTimeZone = ""
                root.userLocalTime = ""
            }
        }

        onMatrixDirectChatCreated: {
            if (!root.conversationRequestActive)
                return
            root.conversationRequestActive = false
            if (error && error.length > 0) {
                root.startCallAfterDirectChat = false
                root.conversationError = error
                return
            }
            root.conversationError = ""
            if (root.startCallAfterDirectChat) {
                root.startCallAfterDirectChat = false
                root.callRoomRequested(roomId, root.userName || root.userId, startWithVideo === true)
            } else {
                root.conversationRoomRequested(roomId)
            }
        }
    }

    Rectangle { anchors.fill: parent; color: root.pageColor }

    Column {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            width: parent.width
            height: units.gu(8)
            color: root.themeManager
                ? root.themeManager.values["header.background"] : "#1B2935"

            Row {
                anchors.fill: parent
                anchors.leftMargin: units.gu(2)
                spacing: units.gu(2)

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: units.gu(5)
                    height: width
                    radius: width / 2
                    color: root.surface
                    Text {
                        anchors.centerIn: parent
                        text: "‹"
                        color: root.primaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(3 * root.textScale)
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.backRequested()
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTranslate("ProfileInformationPage", "Profile")
                    color: root.primaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(2.5 * root.textScale)
                    font.bold: true
                }
            }
        }

        Item {
            width: parent.width
            height: parent.height - units.gu(8)

            // Keep the profile header fixed while allowing long profile
            // sections, including Shared Rooms, to scroll independently.
            Flickable {
                anchors.fill: parent
                clip: true
                contentWidth: width
                contentHeight: profileContent.height + units.gu(6)
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: profileContent
                    x: (parent.width - width) / 2
                    y: units.gu(3)
                    width: Math.min(parent.width - units.gu(6), units.gu(36))
                    spacing: units.gu(2)

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: units.gu(16)
                    height: width
                    radius: width / 2
                    color: root.surface
                    border.color: root.cardBorder
                    border.width: units.gu(0.25)
                    clip: true

                    Text {
                        anchors.centerIn: parent
                        text: (root.userName || root.userId || "?").charAt(0).toUpperCase()
                        color: root.primaryText
                        font.family: root.fontFamily
                        font.bold: true
                        font.pixelSize: units.gu(8)
                        visible: profileAvatar.status !== Image.Ready
                    }

                    Image {
                        id: profileAvatar
                        anchors.fill: parent
                        source: root.avatarUrl
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        visible: status === Image.Ready
                        smooth: true
                        layer.enabled: true
                        layer.effect: OpacityMask {
                            maskSource: Rectangle {
                                width: profileAvatar.width
                                height: profileAvatar.height
                                radius: width / 2
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: profileAvatar.status === Image.Ready
                        onClicked: root.avatarViewerOpen = true
                    }
                }

                Text {
                    width: parent.width
                    text: root.userName || root.userId || "Unknown user"
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    color: root.primaryText
                    font.family: root.themeManager
                        ? (root.themeManager.values["text.heading_font_family"] || root.fontFamily)
                        : root.fontFamily
                    font.pixelSize: units.gu(3.0 * root.textScale)
                    font.bold: true
                }

                Text {
                    width: parent.width
                    text: root.userPronouns
                    visible: root.userPronouns.length > 0
                    horizontalAlignment: Text.AlignHCenter
                    color: root.secondaryText
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(1.65 * root.textScale)
                    wrapMode: Text.Wrap
                }

                Column {
                    width: parent.width
                    spacing: units.gu(0.35)
                    visible: root.userTimeZone.length > 0 && root.userLocalTime.length > 0

                    Text {
                        width: parent.width
                        text: qsTranslate("ProfileInformationPage", "LOCAL TIME")
                        horizontalAlignment: Text.AlignHCenter
                        color: root.secondaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(1.3 * root.textScale)
                        font.bold: true
                    }

                    Text {
                        width: parent.width
                        text: root.userLocalTime + " · " + root.userTimeZone
                        horizontalAlignment: Text.AlignHCenter
                        color: root.secondaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(1.55 * root.textScale)
                        wrapMode: Text.Wrap
                    }
                }
                Column {
                    width: parent.width
                    spacing: units.gu(0.75)
                    visible: root.userDescription.length > 0

                    Text {
                        width: parent.width
                        text: qsTranslate("ProfileInformationPage", "ABOUT")
                        color: root.secondaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(1.35 * root.textScale)
                        font.bold: true
                    }

                    Rectangle {
                        width: parent.width
                        radius: units.gu(1.1)
                        color: root.surface
                        border.color: root.cardBorder
                        border.width: units.gu(0.1)
                        implicitHeight: descriptionText.implicitHeight + units.gu(2.5)

                        Text {
                            id: descriptionText
                            anchors.fill: parent
                            anchors.margins: units.gu(1.25)
                            text: root.userDescription
                            color: root.primaryText
                            font.family: root.fontFamily
                            font.pixelSize: units.gu(1.7 * root.textScale)
                            wrapMode: Text.Wrap
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: units.gu(0.12)
                    color: root.cardBorder
                    opacity: 0.7
                }

                Column {
                    width: parent.width
                    spacing: units.gu(1.2)

                    Rectangle {
                        width: parent.width
                        height: units.gu(5.5)
                        visible: root.isOwnProfile
                        radius: units.gu(1.2)
                        color: root.accentColour
                        Row {
                            anchors.centerIn: parent
                            spacing: units.gu(1)
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "✎"
                                color: root.primaryText
                                font.pixelSize: units.gu(2.1)
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: qsTranslate("ProfileInformationPage", "Edit profile")
                                color: root.primaryText
                                font.family: root.fontFamily
                                font.pixelSize: units.gu(1.8 * root.textScale)
                                font.bold: true
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.editProfileRequested()
                        }
                    }

                    Row {
                        width: parent.width
                        spacing: units.gu(1.2)
                        visible: !root.isOwnProfile

                        Rectangle {
                            width: parent.width - callButton.width - videoButton.width - parent.spacing * 2
                            height: units.gu(5.5)
                            radius: units.gu(1.2)
                            color: root.accentColour
                            opacity: root.conversationRequestActive ? 0.65 : 1.0
                            Row {
                                anchors.centerIn: parent
                                spacing: units.gu(1)
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "💬"
                                    font.pixelSize: units.gu(2)
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.conversationRequestActive
                                        ? qsTranslate("ProfileInformationPage", "Starting…")
                                        : qsTranslate("ProfileInformationPage", "Start conversation")
                                    color: root.primaryText
                                    font.family: root.fontFamily
                                    font.pixelSize: units.gu(1.8 * root.textScale)
                                    font.bold: true
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: !root.conversationRequestActive
                                onClicked: root.startConversation(false)
                            }
                        }

                        Rectangle {
                            id: callButton
                            width: units.gu(6)
                            height: units.gu(5.5)
                            radius: units.gu(1.2)
                            color: root.surface
                            border.color: root.cardBorder
                            border.width: units.gu(0.15)
                            opacity: root.conversationRequestActive ? 0.55 : 1.0
                            Text {
                                anchors.centerIn: parent
                                text: "📞"
                                color: root.primaryText
                                font.pixelSize: units.gu(2.3)
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: !root.conversationRequestActive
                                onClicked: root.startConversation(true)
                            }
                        }

                        Rectangle {
                            id: videoButton
                            width: units.gu(6)
                            height: units.gu(5.5)
                            radius: units.gu(1.2)
                            color: root.surface
                            border.color: root.cardBorder
                            border.width: units.gu(0.15)
                            opacity: root.conversationRequestActive ? 0.55 : 1.0
                            Text {
                                anchors.centerIn: parent
                                text: "📹"
                                color: root.primaryText
                                font.pixelSize: units.gu(2.3)
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: !root.conversationRequestActive
                                onClicked: root.startConversation(true, true)
                            }
                        }
                    }
                }

                Text {
                    width: parent.width
                    text: root.conversationError
                    visible: text.length > 0
                    color: "#E57373"
                    font.family: root.fontFamily
                    font.pixelSize: units.gu(1.35 * root.textScale)
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                }

                Column {
                    width: parent.width
                    spacing: units.gu(0.75)

                    Text {
                        text: qsTranslate("ProfileInformationPage", "MATRIX ID")
                        color: root.secondaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(1.35 * root.textScale)
                        font.bold: true
                    }

                    Rectangle {
                        width: parent.width
                        height: Math.max(matrixIdText.implicitHeight + units.gu(2.5), units.gu(6))
                        radius: units.gu(1.1)
                        color: root.surface
                        border.color: root.cardBorder
                        border.width: units.gu(0.1)

                        TextEdit {
                            id: matrixIdText
                            anchors.left: parent.left
                            anchors.right: copyMatrixIdButton.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.leftMargin: units.gu(1.25)
                            anchors.rightMargin: units.gu(0.5)
                            anchors.topMargin: units.gu(1.25)
                            anchors.bottomMargin: units.gu(1.25)
                            text: root.userId
                            color: root.primaryText
                            font.family: "monospace"
                            font.pixelSize: units.gu(1.55 * root.textScale)
                            wrapMode: TextEdit.Wrap
                            readOnly: true
                            selectByMouse: true
                            selectByKeyboard: true
                            persistentSelection: true
                            activeFocusOnPress: true
                        }

                        Rectangle {
                            id: copyMatrixIdButton
                            width: units.gu(4.5)
                            height: units.gu(4.5)
                            anchors.right: parent.right
                            anchors.rightMargin: units.gu(0.5)
                            anchors.verticalCenter: parent.verticalCenter
                            radius: units.gu(0.9)
                            color: copyMatrixIdMouse.pressed ? root.cardBorder : "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: "⧉"
                                color: root.primaryText
                                font.pixelSize: units.gu(2.2)
                            }

                            MouseArea {
                                id: copyMatrixIdMouse
                                anchors.fill: parent
                                onClicked: root.copyMatrixId()
                            }
                        }
                    }

                    Text {
                        width: parent.width
                        text: root.matrixIdCopied
                            ? qsTranslate("ProfileInformationPage", "Copied")
                            : qsTranslate("ProfileInformationPage", "Your unique Matrix account identifier. Long-press or select the text to copy it.")
                        color: root.secondaryText
                        font.family: root.fontFamily
                        font.pixelSize: units.gu(1.35 * root.textScale)
                        wrapMode: Text.Wrap
                    }
                }

                    SharedRoomsDropdown {
                        width: parent.width
                        userId: root.userId
                        backend: root.backend
                        roomCandidates: root.roomCandidates
                        themeManager: root.themeManager
                        onRoomInformationRequested: root.sharedRoomInformationRequested(roomId)
                    }
                }
            }
        }
    }

    ImageViewer {
        anchors.fill: parent
        z: 10000
        imageUrl: root.avatarUrl
        opened: root.avatarViewerOpen
        backend: root.backend
        themeManager: root.themeManager
        mediaMimeType: "image/jpeg"
        mediaFileName: "avatar.jpg"
        mediaSourceJson: root.avatarMediaSourceJson
        onCloseRequested: root.avatarViewerOpen = false
    }
}

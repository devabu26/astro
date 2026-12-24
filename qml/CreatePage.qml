import QtQuick 2.7
import Lomiri.Components 1.3

Item {
    id: root

    // Boolean state
    property bool creating: false
    property bool encrypted: true
    property bool statusIsError: false

    // Real-valued state
    readonly property real textScale:
        themeManager ? themeManager.values["text.body_size"] / 1.8 : 1.0

    // String state
    property string statusMessage: ""
    readonly property string themeFont:
        themeManager ? themeManager.values["text.font_family"] : "Ubuntu"
    readonly property string themeHeadingFontFamily: themeManager ? (themeManager.values["text.heading_font_family"] || themeManager.values["text.font_family"]) : "Ubuntu"

    // Colour values
    readonly property color accentColour:
        themeManager ? themeManager.values["components.accent"] : "#65B9D6"
    readonly property color borderColour:
        themeManager ? themeManager.values["components.border"] : "#40566A"
    readonly property color headerColour:
        themeManager ? themeManager.values["header.background"] : "#1B2935"
    readonly property color pageColour:
        themeManager ? themeManager.values["background.page"] : "#101820"
    readonly property color primaryText:
        themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color secondaryText:
        themeManager ? themeManager.values["text.secondary"] : "#A9BAC6"
    readonly property color surfaceColour:
        themeManager ? themeManager.values["background.surface"] : "#1B2935"

    // Object references
    property var backend
    property var themeManager

    signal backRequested()
    signal chatCreated(string roomId, string userId)
    signal createSpaceRequested()
    signal createRoomRequested()

    function submit() {
        var userId = usernameField.text.trim()
        if (creating || userId.length === 0)
            return

        if (!userId.startsWith("@") || userId.indexOf(":") < 2) {
            statusIsError = true
            statusMessage = qsTranslate("CreatePage", "Enter a full Matrix username, e.g. @alice:example.org")
            return
        }

        if (!root.backend) {
            statusIsError = true
            statusMessage = qsTranslate("CreatePage", "Matrix backend is unavailable")
            return
        }

        statusMessage = qsTranslate("CreatePage", "Creating chat…")
        statusIsError = false
        creating = true
        root.backend.createDirectChat(userId, encrypted)
    }

    Connections {
        target: root.backend

        onMatrixDirectChatCreated: {
            if (!root.visible)
                return
            root.creating = false
            if (error && error.length > 0) {
                root.statusIsError = true
                root.statusMessage = error
                return
            }

            root.statusMessage = ""
            root.chatCreated(roomId, usernameField.text.trim())
        }
    }

    Rectangle {
        anchors.fill: parent
        color: root.pageColour
    }

    Column {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            width: parent.width
            height: units.gu(8)
            color: root.headerColour

            Row {
                anchors.fill: parent
                anchors.leftMargin: units.gu(1)
                anchors.rightMargin: units.gu(2)
                spacing: units.gu(1)

                Rectangle {
                    width: units.gu(5)
                    height: units.gu(5)
                    radius: units.gu(1)
                    anchors.verticalCenter: parent.verticalCenter
                    color: backMouse.pressed
                           ? (root.themeManager ? root.themeManager.values["background.surface_raised"] : "#40566A")
                           : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: "‹"
                        color: root.themeManager ? root.themeManager.values["header.icon"] : "#F4F6F8"
                        font.family: root.themeFont
                        font.pixelSize: units.gu(3.2 * root.textScale)
                    }

                    MouseArea {
                        id: backMouse
                        anchors.fill: parent
                        onClicked: root.backRequested()
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTranslate("CreatePage", "Create")
                    color: root.primaryText
                    font.family: root.themeHeadingFontFamily
                    font.pixelSize: units.gu(2.3 * root.textScale)
                    font.bold: true
                }
            }
        }

        Flickable {
            width: parent.width
            height: parent.height - units.gu(8)
            contentWidth: width
            contentHeight: createContent.height + units.gu(4)
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: createContent
                x: units.gu(2)
                width: parent.width - units.gu(4)
                spacing: units.gu(2)

                Text {
                    width: parent.width
                    text: qsTranslate("CreatePage", "Start a new chat")
                    color: root.primaryText
                    font.family: root.themeHeadingFontFamily
                    font.pixelSize: units.gu(2.2 * root.textScale)
                    font.bold: true
                }

                Text {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: qsTranslate("CreatePage", "Enter someone's Matrix username to invite them into a new direct conversation.")
                    color: root.secondaryText
                    font.family: root.themeFont
                    font.pixelSize: units.gu(1.7 * root.textScale)
                }

                Rectangle {
                    width: parent.width
                    height: units.gu(7)
                    radius: units.gu(1)
                    color: root.surfaceColour
                    border.color: root.borderColour
                    border.width: units.dp(1)

                    TextInput {
                        id: usernameField
                        anchors.fill: parent
                        anchors.margins: units.gu(1.5)
                        verticalAlignment: TextInput.AlignVCenter
                        color: root.primaryText
                        selectionColor: root.accentColour
                        font.family: root.themeFont
                        font.pixelSize: units.gu(1.8 * root.textScale)
                        clip: true
                        selectByMouse: true
                        inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                        onAccepted: root.submit()

                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: qsTranslate("CreatePage", "@username:server.org")
                            color: root.secondaryText
                            font: usernameField.font
                            visible: usernameField.text.length === 0
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: encryptionContent.implicitHeight + units.gu(3)
                    radius: units.gu(1)
                    color: root.surfaceColour
                    border.color: root.borderColour
                    border.width: units.dp(1)

                    Column {
                        id: encryptionContent
                        anchors.fill: parent
                        anchors.margins: units.gu(1.5)
                        spacing: units.gu(1)

                        Column {
                            width: parent.width
                            spacing: units.gu(0.3)

                            Text {
                                width: parent.width
                                text: qsTranslate("CreatePage", "End-to-end encryption")
                                color: root.primaryText
                                font.family: root.themeFont
                                font.pixelSize: units.gu(1.7 * root.textScale)
                                wrapMode: Text.WordWrap
                            }

                            Text {
                                width: parent.width
                                text: root.encrypted
                                      ? "Messages are encrypted"
                                      : "Messages are not encrypted"
                                color: root.secondaryText
                                font.family: root.themeFont
                                font.pixelSize: units.gu(1.35 * root.textScale)
                                wrapMode: Text.WordWrap
                            }
                        }

                        Row {
                            width: parent.width
                            height: units.gu(3)
                            spacing: units.gu(1)

                            Item {
                                width: parent.width - encryptionSwitch.width - parent.spacing
                                height: parent.height
                            }

                            Rectangle {
                                id: encryptionSwitch
                                width: units.gu(5)
                                height: units.gu(3)
                                radius: height / 2
                                color: root.encrypted ? root.accentColour : root.borderColour

                                Rectangle {
                                    width: units.gu(2.4)
                                    height: width
                                    radius: width / 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: root.encrypted
                                       ? parent.width - width - units.gu(0.3)
                                       : units.gu(0.3)
                                    color: "#FFFFFF"
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: root.encrypted = !root.encrypted
                                }
                            }
                        }
                    }
                }
                Rectangle {
                    width: parent.width
                    height: units.gu(6)
                    radius: units.gu(1)
                    color: root.creating ? root.borderColour : root.accentColour
                    opacity: usernameField.text.trim().length === 0 ? 0.55 : 1

                    Text {
                        anchors.centerIn: parent
                        text: root.creating ? qsTranslate("CreatePage", "Creating…") : qsTranslate("CreatePage", "Create chat")
                        color: root.themeManager ? root.themeManager.values["components.accent_text"] : "#FFFFFF"
                        font.family: root.themeFont
                        font.pixelSize: units.gu(1.8 * root.textScale)
                        font.bold: true
                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: !root.creating && usernameField.text.trim().length > 0
                        onClicked: root.submit()
                    }
                }

                Rectangle {
                    width: parent.width
                    height: units.gu(6)
                    radius: units.gu(1)
                    color: root.surfaceColour
                    border.color: root.borderColour
                    border.width: units.dp(1)

                    Text {
                        anchors.centerIn: parent
                        text: qsTranslate("CreatePage", "Create Room")
                        color: root.primaryText
                        font.family: root.themeFont
                        font.pixelSize: units.gu(1.8 * root.textScale)
                        font.bold: true
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.createRoomRequested()
                    }
                }

                Rectangle {
                    width: parent.width
                    height: units.gu(6)
                    radius: units.gu(1)
                    color: root.surfaceColour
                    border.color: root.borderColour
                    border.width: units.dp(1)

                    Text {
                        anchors.centerIn: parent
                        text: qsTranslate("CreatePage", "Create Space")
                        color: root.primaryText
                        font.family: root.themeFont
                        font.pixelSize: units.gu(1.8 * root.textScale)
                        font.bold: true
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.createSpaceRequested()
                    }
                }

                Text {
                    width: parent.width
                    visible: root.statusMessage.length > 0
                    wrapMode: Text.WordWrap
                    text: root.statusMessage
                    color: root.statusIsError
                           ? (root.themeManager ? root.themeManager.values["components.error"] : "#E46B75")
                           : root.secondaryText
                    font.family: root.themeFont
                    font.pixelSize: units.gu(1.5 * root.textScale)
                }
            }
        }
    }
}

import QtQuick 2.7
import Lomiri.Components 1.3
import Ubuntu.Content 1.1

Item {
    id: root

    // Boolean state
    property bool avatarPickerVisible: false
    property bool creating: false
    property bool isPublic: false
    property bool isRoom: false
    property bool parentPickerExpanded: false
    property bool statusIsError: false

    // Real-valued state
    readonly property real textScale: themeManager ? themeManager.values["text.body_size"] / 1.8 : 1.0

    // String state
    property string avatarUrl: ""
    property string parentSpaceId: ""
    property string parentSpaceName: "No parent Space"
    property string statusMessage: ""
    readonly property string headingFont: themeManager ? (themeManager.values["text.heading_font_family"] || themeManager.values["text.font_family"]) : "Ubuntu"
    readonly property string themeFont: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"

    // Colour values
    readonly property color accentColour: themeManager ? themeManager.values["components.accent"] : "#65B9D6"
    readonly property color borderColour: themeManager ? themeManager.values["components.border"] : "#40566A"
    readonly property color headerColour: themeManager ? themeManager.values["header.background"] : "#1B2935"
    readonly property color pageColour: themeManager ? themeManager.values["background.page"] : "#101820"
    readonly property color primaryText: themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color secondaryText: themeManager ? themeManager.values["text.secondary"] : "#A9BAC6"
    readonly property color surfaceColour: themeManager ? themeManager.values["background.surface"] : "#1B2935"

    // Object and collection references
    property var availableSpaces: []
    property var avatarTransfer: null
    property var backend
    property var themeManager

    signal backRequested()
    signal spaceCreated(string roomId)
    signal roomCreated(string roomId)

    function submit() {
        if (creating)
            return
        if (nameField.text.trim().length === 0) {
            statusIsError = true
            statusMessage = qsTranslate("CreateSpacePage", "Enter a name for your %1.").arg(isRoom ? qsTranslate("CreateSpacePage", "room") : qsTranslate("CreateSpacePage", "Space"))
            return
        }
        if (!backend) {
            statusIsError = true
            statusMessage = qsTranslate("CreateSpacePage", "Matrix backend is unavailable.")
            return
        }

        statusIsError = false
        statusMessage = isRoom ? qsTranslate("CreateSpacePage", "Creating room…") : qsTranslate("CreateSpacePage", "Creating Space…")
        creating = true
        if (isRoom) {
            backend.createRoom(
                nameField.text.trim(),
                descriptionField.text.trim(),
                parentSpaceId,
                isPublic,
                avatarUrl
            )
        } else {
            backend.createSpace(
                nameField.text.trim(),
                descriptionField.text.trim(),
                parentSpaceId,
                isPublic,
                avatarUrl
            )
        }
    }

    onVisibleChanged: {
        if (visible)
            resetForm()
    }

    function chooseParent(spaceId, spaceName) {
        parentSpaceId = spaceId
        parentSpaceName = spaceName
        parentPickerExpanded = false
    }

    function resetForm() {
        nameField.text = ""
        descriptionField.text = ""
        parentSpaceId = ""
        parentSpaceName = "No parent Space"
        avatarUrl = ""
        isPublic = false
        parentPickerExpanded = false
        statusMessage = ""
        statusIsError = false
        creating = false
    }

    Connections {
        target: root.backend
        onMatrixSpaceCreated: {
            if (root.isRoom)
                return
            root.creating = false
            if (error && error.length > 0) {
                root.statusIsError = true
                root.statusMessage = error
                return
            }
            root.statusMessage = ""
            root.spaceCreated(roomId)
        }
    }

    Connections {
        target: root.backend
        onMatrixRoomCreated: {
            root.creating = false
            if (error && error.length > 0) {
                root.statusIsError = true
                root.statusMessage = error
                return
            }
            root.statusMessage = ""
            root.roomCreated(roomId)
        }
    }

    Connections {
        target: root.avatarTransfer
        onStateChanged: {
            if (!root.avatarTransfer)
                return
            if (root.avatarTransfer.state === ContentTransfer.Charged) {
                var items = root.avatarTransfer.items
                if (items && items.length > 0) {
                    root.avatarUrl = items[0].url.toString()
                    root.statusMessage = ""
                    root.statusIsError = false
                } else {
                    root.statusIsError = true
                    root.statusMessage = qsTranslate("CreateSpacePage", "The selected image could not be opened.")
                }
                root.avatarTransfer.finalize()
                root.avatarTransfer = null
            } else if (root.avatarTransfer.state === ContentTransfer.Aborted) {
                root.avatarTransfer.finalize()
                root.avatarTransfer = null
                root.avatarPickerVisible = false
            }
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
                    text: root.isRoom ? qsTranslate("CreateSpacePage", "Create Room") : qsTranslate("CreateSpacePage", "Create Space")
                    color: root.primaryText
                    font.family: root.headingFont
                    font.pixelSize: units.gu(2.3 * root.textScale)
                    font.bold: true
                }
            }
        }

        Flickable {
            width: parent.width
            height: parent.height - units.gu(8)
            contentWidth: width
            contentHeight: formColumn.height + units.gu(4)
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: formColumn
                x: units.gu(2)
                y: units.gu(2)
                width: parent.width - units.gu(4)
                spacing: units.gu(1.5)

                Text {
                    width: parent.width
                    text: root.isRoom ? qsTranslate("CreateSpacePage", "Start a conversation with your community.") : qsTranslate("CreateSpacePage", "Build a place for your community.")
                    color: root.secondaryText
                    wrapMode: Text.WordWrap
                    font.family: root.themeFont
                    font.pixelSize: units.gu(1.6 * root.textScale)
                }

                Row {
                    width: parent.width
                    spacing: units.gu(1.5)

                    Rectangle {
                        width: units.gu(13)
                        height: units.gu(13)
                        radius: units.gu(2)
                        color: root.surfaceColour
                        border.color: root.borderColour
                        border.width: units.dp(1)
                        clip: true

                        Image {
                            anchors.fill: parent
                            source: root.avatarUrl
                            fillMode: Image.PreserveAspectCrop
                            visible: root.avatarUrl.length > 0
                        }
                        Text {
                            anchors.centerIn: parent
                            text: "✦"
                            color: root.secondaryText
                            font.pixelSize: units.gu(5)
                            visible: root.avatarUrl.length === 0
                        }
                    }

                    Column {
                        width: parent.width - units.gu(13) - parent.spacing
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: units.gu(0.7)

                        Text {
                            width: parent.width
                            text: root.isRoom ? qsTranslate("CreateSpacePage", "Room avatar") : qsTranslate("CreateSpacePage", "Space avatar")
                            color: root.primaryText
                            font.family: root.themeFont
                            font.pixelSize: units.gu(1.8 * root.textScale)
                            font.bold: true
                        }
                        Text {
                            width: parent.width
                            text: root.isRoom ? qsTranslate("CreateSpacePage", "Optional. Choose an image to represent this room.") : qsTranslate("CreateSpacePage", "Optional. Choose an image to represent this Space.")
                            color: root.secondaryText
                            wrapMode: Text.WordWrap
                            font.family: root.themeFont
                            font.pixelSize: units.gu(1.4 * root.textScale)
                        }
                        Row {
                            spacing: units.gu(1)
                            Rectangle {
                                width: units.gu(13)
                                height: units.gu(4)
                                radius: units.gu(1)
                                color: root.accentColour
                                Text {
                                    anchors.centerIn: parent
                                    text: root.avatarUrl.length > 0 ? qsTranslate("CreateSpacePage", "Change image") : qsTranslate("CreateSpacePage", "Upload image")
                                    color: root.themeManager ? root.themeManager.values["components.accent_text"] : "#FFFFFF"
                                    font.family: root.themeFont
                                    font.pixelSize: units.gu(1.35 * root.textScale)
                                    font.bold: true
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: !root.creating
                                    onClicked: root.avatarPickerVisible = true
                                }
                            }
                            Rectangle {
                                width: units.gu(9)
                                height: units.gu(4)
                                radius: units.gu(1)
                                color: root.surfaceColour
                                border.color: root.borderColour
                                visible: root.avatarUrl.length > 0
                                Text {
                                    anchors.centerIn: parent
                                    text: qsTranslate("CreateSpacePage", "Remove")
                                    color: root.primaryText
                                    font.family: root.themeFont
                                    font.pixelSize: units.gu(1.35 * root.textScale)
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: root.avatarUrl = ""
                                }
                            }
                        }
                    }
                }

                Text {
                    width: parent.width
                    text: root.isRoom ? qsTranslate("CreateSpacePage", "Room name") : qsTranslate("CreateSpacePage", "Space name")
                    color: root.primaryText
                    font.family: root.themeFont
                    font.pixelSize: units.gu(1.6 * root.textScale)
                    font.bold: true
                }
                Rectangle {
                    width: parent.width
                    height: units.gu(6)
                    radius: units.gu(1)
                    color: root.surfaceColour
                    border.color: nameField.activeFocus ? root.accentColour : root.borderColour
                    border.width: units.dp(1)
                    TextInput {
                        id: nameField
                        anchors.fill: parent
                        anchors.margins: units.gu(1.3)
                        verticalAlignment: TextInput.AlignVCenter
                        color: root.primaryText
                        selectionColor: root.accentColour
                        font.family: root.themeFont
                        font.pixelSize: units.gu(1.7 * root.textScale)
                        clip: true
                        selectByMouse: true
                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: qsTranslate("CreateSpacePage", "Enter a name")
                            color: root.secondaryText
                            font: nameField.font
                            visible: nameField.text.length === 0 && !nameField.inputMethodComposing
                        }
                    }
                }

                Text {
                    width: parent.width
                    text: qsTranslate("CreateSpacePage", "Description (optional)")
                    color: root.primaryText
                    font.family: root.themeFont
                    font.pixelSize: units.gu(1.6 * root.textScale)
                    font.bold: true
                }
                Rectangle {
                    width: parent.width
                    height: units.gu(10)
                    radius: units.gu(1)
                    color: root.surfaceColour
                    border.color: descriptionField.activeFocus ? root.accentColour : root.borderColour
                    border.width: units.dp(1)
                    TextEdit {
                        id: descriptionField
                        anchors.fill: parent
                        anchors.margins: units.gu(1.3)
                        color: root.primaryText
                        selectionColor: root.accentColour
                        font.family: root.themeFont
                        font.pixelSize: units.gu(1.6 * root.textScale)
                        wrapMode: TextEdit.Wrap
                        selectByMouse: true
                        Text {
                            anchors.fill: parent
                            text: root.isRoom ? qsTranslate("CreateSpacePage", "What is this room about?") : qsTranslate("CreateSpacePage", "What is this Space about?")
                            color: root.secondaryText
                            font: descriptionField.font
                            visible: descriptionField.text.length === 0 && !descriptionField.inputMethodComposing
                        }
                    }
                }

                Text {
                    width: parent.width
                    text: qsTranslate("CreateSpacePage", "Parent Space (optional)")
                    color: root.primaryText
                    font.family: root.themeFont
                    font.pixelSize: units.gu(1.6 * root.textScale)
                    font.bold: true
                }
                Rectangle {
                    width: parent.width
                    height: units.gu(2) + units.gu(5) + units.gu(2)
                            + (root.parentPickerExpanded
                               ? Math.min(parentOptions.implicitHeight, units.gu(18))
                               : 0)
                    radius: units.gu(1)
                    color: root.surfaceColour
                    border.color: root.borderColour
                    border.width: units.dp(1)
                    clip: true

                    Column {
                        anchors.fill: parent
                        anchors.margins: units.gu(1)
                        spacing: 0

                        Rectangle {
                            width: parent.width
                            height: units.gu(5)
                            radius: units.gu(0.7)
                            color: root.surfaceColour

                            Text {
                                anchors.fill: parent
                                anchors.leftMargin: units.gu(1)
                                anchors.rightMargin: units.gu(1)
                                verticalAlignment: Text.AlignVCenter
                                text: root.parentSpaceName
                                color: root.primaryText
                                font.family: root.themeFont
                                font.pixelSize: units.gu(1.6 * root.textScale)
                                elide: Text.ElideRight
                            }

                            MouseArea {
                                anchors.fill: parent
                                enabled: !root.creating
                                onClicked: root.parentPickerExpanded = !root.parentPickerExpanded
                            }
                        }

                        Item {
                            width: parent.width
                            height: units.gu(2)

                            Text {
                                anchors.centerIn: parent
                                text: root.parentPickerExpanded ? "⌃" : "⌄"
                                color: root.secondaryText
                                font.pixelSize: units.gu(2)
                            }

                            MouseArea {
                                anchors.fill: parent
                                enabled: !root.creating
                                onClicked: root.parentPickerExpanded = !root.parentPickerExpanded
                            }
                        }

                        Flickable {
                            width: parent.width
                            height: root.parentPickerExpanded
                                    ? Math.min(parentOptions.implicitHeight, units.gu(18))
                                    : 0
                            contentWidth: width
                            contentHeight: parentOptions.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            visible: root.parentPickerExpanded

                            Column {
                                id: parentOptions
                                width: parent.width
                                spacing: units.gu(0.4)

                                Rectangle {
                                    width: parent.width
                                    height: units.gu(4)
                                    radius: units.gu(0.7)
                                    color: root.parentSpaceId.length === 0 ? root.borderColour : "transparent"
                                    Text {
                                        anchors.fill: parent
                                        anchors.leftMargin: units.gu(1)
                                        verticalAlignment: Text.AlignVCenter
                                        text: qsTranslate("CreateSpacePage", "No parent Space")
                                        color: root.primaryText
                                        font.family: root.themeFont
                                        font.pixelSize: units.gu(1.45 * root.textScale)
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: root.chooseParent("", "No parent Space")
                                    }
                                }

                                Repeater {
                                    model: root.availableSpaces
                                    delegate: Rectangle {
                                        width: parent.width
                                        height: units.gu(4)
                                        radius: units.gu(0.7)
                                        color: root.parentSpaceId === modelData.roomId ? root.borderColour : "transparent"
                                        Text {
                                            anchors.fill: parent
                                            anchors.leftMargin: units.gu(1)
                                            anchors.rightMargin: units.gu(1)
                                            verticalAlignment: Text.AlignVCenter
                                            text: modelData.name
                                            color: root.primaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(1.45 * root.textScale)
                                            elide: Text.ElideRight
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            onClicked: root.chooseParent(modelData.roomId, modelData.name)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Text {
                    width: parent.width
                    text: qsTranslate("CreateSpacePage", "Who can join?")
                    color: root.primaryText
                    font.family: root.themeFont
                    font.pixelSize: units.gu(1.6 * root.textScale)
                    font.bold: true
                }
                Rectangle {
                    width: parent.width
                    height: units.gu(13)
                    radius: units.gu(1)
                    color: root.surfaceColour
                    border.color: root.borderColour
                    border.width: units.dp(1)

                    Column {
                        anchors.fill: parent
                        anchors.margins: units.gu(1)
                        spacing: units.gu(0.5)

                        Repeater {
                            model: [
                                { value: true, title: qsTranslate("CreateSpacePage", "Public"), detail: qsTranslate("CreateSpacePage", "Discoverable and open to join"), icon: "◎" },
                                { value: false, title: qsTranslate("CreateSpacePage", "Private"), detail: qsTranslate("CreateSpacePage", "Members join by invitation"), icon: "▣" }
                            ]
                            delegate: Row {
                                width: parent.width
                                height: units.gu(5)
                                spacing: units.gu(1.2)

                                Text {
                                    width: units.gu(2.5)
                                    anchors.verticalCenter: parent.verticalCenter
                                    horizontalAlignment: Text.AlignLeft
                                    text: root.isPublic === modelData.value ? "●" : "○"
                                    color: root.isPublic === modelData.value ? root.accentColour : root.secondaryText
                                    font.pixelSize: units.gu(2)
                                }

                                Text {
                                    width: units.gu(3)
                                    anchors.verticalCenter: parent.verticalCenter
                                    horizontalAlignment: Text.AlignHCenter
                                    text: modelData.icon
                                    color: root.secondaryText
                                    font.pixelSize: units.gu(2.1)
                                }

                                Column {
                                    width: parent.width - units.gu(10)
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 0
                                    Text {
                                        text: modelData.title
                                        color: root.primaryText
                                        font.family: root.themeFont
                                        font.pixelSize: units.gu(1.55 * root.textScale)
                                    }
                                    Text {
                                        text: modelData.detail
                                        color: root.secondaryText
                                        font.family: root.themeFont
                                        font.pixelSize: units.gu(1.25 * root.textScale)
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: root.isPublic = modelData.value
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
                    opacity: nameField.text.trim().length === 0 ? 0.65 : 1
                    Text {
                        anchors.centerIn: parent
                        text: root.creating ? "Creating…" : (root.isRoom ? qsTranslate("CreateSpacePage", "Create Room") : qsTranslate("CreateSpacePage", "Create Space"))
                        color: root.themeManager ? root.themeManager.values["components.accent_text"] : "#FFFFFF"
                        font.family: root.themeFont
                        font.pixelSize: units.gu(1.8 * root.textScale)
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: !root.creating
                        onClicked: root.submit()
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
                    font.pixelSize: units.gu(1.45 * root.textScale)
                }
            }
        }
    }

    ContentPeerPicker {
        anchors.fill: parent
        z: 2000
        visible: root.avatarPickerVisible
        showTitle: true
        headerText: root.isRoom ? qsTranslate("CreateSpacePage", "Choose Room avatar") : qsTranslate("CreateSpacePage", "Choose Space avatar")
        contentType: ContentType.Pictures
        handler: ContentHandler.Source
        onPeerSelected: {
            peer.selectionType = ContentTransfer.Single
            root.avatarTransfer = peer.request()
            root.avatarPickerVisible = false
        }
        onCancelPressed: root.avatarPickerVisible = false
    }

    ContentTransferHint {
        anchors.fill: parent
        z: 2001
        activeTransfer: root.avatarTransfer
    }
}

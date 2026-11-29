
import QtQuick 2.7
import Lomiri.Components 1.3

Rectangle {
    id: root

    property var themeManager
    readonly property real themeTextScale: themeManager ? (themeManager.values["text.body_size"] !== undefined ? themeManager.values["text.body_size"] : 1.8) undefined ? themeManager.values["text.body_size"] : 1.8 / 1.8 : 1.0
    readonly property string themeFontFamily: themeManager ? (themeManager.values["text.font_family"] !== undefined ? themeManager.values["text.font_family"] : "Ubuntu")fined ? themeManager.values["text.font_family"] : "Ubuntu" : "Ubuntu"
    readonly property color composerBackground: themeManager ? (themeManager.values["chat.composer_background"] !== undefined ? themeManager.values["chat.composer_background"] : (themeManager.values["background.surface"] !== undefined ? themeManager.values["background.surface"] : "#1B2935")ined ? themeManager.values["background.surface"] : "#1B2935")2935")ined ? themeManager.values["background.surface"] : "#1B2935" : "#1B2935"
    readonly property color composerText: themeManager ? (themeManager.values["chat.composer_text"] !== undefined ? themeManager.values["chat.composer_text"] : "#F4F6F8")ined ? themeManager.values["chat.composer_text"] : "#F4F6F8" : "#F4F6F8"

    height: inputFrame.height + units.gu(3) +
            (root.statusText !== "" ? units.gu(2.5) : 0) +
            (root.contextLabel !== "" ? units.gu(2.5) : 0)
    color: root.composerBackground

    signal sendRequested(string message)
    signal attachRequested(string caption)
    signal contextCancelRequested()

    property bool sending: false
    property bool pasteVisible: false
    property bool attachmentBusy: false
    property bool attachmentMenuVisible: false
    property string statusText: ""
    property string contextMode: ""
    property string contextLabel: ""

    // Expose the plus button so RoomView can position its
    // unclipped attachment-menu overlay relative to it.
    property alias attachmentButtonItem: attachButton

    function submitMessage() {
        var message = root.currentMessage().trim()

        if (message === "" || root.sending || root.attachmentBusy)
            return

        root.sendRequested(message)
    }

    function dismissKeyboard() {
        messageInput.focus = false
    }

    function setInputText(value) {
        Qt.inputMethod.reset()
        messageInput.text = String(value || "")
        messageInput.cursorPosition = messageInput.text.length
        messageInput.deselect()
        messageInput.forceActiveFocus()
    }

    function pasteFromClipboard() {
        messageInput.forceActiveFocus()
        messageInput.paste()
    }

    function currentMessage() {
    var text = messageInput.text
    var cursor = messageInput.cursorPosition

    return text.slice(0, cursor)
            + messageInput.preeditText
            + text.slice(cursor)
    }

    function insertEmoji(emoji) {
        if (!emoji || root.sending || root.attachmentBusy)
            return

        var start = messageInput.selectionStart
        var end = messageInput.selectionEnd

        if (start !== end) {
            messageInput.remove(start, end)
        } else {
            start = messageInput.cursorPosition
        }

        messageInput.insert(start, emoji)
        messageInput.cursorPosition = start + emoji.length
        messageInput.forceActiveFocus()
    }

    function clearInput() {
        // Cancel any active keyboard composition.
        Qt.inputMethod.reset()

        // Clear the committed text immediately.
        messageInput.text = ""
        messageInput.cursorPosition = 0
        messageInput.deselect()

        // Clear again after the input method has processed
        // its composition reset. This prevents stale pre-edit
        // text from reappearing in the editor.
        Qt.callLater(function() {
            Qt.inputMethod.reset()
            messageInput.text = ""
            messageInput.cursorPosition = 0
            messageInput.deselect()
        })
    }

    Rectangle {
        id: inputFrame

        anchors {
            left: parent.left
            right: sendButton.left
            leftMargin: units.gu(1.5)
            rightMargin: units.gu(1)
            verticalCenter: parent.verticalCenter
        }

        height: messageInput.lineCount <= 1
                ? units.gu(6)
                : Math.min(
                    units.gu(16),
                    units.gu(12) +
                    Math.max(0, messageInput.lineCount - 2) * units.gu(2)
                )

        Behavior on height {
            NumberAnimation {
                duration: 200
                easing.type: Easing.OutCubic
            }
        }

        clip: true
        radius: units.gu(root.themeManager ? (root.themeManager.values["components.corner_radius"] !== undefined ? root.themeManager.values["components.corner_radius"] : 1.5) undefined ? root.themeManager.values["components.corner_radius"] : 1.5 : 1.5)
        color: root.composerBackground

        Rectangle {
            id: attachButton

            anchors {
                right: clipboardButton.left
                rightMargin: units.gu(0.25)
                verticalCenter: parent.verticalCenter
            }

            width: units.gu(4)
            height: units.gu(4)
            radius: units.gu(1)
            color: attachMouse.pressed ? (root.themeManager ? (root.themeManager.values["chat.control_hover"] !== undefined ? root.themeManager.values["chat.control_hover"] : "#40596B")ined ? root.themeManager.values["chat.control_hover"] : "#40596B" : "#40596B") : "transparent"

            Text {

                font.family: root.themeFontFamily
                anchors.centerIn: parent
                text: "+"
                color: root.themeManager ? (root.themeManager.values["text.secondary"] !== undefined ? root.themeManager.values["text.secondary"] : "#A8B7C5")ined ? root.themeManager.values["text.secondary"] : "#A8B7C5" : "#A8B7C5"
                font.pixelSize: units.gu(3 * root.themeTextScale)
            }

            MouseArea {
                id: attachMouse
                anchors.fill: parent
                enabled: !root.sending && !root.attachmentBusy

                onClicked: {
                    root.pasteVisible = false
                    root.attachmentMenuVisible =
                        !root.attachmentMenuVisible
                }
            }
        }

        TextEdit {
            id: messageInput

            anchors {
                left: parent.left
                right: attachButton.left
                top: parent.top
                bottom: parent.bottom
                leftMargin: units.gu(1)
                rightMargin: units.gu(0.5)
                topMargin: units.gu(1)
                bottomMargin: units.gu(1)
            }

            color: root.composerText
            selectionColor: root.themeManager ? (root.themeManager.values["components.selection"] !== undefined ? root.themeManager.values["components.selection"] : "#477FA0")ined ? root.themeManager.values["components.selection"] : "#477FA0" : "#477fa0"
            font.pixelSize: units.gu((root.themeManager ? (root.themeManager.values["text.message_size"] !== undefined ? root.themeManager.values["text.message_size"] : 1.8) undefined ? root.themeManager.values["text.message_size"] : 1.8 : 1.8) * root.themeTextScale)
            wrapMode: TextEdit.Wrap
            textFormat: TextEdit.PlainText
            readOnly: root.sending || root.attachmentBusy
            verticalAlignment: TextEdit.AlignVCenter
            selectByMouse: true
            clip: true

            Keys.onReturnPressed: {
                if (event.modifiers & Qt.ShiftModifier) {
                    messageInput.insert(
                        messageInput.cursorPosition,
                        "\\n"
                    )
                } else {
                    root.submitMessage()
                }

                event.accepted = true
            }

            Text {

                font.family: root.themeFontFamily
                anchors.fill: parent
                anchors.leftMargin: units.gu(0.5)
                text: "Also write a message…"
                color: (root.themeManager ? (root.themeManager.values["chat.control_muted"] !== undefined ? root.themeManager.values["chat.control_muted"] : "#91A4B2")ined ? root.themeManager.values["chat.control_muted"] : "#91A4B2" : "#91A4B2")
                font.pixelSize: units.gu(1.8 * root.themeTextScale)
                verticalAlignment: Text.AlignVCenter

                visible: messageInput.text.length === 0
                         && messageInput.preeditText.length === 0

                enabled: false
            }
        }

        Rectangle {
            id: clipboardButton

            anchors {
                right: parent.right
                rightMargin: units.gu(1)
                verticalCenter: parent.verticalCenter
            }

            width: units.gu(4)
            height: units.gu(4)
            radius: units.gu(1)
            color: clipboardMouse.pressed ? (root.themeManager ? (root.themeManager.values["chat.control_hover"] !== undefined ? root.themeManager.values["chat.control_hover"] : "#40596B")ined ? root.themeManager.values["chat.control_hover"] : "#40596B" : "#40596B") : "transparent"

            Text {

                font.family: root.themeFontFamily
                anchors.centerIn: parent
                text: "▤"
                color: root.themeManager ? (root.themeManager.values["text.secondary"] !== undefined ? root.themeManager.values["text.secondary"] : "#A8B7C5")ined ? root.themeManager.values["text.secondary"] : "#A8B7C5" : (root.themeManager ? (root.themeManager.values["text.secondary"] !== undefined ? root.themeManager.values["text.secondary"] : "#B8CBD8")ined ? root.themeManager.values["text.secondary"] : "#B8CBD8" : "#B8CBD8")
                font.pixelSize: units.gu(2.5 * root.themeTextScale)
            }

            MouseArea {
                id: clipboardMouse
                anchors.fill: parent

                onClicked: {
                    root.attachmentMenuVisible = false
                    root.pasteVisible = !root.pasteVisible
                }
            }
        }
    }

    Text {

        font.family: root.themeFontFamily
        id: contextLabelText

        anchors {
            left: inputFrame.left
            right: contextCancelButton.left
            bottom: inputFrame.top
            bottomMargin: units.gu(0.2)
        }

        height: units.gu(2.2)
        text: root.contextLabel
        color: root.themeManager ? (root.themeManager.values["text.primary"] !== undefined ? root.themeManager.values["text.primary"] : "#F4F6F8")ined ? root.themeManager.values["text.primary"] : "#F4F6F8" : "white"
        font.pixelSize: units.gu(1.5 * root.themeTextScale)
        font.bold: root.contextMode === "edit"
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
        visible: root.contextLabel !== ""
    }

    Rectangle {
        id: contextCancelButton

        anchors {
            right: inputFrame.right
            bottom: inputFrame.top
            bottomMargin: units.gu(0.2)
        }

        width: units.gu(2.5)
        height: units.gu(2.2)
        radius: units.gu(0.5)
        color: contextCancelMouse.pressed ? (root.themeManager ? (root.themeManager.values["chat.control_pressed"] !== undefined ? root.themeManager.values["chat.control_pressed"] : "#526E82")ined ? root.themeManager.values["chat.control_pressed"] : "#526E82" : "#526E82") : "transparent"
        visible: root.contextLabel !== ""

        Text {

            font.family: root.themeFontFamily
            anchors.centerIn: parent
            text: "×"
            color: root.themeManager ? (root.themeManager.values["text.primary"] !== undefined ? root.themeManager.values["text.primary"] : "#F4F6F8")ined ? root.themeManager.values["text.primary"] : "#F4F6F8" : "white"
            font.pixelSize: units.gu(2 * root.themeTextScale)
        }

        MouseArea {
            id: contextCancelMouse
            anchors.fill: parent
            onClicked: root.contextCancelRequested()
        }
    }

    Text {

        font.family: root.themeFontFamily
        id: attachmentStatusLabel

        anchors {
            left: inputFrame.left
            right: inputFrame.right
            bottom: root.contextLabel !== ""
                    ? contextLabelText.top : inputFrame.top
            bottomMargin: units.gu(0.2)
        }

        height: units.gu(2.2)
        text: root.statusText
        color: root.themeManager ? (root.themeManager.values["text.secondary"] !== undefined ? root.themeManager.values["text.secondary"] : "#A8B7C5")ined ? root.themeManager.values["text.secondary"] : "#A8B7C5" : (root.themeManager ? (root.themeManager.values["text.secondary"] !== undefined ? root.themeManager.values["text.secondary"] : "#B8CBD8")ined ? root.themeManager.values["text.secondary"] : "#B8CBD8" : "#B8CBD8")
        font.pixelSize: units.gu(1.4 * root.themeTextScale)
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
        visible: root.statusText !== ""
    }

    // Floating text-editing toolbar.
    Rectangle {
        id: pastePopover

        anchors {
            right: inputFrame.right
            bottom: inputFrame.top
            bottomMargin: units.gu(1)
        }

        width: units.gu(25)
        height: units.gu(6)
        radius: units.gu(1.5)
        color: (root.themeManager ? (root.themeManager.values["chat.control_background"] !== undefined ? root.themeManager.values["chat.control_background"] : "#354B5B")ined ? root.themeManager.values["chat.control_background"] : "#354B5B" : "#354B5B")
        border.color: (root.themeManager ? (root.themeManager.values["chat.control_border"] !== undefined ? root.themeManager.values["chat.control_border"] : "#587184")ined ? root.themeManager.values["chat.control_border"] : "#587184" : "#587184")
        visible: root.pasteVisible && !root.sending && !root.attachmentBusy
        z: 10

        Row {
            anchors.fill: parent
            anchors.margins: units.gu(0.5)
            spacing: units.gu(0.5)

            Repeater {
                model: [
                    { label: "Paste", action: "paste" },
                    { label: "Copy", action: "copy" },
                    { label: "Select All", action: "selectAll" }
                ]

                delegate: Rectangle {
                    width: (parent.width - units.gu(1)) / 3
                    height: parent.height
                    radius: units.gu(1)
                    color: toolbarMouse.pressed
                           ? (root.themeManager ? (root.themeManager.values["chat.control_pressed"] !== undefined ? root.themeManager.values["chat.control_pressed"] : "#526E82")ined ? root.themeManager.values["chat.control_pressed"] : "#526E82" : "#526E82") : "transparent"

                    opacity: modelData.action === "copy" &&
                             messageInput.selectionStart ===
                             messageInput.selectionEnd ? 0.45 : 1

                    Text {

                        font.family: root.themeFontFamily
                        anchors.centerIn: parent
                        text: modelData.label
                        color: root.themeManager ? (root.themeManager.values["text.primary"] !== undefined ? root.themeManager.values["text.primary"] : "#F4F6F8")ined ? root.themeManager.values["text.primary"] : "#F4F6F8" : "white"
                        font.pixelSize: units.gu(1.5 * root.themeTextScale)
                    }

                    MouseArea {
                        id: toolbarMouse
                        anchors.fill: parent

                        enabled: modelData.action !== "copy" ||
                                 messageInput.selectionStart !==
                                 messageInput.selectionEnd

                        onClicked: {
                            if (modelData.action === "paste") {
                                messageInput.forceActiveFocus()
                                messageInput.paste()
                                root.pasteVisible = false
                            } else if (modelData.action === "copy") {
                                messageInput.copy()
                                root.pasteVisible = false
                            } else if (modelData.action === "selectAll") {
                                messageInput.forceActiveFocus()
                                messageInput.cursorPosition = 0
                                messageInput.select(messageInput.text.length, 0)                            }
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        id: sendButton

        anchors {
            right: parent.right
            rightMargin: units.gu(1.5)
            verticalCenter: parent.verticalCenter
        }

        width: units.gu(6)
        height: units.gu(6)

        radius: units.gu(3)

       color: root.currentMessage().trim().length > 0 &&
              !root.sending && !root.attachmentBusy
       ? (root.themeManager ? (root.themeManager.values["chat.control_active"] !== undefined ? root.themeManager.values["chat.control_active"] : "#245B78")ined ? root.themeManager.values["chat.control_active"] : "#245B78" : "#245B78") : (root.themeManager ? (root.themeManager.values["navigation.selected_background"] !== undefined ? root.themeManager.values["navigation.selected_background"] : "#293C4C")ined ? root.themeManager.values["navigation.selected_background"] : "#293C4C" : "#293C4C")

opacity: root.currentMessage().trim().length > 0 &&
         !root.sending && !root.attachmentBusy
         ? 1 : 0.55

        Text {

            font.family: root.themeFontFamily
            anchors.centerIn: parent

            text: "➤"
            color: root.themeManager ? (root.themeManager.values["text.primary"] !== undefined ? root.themeManager.values["text.primary"] : "#F4F6F8")ined ? root.themeManager.values["text.primary"] : "#F4F6F8" : "white"

            font.pixelSize: units.gu(2.5 * root.themeTextScale)
        }

        MouseArea {
            anchors.fill: parent

            enabled: root.currentMessage().trim().length > 0
         && !root.sending && !root.attachmentBusy

            onClicked: {
                root.submitMessage()
            }
        }
    }

}

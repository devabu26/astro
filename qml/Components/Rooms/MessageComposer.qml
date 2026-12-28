
import "../../BuildInfo.js" as BuildInfo
import QtQuick 2.12
import QtMultimedia 5.8
import Lomiri.Components 1.3

Rectangle {
    id: root

    // Boolean state
    property bool attachmentBusy: false
    property bool attachmentMenuVisible: false
    property bool formattingVisible: false
    readonly property bool desktopBuild: BuildInfo.isDesktop
    property bool gifSupportEnabled: true
    readonly property bool inlineActionsAvailable:
        root.desktopBuild && inputFrame.width >= units.gu(44)
    property bool pasteVisible: false
    property bool sending: false
    property bool typingNoticeActive: false
    property bool voiceRecording: false
    property bool voicePreviewRequested: false

    property int voiceRecordingDurationMs: 0
    property int voiceRecordingElapsedMs: 0
    // Integer state
    property int mentionHighlightIndex: 0
    property int mentionStart: -1
    // Real-valued state

    readonly property real themeTextScale: themeManager ? themeManager.values["text.body_size"] / 1.8 : 1.0
    // String state
    property string voiceRecordingFileUrl: ""
    property string contextLabel: ""
    property string contextMode: ""
    property string mentionQuery: ""
    property string mentionTrackedText: ""
    property string statusText: ""
    property string typingText: ""
    readonly property string themeFontFamily: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"
    // Colour values

    readonly property color composerBackground: themeManager ? themeManager.values["chat.composer_background"] : "#1B2935"
    readonly property color composerText: themeManager ? themeManager.values["chat.composer_text"] : "#F4F6F8"
    // Object, collection and alias references

    property var mentionSuggestions: []
    property var mentionTokens: []
    property var roomMembers: []
    property var selectedMentionIds: []
    property var themeManager

    property alias attachmentButtonItem: attachButton

    height: inputFrame.height + units.gu(3) +
            (root.formattingVisible ? units.gu(5.5) : 0) +
            ((root.statusText !== "" || root.voiceRecording ||
              root.voiceRecordingFileUrl !== "") ? units.gu(2.5) : 0) +
            (root.contextLabel !== "" ? units.gu(2.5) : 0) +
            (root.typingText !== "" ? units.gu(2.5) : 0)
    color: root.composerBackground

    signal sendRequested(string message, var mentionUserIds)
    signal attachRequested(string caption)
    signal emojiRequested()
    signal gifRequested()
    signal pollRequested()
    signal contextCancelRequested()
    signal typingChanged(bool typing)
    signal voiceRecordRequested()
    signal voiceStopRequested()
    signal voiceDiscardRequested()
    signal voiceSendRequested(string fileUrl, int durationMs)

    function applyFormatting(marker) {
        if (root.sending || root.attachmentBusy || root.voiceRecording ||
                root.voiceRecordingFileUrl !== "")
            return
        var start = Math.min(messageInput.selectionStart, messageInput.selectionEnd)
        var end = Math.max(messageInput.selectionStart, messageInput.selectionEnd)
        var selected = start !== end
        var value = selected ? messageInput.text.substring(start, end) : ""
        var replacement = marker + value + marker
        var targetCursor = selected
                ? start + replacement.length
                : start + marker.length

        messageInput.forceActiveFocus()
        messageInput.remove(start, end)
        messageInput.insert(start, replacement)
        root.formattingVisible = true
        root.pasteVisible = false
        Qt.inputMethod.show()

        // Showing the Ubuntu Touch input method can asynchronously restore
        // its previous cursor/selection after the text edit. Reapply the
        // intended caret once that focus/IME transition has settled.
        Qt.callLater(function() {
            messageInput.forceActiveFocus()
            messageInput.deselect()
            messageInput.cursorPosition = targetCursor
            Qt.inputMethod.show()
        })
    }

    function updateSelectionClipboardActions() {
        // Selection changes must not open the editing menu. It is shown only
        // by the explicit long-press gesture; ordinary taps remain TextEdit
        // taps so they place the caret and bring up the keyboard.
        if (root.sending || root.attachmentBusy ||
                root.voiceRecording || root.voiceRecordingFileUrl !== "")
            root.pasteVisible = false
    }

    function updateTypingActivity() {
        var hasMessage = root.currentMessage().trim().length > 0 &&
                         root.contextMode !== "edit" &&
                         !root.sending &&
                         !root.attachmentBusy &&
                         !root.voiceRecording &&
                         root.voiceRecordingFileUrl === ""

        if (!hasMessage) {
            root.stopTypingNotice()
            return
        }

        // The SDK keeps a typing notice alive for four seconds and throttles
        // repeated true calls. Calling this on input changes lets the SDK
        // refresh during long typing sessions without flooding the server.
        typingIdleTimer.restart()
        if (!root.typingNoticeActive)
            root.typingNoticeActive = true
        root.typingChanged(true)
    }

    function stopTypingNotice() {
        typingIdleTimer.stop()
        if (!root.typingNoticeActive)
            return
        root.typingNoticeActive = false
        root.typingChanged(false)
    }

    function submitMessage() {
        var rawMessage = root.currentMessage()
        var leadingWhitespace = (rawMessage.match(/^\s*/) || [""])[0]
        var message = rawMessage.trim()

        if (message === "" || root.sending || root.attachmentBusy)
            return

        // Collection values
        var selectedMentions = []
        var members = root.roomMembers || []
        var candidates = []

        // Lookup map
        var nameCounts = ({})

        root.stopTypingNotice()
        for (var i = 0; i < root.mentionTokens.length; ++i) {
            var token = root.mentionTokens[i]
            var messageStart = token.start - leadingWhitespace.length
            if (messageStart >= 0 &&
                    message.substr(messageStart, token.text.length) === token.text) {
                selectedMentions.push({
                    start: messageStart,
                    length: token.text.length,
                    user_id: token.user_id
                })
            }
        }

        // Recognise a complete @display-name typed directly into the
        // composer. An exact username at end-of-message must not require
        // selecting the suggestion or typing a trailing space.
        for (var j = 0; j < members.length; ++j) {
            var member = members[j]
            var userId = String(member.user_id || "")
            var displayName = String(member.display_name || "")
            if (!userId)
                continue

            var aliases = []
            if (displayName) {
                aliases.push(displayName.charAt(0) === "@" ? displayName : "@" + displayName)
            }
            // Also recognise the full Matrix ID, e.g. @alice:example.org.
            aliases.push(userId)
            for (var a = 0; a < aliases.length; ++a) {
                var label = aliases[a]
                var key = label.toLowerCase()
                var duplicate = false
                for (var d = 0; d < candidates.length; ++d) {
                    if (candidates[d].key === key &&
                            candidates[d].user_id === userId) {
                        duplicate = true
                        break
                    }
                }
                if (!duplicate) {
                    nameCounts[key] = (nameCounts[key] || 0) + 1
                    candidates.push({ label: label, user_id: userId, key: key })
                }
            }
        }
        candidates.sort(function(a, b) {
            return b.label.length - a.label.length
        })

        for (var c = 0; c < candidates.length; ++c) {
            var candidate = candidates[c]
            if (nameCounts[candidate.key] !== 1)
                continue
            var searchFrom = 0
            while (searchFrom < message.length) {
                var start = message.toLowerCase().indexOf(
                    candidate.label.toLowerCase(), searchFrom
                )
                if (start < 0)
                    break
                var end = start + candidate.label.length
                var beforeOk = start === 0 || /\s/.test(message.charAt(start - 1))
                var after = end < message.length ? message.charAt(end) : ""
                var afterOk = end === message.length ||
                    /[\s.,!?;:)\]]/.test(after)
                if (beforeOk && afterOk) {
                    var overlaps = false
                    for (var k = 0; k < selectedMentions.length; ++k) {
                        var existing = selectedMentions[k]
                        if (start < existing.start + existing.length &&
                                end > existing.start) {
                            overlaps = true
                            break
                        }
                    }
                    if (!overlaps) {
                        selectedMentions.push({
                            start: start,
                            length: candidate.label.length,
                            user_id: candidate.user_id
                        })
                    }
                }
                searchFrom = Math.max(end, start + 1)
            }
        }

        selectedMentions.sort(function(a, b) { return a.start - b.start })
        var mentionIds = selectedMentions.map(function(item) {
            return item.start + ":" + item.length + ":" + item.user_id
        })
        root.sendRequested(message, mentionIds)
    }

    function escapeMentionHtml(value) {
        return String(value).replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/"/g, "&quot;")
            .replace(/'/g, "&#39;")
    }

    function mentionHighlightHtml() {
        var message = messageInput.text
        var tokens = (root.mentionTokens || []).slice(0)
        tokens.sort(function(a, b) { return a.start - b.start })
        var accent = root.themeManager
                ? String(root.themeManager.values["components.accent"] || "#A78BFA")
                : "#A78BFA"
        var html = ""
        var cursor = 0
        for (var i = 0; i < tokens.length; ++i) {
            var token = tokens[i]
            if (!token || token.start < cursor || token.start < 0 ||
                    message.substr(token.start, token.text.length) !== token.text)
                continue
            html += '<font color="' + String(root.composerText) + '">' +
                    root.escapeMentionHtml(message.substring(cursor, token.start)) +
                    '</font>'
            html += '<font color="' + accent + '">' +
                    root.escapeMentionHtml(token.text) + '</font>'
            cursor = token.start + token.text.length
        }
        html += '<font color="' + String(root.composerText) + '">' +
                root.escapeMentionHtml(message.substring(cursor)) + '</font>'
        return html.replace(/\n/g, "<br/>")
    }

    function updateMentionTokens() {
        var current = messageInput.text
        var previous = root.mentionTrackedText
        if (current === previous)
            return

        var prefix = 0
        while (prefix < previous.length && prefix < current.length &&
                previous.charAt(prefix) === current.charAt(prefix))
            ++prefix

        var suffix = 0
        while (suffix < previous.length - prefix &&
                suffix < current.length - prefix &&
                previous.charAt(previous.length - 1 - suffix) ===
                    current.charAt(current.length - 1 - suffix))
            ++suffix

        var oldEnd = previous.length - suffix
        var newEnd = current.length - suffix
        var delta = newEnd - oldEnd
        var retained = []
        for (var i = 0; i < root.mentionTokens.length; ++i) {
            var token = root.mentionTokens[i]
            if (token.start + token.text.length <= prefix) {
                retained.push(token)
            } else if (token.start >= oldEnd) {
                token.start += delta
                retained.push(token)
            }
        }
        root.mentionTokens = retained
        root.mentionTrackedText = current
    }

    function updateMentionSuggestions() {
        var text = messageInput.text
        var cursor = messageInput.cursorPosition
        var at = text.lastIndexOf("@", cursor - 1)
        if (at < 0 || (at > 0 && !/\s/.test(text.charAt(at - 1)))) {
            root.mentionSuggestions = []
            root.mentionStart = -1
            return
        }

        var query = text.substring(at + 1, cursor)
        if (/[\s@]/.test(query) || query.length > 40) {
            root.mentionSuggestions = []
            root.mentionStart = -1
            return
        }

        root.mentionStart = at
        root.mentionHighlightIndex = 0
        root.mentionQuery = query.toLowerCase()
        var matches = []
        var members = root.roomMembers || []
        for (var i = 0; i < members.length; ++i) {
            var member = members[i]
            var name = String(member.display_name || member.user_id || "")
            var userId = String(member.user_id || "")
            if (!userId)
                continue
            var searchableUserId = userId.replace(/^@/, "").toLowerCase()
            if (name.toLowerCase().indexOf(root.mentionQuery) === 0 ||
                    searchableUserId.indexOf(root.mentionQuery) === 0) {
                matches.push({
                    user_id: userId,
                    display_name: name
                })
                if (matches.length >= 8)
                    break
            }
        }
        root.mentionSuggestions = matches
    }

    function insertMention(member) {
        if (!member || root.mentionStart < 0)
            return
        var start = root.mentionStart
        var end = messageInput.cursorPosition
        var label = String(member.display_name || member.user_id)
        var token = label.charAt(0) === "@" ? label : "@" + label
        messageInput.remove(start, end)
        messageInput.insert(start, token + " ")
        messageInput.cursorPosition = start + token.length + 1
        // Replace the array rather than mutating it in place. QML bindings
        // watching mentionTokens otherwise do not get notified until the
        // next text edit (often the trailing space), delaying the highlight.
        var updatedTokens = (root.mentionTokens || []).slice(0)
        updatedTokens.push({
            text: token,
            user_id: String(member.user_id),
            start: start
        })
        root.mentionTokens = updatedTokens
        root.mentionTrackedText = messageInput.text
        root.mentionSuggestions = []
        root.mentionStart = -1
        root.mentionHighlightIndex = 0
        messageInput.forceActiveFocus()
    }

    function dismissKeyboard() {
        root.pasteVisible = false
        messageInput.focus = false
        Qt.inputMethod.hide()
    }

    function setInputText(value) {
        root.mentionTokens = []
        root.mentionSuggestions = []
        root.mentionStart = -1
        Qt.inputMethod.reset()
        messageInput.text = String(value || "")
        root.mentionTrackedText = messageInput.text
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
        root.stopTypingNotice()
        root.mentionTokens = []
        root.mentionSuggestions = []
        root.mentionStart = -1

        // Cancel any active keyboard composition.
        Qt.inputMethod.reset()

        // Clear the committed text immediately.
        messageInput.text = ""
        root.mentionTrackedText = ""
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

    function stopVoicePreview() {
        root.voicePreviewRequested = false
        voicePreviewPlayer.stop()
    }

    function toggleVoicePreview() {
        if (voicePreviewPlayer.playing) {
            root.stopVoicePreview()
            return
        }

        root.voicePreviewRequested = true
        if (voicePreviewPlayer.status === SoundEffect.Ready)
            voicePreviewPlayer.play()
    }

    // Ubuntu Touch's QMediaPlayer/MediaHub path does not reliably recognise
    // the valid PCM WAV produced by our recorder. SoundEffect uses the
    // platform's short-WAV backend, which is already used successfully for
    // Astro's call tones.
    SoundEffect {
        id: voicePreviewPlayer
        source: root.voiceRecordingFileUrl
        loops: 1

        onStatusChanged: {
            if (status === SoundEffect.Ready && root.voicePreviewRequested) {
                play()
                root.voicePreviewRequested = false
            } else if (status === SoundEffect.Error) {
                root.voicePreviewRequested = false
                console.warn("ASTRO_VOICE_PREVIEW: could not load recording",
                             source)
                root.statusText = qsTranslate("MessageComposer", "Could not play this recording")
            }
        }
    }

    Timer {
        id: voiceRecordingClock
        interval: 1000
        repeat: true
        running: root.voiceRecording
        onTriggered: {
            root.voiceRecordingElapsedMs += 1000
            if (root.voiceRecordingElapsedMs >= 5 * 60 * 1000)
                root.voiceStopRequested()
        }
    }

    Timer {
        id: typingIdleTimer
        interval: 4000
        repeat: false
        onTriggered: root.stopTypingNotice()
    }

    Connections {
        target: Qt.inputMethod
        onVisibleChanged: {
            if (!Qt.inputMethod.visible)
                root.pasteVisible = false
        }
    }

    onContextModeChanged: root.updateTypingActivity()
    onSendingChanged: root.updateTypingActivity()
    onAttachmentBusyChanged: root.updateTypingActivity()
    onVoiceRecordingChanged: {
        if (root.voiceRecording)
            root.stopTypingNotice()
        root.updateTypingActivity()
    }
    onVoiceRecordingFileUrlChanged: {
        root.stopVoicePreview()
        root.updateTypingActivity()
    }

    Rectangle {
        id: inputFrame

        anchors {
            left: parent.left
            right: sendButton.left
            leftMargin: units.gu(1.5)
            rightMargin: units.gu(1)
            // Keep the actual input bar pinned to the bottom edge. The
            // composer grows upwards to make room for typing/context labels,
            // so incoming typing notices never nudge the input controls.
            bottom: parent.bottom
            bottomMargin: units.gu(1.5)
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
        radius: units.gu(root.themeManager ? root.themeManager.values["components.corner_radius"] : 1.5)
        color: root.composerBackground

        Rectangle {
            id: attachButton

            anchors {
                right: parent.right
                rightMargin: units.gu(1)
                verticalCenter: parent.verticalCenter
            }

            width: units.gu(4)
            height: units.gu(4)
            radius: units.gu(1)
            visible: !root.inlineActionsAvailable
            color: attachMouse.pressed ? (root.themeManager ? root.themeManager.values["chat.control_hover"] : "#40596B") : "transparent"

            Text {

                font.family: root.themeFontFamily
                anchors.centerIn: parent
                text: "+"
                color: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"
                font.pixelSize: units.gu(3 * root.themeTextScale)
            }

            MouseArea {
                id: attachMouse
                anchors.fill: parent
                enabled: !root.sending && !root.attachmentBusy && !root.voiceRecording && root.voiceRecordingFileUrl === ""

                onClicked: {
                    root.pasteVisible = false
                    root.attachmentMenuVisible =
                        !root.attachmentMenuVisible
                }
            }
        }

        Text {
            id: mentionHighlightOverlay
            // Keep the rich-text layer out of the normal typing path. TextEdit
            // paints ordinary input directly; the overlay is only needed to
            // colour explicitly selected @mentions.
            visible: root.mentionTokens.length > 0
            anchors {
                left: messageInput.left
                right: messageInput.right
            }
            height: Math.max(messageInput.height, contentHeight)
            y: messageInput.y + (messageInput.contentHeight <= messageInput.height
               ? (messageInput.height - height) / 2
               : -messageInput.contentY)
            text: root.mentionHighlightHtml()
            textFormat: Text.RichText
            font.family: messageInput.font.family
            font.pixelSize: messageInput.font.pixelSize
            wrapMode: Text.WordWrap
            verticalAlignment: Text.AlignVCenter
            color: root.composerText
            clip: true
            enabled: false
        }

        TextEdit {
            id: messageInput
            font.family: root.themeFontFamily

            anchors {
                left: parent.left
                right: root.inlineActionsAvailable ? fileButton.left : attachButton.left
                top: parent.top
                bottom: parent.bottom
                leftMargin: units.gu(1)
                rightMargin: units.gu(0.5)
                topMargin: units.gu(1)
                bottomMargin: units.gu(1)
            }

            color: mentionHighlightOverlay.visible ? "transparent" : root.composerText
            // Keep the caret tied to actual editor/IME focus. QtQuick's
            // default cursor blinking is retained by the TextEdit; the
            // custom delegate only supplies its themed appearance.
            cursorVisible: activeFocus && Qt.inputMethod.visible
            cursorDelegate: Rectangle {
                width: units.dp(1)
                height: messageInput.cursorRectangle.height
                color: root.composerText
            }
            selectionColor: root.themeManager ? root.themeManager.values["components.selection"] : "#477fa0"
            font.pixelSize: units.gu((root.themeManager ? root.themeManager.values["text.message_size"] : 1.8) * root.themeTextScale)
            wrapMode: TextEdit.Wrap
            textFormat: TextEdit.PlainText
            readOnly: root.sending || root.attachmentBusy || root.voiceRecording || root.voiceRecordingFileUrl !== ""
            verticalAlignment: TextEdit.AlignVCenter
            selectByMouse: true
            clip: true

            onTextChanged: {
                root.updateTypingActivity()
                root.updateMentionTokens()
                root.updateMentionSuggestions()
            }
            onCursorPositionChanged: root.updateMentionSuggestions()
            onSelectionStartChanged: root.updateSelectionClipboardActions()
            onSelectionEndChanged: root.updateSelectionClipboardActions()
            onPreeditTextChanged: root.updateTypingActivity()

            // TapHandler uses a passive pointer grab, so a long press can
            // expose editing actions without interfering with caret placement,
            // text selection, or normal typing in the TextEdit.
            TapHandler {
                acceptedButtons: Qt.LeftButton

                // TapHandler observes the gesture without taking the pointer
                // away from TextEdit. A normal tap therefore keeps native
                // caret placement, focus and keyboard behaviour.
                onTapped: {
                    // Explicitly map the tap back to a TextEdit character
                    // position. On Ubuntu Touch, the passive TapHandler can
                    // receive the tap without the TextEdit updating its caret.
                    var tappedPosition = messageInput.positionAt(
                        point.position.x, point.position.y
                    )
                    messageInput.forceActiveFocus()
                    messageInput.cursorPosition = tappedPosition
                    messageInput.deselect()
                    Qt.inputMethod.show()
                    if (root.pasteVisible)
                        root.pasteVisible = false
                }

                onLongPressed: {
                    if (!root.sending && !root.attachmentBusy &&
                            !root.voiceRecording &&
                            root.voiceRecordingFileUrl === "") {
                        messageInput.forceActiveFocus()
                        Qt.inputMethod.show()
                        root.pasteVisible = true
                    }
                }
            }

            Keys.onPressed: {
                if (root.mentionSuggestions.length > 0 &&
                        (event.key === Qt.Key_Up || event.key === Qt.Key_Down)) {
                    var delta = event.key === Qt.Key_Down ? 1 : -1
                    var count = root.mentionSuggestions.length
                    root.mentionHighlightIndex =
                        (root.mentionHighlightIndex + delta + count) % count
                    event.accepted = true
                }
            }

            Keys.onReturnPressed: {
                if (root.mentionSuggestions.length > 0 && root.mentionStart >= 0) {
                    root.insertMention(
                        root.mentionSuggestions[root.mentionHighlightIndex]
                    )
                } else if (event.modifiers & Qt.ShiftModifier) {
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
                text: qsTranslate("MessageComposer", "Also write a message…")
                color: (root.themeManager ? root.themeManager.values["chat.control_muted"] : "#91A4B2")
                font.pixelSize: units.gu(1.8 * root.themeTextScale)
                verticalAlignment: Text.AlignVCenter

                visible: messageInput.text.length === 0
                         && messageInput.preeditText.length === 0
                         && !root.voiceRecording
                         && root.voiceRecordingFileUrl === ""

                enabled: false
            }
        }

        Rectangle {
            id: emojiButton
            anchors {
                right: parent.right
                rightMargin: units.gu(1)
                verticalCenter: parent.verticalCenter
            }
            width: units.gu(4)
            height: units.gu(4)
            radius: units.gu(1)
            visible: root.inlineActionsAvailable
            color: emojiButtonMouse.pressed
                   ? (root.themeManager ? root.themeManager.values["chat.control_hover"] : "#40596B")
                   : "transparent"

            Text {
                anchors.centerIn: parent
                text: "😀"
                font.family: root.themeManager
                              ? root.themeManager.values["emoji.font_family"]
                              : "Noto Color Emoji [GOOG]"
                font.pixelSize: units.gu(2.4 * root.themeTextScale)
                color: root.themeManager ? root.themeManager.values["text.secondary"] : "#B8CBD8"
            }

            MouseArea {
                id: emojiButtonMouse
                anchors.fill: parent
                enabled: !root.sending && !root.attachmentBusy
                onClicked: {
                    root.pasteVisible = false
                    root.attachmentMenuVisible = false
                    root.emojiRequested()
                }
            }
        }

        Rectangle {
            id: gifButton
            anchors { right: emojiButton.left; rightMargin: units.gu(0.25); verticalCenter: parent.verticalCenter }
            width: units.gu(4)
            height: units.gu(4)
            radius: units.gu(1)
            visible: root.inlineActionsAvailable && root.gifSupportEnabled
            color: gifButtonMouse.pressed ? (root.themeManager ? root.themeManager.values["chat.control_hover"] : "#40596B") : "transparent"
            Text {
                anchors.centerIn: parent
                text: qsTranslate("MessageComposer", "GIF")
                color: root.themeManager ? root.themeManager.values["text.secondary"] : "#B8CBD8"
                font.bold: true
                font.pixelSize: units.gu(1.35 * root.themeTextScale)
            }
            MouseArea {
                id: gifButtonMouse
                anchors.fill: parent
                enabled: !root.sending && !root.attachmentBusy
                onClicked: { root.pasteVisible = false; root.attachmentMenuVisible = false; root.gifRequested() }
            }
        }

        Rectangle {
            id: fileButton
            anchors {
                right: pollButton.left
                rightMargin: units.gu(0.25)
                verticalCenter: parent.verticalCenter
            }
            width: units.gu(4)
            height: units.gu(4)
            radius: units.gu(1)
            visible: root.inlineActionsAvailable
            color: fileButtonMouse.pressed
                   ? (root.themeManager ? root.themeManager.values["chat.control_hover"] : "#40596B")
                   : "transparent"

            Text {
                anchors.centerIn: parent
                text: "📎"
                font.family: root.themeManager
                              ? root.themeManager.values["emoji.font_family"]
                              : "Noto Color Emoji [GOOG]"
                font.pixelSize: units.gu(2.4 * root.themeTextScale)
                color: root.themeManager ? root.themeManager.values["text.secondary"] : "#B8CBD8"
            }

            MouseArea {
                id: fileButtonMouse
                anchors.fill: parent
                enabled: !root.sending && !root.attachmentBusy
                onClicked: {
                    root.pasteVisible = false
                    root.attachmentMenuVisible = false
                    root.attachRequested("")
                }
            }
        }
    Rectangle {
        id: pollButton
        anchors {
            right: gifButton.left
            rightMargin: units.gu(0.25)
            verticalCenter: inputFrame.verticalCenter
        }
        width: units.gu(4)
        height: units.gu(4)
        radius: units.gu(1)
        visible: root.inlineActionsAvailable
        color: pollButtonMouse.pressed
               ? (root.themeManager ? root.themeManager.values["chat.control_hover"] : "#40596B")
               : "transparent"
        Text {
            anchors.centerIn: parent
            text: "▤"
            color: root.themeManager ? root.themeManager.values["text.secondary"] : "#B8CBD8"
            font.pixelSize: units.gu(2.1 * root.themeTextScale)
        }
        MouseArea {
            id: pollButtonMouse
            anchors.fill: parent
            enabled: !root.sending && !root.attachmentBusy &&
                     !root.voiceRecording && root.voiceRecordingFileUrl === ""
            onClicked: {
                root.pasteVisible = false
                root.attachmentMenuVisible = false
                root.pollRequested()
            }
        }
    }

    }

    Rectangle {
        id: attachmentMenuPanel
        z: 220
        anchors {
            left: inputFrame.left
            bottom: inputFrame.top
            bottomMargin: units.gu(1)
        }
        width: units.gu(25)
        height: units.gu(14)
        radius: units.gu(1.2)
        color: root.themeManager
            ? root.themeManager.values["chat.control_background"] : "#354B5B"
        border.color: root.themeManager
            ? root.themeManager.values["chat.control_border"] : "#587184"
        visible: root.attachmentMenuVisible && !root.sending &&
                 !root.attachmentBusy && !root.voiceRecording &&
                 root.voiceRecordingFileUrl === ""

        Column {
            anchors.fill: parent
            anchors.margins: units.gu(0.6)
            spacing: units.gu(0.25)

            Repeater {
                model: [
                    { label: qsTranslate("MessageComposer", "Create poll"), action: "poll", glyph: "▤" },
                    { label: qsTranslate("MessageComposer", "Attach file"), action: "file", glyph: "📎" },
                    { label: qsTranslate("MessageComposer", "GIF"), action: "gif", glyph: "GIF" }
                ]
                delegate: Rectangle {
                    width: parent.width
                    height: units.gu(4)
                    radius: units.gu(0.7)
                    color: menuItemMouse.pressed
                        ? (root.themeManager
                            ? root.themeManager.values["chat.control_pressed"] : "#526E82")
                        : "transparent"

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: units.gu(1)
                        spacing: units.gu(1)
                        Text {
                            width: units.gu(3)
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.glyph
                            color: root.themeManager
                                ? root.themeManager.values["text.secondary"] : "#B8CBD8"
                            font.pixelSize: units.gu(1.7)
                            horizontalAlignment: Text.AlignHCenter
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.label
                            color: root.themeManager
                                ? root.themeManager.values["text.primary"] : "white"
                            font.family: root.themeFontFamily
                            font.pixelSize: units.gu(1.5 * root.themeTextScale)
                        }
                    }

                    MouseArea {
                        id: menuItemMouse
                        anchors.fill: parent
                        onClicked: {
                            root.attachmentMenuVisible = false
                            root.pasteVisible = false
                            if (modelData.action === "poll")
                                root.pollRequested()
                            else if (modelData.action === "file")
                                root.attachRequested("")
                            else if (modelData.action === "gif")
                                root.gifRequested()
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        id: formattingToolbar
        visible: root.formattingVisible
        z: 150
        anchors.left: inputFrame.left
        anchors.right: inputFrame.right
        anchors.bottom: inputFrame.top
        anchors.bottomMargin: units.gu(0.5)
        height: units.gu(5)
        radius: units.gu(1.2)
        color: root.themeManager
            ? root.themeManager.values["chat.control_background"] : "#354B5B"
        border.color: root.themeManager
            ? root.themeManager.values["chat.control_border"] : "#587184"

        Row {
            anchors.fill: parent
            anchors.margins: units.gu(0.35)
            spacing: units.gu(0.25)
            Repeater {
                model: [
                    { label: "B", marker: "**", bold: true, italic: false },
                    { label: "I", marker: "*", bold: false, italic: true },
                    { label: "S", marker: "~~", bold: false, italic: false },
                    { label: "</>", marker: "`", bold: false, italic: false }
                ]
                delegate: Rectangle {
                    width: (parent.width - units.gu(1)) / 4
                    height: parent.height
                    radius: units.gu(0.8)
                    color: formatMouse.pressed
                        ? (root.themeManager
                            ? root.themeManager.values["chat.control_pressed"] : "#526E82")
                        : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: modelData.label
                        color: root.themeManager
                            ? root.themeManager.values["text.primary"] : "white"
                        font.family: root.themeFontFamily
                        font.pixelSize: units.gu(1.8 * root.themeTextScale)
                        font.bold: modelData.bold
                        font.italic: modelData.italic
                    }
                    MouseArea {
                        id: formatMouse
                        anchors.fill: parent
                        onClicked: root.applyFormatting(modelData.marker)
                    }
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
            bottom: root.formattingVisible ? formattingToolbar.top : inputFrame.top
            bottomMargin: units.gu(0.2)
        }

        height: units.gu(2.2)
        text: root.contextLabel
        color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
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
            bottom: root.formattingVisible ? formattingToolbar.top : inputFrame.top
            bottomMargin: units.gu(0.2)
        }

        width: units.gu(2.5)
        height: units.gu(2.2)
        radius: units.gu(0.5)
        color: contextCancelMouse.pressed ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82") : "transparent"
        visible: root.contextLabel !== ""

        Text {

            font.family: root.themeFontFamily
            anchors.centerIn: parent
            text: "×"
            color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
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
            right: (root.voiceRecording || root.voiceRecordingFileUrl !== "")
                    ? voiceDiscardButton.left : inputFrame.right
            bottom: root.contextLabel !== ""
                    ? contextLabelText.top : inputFrame.top
            bottomMargin: units.gu(0.2)
        }

        height: units.gu(2.2)
        text: root.voiceRecording
              ? qsTranslate("MessageComposer", "Recording voice message · %1").arg(
                Math.floor(root.voiceRecordingElapsedMs / 60000) + ":" +
                ("0" + Math.floor((root.voiceRecordingElapsedMs % 60000) / 1000)).slice(-2))
              : root.statusText !== ""
                ? root.statusText
                : root.voiceRecordingFileUrl !== ""
                  ? qsTranslate("MessageComposer", "Voice message ready · %1").arg(
                    Math.floor(root.voiceRecordingDurationMs / 60000) + ":" +
                    ("0" + Math.floor((root.voiceRecordingDurationMs % 60000) / 1000)).slice(-2))
                  : ""
        color: root.themeManager ? root.themeManager.values["text.secondary"] : (root.themeManager ? root.themeManager.values["text.secondary"] : "#B8CBD8")
        font.pixelSize: units.gu(1.4 * root.themeTextScale)
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
        visible: root.statusText !== "" || root.voiceRecording || root.voiceRecordingFileUrl !== ""
    }

    Rectangle {
        id: voicePreviewPlayButton
        anchors {
            right: inputFrame.right
            bottom: inputFrame.top
            bottomMargin: units.gu(0.2)
        }
        width: units.gu(4)
        height: units.gu(2.2)
        radius: units.gu(0.5)
        visible: root.voiceRecordingFileUrl !== "" && !root.voiceRecording
        color: voicePreviewMouse.pressed
               ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82")
               : "transparent"
        Text {
            anchors.centerIn: parent
            text: voicePreviewPlayer.playing ? "■" : "▶"
            color: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"
            font.pixelSize: units.gu(1.5 * root.themeTextScale)
        }
        MouseArea {
            id: voicePreviewMouse
            anchors.fill: parent
            onClicked: root.toggleVoicePreview()
        }
    }

    Rectangle {
        id: voiceDiscardButton
        anchors {
            right: voicePreviewPlayButton.left
            bottom: inputFrame.top
            bottomMargin: units.gu(0.2)
        }
        width: units.gu(7)
        height: units.gu(2.2)
        radius: units.gu(0.5)
        visible: root.voiceRecording || root.voiceRecordingFileUrl !== ""
        color: voiceDiscardMouse.pressed
               ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82")
               : "transparent"
        Text {
            anchors.centerIn: parent
            text: root.voiceRecording ? qsTranslate("MessageComposer", "Cancel") : qsTranslate("MessageComposer", "Discard")
            color: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"
            font.family: root.themeFontFamily
            font.pixelSize: units.gu(1.25 * root.themeTextScale)
        }
        MouseArea {
            id: voiceDiscardMouse
            anchors.fill: parent
            onClicked: root.voiceDiscardRequested()
        }
    }

    Item {
        id: typingIndicator
        anchors {
            left: inputFrame.left
            right: inputFrame.right
            bottom: (root.statusText !== "" || root.voiceRecording ||
                     root.voiceRecordingFileUrl !== "")
                    ? attachmentStatusLabel.top
                    : (root.contextLabel !== ""
                       ? contextLabelText.top : inputFrame.top)
            bottomMargin: units.gu(0.2)
        }
        height: units.gu(2.2)
        visible: root.typingText !== ""

        Row {
            anchors.fill: parent
            spacing: units.gu(0.35)

            Text {
                width: Math.max(0, parent.width - units.gu(3))
                height: parent.height
                text: root.typingText
                color: root.themeManager
                       ? root.themeManager.values["text.secondary"] : "#A8B7C5"
                font.family: root.themeFontFamily
                font.pixelSize: units.gu(1.35 * root.themeTextScale)
                elide: Text.ElideRight
                verticalAlignment: Text.AlignVCenter
            }

            Repeater {
                model: 3
                delegate: Rectangle {
                    width: units.gu(0.55)
                    height: width
                    radius: width / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: root.themeManager
                           ? root.themeManager.values["components.accent"] : "#A78BFA"
                    opacity: 0.3

                    SequentialAnimation on opacity {
                        loops: Animation.Infinite
                        PauseAnimation { duration: index * 160 }
                        NumberAnimation { from: 0.3; to: 1; duration: 260 }
                        NumberAnimation { from: 1; to: 0.3; duration: 360 }
                        PauseAnimation { duration: (2 - index) * 160 }
                    }
                }
            }
        }
    }

    // Floating text-editing toolbar.
    Rectangle {
        id: pastePopover
        // Keep the editing actions above the formatting toolbar when both
        // are visible, so the copy/paste menu remains fully accessible.
        z: 180

        anchors {
            horizontalCenter: inputFrame.horizontalCenter
            bottom: inputFrame.top
            bottomMargin: units.gu(1)
        }

        width: units.gu(25)
        height: units.gu(6)
        radius: units.gu(1.5)
        color: (root.themeManager ? root.themeManager.values["chat.control_background"] : "#354B5B")
        border.color: (root.themeManager ? root.themeManager.values["chat.control_border"] : "#587184")
        visible: root.pasteVisible && !root.sending && !root.attachmentBusy

        Row {
            anchors.fill: parent
            anchors.margins: units.gu(0.5)
            spacing: units.gu(0.5)

            Repeater {
                model: [
                    { label: qsTranslate("MessageComposer", "Cut"), action: "cut" },
                    { label: qsTranslate("MessageComposer", "Copy"), action: "copy" },
                    { label: qsTranslate("MessageComposer", "Select All"), action: "selectAll" },
                    { label: qsTranslate("MessageComposer", "Paste"), action: "paste" }
                ]

                delegate: Rectangle {
                    width: (parent.width - units.gu(1.5)) / 4
                    height: parent.height
                    radius: units.gu(1)
                    color: toolbarMouse.pressed
                           ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82") : "transparent"

                    opacity: modelData.action === "copy" &&
                             messageInput.selectionStart ===
                             messageInput.selectionEnd ? 0.45 : 1

                    Text {

                        font.family: root.themeFontFamily
                        anchors.centerIn: parent
                        text: modelData.label
                        color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                        font.pixelSize: units.gu(1.5 * root.themeTextScale)
                    }

                    MouseArea {
                        id: toolbarMouse
                        anchors.fill: parent

                        enabled: (modelData.action !== "copy" &&
                                  modelData.action !== "cut") ||
                                 messageInput.selectionStart !==
                                 messageInput.selectionEnd

                        onClicked: {
                            // Every toolbar action consumes the transient menu.
                            root.pasteVisible = false
                            if (modelData.action === "cut") {
                                messageInput.cut()
                            } else if (modelData.action === "copy") {
                                messageInput.copy()
                            } else if (modelData.action === "selectAll") {
                                messageInput.forceActiveFocus()
                                Qt.inputMethod.show()
                                // Apply selection after focus/IME activation.
                                // On the Ubuntu Touch Qt build, selecting in
                                // the same event turn can use a stale cursor
                                // boundary and omit the final character.
                                Qt.callLater(function() {
                                    var end = messageInput.text.length
                                    messageInput.select(0, end)
                                })
                            } else if (modelData.action === "paste") {
                                messageInput.forceActiveFocus()
                                messageInput.paste()
                                Qt.inputMethod.show()
                            }
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        id: mentionSuggestionPopup
        visible: root.mentionSuggestions.length > 0 &&
                 root.mentionStart >= 0 &&
                 !root.sending && !root.attachmentBusy
        z: 200
        anchors.left: inputFrame.left
        anchors.right: inputFrame.right
        anchors.bottom: root.formattingVisible ? formattingToolbar.top : inputFrame.top
        anchors.bottomMargin: units.gu(0.5)
        height: Math.min(root.mentionSuggestions.length, 5) * units.gu(5)
        radius: units.gu(1)
        color: root.composerBackground
        border.color: root.themeManager
                      ? root.themeManager.values["chat.control_muted"]
                      : "#607080"

        ListView {
            anchors.fill: parent
            clip: true
            model: root.mentionSuggestions
            currentIndex: root.mentionHighlightIndex
            delegate: Item {
                width: ListView.view.width
                height: units.gu(5)
                Rectangle {
                    anchors.fill: parent
                    color: index === root.mentionHighlightIndex
                           ? (root.themeManager ? root.themeManager.values["chat.control_muted"] : "#40596b")
                           : "transparent"
                }
                Row {
                    anchors.fill: parent
                    anchors.leftMargin: units.gu(1.5)
                    spacing: units.gu(1)
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.display_name
                        color: root.composerText
                        elide: Text.ElideRight
                        width: parent.width - units.gu(3)
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.insertMention(modelData)
                }
            }
        }
    }

    Rectangle {
        id: sendButton

        anchors {
            right: parent.right
            rightMargin: units.gu(1.5)
            bottom: parent.bottom
            bottomMargin: units.gu(1.5)
        }

        width: units.gu(6)
        height: units.gu(6)

        radius: units.gu(3)

       color: (root.voiceRecording || root.voiceRecordingFileUrl !== "" ||
               root.currentMessage().trim().length > 0 || root.contextMode === "") &&
              !root.sending && !root.attachmentBusy
       ? (root.themeManager ? root.themeManager.values["chat.control_active"] : "#245B78")
       : (root.themeManager ? root.themeManager.values["navigation.selected_background"] : "#293C4C")

       opacity: (root.voiceRecording || root.voiceRecordingFileUrl !== "" ||
                 root.currentMessage().trim().length > 0 || root.contextMode === "") &&
                !root.sending && !root.attachmentBusy ? 1 : 0.55

        Text {

            font.family: root.themeFontFamily
            anchors.centerIn: parent

            text: root.voiceRecording ? "■" : (root.voiceRecordingFileUrl !== "" ? "➤" : (root.currentMessage().trim().length > 0 ? "➤" : "🎙"))
            color: root.themeManager ? root.themeManager.values["text.primary"] : "white"

            font.pixelSize: units.gu(2.5 * root.themeTextScale)
        }

        MouseArea {
            anchors.fill: parent

            enabled: !root.sending && !root.attachmentBusy &&
                     (root.voiceRecording || root.voiceRecordingFileUrl !== "" ||
                      root.currentMessage().trim().length > 0 ||
                      root.contextMode === "")

            onClicked: {
                if (root.voiceRecording) {
                    root.voiceStopRequested()
                } else if (root.voiceRecordingFileUrl !== "") {
                    root.voiceSendRequested(
                        root.voiceRecordingFileUrl,
                        root.voiceRecordingDurationMs
                    )
                } else if (root.currentMessage().trim().length > 0) {
                    root.submitMessage()
                } else {
                    root.voiceRecordingElapsedMs = 0
                    root.voiceRecordRequested()
                }
            }
        }
    }

}

import QtQuick 2.7
import "../../BuildInfo.js" as BuildInfo
import QtQuick 2.12 as QtQuick12
import Lomiri.Components 1.3
import Lomiri.Components.Popups 1.3
import QtGraphicalEffects 1.0

Item {
    id: root
    property bool isAudio: false
    property var audioController
    property string audioEventId: ""
    readonly property bool audioIsActive: root.audioController &&
        root.audioController.activeAudioEventId === root.audioEventId
    readonly property bool audioIsPlaying: root.audioIsActive &&
        root.audioController.audioIsPlaying(root.audioEventId)
    readonly property bool audioIsLoading: root.audioIsActive &&
        root.audioController.audioIsLoading(root.audioEventId)
    // RoomMedia emits this signal for every playback-position update.
    // Track it explicitly so waveform delegates refresh as playback advances.
    property int audioProgressRevision: 0
    Connections {
        target: root.audioController
        ignoreUnknownSignals: true
        onAudioPlaybackStateChanged: root.audioProgressRevision++
    }
    // Poll playback position while active. Qt 5 does not consistently
    // reevaluate nested Repeater delegate bindings from controller signals,
    // so this keeps the played portion of the waveform moving on every tick.
    Timer {
        interval: 100
        repeat: true
        running: root.audioIsPlaying
        onTriggered: root.audioProgressRevision++
    }
    readonly property real audioProgress: {
        // Keep an explicit dependency on the playback tick. Some Qt 5 QML
        // bindings do not reliably invalidate when the only use of a
        // dependency is an otherwise-unused local variable.
        var revision = root.audioProgressRevision
        if (!root.audioIsActive || !root.audioController ||
                root.audioController.audioDuration <= 0)
            return revision * 0
        var duration = Number(root.audioController.audioDuration)
        var position = Number(root.audioController.audioPosition)
        return Math.max(0, Math.min(1, position / duration)) + revision * 0
    }
    readonly property var audioWaveformLevels: root.audioController
        ? root.audioController.audioWaveformFor(root.audioEventId) : []
    property bool actionTrayVisible: false
    property bool collapsed: false
    readonly property bool desktopBuild:
        BuildInfo.isDesktop
    property bool imageInViewport: true
    readonly property bool isActiveVideoPlayback:
        root.isVideo && root.videoRequestKey !== "" &&
        root.sharedPlaybackKey === root.videoRequestKey
    // Media sent without a caption should sit directly on the timeline; the
    // media component provides its own controls/surface where one is needed.
    readonly property bool isMediaOnlyMessage:
        (root.isImage || root.isVideo || root.isFile || root.isAudio || root.isSticker) &&
        (!root.body || root.body === root.fileName) &&
        !String(root.formattedBody || "").trim()
    property bool isEncrypted: false
    property bool isFile: false
    property bool isImage: false
    property bool isOwn: false
    property bool isSticker: false
    property bool isVideo: false
    property bool messageSelected: false
    property bool searchResultSelected: false
    property bool selectionToolbarVisible: false
    property bool showAvatar: true
    property bool showSenderName: true
    property bool swipeClosingGesture: false
    property bool tapSelectionAllowed: true
    property bool tapSelectionWasAllowed: false
    property bool touchMoved: false
    property bool touchSelectionMode: false
    property bool touchSwipeHandled: false
    readonly property int readReceiptCount: root.readReceiptReaders.length
    property int touchSelectionAnchor: -1
    property real actionTrayRevealDistance: units.gu(23)
    readonly property real mediaCornerRadius: units.gu(
        root.themeManager
            ? root.themeManager.values["components.message_corner_radius"]
            : 1.5
    )
    property real mediaSwipeLastDx: 0
    property real swipeOffset: 0
    property real swipeProgress: 0
    property real swipeStartOffset: 0
    readonly property real themeTextScale: themeManager ? themeManager.values["text.body_size"] / 1.8 : 1.0
    property real touchPressX: 0
    property real touchPressY: 0
    property double fileSize: 0
    readonly property string avatarRadiusMode: themeManager ? themeManager.values["avatars.radius"] : "circle"
    property string avatarUrl: ""
    property string body: ""
    property string fileMimeType: ""
    property string fileName: ""
    property string formattedBody: ""
    property string imageUrl: ""
    property string mediaSourceJson: ""

    Component.onCompleted: root.requestOwnAudioWaveform()
    onMediaSourceJsonChanged: root.requestOwnAudioWaveform()
    onIsAudioChanged: root.requestOwnAudioWaveform()

    function requestOwnAudioWaveform() {
        if (root.isAudio && root.audioController && root.mediaSourceJson)
            root.audioController.requestMessageAudioWaveform(
                root.audioEventId, root.mediaSourceJson, root.fileMimeType)
    }
    property string msgtype: "m.text"
    property string reactionsJson: "[]"
    property string readReceiptsJson: "[]"
    property string searchHighlight: ""
    property string selectionId: ""
    property string sender: ""
    property string senderDisplayName: ""
    property string sharedPlaybackKey: ""
    readonly property string themeFontFamily: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"
    property string timestamp: ""
    property string videoMediaSourceJson: ""
    property string videoMimeType: ""
    property string videoRequestKey: ""
    property string videoThumbnailUrl: ""
    readonly property color mentionAccentColor: themeManager
        ? themeManager.values["chat.mention"]
        : "#A78BFA"
    readonly property color replyAccentColor: themeManager ? themeManager.values["chat.reply_accent"] : "#83D9A5"
    property var backend
    property var fullscreenHost
    readonly property var linkPreviewUrls:
        root.isEncrypted || !root.mediaPreferences ||
        !root.mediaPreferences.linkPreviewsEnabled ||
        root.isImage || root.isVideo || root.isSticker
            ? [] : root.webLinks(root.body + "\n" + root.formattedBody)
    property var mediaPreferences
    readonly property var readReceiptReaders: {
        try {
            var receipts = JSON.parse(root.readReceiptsJson || "[]")
            return Array.isArray(receipts) ? receipts : []
        } catch (error) {
            return []
        }
    }
    property var receiptPopoverInstance: null
    property var sharedVideoOutput: null
    property var sharedVideoPlayer: null
    property var themeManager
    signal externalLinkRequested(string url)
    readonly property var usernameColours: themeManager
        && themeManager.values["chat.username_colours"]
        && themeManager.values["chat.username_colours"].length > 0
            ? themeManager.values["chat.username_colours"]
            : ["#A78BFA"]


    function usernameColour(userId) {
        var identity = String(userId || "")
        if (identity.length === 0)
            return themeManager ? themeManager.values["components.accent"] : "#A78BFA"

        var hash = 2166136261
        for (var i = 0; i < identity.length; ++i) {
            hash ^= identity.charCodeAt(i)
            hash = Math.imul(hash, 16777619) >>> 0
        }
        return root.usernameColours[hash % root.usernameColours.length]
    }

    function avatarRadius(size) {
        if (root.avatarRadiusMode === "square") return 0
        if (root.avatarRadiusMode === "rounded") return units.gu(1.2)
        return size / 2
    }
    z: root.isActiveVideoPlayback ? 2 : 0

    signal imageClicked(string imageUrl)
    signal userProfileRequested(string userId, string displayName, string avatarUrl)
    signal fileClicked(string fileName, string mimeType, string mediaSourceJson)
    signal audioPlaybackRequested(string eventId, string mediaSourceJson, string mimeType)
    signal videoFullscreenRequested(var output, var originalParent, var mediaPlayer,var downloadItem)
    signal pasteRequested()
    signal selectionRequested(string selectionId)
    signal selectionCleared(string selectionId)
    signal messageTouched(string selectionId)
    signal messageTapRequested(string selectionId, bool wasAllowed)
    signal reactionRequested(string eventId, string reactionKey)
    signal reactionPickerRequested(string eventId, real anchorX, real anchorY)
    signal messageActionTrayToggled(string selectionId, bool visible)
    signal messageActionRequested(string eventId, string action)
    signal videoPlaybackRequested(
        string requestKey,
        string fileUrl,
        var outputHost,
        var owner
    )
    signal videoPlaybackReleased(
        string requestKey,
        var outputHost,
        var owner
    )

    function webLinks(value) {
        var matches = String(value || "").match(/https?:\/\/[^\s<>"']+/ig) || []
        var results = []
        for (var i = 0; i < matches.length && results.length < 3; i++) {
            var candidate = matches[i].replace(/&amp;/gi, "&").replace(/[),.!?;:]+$/, "")
            // Matrix user mentions are identity links, not web pages. Previewing
            // matrix.to/#/@user:server can expose an irrelevant homeserver card.
            var isMatrixUserMention =
                /^https?:\/\/matrix\.to\/#\/(?:%40|@)[^/?#]+/i.test(candidate)
            if (candidate && !isMatrixUserMention &&
                    results.indexOf(candidate) === -1)
                results.push(candidate)
        }
        return results
    }
    function escapeMentionHtml(value) {
        return String(value).replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/"/g, "&quot;")
            .replace(/\x27/g, "&#39;")
    }

    function decodeMentionHtml(value) {
        return String(value).replace(/<br\s*\/?\s*>/gi, "\n")
            .replace(/&nbsp;/g, " ")
            .replace(/&amp;/g, "&")
            .replace(/&lt;/g, "<")
            .replace(/&gt;/g, ">")
            .replace(/&quot;/g, '"')
            .replace(/&#39;/g, "'")
    }

    function highlightedSearchText(value) {
        var text = String(value || "")
        var needle = String(root.searchHighlight || "")
        if (needle.length === 0)
            return root.escapeMentionHtml(text)

        var lowerText = text.toLocaleLowerCase()
        var lowerNeedle = needle.toLocaleLowerCase()
        var output = ""
        var cursor = 0
        var position = lowerText.indexOf(lowerNeedle)

        while (position !== -1) {
            output += root.escapeMentionHtml(text.substring(cursor, position))
            var highlightColor = root.searchResultSelected ? "#D6A52B" : "#F5D76E"
            output += '<span style="background-color:' + highlightColor + '; color:#202020;">' +
                root.escapeMentionHtml(text.substring(position, position + needle.length)) +
                '</span>'
            cursor = position + needle.length
            position = lowerText.indexOf(lowerNeedle, cursor)
        }

        output += root.escapeMentionHtml(text.substring(cursor))
        return output
    }

    function highlightedPlainBody() {
        return root.applyThemeFontToHtml(
            root.highlightedSearchText(root.body).replace(/\n/g, "<br/>")
        )
    }

    function applyThemeFontToHtml(value) {
        var html = String(value || "")
        var family = String(root.themeFontFamily || "Ubuntu")
            .replace(/&/g, "&amp;").replace(/"/g, "&quot;")
            .replace(/</g, "&lt;").replace(/>/g, "&gt;")

        // QTextDocument does not consistently inherit TextEdit.font.family
        // through arbitrary Matrix HTML. A <font face> tag is supported by
        // Qt's rich-text parser and applies to nested formatting elements.
        html = html.replace(/<style\b[^>]*>[\s\S]*?<\/style\s*>/gi, "")
        html = html.replace(/\sface\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, "")
        html = html.replace(/\sstyle\s*=\s*(["'])([\s\S]*?)\1/gi,
            function (whole, quote, style) {
                var kept = []
                var declarations = style.split(";")
                for (var i = 0; i < declarations.length; ++i) {
                    var declaration = declarations[i].trim()
                    if (!declaration)
                        continue
                    var property = declaration.split(":")[0].trim().toLowerCase()
                    if (property === "font-family" || property === "font")
                        continue
                    kept.push(declaration)
                }
                return kept.length
                    ? " style=" + quote + kept.join("; ") + quote
                    : ""
            })
        return '<font face="' + family + '">' + html + "</font>"
    }

    function themedFormattedBody() {
        var html = root.applyThemeFontToHtml(root.formattedBody)

        // QTextDocument's HTML subset does not consistently render the
        // semantic <del> and <code> tags used by Matrix clients. Convert
        // them to explicit rich-text styling that Qt's TextEdit supports.
        html = html.replace(/<\/?(?:del|s|strike)\b[^>]*>/gi,
            function (tag) {
                return /^<\s*\//.test(tag)
                    ? "</span>"
                    : '<span style="text-decoration: line-through">'
            })
        html = html.replace(/<code\b[^>]*>/gi,
            '<span style="font-family: monospace; background-color: #303944">')
        html = html.replace(/<\/code\s*>/gi, "</span>")

        var accent = String(root.mentionAccentColor)
        var linkPattern = /<a\b([^>]*\bhref\s*=\s*(["'])https:\/\/matrix\.to\/#\/([^"']+)\2[^>]*)>([\s\S]*?)<\/a>/gi
        return html.replace(linkPattern, function (whole, attributes, quote, target, label) {
            var identity = String(target || "")
            if (identity.indexOf("@") !== 0 && identity.toLowerCase().indexOf("%40") !== 0)
                return whole
            return "<a" + attributes + '<font color="' + accent + '">' +
                label + "</font></a>"
        })
    }
    function highlightedFormattedBody() {
        var body = String(root.body || "")
        var html = String(root.formattedBody || "")
        var accent = String(root.mentionAccentColor)
        // Accept matrix.to links with href in any attribute position and
        // both literal @ and percent-encoded %40 Matrix user IDs.
        var linkPattern = /<a\b[^>]*\bhref\s*=\s*(["'])https:\/\/matrix\.to\/#\/([^"']+)\1[^>]*>([\s\S]*?)<\/a>/gi
        var output = ""
        var cursor = 0
        var match
        while ((match = linkPattern.exec(html)) !== null) {
            var target = String(match[2] || "")
            if (target.indexOf("@") !== 0 && target.toLowerCase().indexOf("%40") !== 0)
                continue
            var label = root.decodeMentionHtml(match[3].replace(/<[^>]*>/g, ""))
            if (!label)
                continue
            var prefix = root.decodeMentionHtml(html.substring(0, match.index)
                .replace(/<[^>]*>/g, ""))
            var position = prefix.length
            if (position < cursor || body.substr(position, label.length) !== label)
                continue
            output += root.highlightedSearchText(body.substring(cursor, position))
            output += '<font color="' + accent + '">' +
                root.highlightedSearchText(label) + '</font>'
            cursor = position + label.length
        }
        output += root.highlightedSearchText(body.substring(cursor))
        return root.applyThemeFontToHtml(
            output.replace(/\n/g, "<br/>")
        )
    }
    function fileTypeLabel() {
        var mime = String(root.fileMimeType || "").toLowerCase()
        if (mime.length > 0 && mime.indexOf("/") >= 0 &&
                mime !== "application/octet-stream" &&
                mime !== "application/x-unknown")
            return mime.split("/")[1].toUpperCase()
        var name = String(root.fileName || root.body || "")
        var dot = name.lastIndexOf(".")
        return dot >= 0 && dot < name.length - 1
            ? name.substring(dot + 1).toUpperCase() : "FILE"
    }

    function formattedFileSize() {
        var size = Number(root.fileSize || 0)
        if (!isFinite(size) || size <= 0)
            return ""
        if (size >= 1073741824)
            return (size / 1073741824).toFixed(1) + " GB"
        if (size >= 1048576)
            return (size / 1048576).toFixed(1) + " MB"
        if (size >= 1024)
            return (size / 1024).toFixed(1) + " KB"
        return Math.round(size) + " B"
    }

    function toggleReceiptPopover() {
        if (receiptPopoverInstance && receiptPopoverInstance.visible) {
            PopupUtils.close(receiptPopoverInstance)
            receiptPopoverInstance = null
            return
        }

        receiptPopoverInstance = PopupUtils.open(
            receiptPopoverComponent,
            seenByText
        )
    }

    Component {
        id: receiptPopoverComponent

        Popover {
            caller: seenByText
            autoClose: true
            contentWidth: units.gu(38)
            contentHeight: Math.min(
                units.gu(8) * root.readReceiptCount + units.gu(2),
                units.gu(42)
            )

            Rectangle {
                anchors.fill: parent
                color: root.themeManager
                       ? root.themeManager.values["background.surface"]
                       : "#1B2935"
                radius: units.gu(1)
                z: -1
            }

            Column {
                width: parent.width
                spacing: units.gu(0.5)

                Text {
                    text: qsTranslate("MessageBubble", "Read by")
                    color: root.themeManager ? root.themeManager.values["text.primary"] : "#FFFFFF"
                    font.family: root.themeFontFamily
                    font.bold: true
                    font.pixelSize: units.gu(1.7 * root.themeTextScale)
                    width: parent.width
                    height: units.gu(4)
                    verticalAlignment: Text.AlignVCenter
                }

                Flickable {
                    width: parent.width
                    height: Math.min(
                        units.gu(8) * root.readReceiptCount,
                        units.gu(38)
                    )
                    contentWidth: width
                    contentHeight: readerColumn.height
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Column {
                        id: readerColumn
                        width: parent.width
                        spacing: units.gu(0.5)

                        Repeater {
                            model: root.readReceiptReaders

                            delegate: Row {
                                width: readerColumn.width
                                height: units.gu(7)
                                spacing: units.gu(1)

                                Rectangle {
                                    width: units.gu(5.5)
                                    height: width
                                    radius: root.avatarRadius(width)
                                    color: root.themeManager ? root.themeManager.values["navigation.avatar_background"] : "#40566a"

                                    Image {
                                        id: readerAvatar
                                        anchors.fill: parent
                                        source: modelData.avatar_url || ""
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        visible: status === Image.Ready
                                        layer.enabled: true
                                        layer.effect: OpacityMask {
                                            maskSource: Rectangle {
                                                width: readerAvatar.width
                                                height: readerAvatar.height
                                                radius: root.avatarRadius(width)
                                            }
                                        }
                                    }

                                    Text {
                                        font.family: root.themeFontFamily
                                        anchors.centerIn: parent
                                        visible: readerAvatar.status !== Image.Ready
                                        text: {
                                            var name = modelData.display_name || modelData.user_id || "?"
                                            return name.charAt(0).toUpperCase()
                                        }
                                        color: root.themeManager ? root.themeManager.values["text.primary"] : "#FFFFFF"
                                        font.bold: true
                                        font.pixelSize: units.gu(2.2 * root.themeTextScale)
                                    }
                                }

                                Column {
                                    width: parent.width - units.gu(6.5)
                                    height: parent.height
                                    spacing: 0

                                    Text {
                                        width: parent.width
                                        text: modelData.display_name || modelData.user_id || qsTranslate("MessageBubble", "Unknown user")
                                        color: root.themeManager ? root.themeManager.values["text.primary"] : "#FFFFFF"
                                        font.family: root.themeFontFamily
                                        font.pixelSize: units.gu(1.7 * root.themeTextScale)
                                        elide: Text.ElideRight
                                        verticalAlignment: Text.AlignVCenter
                                    }

                                    Text {
                                        width: parent.width
                                        text: modelData.user_id || ""
                                        color: root.themeManager ? root.themeManager.values["text.secondary"] : "#A9BAC6"
                                        font.family: root.themeFontFamily
                                        font.pixelSize: units.gu(1.3 * root.themeTextScale)
                                        elide: Text.ElideRight
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    onActionTrayVisibleChanged: {
        if (!actionTrayVisible) {
            swipeOffset = 0
            swipeProgress = 0
        }
    }

    Behavior on swipeOffset {
        NumberAnimation {
            duration: 110
            easing.type: Easing.OutCubic
        }
    }

    function beginMediaSwipe() {
        root.messageTouched(root.selectionId)
        root.swipeStartOffset = root.swipeOffset
        root.swipeClosingGesture = false
        root.touchSwipeHandled = false
        root.mediaSwipeLastDx = 0
    }

    function updateMediaSwipe(dx, dy) {
        if (root.touchSelectionMode)
            return

        var horizontalSwipe =
            Math.abs(dx) > units.gu(0.65) &&
            Math.abs(dx) > Math.abs(dy) * 1.05

        if (!horizontalSwipe)
            return

        root.touchSwipeHandled = true
        root.mediaSwipeLastDx = dx

        var limit = root.actionTrayRevealDistance
        var closingDistance = units.gu(0.8)
        var movingOpposite =
            root.actionTrayVisible &&
            root.swipeStartOffset * dx < 0 &&
            Math.abs(dx) > closingDistance

        if (root.swipeClosingGesture || movingOpposite) {
            root.swipeClosingGesture = true
            root.swipeOffset = 0
            root.swipeProgress = 0
        } else {
            var candidate = root.swipeStartOffset + dx
            root.swipeOffset = Math.max(
                -limit,
                Math.min(limit, candidate)
            )
            root.swipeProgress = Math.min(
                1.0,
                Math.abs(root.swipeOffset) / limit
            )
        }
    }

    function finishMediaSwipe(cancelled) {
        if (cancelled) {
            // A cancelled gesture restores the current tray state.
            if (root.actionTrayVisible) {
                root.swipeOffset =
                    root.swipeStartOffset < 0
                    ? -root.actionTrayRevealDistance : root.actionTrayRevealDistance
                root.swipeProgress = 1.0
            } else {
                root.swipeOffset = 0
                root.swipeProgress = 0
            }
        } else if (root.touchSwipeHandled) {
            var shouldOpen = !root.swipeClosingGesture

            if (shouldOpen) {
                var direction = root.mediaSwipeLastDx < 0 ? -1 : 1
                root.swipeOffset = direction * root.actionTrayRevealDistance
                root.swipeProgress = 1.0
            } else {
                root.swipeOffset = 0
                root.swipeProgress = 0
            }

            root.messageActionTrayToggled(
                root.selectionId,
                shouldOpen
            )
        } else {
            // No recognised swipe: leave the tray where it was.
            if (root.actionTrayVisible) {
                root.swipeOffset =
                    root.swipeStartOffset < 0
                    ? -root.actionTrayRevealDistance : root.actionTrayRevealDistance
                root.swipeProgress = 1.0
            } else {
                root.swipeOffset = 0
                root.swipeProgress = 0
            }
        }

        root.touchSwipeHandled = false
        root.swipeClosingGesture = false
        root.mediaSwipeLastDx = 0
    }

    function isEmojiBaseCodePoint(cp) {
        return (cp >= 0x1F000 && cp <= 0x1FAFF) ||
               (cp >= 0x2600 && cp <= 0x27BF) ||
               (cp >= 0x2300 && cp <= 0x23FF) ||
               (cp >= 0x2190 && cp <= 0x21FF) ||
               cp === 0x00A9 || cp === 0x00AE ||
               cp === 0x203C || cp === 0x2049 ||
               cp === 0x2122 || cp === 0x2139 ||
               cp === 0x24C2 || cp === 0x3030 ||
               cp === 0x303D || cp === 0x3297 ||
               cp === 0x3299 || cp === 0x2B50 ||
               cp === 0x2B55;
    }

    function emojiMessageFontSize() {
        var normalSize = units.gu((root.themeManager ? root.themeManager.values["text.message_size"] : 1.8) * root.themeTextScale);

        if (root.isEncrypted || root.isSticker)
            return normalSize;

        var value = String(root.body || "");
        var count = 0;
        var regionalCount = 0;
        var joined = false;

        if (value.length === 0)
            return normalSize;

        for (var i = 0; i < value.length; i++) {
            var cp = value.charCodeAt(i);

            if (cp >= 0xD800 && cp <= 0xDBFF &&
                    i + 1 < value.length) {
                var low = value.charCodeAt(i + 1);
                if (low >= 0xDC00 && low <= 0xDFFF) {
                    cp = 0x10000 +
                         ((cp - 0xD800) << 10) +
                         (low - 0xDC00);
                    i++;
                }
            }

            // Allow whitespace between emoji.
            if (cp === 0x20 || cp === 0x09 ||
                    cp === 0x0A || cp === 0x0D ||
                    cp === 0x00A0) {
                regionalCount = 0;
                joined = false;
                continue;
            }

            // Keycap emoji: 1️⃣, #️⃣, etc.
            if (cp === 0x23 || cp === 0x2A ||
                    (cp >= 0x30 && cp <= 0x39)) {
                var next = i + 1;

                if (value.charCodeAt(next) === 0xFE0F)
                    next++;

                if (value.charCodeAt(next) === 0x20E3) {
                    count++;
                    i = next;
                    continue;
                }

                return normalSize;
            }

            // Emoji presentation selectors, skin tones and tag characters.
            if (cp === 0xFE0F || cp === 0xFE0E ||
                    (cp >= 0x1F3FB && cp <= 0x1F3FF) ||
                    (cp >= 0xE0020 && cp <= 0xE007F))
                continue;

            // Zero-width joiner connects a multi-code-point emoji.
            if (cp === 0x200D) {
                joined = true;
                continue;
            }

            // Regional indicator pairs form flags.
            if (cp >= 0x1F1E6 && cp <= 0x1F1FF) {
                if (regionalCount % 2 === 0)
                    count++;

                regionalCount++;
                joined = false;
                continue;
            }

            regionalCount = 0;

            if (isEmojiBaseCodePoint(cp)) {
                if (!joined)
                    count++;

                joined = false;
                continue;
            }

            // Any ordinary character means normal text sizing.
            return normalSize;
        }

        if (count === 0)
            return normalSize;

        if (count <= 3)
            return units.gu(4);

        if (count <= 6)
            return units.gu(3);

        return units.gu(Math.max(2.1, 3 - (count - 6) * 0.12));
    }

    function emojiMessageFontFamily() {
        var normalSize = units.gu(
            (root.themeManager ? root.themeManager.values["text.message_size"] : 1.8) *
            root.themeTextScale
        )

        return root.emojiMessageFontSize() > normalSize
               ? (root.themeManager
                  ? root.themeManager.values["emoji.font_family"]
                  : "Noto Color Emoji [GOOG]")
               : root.themeFontFamily
    }

    function parsedReactions() {
        try {
            var value = JSON.parse(root.reactionsJson || "[]")
            return value instanceof Array ? value : []
        } catch (error) {
            console.log("ASTRO: Could not parse message reactions:", error)
            return []
        }
    }

    function scheduleSelectionToolbar() {
        if (bodyText.selectedText.length === 0) {
            selectionToolbarTimer.stop()
            selectionToolbarVisible = false
            root.selectionCleared(root.selectionId)
        } else {
            selectionToolbarTimer.restart()
        }
    }

    function clearTextSelection() {
        selectionToolbarTimer.stop()
        bodyText.deselect()
        selectionToolbarVisible = false
        touchSelectionMode = false
        touchSelectionAnchor = -1
        root.selectionCleared(root.selectionId)
    }

    function beginTouchTextSelection(x, y) {
        console.log("ASTRO SELECT: begin called", x, y)

        var value = bodyText.text

        if (value.length === 0)
            return

        var position = bodyText.positionAt(x, y)
        console.log("ASTRO SELECT: text position", position,
                    "length", value.length)
        position = Math.max(0, Math.min(position, value.length - 1))

        var start = position
        var end = position + 1

        while (start > 0 && !/\s/.test(value.charAt(start - 1)))
            start--

        while (end < value.length && !/\s/.test(value.charAt(end)))
            end++

        touchSelectionAnchor =
            position - start < (end - start) / 2 ? end : start

        touchSelectionMode = true
        bodyText.select(start, end)
        console.log("ASTRO SELECT: selected", start, end,
                    "text:", bodyText.selectedText)
        selectionToolbarTimer.stop()
    }

    function updateTouchTextSelection(x, y) {
        if (!touchSelectionMode || touchSelectionAnchor < 0)
            return

        var position = bodyText.positionAt(x, y)
        bodyText.select(touchSelectionAnchor, position)
        selectionToolbarTimer.stop()
    }

    width: parent ? parent.width : 0
    visible: !root.collapsed
    height: root.collapsed ? 0 : (messageBubble.height + (reactionFlow.visible
             ? reactionFlow.height - units.gu(1.5) + units.gu(1)
             : units.gu(1)))

    Row {
        anchors {
            left: parent.left
            right: parent.right
        }

        spacing: units.gu(1)

        layoutDirection: root.isOwn
                        ? Qt.RightToLeft
                        : Qt.LeftToRight

        Item {
            id: avatarContainer

            width: units.gu(5)
            height: units.gu(5)

            Rectangle {
                id: avatarBackground

                anchors.fill: parent
                radius: root.avatarRadius(width)
                color: root.themeManager ? root.themeManager.values["navigation.avatar_background"] : "#40566a"
                visible: root.showAvatar && senderAvatarImage.status !== Image.Ready

                Text {

                    font.family: root.themeFontFamily
                    anchors.centerIn: parent

                    text: {
                        var name = root.senderDisplayName ||
                                   root.sender

                        if (!name)
                            return "?"

                        if (name.charAt(0) === "@")
                            name = name.substring(1)

                        return name.charAt(0).toUpperCase()
                    }
                    color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                    font.bold: true
                    font.pixelSize: units.gu(2 * root.themeTextScale)
                    visible: root.showAvatar && senderAvatarImage.status !== Image.Ready
                }
            }

            Image {
                id: senderAvatarImage

                anchors.fill: parent

                source: root.avatarUrl
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                visible: root.showAvatar && status === Image.Ready

                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: senderAvatarImage.width
                        height: senderAvatarImage.height
                        radius: root.avatarRadius(senderAvatarImage.width)
                    }
                }
            }

            visible: true

            MouseArea {
                anchors.fill: parent
                enabled: root.showAvatar && root.sender.length > 0
                onClicked: root.userProfileRequested(
                    root.sender,
                    root.senderDisplayName || root.sender,
                    root.avatarUrl
                )
            }
        }

        Rectangle {
            id: messageBubble
            transform: Translate { x: root.swipeOffset }

            // The existing MultiPointTouchArea intentionally ignores mouse
            // input. Use a passive pointer handler for desktop dragging so
            // ordinary clicks and text selection continue to work.
            // Use a directional pointer handler for touch swipes as well.
            // MultiPointTouchArea can lose the gesture to the room Flickable
            // before its late grab() call; DragHandler arbitrates the gesture
            // by axis, leaving vertical room scrolling with the Flickable.
            QtQuick12.DragHandler {
                id: touchMessageSwipe
                enabled: !root.desktopBuild && !root.touchSelectionMode
                target: null
                acceptedButtons: Qt.NoButton
                acceptedDevices: QtQuick12.PointerDevice.TouchScreen
                xAxis.enabled: true
                yAxis.enabled: false

                onActiveChanged: {
                    if (active)
                        root.beginMediaSwipe()
                    else
                        root.finishMediaSwipe(false)
                }

                onTranslationChanged: {
                    if (active)
                        root.updateMediaSwipe(translation.x, translation.y)
                }

                onCanceled: root.finishMediaSwipe(true)
            }

            QtQuick12.DragHandler {
                id: desktopMessageSwipe
                enabled: root.desktopBuild && !root.touchSelectionMode
                target: null
                acceptedButtons: Qt.LeftButton
                acceptedDevices: QtQuick12.PointerDevice.Mouse |
                                 QtQuick12.PointerDevice.TouchPad

                onActiveChanged: {
                    if (active)
                        root.beginMediaSwipe()
                    else
                        root.finishMediaSwipe(false)
                }

                onTranslationChanged: {
                    if (active)
                        root.updateMediaSwipe(translation.x, translation.y)
                }

                onCanceled: root.finishMediaSwipe(true)
            }
            width: root.width - units.gu(7)
            height: messageContent.height + units.gu(2)

            radius: units.gu(root.themeManager ? root.themeManager.values["components.message_corner_radius"] : 1.5)

            color: (root.isActiveVideoPlayback ||
                    (root.isMediaOnlyMessage && root.swipeProgress <= 0))
                   ? "transparent"
                   : Qt.tint(
                       Qt.lighter(
                           root.themeManager
                               ? root.themeManager.values[root.isOwn ? "chat.message_sent" : "chat.message_received"]
                               : (root.isOwn ? "#245b78" : "#263744"),
                           1.0 + root.swipeProgress * 0.32
                       ),
                       Qt.rgba(root.replyAccentColor.r, root.replyAccentColor.g, root.replyAccentColor.b, root.swipeProgress * 0.55)
                   )
            border.width: root.messageSelected
                          ? units.gu(0.25)
                          : (root.isMediaOnlyMessage
                             ? 0
                             : units.gu(root.themeManager ? root.themeManager.values["components.border_width"] : 0))
            border.color: root.themeManager ? root.themeManager.values["components.border"] : "#30414E"
            Column {
                id: messageContent

                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    margins: units.gu(1)
                }

                spacing: units.gu(0.5)

                Text {

                    font.family: root.themeFontFamily
                    width: parent.width

                    text: root.isOwn
                          ? "You"
                          : (root.senderDisplayName || root.sender)

                    visible: root.showSenderName
                    color: root.usernameColour(root.sender)
                    font.bold: true
                    font.pixelSize: units.gu((root.themeManager ? root.themeManager.values["text.username_size"] : 1.5) * root.themeTextScale)

                    elide: Text.ElideRight
                }

                Repeater {
                    model: root.linkPreviewUrls

                    delegate: LinkPreview {
                        width: messageContent.width
                        url: modelData
                        themeManager: root.themeManager
                        onExternalLinkRequested: root.externalLinkRequested(url)
                    }
                }

                Item {
                    id: imageWithTimestamp
                    width: root.isSticker
                        ? Math.min(parent.width, root.actionTrayRevealDistance)
                        : Math.min(parent.width, units.gu(42))
                    height: image.height + imageTimestamp.height
                    visible: root.isImage && root.imageUrl !== ""

                    MessageImage {
                        id: image
                        width: parent.width
                        imageHeightLimit: root.isSticker
                            ? root.actionTrayRevealDistance
                            : units.gu(32)
                        cornerRadius: root.mediaCornerRadius
                        outlineColor: root.themeManager
                            ? root.themeManager.values["components.border"] : "#40515D"
                        source: root.imageUrl
                        inViewport: root.imageInViewport

                        onImageClicked: root.imageClicked(imageUrl)
                        onSwipeStarted: root.beginMediaSwipe()
                        onSwipeMoved: root.updateMediaSwipe(dx, dy)
                        onSwipeEnded: root.finishMediaSwipe(cancelled)
                    }

                    Text {
                        id: imageTimestamp
                        anchors.top: image.bottom
                        anchors.right: parent.right
                        width: parent.width
                        height: units.gu(2.8)
                        text: root.timestamp
                        color: root.themeManager
                            ? root.themeManager.values["text.secondary"] : "#A9BAC6"
                        font.family: root.themeFontFamily
                        font.pixelSize: units.gu(
                            (root.themeManager
                                ? root.themeManager.values["text.timestamp_size"] : 1.3) *
                            root.themeTextScale
                        )
                        verticalAlignment: Text.AlignVCenter
                        horizontalAlignment: Text.AlignRight
                    }
                }

                Loader {
                    width: parent.width
                    height: root.isVideo ? Math.min(parent.width * 9 / 16, units.gu(25)) : 0
                    active: root.isVideo
                    visible: root.isVideo

                    sourceComponent: Component {
                    MessageVideo {
                        themeManager: root.themeManager
                        width: Math.min(parent.width, units.gu(42))
                        height: parent.height
                        cornerRadius: root.mediaCornerRadius

                        backend: root.backend
                        requestKey: root.videoRequestKey
                        mediaSourceJson: root.videoMediaSourceJson
                        thumbnailUrl: root.videoThumbnailUrl
                        mimeType: root.videoMimeType
                        fullscreenHost: root.fullscreenHost

                        sharedPlayer: root.sharedVideoPlayer
                        sharedVideoOutput: root.sharedVideoOutput
                        sharedPlaybackKey: root.sharedPlaybackKey

                        onSwipeStarted: root.beginMediaSwipe()
                        onSwipeMoved: root.updateMediaSwipe(dx, dy)
                        onSwipeEnded: root.finishMediaSwipe(cancelled)

                        onPlaybackRequested: {
                            root.videoPlaybackRequested(
                                requestKey,
                                fileUrl,
                                outputHost,
                                owner
                            )
                        }

                        onPlaybackReleased: {
                            root.videoPlaybackReleased(
                                requestKey,
                                outputHost,
                                owner
                            )
                        }

                        onFullscreenRequested: {
                            root.videoFullscreenRequested(
                                output,
                                originalParent,
                                mediaPlayer,
                                downloadItem
                            )
                        }
                    }
                    }
                }

                Rectangle {
                    id: fileAttachmentCard
                    width: Math.min(parent.width, units.gu(42))
                    height: root.isAudio ? units.gu(11.5) : units.gu(9)
                    radius: root.mediaCornerRadius
                    visible: root.isFile
                    // Attachment cards belong to the chat palette, not the
                    // intentionally dark full-screen media-player palette.
                    color: root.isAudio
                        ? (root.themeManager
                           ? root.themeManager.values["media.background"] : "#17131D")
                        : (root.themeManager
                           ? root.themeManager.values["chat.message_received"] : "#FFFFFF")
                    border.width: units.gu(0.15)
                    border.color: root.themeManager
                        ? (root.isAudio
                           ? root.themeManager.values["media.accent_secondary"]
                           : root.themeManager.values["components.border"])
                        : "#40515D"

                    Row {
                        anchors.fill: parent
                        anchors.margins: units.gu(1)
                        spacing: units.gu(1)

                        Rectangle {
                            width: units.gu(7)
                            height: width
                            radius: Math.max(units.gu(0.8), root.mediaCornerRadius * 0.65)
                            color: root.themeManager
                                ? (root.isAudio
                                   ? root.themeManager.values["media.control_background"]
                                   : root.themeManager.values["background.surface_raised"])
                                : "#EEF1F4"
                            anchors.verticalCenter: parent.verticalCenter

                            Canvas {
                                id: audioPlayGlyph
                                anchors.centerIn: parent
                                width: units.gu(2.7)
                                height: units.gu(2.7)
                                visible: root.isAudio && !root.audioIsLoading
                                onPaint: {
                                    var ctx = getContext("2d")
                                    ctx.clearRect(0, 0, width, height)
                                    ctx.fillStyle = root.themeManager
                                        ? root.themeManager.values["components.accent"] : "#3978A8"
                                    if (root.audioIsPlaying) {
                                        ctx.fillRect(width * 0.12, height * 0.12,
                                                     width * 0.25, height * 0.76)
                                        ctx.fillRect(width * 0.63, height * 0.12,
                                                     width * 0.25, height * 0.76)
                                    } else {
                                        ctx.beginPath()
                                        ctx.moveTo(width * 0.2, height * 0.08)
                                        ctx.lineTo(width * 0.88, height * 0.5)
                                        ctx.lineTo(width * 0.2, height * 0.92)
                                        ctx.closePath()
                                        ctx.fill()
                                    }
                                }
                                Connections {
                                    target: root
                                    onAudioIsPlayingChanged: audioPlayGlyph.requestPaint()
                                    onAudioIsLoadingChanged: audioPlayGlyph.requestPaint()
                                }
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: !root.isAudio
                                text: "📄"
                                font.pixelSize: units.gu(3.2)
                            }
                            ActivityIndicator {
                                anchors.centerIn: parent
                                visible: root.isAudio && root.audioIsLoading
                                running: visible
                                width: units.gu(2.5)
                                height: width
                            }
                        }

                        Column {
                            width: parent.width - units.gu(9)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: units.gu(0.35)

                            Text {
                                width: parent.width
                                text: root.fileName || root.body || qsTranslate("MessageBubble", "Attachment")
                                color: root.themeManager
                                    ? root.themeManager.values["text.primary"] : "#202020"
                                font.family: root.themeFontFamily
                                font.pixelSize: units.gu(1.65 * root.themeTextScale)
                                font.bold: true
                                elide: Text.ElideMiddle
                            }

                            Text {
                                width: parent.width
                                text: root.isAudio
                                    ? (root.audioIsLoading ? i18n.tr("Loading audio…") :
                                       (root.audioController && root.audioController.audioErrorMessage && root.audioIsActive
                                            ? root.audioController.audioErrorMessage
                                            : root.fileTypeLabel() +
                                              (root.formattedFileSize() !== ""
                                                  ? " · " + root.formattedFileSize() : "")))
                                    : root.fileTypeLabel() +
                                      (root.formattedFileSize() !== ""
                                          ? " · " + root.formattedFileSize() : "")
                                color: root.themeManager
                                    ? root.themeManager.values["text.secondary"] : "#606060"
                                font.family: root.themeFontFamily
                                font.pixelSize: units.gu(1.35 * root.themeTextScale)
                                elide: Text.ElideRight
                            }
                            Item {
                                id: audioWaveform
                                visible: root.isAudio
                                width: parent.width
                                height: units.gu(3.8)

                                Repeater {
                                    model: 40
                                    delegate: Rectangle {
                                        property real level: root.audioWaveformLevels &&
                                            root.audioWaveformLevels.length > index
                                                ? Number(root.audioWaveformLevels[index])
                                                : 0.08
                                        // Make each delegate observe the playback
                                        // tick directly. Qt 5 can otherwise keep
                                        // nested Repeater colour bindings stale
                                        // when the controller's properties change.
                                        property real playedFraction: {
                                            var tick = root.audioProgressRevision
                                            if (!root.audioIsActive || !root.audioController ||
                                                    root.audioController.audioDuration <= 0)
                                                return 0
                                            return Math.max(0, Math.min(1,
                                                Number(root.audioController.audioPosition) /
                                                Number(root.audioController.audioDuration))) + tick * 0
                                        }
                                        width: Math.max(units.gu(0.12),
                                            (audioWaveform.width / 40) * 0.48)
                                        height: Math.max(units.gu(0.35),
                                            audioWaveform.height * level * 0.82)
                                        x: index * audioWaveform.width / 40
                                        anchors.verticalCenter: parent.verticalCenter
                                        radius: width / 2
                                        // Each theme defines its own played and
                                        // remaining waveform colours.
                                        color: root.themeManager
                                            ? (root.audioIsActive &&
                                               ((index + 0.5) / 40) <= playedFraction
                                                ? root.themeManager.values["media.audio_waveform_played"]
                                                : root.themeManager.values["media.audio_waveform_unplayed"])
                                            : (root.audioIsActive &&
                                               ((index + 0.5) / 40) <= root.audioProgress
                                                ? "#4A9EFF" : "#747B86")
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    enabled: root.audioIsActive &&
                                             root.audioController.audioDuration > 0
                                    onPressed: root.audioController.seekAudio(
                                        root.audioEventId, mouse.x / width)
                                    onPositionChanged: {
                                        if (pressed)
                                            root.audioController.seekAudio(
                                                root.audioEventId, mouse.x / width)
                                    }
                                }
                            }

                            Text {
                                visible: root.isAudio
                                width: parent.width
                                text: root.audioIsActive
                                    ? root.audioController.formatAudioTime(root.audioController.audioPosition) +
                                      " / " + root.audioController.formatAudioTime(root.audioController.audioDuration)
                                    : (root.audioController && root.audioController.audioUsesSoundEffect
                                        ? i18n.tr("WAV audio")
                                        : root.fileTypeLabel())
                                color: root.themeManager
                                    ? root.themeManager.values["text.secondary"] : "#A9BAC6"
                                font.family: root.themeFontFamily
                                font.pixelSize: units.gu(1.2 * root.themeTextScale)
                            }
                        }
                    }

                    MouseArea {
                        // Keep the attachment tap target behind its contents so
                        // the waveform's own MouseArea can receive seek gestures.
                        z: -1
                        anchors.fill: parent
                        onClicked: {
                            if (root.isAudio) {
                                root.audioPlaybackRequested(root.audioEventId,
                                    root.mediaSourceJson, root.fileMimeType)
                            } else if (root.fileMimeType.toLowerCase() === "application/pdf" ||
                                    String(root.fileName).toLowerCase().endsWith(".pdf"))
                                root.fileClicked(root.fileName, root.fileMimeType,
                                                 root.mediaSourceJson)
                        }
                    }
                }

                Item {
                    width: parent.width
                    height: (root.isImage || root.isVideo || root.isFile) &&
                            bodyTextContainer.visible ? units.gu(1.25) : 0
                }

                Item {
                    id: bodyTextContainer

                    width: parent.width
                    height: bodyText.height
                    visible: !root.isSticker &&
                             !(root.isMediaOnlyMessage &&
                               (root.body === "" || root.body === root.fileName)) &&
                             !(root.isFile &&
                               (root.body === "" || root.body === root.fileName))
                    Text {
                        font.family: root.themeFontFamily
                        id: encryptionLock

                        visible: root.isEncrypted
                        width: visible ? implicitWidth : 0
                        height: bodyText.height

                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter

                        text: "🔒"
                        color: (root.themeManager ? root.themeManager.values["chat.encryption_accent"] : "#A9D6ED")
                        font.pixelSize: units.gu(1.8 * root.themeTextScale)
                        verticalAlignment: Text.AlignVCenter
                    }

                    TextEdit {
                        id: bodyText

                        x: encryptionLock.width +
                           (root.isEncrypted ? units.gu(0.7) : 0)

                        width: parent.width - x
                        height: Math.max(font.pixelSize * 1.5, contentHeight)

                        // Keep Matrix rich-text markup stable while searching.
                        // Rebuilding formatted messages from their plain body
                        // changes wrapping and delegate heights across the list,
                        // which makes a virtualised ListView visibly jump.
                        // Plain-text messages can still be highlighted without
                        // discarding their original formatting. Both plain and Matrix
                        // rich-text bodies are wrapped with the active theme font
                        // because QTextDocument may ignore TextEdit.font.family.
                        text: root.isEncrypted
                              ? qsTranslate("MessageBubble", "Encrypted message — unable to decrypt")
                              : (root.formattedBody
                                 ? root.themedFormattedBody()
                                 : root.highlightedPlainBody())

                        color: root.isEncrypted
                               ? (root.themeManager ? root.themeManager.values["chat.encrypted_indicator"] : (root.themeManager ? root.themeManager.values["chat.encryption_accent"] : "#A9D6ED"))
                               : root.themeManager ? root.themeManager.values[root.isOwn ? "chat.message_sent_text" : "chat.message_received_text"] : "white"
                        selectionColor: root.themeManager ? root.themeManager.values["components.selection"] : "#477fa0"

                        font.family: root.themeFontFamily
                        font.italic: root.isEncrypted
                        font.pixelSize: root.emojiMessageFontSize()
                        wrapMode: TextEdit.Wrap
                        // Keep one rendering mode across search open/close.
                        // Plain messages are escaped by highlightedPlainBody(),
                        // while formattedBody retains its Matrix-provided markup.
                        textFormat: TextEdit.RichText
                        readOnly: true
                        selectByMouse: true
                        persistentSelection: true

                        onSelectionStartChanged: root.scheduleSelectionToolbar()
                        onSelectionEndChanged: root.scheduleSelectionToolbar()
                        onSelectedTextChanged: root.scheduleSelectionToolbar()
                    }

                    MultiPointTouchArea {
                        id: textTouchSelection

                        anchors.fill: bodyText
                        minimumTouchPoints: 1
                        maximumTouchPoints: 1
                        mouseEnabled: false

                        onPressed: {
                            console.log("ASTRO SELECT: touch pressed",
                                        touchPoints.length)

                            if (touchPoints.length === 0)
                                return

                            root.messageTouched(root.selectionId)
                            root.tapSelectionWasAllowed = root.tapSelectionAllowed
                            root.touchMoved = false
                            root.touchPressX = touchPoints[0].x
                            root.touchPressY = touchPoints[0].y
                            root.swipeStartOffset = root.swipeOffset
                            root.swipeClosingGesture = false
                            root.touchSwipeHandled = false
                            longPressTimer.restart()
                        }

                        onUpdated: {
                            if (touchPoints.length === 0)
                                return

                            var point = touchPoints[0]

                            if (!root.touchSelectionMode) {
                                var dx = point.x - root.touchPressX
                                var dy = point.y - root.touchPressY
                                if (Math.sqrt(dx * dx + dy * dy) > units.gu(2.0))
                                    root.touchMoved = true
                                var limit = root.actionTrayRevealDistance
                            var closingDistance = units.gu(1.0)

                            // Ignore vertical movement. Only a clearly
                            // horizontal gesture may move the bubble.
                            // Claim horizontal reply gestures earlier. The
                            // room viewport's vertical Flickable can otherwise
                            // steal a shallow sideways movement before the
                            // message has a chance to reveal its action tray.
                            var horizontalSwipe =
                                Math.abs(dx) > units.gu(0.25) &&
                                Math.abs(dx) > Math.abs(dy) * 0.85
                            var verticalScroll =
                                Math.abs(dy) > units.gu(0.35) &&
                                Math.abs(dy) > Math.abs(dx) * 1.15

                            if (horizontalSwipe) {
                                // Claim only deliberate horizontal swipes. The
                                // parent room ListView must retain vertical
                                // gestures so scrolling works over message text.
                                gesture.grab()
                                root.touchSwipeHandled = true
                            } else if (verticalScroll) {
                                gesture.ungrab()
                            }

                            if (root.touchSwipeHandled) {
                                var movingOpposite =
                                    root.actionTrayVisible &&
                                    root.swipeStartOffset * dx < 0 &&
                                    Math.abs(dx) > closingDistance

                                if (root.swipeClosingGesture ||
                                        movingOpposite) {
                                    root.swipeClosingGesture = true
                                    root.swipeOffset = 0
                                    root.swipeProgress = 0
                                } else {
                                    var candidate =
                                        root.swipeStartOffset + dx

                                    root.swipeOffset = Math.max(
                                        -limit,
                                        Math.min(limit, candidate)
                                    )

                                    root.swipeProgress = Math.min(
                                        1.0,
                                        Math.abs(root.swipeOffset) / limit
                                    )
                                }
                            }
                            } else {
                                root.updateTouchTextSelection(
                                    point.x,
                                    point.y
                                )
                            }
                        }

                        onGestureStarted: {
                            if (root.touchSelectionMode)
                                gesture.grab()
                        }

                        onReleased: {
                            longPressTimer.stop()

                            if (root.touchSwipeHandled) {
                                var shouldOpen = !root.swipeClosingGesture &&
                                    root.touchSwipeHandled
                                if (shouldOpen) {
                                    root.swipeOffset = root.swipeOffset < 0
                                        ? -root.actionTrayRevealDistance : root.actionTrayRevealDistance
                                    root.swipeProgress = 1.0
                                } else {
                                    root.swipeOffset = 0
                                    root.swipeProgress = 0
                                }
                                root.messageActionTrayToggled(
                                    root.selectionId,
                                    shouldOpen
                                )
                            } else {
                                // A non-swipe release must never leave
                                // the bubble at an intermediate position.
                                if (root.actionTrayVisible) {
                                    root.swipeOffset =
                                        root.swipeStartOffset < 0
                                        ? -root.actionTrayRevealDistance : root.actionTrayRevealDistance
                                    root.swipeProgress = 1.0
                                } else {
                                    root.swipeOffset = 0
                                    root.swipeProgress = 0
                                }
                            }
                            if (!root.isImage && !root.isVideo &&
                                    !root.touchSwipeHandled &&
                                    !root.touchSelectionMode &&
                                    !root.touchMoved) {
                                root.messageTapRequested(
                                    root.selectionId,
                                    root.tapSelectionWasAllowed
                                )
                            }
                            root.touchSwipeHandled = false
                            root.swipeClosingGesture = false
                            root.touchSwipeHandled = false

                            if (root.touchSelectionMode)
                                root.scheduleSelectionToolbar()

                            root.touchSelectionMode = false
                            root.touchSelectionAnchor = -1
                        }

                        onCanceled: {
                            console.log("ASTRO SELECT: touch canceled")
                            longPressTimer.stop()
                            if (root.actionTrayVisible) {
                                root.swipeOffset =
                                    root.swipeStartOffset < 0
                                    ? -root.actionTrayRevealDistance : root.actionTrayRevealDistance
                                root.swipeProgress = 1.0
                            } else {
                                root.swipeOffset = 0
                                root.swipeProgress = 0
                            }

                            root.touchSwipeHandled = false
                            root.swipeClosingGesture = false
                            root.touchSelectionMode = false
                            root.touchSelectionAnchor = -1
                        }

                        Timer {
                            id: longPressTimer
                            interval: 900
                            repeat: false

                            onTriggered: {
                                console.log("ASTRO SELECT: long press timer fired",
                                            textTouchSelection.touchPoints.length)

                                root.beginTouchTextSelection(
                                    root.touchPressX,
                                    root.touchPressY
                                )
                            }
                        }
                    }
                }



                Column {
                    // Keep media timestamps aligned with the media's right edge
                    // (including GIFs delivered as video messages), rather than
                    // stretching them to the full message bubble width.
                    width: (root.isImage || root.isVideo)
                        ? Math.min(parent.width, units.gu(42))
                        : parent.width
                    height: units.gu(2.8) + (seenByText.visible ? units.gu(2) : 0)
                    spacing: units.gu(0.1)
                    transform: Translate { x: root.swipeOffset }

                    Text {
                        width: parent.width
                        height: units.gu(2.8)
                        // Images and GIFs render their timestamp directly below
                        // the media surface; don't repeat it in the message footer.
                        visible: !root.isImage
                        text: root.timestamp
                        color: root.themeManager ? root.themeManager.values["text.secondary"] : "#A9BAC6"
                        font.family: root.themeFontFamily
                        font.pixelSize: units.gu((root.themeManager ? root.themeManager.values["text.timestamp_size"] : 1.3) * root.themeTextScale)
                        verticalAlignment: Text.AlignVCenter
                        horizontalAlignment: Text.AlignRight
                    }

                    Text {
                        id: seenByText
                        visible: root.isOwn && root.readReceiptCount > 0
                        width: parent.width
                        height: visible ? units.gu(2) : 0
                        text: "👁 " + root.readReceiptCount
                        color: root.themeManager ? root.themeManager.values["components.accent"] : "#83D9A5"
                        font.family: root.themeFontFamily
                        font.pixelSize: units.gu((root.themeManager ? root.themeManager.values["text.timestamp_size"] : 1.3) * root.themeTextScale * 0.9)
                        verticalAlignment: Text.AlignVCenter
                        horizontalAlignment: Text.AlignRight

                        MouseArea {
                            anchors.fill: parent
                            enabled: parent.visible
                            onClicked: root.toggleReceiptPopover()
                        }
                    }
                }
            }

            Item {
                id: messageActionTray

                transform: Translate { x: -root.swipeOffset }
                x: root.swipeOffset > 0
                   ? units.gu(0.7)
                   : parent.width - width - units.gu(0.7)
                // Keep the complete tray inside the message row. When the
                // row is shorter than the tray (the common case), align the
                // tray bottom with the row bottom so the menu opens upward
                // instead of being clipped by the timeline at the viewport edge.
                y: parent.height >= height + units.gu(1)
                   ? (parent.height - height) / 2
                   : parent.height - height - units.gu(0.5)

                width: units.gu(25)
                height: quickReactionBar.height + units.gu(0.7) +
                        actionMenuSurface.height
                visible: root.actionTrayVisible
                z: 20

                Rectangle {
                    id: quickReactionBar
                    anchors.top: parent.top
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: units.gu(24)
                    height: units.gu(5)
                    radius: height / 2
                    color: root.themeManager
                           ? root.themeManager.values["chat.control_background"]
                           : "#202124"
                    border.width: units.gu(0.08)
                    border.color: root.themeManager
                                  ? root.themeManager.values["chat.control_border"]
                                  : "#46515B"

                    Row {
                        anchors.fill: parent
                        anchors.margins: units.gu(0.35)
                        spacing: 0

                        Repeater {
                            model: ["❤️", "👍", "👎", "😂", "😮"]

                            delegate: Item {
                                width: (parent.width - units.gu(0.2)) / 5
                                height: parent.height

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: units.gu(0.15)
                                    radius: width / 2
                                    color: quickReactionMouse.pressed
                                           ? (root.themeManager
                                              ? root.themeManager.values["chat.control_hover"]
                                              : "#46515B")
                                           : "transparent"
                                }

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData
                                    font.family: root.themeManager
                                                  ? root.themeManager.values["emoji.font_family"]
                                                  : "Noto Color Emoji [GOOG]"
                                    font.pixelSize: units.gu(2.35)
                                }

                                MouseArea {
                                    id: quickReactionMouse
                                    anchors.fill: parent
                                    onClicked: {
                                        root.reactionRequested(
                                            root.selectionId,
                                            modelData
                                        )
                                    }
                                }
                            }
                        }
                    }
                }

                DropShadow {
                    anchors.fill: actionMenuSurface
                    source: actionMenuSurface
                    horizontalOffset: 0
                    verticalOffset: units.gu(0.6)
                    radius: units.gu(2)
                    samples: 17
                    color: "#55000000"
                    z: -1
                }

                Rectangle {
                    id: actionMenuSurface
                    anchors.top: quickReactionBar.bottom
                    anchors.topMargin: units.gu(0.7)
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: units.gu(24)
                    height: actionMenuColumn.implicitHeight + units.gu(1.2)
                    radius: units.gu(1.6)
                    color: root.themeManager
                           ? root.themeManager.values["chat.control_background"]
                           : "#202124"
                    border.width: units.gu(0.08)
                    border.color: root.themeManager
                                  ? root.themeManager.values["chat.control_border"]
                                  : "#46515B"

                    Column {
                        id: actionMenuColumn
                        anchors.fill: parent
                        anchors.margins: units.gu(0.6)
                        spacing: units.gu(0.2)

                        Repeater {
                            model: root.isOwn
                                   ? (root.msgtype === "m.text"
                                      ? [
                                          { glyph: "↩", label: qsTranslate("MessageBubble", "Reply"), action: "reply" },
                                          { glyph: "☺", label: qsTranslate("MessageBubble", "More Reactions"), action: "react" },
                                          { glyph: "▤", label: qsTranslate("MessageBubble", "Copy Message"), action: "copy" },
                                          { glyph: "✎", label: qsTranslate("MessageBubble", "Edit Message"), action: "edit" },
                                          { separator: true },
                                          { glyph: "▤", label: qsTranslate("MessageBubble", "Delete Message"), action: "delete" }
                                        ]
                                      : [
                                          { glyph: "↩", label: qsTranslate("MessageBubble", "Reply"), action: "reply" },
                                          { glyph: "☺", label: qsTranslate("MessageBubble", "More Reactions"), action: "react" },
                                          { glyph: "▤", label: qsTranslate("MessageBubble", "Copy Message"), action: "copy" },
                                          { separator: true },
                                          { glyph: "▤", label: qsTranslate("MessageBubble", "Delete Message"), action: "delete" }
                                        ])
                                   : [
                                       { glyph: "↩", label: qsTranslate("MessageBubble", "Reply"), action: "reply" },
                                       { glyph: "☺", label: qsTranslate("MessageBubble", "More Reactions"), action: "react" },
                                       { glyph: "▤", label: qsTranslate("MessageBubble", "Copy Message"), action: "copy" }
                                     ]

                            delegate: Item {
                                width: actionMenuColumn.width
                                height: modelData.separator ? units.gu(0.9) : units.gu(4.4)

                                Rectangle {
                                    visible: modelData.separator === true
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - units.gu(1.2)
                                    height: units.gu(0.08)
                                    x: units.gu(0.6)
                                    color: root.themeManager
                                           ? root.themeManager.values["chat.control_border"]
                                           : "#46515B"
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    visible: !modelData.separator
                                    radius: units.gu(0.8)
                                    color: actionMenuMouse.pressed
                                           ? (root.themeManager
                                              ? root.themeManager.values["chat.control_hover"]
                                              : "#46515B")
                                           : "transparent"
                                }

                                Row {
                                    anchors.fill: parent
                                    anchors.leftMargin: units.gu(0.8)
                                    anchors.rightMargin: units.gu(0.5)
                                    visible: !modelData.separator
                                    spacing: units.gu(1.1)

                                    Text {
                                        width: units.gu(2.4)
                                        height: parent.height
                                        text: modelData.glyph || ""
                                        color: modelData.action === "delete"
                                               ? "#E36B78"
                                               : (root.themeManager
                                                  ? root.themeManager.values["text.secondary"]
                                                  : "#C3C8CE")
                                        font.family: root.themeFontFamily
                                        font.pixelSize: units.gu(2.1 * root.themeTextScale)
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }

                                    Text {
                                        width: parent.width - units.gu(3.5)
                                        height: parent.height
                                        text: modelData.label || ""
                                        color: modelData.action === "delete"
                                               ? "#E36B78"
                                               : (root.themeManager
                                                  ? root.themeManager.values["text.primary"]
                                                  : "#FFFFFF")
                                        font.family: root.themeFontFamily
                                        font.pixelSize: units.gu(1.65 * root.themeTextScale)
                                        verticalAlignment: Text.AlignVCenter
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: actionMenuMouse
                                    anchors.fill: parent
                                    enabled: !modelData.separator
                                    onClicked: {
                                        if (modelData.action === "copy") {
                                            bodyText.selectAll()
                                            bodyText.copy()
                                            root.clearTextSelection()
                                        } else if (modelData.action === "react") {
                                            var anchor = messageActionTray.mapToItem(
                                                root, 0, 0
                                            )
                                            root.reactionPickerRequested(
                                                root.selectionId,
                                                anchor.x,
                                                anchor.y + messageActionTray.height
                                            )
                                        } else {
                                            root.messageActionRequested(
                                                root.selectionId,
                                                modelData.action
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // =====================================
            Flow {
                id: reactionFlow
                x: units.gu(1)
            y: parent.height - units.gu(1.5)
            width: parent.width - units.gu(2)
            height: implicitHeight
            z: 2
                spacing: units.gu(0.5)
                visible: reactionRepeater.count > 0

                Repeater {
                    id: reactionRepeater
                    model: root.parsedReactions()

                    delegate: Rectangle {
                        property var reaction: modelData

                        width: reactionLabel.implicitWidth + units.gu(1.6)
                        height: units.gu(4)
                        radius: units.gu(2)
                        color: root.themeManager ? root.themeManager.values[reaction.is_own ? "chat.reaction_selected" : "chat.reaction_background"] : (reaction.is_own ? "#315f78" : (root.themeManager ? root.themeManager.values["chat.control_background"] : "#354957"))
                        border.width: reaction.is_own ? 1 : 0
                        border.color: (root.themeManager ? root.themeManager.values["chat.encrypted_indicator"] : "#80B9E8")

                        Text {

                            font.family: root.themeManager
                                          ? root.themeManager.values["emoji.font_family"]
                                          : "Noto Color Emoji [GOOG]"
                            id: reactionLabel
                            anchors.centerIn: parent
                            text: (reaction.key || "") + " " +
                                  String(reaction.count || 0)
                            color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                            font.pixelSize: units.gu(1.6 * root.themeTextScale)
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                if (reaction.key && root.selectionId) {
                                    root.reactionRequested(
                                        root.selectionId,
                                        reaction.key
                                    )
                                }
                            }
                        }
                    }
                }
            }

            Timer {
                id: selectionToolbarTimer
                interval: 350
                repeat: false

                onTriggered: {
                    if (bodyText.selectedText.length > 0) {
                        root.selectionToolbarVisible = true
                        root.selectionRequested(root.selectionId)
                    } else {
                        root.selectionToolbarVisible = false
                        root.selectionCleared(root.selectionId)
                    }
                }
            }

            Rectangle {
                id: selectionToolbar

                anchors.right: parent.right
                y: units.gu(0.5)

                width: units.gu(25)
                height: units.gu(6)
                radius: units.gu(1.5)
                color: (root.themeManager ? root.themeManager.values["chat.control_background"] : "#354B5B")
                border.color: (root.themeManager ? root.themeManager.values["chat.control_border"] : "#587184")
                visible: root.selectionToolbarVisible
                z: 20

                Row {
                    anchors.fill: parent
                    anchors.margins: units.gu(0.5)
                    spacing: units.gu(0.5)

                    Repeater {
                        model: [
                            { label: qsTranslate("MessageBubble", "Paste"), action: "paste" },
                            { label: qsTranslate("MessageBubble", "Copy"), action: "copy" },
                            { label: qsTranslate("MessageBubble", "Select All"), action: "selectAll" }
                        ]

                        delegate: Rectangle {
                            width: (parent.width - units.gu(1)) / 3
                            height: parent.height
                            radius: units.gu(1)
                            color: selectionActionMouse.pressed
                                   ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82") : "transparent"

                            Text {

                                font.family: root.themeFontFamily
                                anchors.centerIn: parent
                                text: modelData.label
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.pixelSize: units.gu(1.5 * root.themeTextScale)
                            }

                            MouseArea {
                                id: selectionActionMouse
                                anchors.fill: parent

                                onClicked: {
                                    if (modelData.action === "paste") {
                                        if (bodyText.selectedText.length > 0) {
                                            bodyText.copy()
                                        } else {
                                            bodyText.selectAll()
                                            bodyText.copy()
                                        }

                                        root.pasteRequested()
                                        root.clearTextSelection()
                                    } else if (modelData.action === "copy") {
                                        bodyText.copy()
                                        root.clearTextSelection()
                                    } else if (modelData.action === "selectAll") {
                                        bodyText.selectAll()
                                        root.selectionToolbarVisible = true
                                        root.selectionRequested(root.selectionId)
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
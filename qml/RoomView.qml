import QtQuick 2.15
import QtQuick.Controls 2.3 as QQC2
import QtGraphicalEffects 1.0
import QtMultimedia 5.8
import Lomiri.Components 1.3
import "Components"
import "Components/Rooms"
import "BuildInfo.js" as BuildInfo

Item {
    id: root

    TimelineScrollController {
        id: timelineScroll
    }
    signal userProfileRequested(string userId, string displayName, string avatarUrl)
    signal externalLinkRequested(string url)
    readonly property bool applicationActive:
        Qt.application.state === Qt.ApplicationActive
    property bool attachmentBatchActive: false
    property bool attachmentPickerOpen: false
    property bool composerEmojiPickerVisible: false
    property bool composerGifPickerVisible: false
    property bool conversationActive: true
    property bool deleteConfirmationVisible: false
    property bool deleteRequestInFlight: false
    readonly property bool desktopBuild:
        BuildInfo.isDesktop
    property bool fullscreenControlsVisible: true
    readonly property bool fullscreenVideoActive:
        fullscreenVideoOutput !== null
    readonly property bool gifSupportEnabled:
        !root.mediaPreferences || root.mediaPreferences.gifSupportEnabled !== false
    property bool hasMoreHistory: true
    readonly property bool imageViewerOpen: roomMedia.imageViewerOpen
    readonly property bool modalMediaViewerOpen:
        roomMedia.imageViewerOpen || roomMedia.pdfViewerOpen ||
        root.fullscreenVideoActive
    property bool isEncrypted: false
    property bool isLoadingInitial: roomId !== ""
    property bool isLoadingOlder: false
    property bool leaveConfirmationVisible: false
    property bool leavingRoom: false
    property bool olderPaginationConsumedThisGesture: false
    property bool reactionPickerVisible: false
    property bool readReceiptSent: false
    property bool roomMenuVisible: false
    property bool roomSearchOlderRequestPending: false
    property bool roomSearchScanning: false
    property bool roomSearchSessionActive: false
    property bool roomSearchVisible: false
    property bool sendReadReceiptsEnabled: true
    property bool wideLayout: false
    property bool pendingGifAllowNsfw: false

    property int pendingOlderAnchorScrollSerial: -1
    property int attachmentCompletedCount: 0
    property int attachmentPendingCount: 0
    property int attachmentRequestSerial: 0
    property int attachmentSuccessfulCount: 0
    property int receiptPresentationRevision: 0
    property int roomSearchCurrentIndex: -1
    property int roomSearchPendingRowIndex: 0
    property int roomSearchResultCount: 0
    property int targetPaginationStartCount: -1
    property int targetRequestSerial: 0

    property real pendingOlderAnchorOffset: 0
    property real reactionPickerX: 0
    property real reactionPickerY: 0
    readonly property real themeTextScale: themeManager ? themeManager.values["text.body_size"] / 1.8 : 1.0

    property string pendingOlderAnchorEventId: ""
    property string activeVideoKey: ""
    property string attachmentBatchRoomId: ""
    property string attachmentCaption: ""
    property string attachmentLastError: ""
    property string avatarFallbackColour: root.themeManager ? root.themeManager.values["chat.room_group"] : "#A16B9B"
    readonly property string avatarRadiusMode: themeManager ? themeManager.values["avatars.radius"] : "circle"
    property string avatarUrl: ""
    property string composerContextEventId: ""
    property string openMessageActionsId: ""
    property string pendingDeleteBody: ""
    property string pendingDeleteEventId: ""
    property string pendingDeleteRoomId: ""
    property string pendingGifAttribution: ""
    property string pendingGifDownloadKey: ""
    property string pendingGifClassificationKey: ""
    property string pendingGifLocalUrl: ""
    property string pendingGifMediaKind: "gif"
    property string pendingGifRoomId: ""
    property string pendingGifTitle: ""
    property string pendingSharedVideoKey: ""
    property string pendingSharedVideoUrl: ""
    property string pendingTargetEventId: ""
    property string reactionPickerEventId: ""
    property string roomId: ""
    property string roomLeaveError: ""
    property string roomName: "Welcome to Astro"
    property string roomSearchNavigatedEventId: ""
    property string roomSearchPendingNeedle: ""
    property string roomSearchQuery: ""
    property string roomSearchStatus: ""
    property string selectedMessageEventId: ""
    property string targetEventId: ""
    readonly property string themeFontFamily: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"
    readonly property string themeHeadingFontFamily: themeManager ? (themeManager.values["text.heading_font_family"] || themeManager.values["text.font_family"]) : "Ubuntu"
    property string timelineLoadError: ""
    property string timelineRoomId: ""
    property string typingRoomId: ""
    property string voiceRecordingRoomId: ""

    property var activeAttachmentTransfer: null
    property var backend
    property var chatPreferences
    property var generalPreferences
    property var mediaPreferences
    property var activeMessageBubble: null
    property var activeVideoOutputHost: null
    property var activeVideoOwner: null
    property var attachmentRequests: ({})
    property var fullscreenVideoDownloadItem: null
    property var fullscreenVideoOriginalParent: null
    property var fullscreenVideoOutput: null
    property var fullscreenVideoPlayer: null
    property var pendingOlderTimelineRequestId: null
    property var pendingSharedVideoHost: null
    property var pendingSharedVideoOwner: null
    property var roomMembers: []
    property var roomSearchHistoryCache: []
    property var roomSearchHistoryPages: []
    property var roomSearchMatchIds: []
    property var roomSearchPendingMatches: []
    property var roomSearchPendingRows: []
    property var roomSearchResultDiscoveryIndices: ({})
    property var roomSearchResultRows: ({})
    property var roomSearchScannedEventIds: ({})
    property var roomSearchTransientEventIds: []
    property var roomSharedVideoOutput: roomSharedVideoOutputItem
    property var roomSharedVideoPlayer: null
    property var rtcAudioState: ({})
    property var rtcCallState: ({})
    property var rtcMemberships: []
    property var rtcTimelineEvents: []
    property var senderAvatarCache: ({})
    property var senderAvatarRequests: ({})
    property var themeManager
    property var typingUserIds: []


    onRtcMembershipsChanged: root.requestRtcParticipantAvatars()
    onBackendChanged: root.refreshReadReceiptPreference()
    onApplicationActiveChanged: {
        if (!root.applicationActive) {
            console.info("[AstroBackground] Suspending room video playback")
            root.stopSharedVideo()
            if (root.voiceRecordingRoomId !== "")
                root.discardVoiceRecording()
        }
    }

    Component.onCompleted: {
        timelineScroll.bottomScrollTimer = bottomScrollSettleTimer
        root.refreshReadReceiptPreference()
        root.updateRoomTypingSubscription()
        root.requestRtcParticipantAvatars()
        if (!root.replaceSharedVideoPlayer())
            console.error("[AstroVideo] Initial MediaPlayer creation failed")
    }

    function updateRoomTypingSubscription() {
        if (!root.backend)
            return

        var targetRoomId = root.visible && root.roomId !== "" &&
                (!root.chatPreferences || root.chatPreferences.typingIndicatorsEnabled)
                ? root.roomId : ""
        if (targetRoomId === root.typingRoomId)
            return

        // The worker stops the previous room's notice and drops its
        // subscription before it starts watching the new room.
        root.backend.watchRoomTyping(targetRoomId)
        root.typingRoomId = targetRoomId
        root.typingUserIds = []
    }

    function typingDisplayName(userId) {
        var id = String(userId || "")
        for (var i = 0; i < messageModel.count; ++i) {
            var message = messageModel.get(i)
            if (message.sender === id &&
                message.senderDisplayName &&
                message.senderDisplayName.length > 0) {
                return message.senderDisplayName
            }
        }

        if (id.charAt(0) === "@")
            id = id.substring(1)
        var colon = id.indexOf(":")
        if (colon >= 0)
            id = id.substring(0, colon)
        if (id.length > 0)
            return id.charAt(0).toUpperCase() + id.substring(1)
        return qsTranslate("RoomView", "Someone")
    }

    function typingIndicatorText() {
        var count = root.typingUserIds ? root.typingUserIds.length : 0
        if (count === 0)
            return ""
        if (count === 1)
            return qsTranslate("RoomView", "%1 is typing…").arg(root.typingDisplayName(root.typingUserIds[0]))
        if (count === 2)
            return qsTranslate("RoomView", "%1 and %2 are typing…").arg(root.typingDisplayName(root.typingUserIds[0])).arg(root.typingDisplayName(root.typingUserIds[1]))
        return qsTranslate("RoomView", "Several people are typing…")
    }

    // The participant/presence panel is transient UI. Never carry an
    // expanded panel into another room or leave it open after navigating
    // away from this conversation.
    function collapseRtcParticipants() {
        if (rtcParticipants)
            rtcParticipants.expanded = false
    }



    function openGifPicker() {
        if (!root.gifSupportEnabled || !root.backend || root.roomId === "" || messageComposer.sending ||
            messageComposer.attachmentBusy || root.attachmentBatchActive)
            return
        root.composerEmojiPickerVisible = false

        // GIF picker playback is resource-intensive. Suspend every RoomView
        // video (including fullscreen playback) before the picker creates its
        // own preview player. Playback intentionally stays paused after close.
        root.stopSharedVideo()

        root.composerGifPickerVisible = true
        messageComposer.dismissKeyboard()
    }

    function selectOpenGif(url, title, attribution, mediaKind, allowNsfw) {
        root.composerGifPickerVisible = false
        if (!root.backend || root.roomId === "" || root.attachmentBatchActive)
            return
        root.attachmentRequestSerial++
        root.pendingGifDownloadKey = "astro-gif-" + Date.now().toString() + "-" + root.attachmentRequestSerial.toString()
        root.pendingGifRoomId = root.roomId
        root.pendingGifTitle = title || "animated.gif"
        root.pendingGifMediaKind = mediaKind || "gif"
        root.pendingGifAttribution = attribution || ""
        root.pendingGifAllowNsfw = allowNsfw === true
        messageComposer.attachmentBusy = true
        messageComposer.statusText = mediaKind === "video" ? "Downloading animated video…" : "Downloading GIF…"
        root.backend.downloadGif(root.pendingGifDownloadKey, url, root.pendingGifTitle)
    }

    function uploadPendingGif(fileUrl) {
        var caption = messageComposer.currentMessage().trim()
        if (root.pendingGifAttribution !== "")
            caption += (caption !== "" ? "\n\n" : "") + root.pendingGifAttribution
        root.attachmentCaption = caption
        messageComposer.statusText = qsTranslate("RoomView", "Uploading animated media…")
        root.startAttachmentUploads([{ url: fileUrl, text: root.pendingGifTitle }])
    }

    // Active reply/edit target.
    // Pending message deletion.
    // ---------------------------------------------------------
    // Matrix attachment upload state
    // ---------------------------------------------------------

    function openAttachmentPicker(caption) {
        if (!root.backend ||
            root.roomId === "" ||
            root.attachmentBatchActive ||
            messageComposer.sending ||
            messageComposer.attachmentBusy) {
            return
        }

        root.attachmentCaption = caption
        root.attachmentPickerOpen = true
        messageComposer.dismissKeyboard()
        if (BuildInfo.isDesktop) {
            if (root.backend)
                root.backend.openDesktopFileDialog(
                    "room-attachments",
                    qsTranslate("RoomView", "Choose files to attach"),
                    true
                )
        }
    }

    function finishAttachmentTransfer() {
        var transfer = root.activeAttachmentTransfer
        root.activeAttachmentTransfer = null
        root.attachmentPickerOpen = false

        if (transfer && typeof transfer.finalize === "function")
            transfer.finalize()
    }

    function discardVoiceRecording() {
        if (root.backend)
            root.backend.cancelVoiceRecording()
        messageComposer.voiceRecording = false
        messageComposer.voiceRecordingFileUrl = ""
        messageComposer.voiceRecordingDurationMs = 0
        messageComposer.voiceRecordingElapsedMs = 0
        messageComposer.statusText = ""
        root.voiceRecordingRoomId = ""
    }

    function sendVoiceRecording(fileUrl, durationMs) {
        if (!root.backend || root.roomId === "" ||
            root.attachmentBatchActive || messageComposer.sending ||
            messageComposer.attachmentBusy || !fileUrl ||
            durationMs <= 0) {
            return
        }

        root.attachmentRequestSerial++
        var requestKey = "astro-voice-" + Date.now().toString() + "-" +
                         root.attachmentRequestSerial.toString()
        var requests = Object.assign({}, root.attachmentRequests)
        requests[requestKey] = {
            roomId: root.roomId,
            fileName: "Voice message",
            isVoice: true
        }
        root.attachmentRequests = requests
        messageComposer.stopVoicePreview()
        root.attachmentBatchRoomId = root.roomId
        root.attachmentBatchActive = true
        root.attachmentPendingCount = 1
        root.attachmentCompletedCount = 0
        root.attachmentSuccessfulCount = 0
        root.attachmentLastError = ""
        messageComposer.attachmentBusy = true
        messageComposer.statusText = qsTranslate("RoomView", "Sending voice message…")
        root.backend.sendRoomVoiceMessage(
            requestKey, root.roomId, fileUrl, durationMs
        )
    }

    function startAttachmentUploads(items) {
        if (!root.backend || root.roomId === "") {
            root.finishAttachmentTransfer()
            return
        }

        var queued = []
        var requests = {}

        for (var i = 0; items && i < items.length; i++) {
            var item = items[i]

            if (!item || !item.url)
                continue

            var fileUrl = String(item.url)

            if (fileUrl === "")
                continue

            var fileName = item.text
                ? String(item.text)
                : "Attachment " + (i + 1)

            root.attachmentRequestSerial++

            var requestKey =
                "astro-upload-" +
                Date.now().toString() + "-" +
                root.attachmentRequestSerial.toString()

            queued.push({
                requestKey: requestKey,
                fileUrl: fileUrl,
                fileName: fileName
            })

            requests[requestKey] = {
                roomId: root.roomId,
                fileName: fileName
            }
        }

        if (queued.length === 0) {
            messageComposer.statusText = qsTranslate("RoomView", "No usable files were selected")
            root.finishAttachmentTransfer()
            return
        }

        root.attachmentRequests = requests
        root.attachmentBatchRoomId = root.roomId
        root.attachmentBatchActive = true
        root.attachmentPendingCount = queued.length
        root.attachmentCompletedCount = 0
        root.attachmentSuccessfulCount = 0
        root.attachmentLastError = ""

        messageComposer.attachmentBusy = true
        messageComposer.statusText =
            queued.length === 1
            ? "Uploading attachment…"
            : "Uploading " + queued.length + " attachments…"

        // Register every request before dispatching any work.
        // This also handles immediate Backend validation errors.
        for (var j = 0; j < queued.length; j++) {
            root.backend.sendRoomAttachment(
                queued[j].requestKey,
                root.roomId,
                queued[j].fileUrl,
                j === 0 ? root.attachmentCaption : ""
            )
        }
    }


    // RoomView owns one active player and one persistent video output.
    // A fresh MediaPlayer is created for each new video because the Ubuntu
    // Touch AAL/media-hub backend can stall when its source is replaced.
    Component {
        id: sharedVideoPlayerComponent

        MediaPlayer {
            autoPlay: false
            // Treat message attachments as video playback, not background
            // music. Keep the media player's own gain fully open; the device's
            // system volume still controls the audible output. This matters for
            // MP4 attachments that contain an audio track (ordinary videos),
            // while silent Mastodon GIFV files remain naturally silent.
            audioRole: MediaPlayer.VideoRole
            volume: 1.0

            Component.onCompleted: {
                console.log("[AstroVideoDiag] fresh MediaPlayer created")
            }

            onSourceChanged: {
                console.log("[AstroVideoDiag] source changed", source,
                            "status:", status, "playbackState:", playbackState)
            }

            onStatusChanged: {
                console.log("[AstroVideoDiag] status changed", status,
                            "playbackState:", playbackState,
                            "duration:", duration, "error:", error,
                            "errorString:", errorString)

                // Ubuntu Touch's media-hub backend tears down its video sink
                // at EndOfMedia. Recreate the player/output session so videos
                // loop reliably both inline and in the fullscreen viewer.
                if (status === MediaPlayer.EndOfMedia)
                    root.scheduleSharedVideoLoop()
            }

            onPlaybackStateChanged: {
                console.log("[AstroVideoDiag] playback state changed",
                            playbackState, "status:", status,
                            "position:", position, "duration:", duration)
            }

            onError: {
                console.error("[AstroVideoDiag] MediaPlayer error",
                              error, errorString, "status:", status)
            }
        }
    }

    VideoOutput {
        id: roomSharedVideoOutputItem
        parent: root
        source: null
        fillMode: VideoOutput.PreserveAspectFit
        visible: false
        z: 100
    }

    Component.onDestruction: {
        if (root.roomSharedVideoPlayer) {
            root.roomSharedVideoPlayer.stop()
            root.roomSharedVideoPlayer.destroy()
            root.roomSharedVideoPlayer = null
        }
    }

    // Keep the VideoOutput directly attached to its active message host.
    // This avoids an independently positioned overlay in Flickable content.
    function positionSharedVideoOutput(host, fullscreen) {
        var output = root.roomSharedVideoOutput
        if (!output || !host)
            return

        var target = fullscreen ? fullscreenVideoOverlay : host
        output.parent = target
        if (fullscreen) {
            // Keep the fullscreen player at a generous, bounded size. The
            // VideoOutput preserves the video's own aspect ratio inside this
            // two-thirds-screen viewport.
            output.anchors.fill = null
            output.anchors.centerIn = target
            output.width = Math.min(
                target.width,
                Math.max(target.width * 2 / 3, units.gu(30))
            )
            output.height = Math.min(
                target.height,
                Math.max(target.height * 2 / 3, units.gu(24))
            )
        } else {
            output.anchors.centerIn = undefined
            output.anchors.fill = target
            output.width = target.width
            output.height = target.height
        }
        output.z = fullscreen ? 2 : 1
        output.visible = true
    }

    Timer {
        id: sharedVideoOutputRecreateTimer
        interval: 0
        repeat: false

        onTriggered: {
            var requestKey = root.pendingSharedVideoKey
            var fileUrl = root.pendingSharedVideoUrl
            var outputHost = root.pendingSharedVideoHost
            var owner = root.pendingSharedVideoOwner

            root.pendingSharedVideoKey = ""
            root.pendingSharedVideoUrl = ""
            root.pendingSharedVideoHost = null
            root.pendingSharedVideoOwner = null

            if (!requestKey || !fileUrl || !outputHost || !owner)
                return
            if (root.activeVideoKey !== requestKey ||
                    root.activeVideoOwner !== owner)
                return

            var output = root.roomSharedVideoOutput
            if (!output) {
                console.error("[AstroVideo] Shared VideoOutput is unavailable")
                root.activeVideoKey = ""
                root.activeVideoOwner = null
                root.activeVideoOutputHost = null
                return
            }

            root.positionSharedVideoOutput(outputHost, false)

            // Replace the MediaPlayer object, not merely its source. This
            // forces AAL/media-hub to establish a clean playback session.
            var player = root.replaceSharedVideoPlayer()
            if (!player) {
                console.error("[AstroVideo] Could not create fresh MediaPlayer")
                root.activeVideoKey = ""
                root.activeVideoOwner = null
                root.activeVideoOutputHost = null
                return
            }

            console.log("[AstroVideoDiag] assigning local media",
                        "requestKey:", requestKey, "url:", fileUrl)
            player.source = fileUrl
            player.play()

            console.log("[AstroVideoDiag] play() returned",
                        "source:", player.source,
                        "status:", player.status,
                        "playbackState:", player.playbackState)
        }
    }

    onThemeManagerChanged: {
        console.log("ASTRO_THEME_DIAG: RoomView themeManager:",
            root.themeManager ? root.themeManager.themeId : "NULL",
            "page:", root.themeManager ? root.themeManager.values["background.page"] : "<no manager>",
            "header:", root.themeManager ? root.themeManager.values["header.background"] : "<no manager>")
    }
    function avatarRadius(size) {
        if (root.avatarRadiusMode === "square") return 0
        if (root.avatarRadiusMode === "rounded") return units.gu(1.2)
        return size / 2
    }

    // Event requested by an in-app notification.
    // Sender avatar cache, indexed by Matrix MXC URI.
    // Timeline loading state.
    // Invalidates deferred anchor restores when a newer restore or user scroll takes over.
    // In-room message search. Search walks the decrypted timeline backwards
    // in normal pagination batches, rather than relying on server-side search
    // (which cannot reliably index end-to-end encrypted message bodies).
    // Search history is held outside the virtualised visible timeline.
    // Search-only rows are tracked separately so result navigation never
    // removes/reinserts the previous result while the user is moving through matches.
    // Search-only pages are retained as role maps for later normal pagination.
    // Search work is sliced across event-loop turns to keep scrolling and input responsive.
    function releaseTimelineForNavigation() {
        var inactiveRoomId = root.roomId
        if (inactiveRoomId === "")
            return

        root.clearRoomSearch()
        root.roomSearchVisible = false
        root.selectedMessageEventId = ""
        root.openMessageActionsId = ""
        root.reactionPickerVisible = false
        root.reactionPickerEventId = ""
        root.isLoadingOlder = false
        root.pendingOlderAnchorEventId = ""
        root.pendingOlderAnchorScrollSerial = -1
        root.pendingOlderTimelineRequestId = null
        root.isLoadingInitial = false
        root.pendingTargetEventId = ""
        root.targetPaginationStartCount = -1

        // Keep only the newest 60 visible events while the room is inactive.
        if (messageModel.count > 60)
            messageModel.remove(0, messageModel.count - 60)

        if (root.backend)
            root.backend.releaseRoomTimeline(inactiveRoomId)
    }

    function restoreCachedRoomHistory(limit) {
        var availableRows = []
        for (var pageIndex = roomSearchHistoryPages.length - 1;
             pageIndex >= 0; pageIndex--) {
            var page = roomSearchHistoryPages[pageIndex]
            for (var rowIndex = 0; rowIndex < page.length; rowIndex++)
                availableRows.push(page[rowIndex])
        }
        for (var cachedIndex = 0; cachedIndex < roomSearchHistoryCache.length; cachedIndex++)
            availableRows.push(roomSearchHistoryCache[cachedIndex])
        if (availableRows.length === 0)
            return 0

        var timelineAnchor = root.captureTimelineAnchor()
        var anchorEventId = timelineAnchor ? timelineAnchor.eventId : ""
        var anchorOffset = timelineAnchor ? timelineAnchor.offset : 0
        var scrollSerialAtRestore = timelineAnchor
            ? timelineAnchor.scrollSerial : timelineScroll.userScrollSerial
        var count = limit > 0 ? Math.min(limit, availableRows.length) : availableRows.length
        var batch = availableRows.slice(0, count)
        roomSearchHistoryPages = []
        roomSearchHistoryCache = availableRows.slice(count)

        // Rows restored from the search cache become ordinary history.
        // Remove them from the transient set so closing search cannot remove
        // content that has now been incorporated into the real timeline.
        var restoredTransientIds = ({})
        for (var restoredIndex = 0; restoredIndex < batch.length; restoredIndex++)
            restoredTransientIds[String(batch[restoredIndex].eventId || "")] = true
        var remainingTransientIds = []
        for (var transientIndex = 0;
             transientIndex < roomSearchTransientEventIds.length;
             transientIndex++) {
            var transientId = String(roomSearchTransientEventIds[transientIndex])
            if (restoredTransientIds[transientId] !== true)
                remainingTransientIds.push(transientId)
        }
        roomSearchTransientEventIds = remainingTransientIds
        if (roomSearchNavigatedEventId !== "" &&
                restoredTransientIds[roomSearchNavigatedEventId] === true)
            roomSearchNavigatedEventId = ""

        var insertedCount = 0
        var existingIds = ({})
        for (var existingIndex = 0; existingIndex < messageModel.count; existingIndex++) {
            var existingId = String(messageModel.get(existingIndex).eventId || "")
            if (existingId !== "")
                existingIds[existingId] = true
        }
        for (var i = batch.length - 1; i >= 0; i--) {
            var row = batch[i]
            var eventId = String(row.eventId || "")
            if (eventId === "" || existingIds[eventId] === true)
                continue
            messageModel.insert(0, row)
            existingIds[eventId] = true
            root.requestRoomMessageRichContent(row)
            insertedCount++
        }

        if (insertedCount > 0 && anchorEventId !== "") {
            Qt.callLater(function() {
                if (timelineScroll.userScrollSerial !== scrollSerialAtRestore)
                    return
                root.restoreTimelineAnchor(anchorEventId, anchorOffset, scrollSerialAtRestore)
            })
        }
        return insertedCount
    }

    function clearRoomSearch() {
        // Remove every row introduced solely to display a search result, in one
        // descending pass. Rows restored into ordinary history are removed from
        // this set by restoreCachedRoomHistory().
        var transientIds = ({})
        for (var transientIndex = 0;
             transientIndex < roomSearchTransientEventIds.length;
             transientIndex++)
            transientIds[String(roomSearchTransientEventIds[transientIndex])] = true
        for (var rowIndex = messageModel.count - 1; rowIndex >= 0; rowIndex--) {
            var rowId = String(messageModel.get(rowIndex).eventId || "")
            if (transientIds[rowId] === true)
                messageModel.remove(rowIndex)
        }
        roomSearchTransientEventIds = []
        roomSearchNavigatedEventId = ""
        roomSearchSessionActive = false
        roomSearchQuery = ""
        roomSearchMatchIds = []
        roomSearchResultDiscoveryIndices = ({})
        roomSearchResultCount = 0
        roomSearchResultRows = ({})
        roomSearchCurrentIndex = -1
        roomSearchScannedEventIds = ({})
        roomSearchScanning = false
        roomSearchWorkTimer.stop()
        // Preserve the pending marker if pagination is already in flight so
        // its response can still be cached after search closes.
        var delayedSearchPage = roomSearchNextPageTimer.running
        roomSearchNextPageTimer.stop()
        if (delayedSearchPage)
            roomSearchOlderRequestPending = false
        roomSearchPendingRows = []
        roomSearchPendingMatches = []
        roomSearchPendingRowIndex = 0
        roomSearchStatus = ""
    }

    function restoreTimelineAnchorAttempt(eventId, viewportOffset,
                                          expectedScrollSerial,
                                          restoreSerial, attempt,
                                          fallbackContentY, fallbackContentHeight) {
        if (restoreSerial !== timelineScroll.timelineAnchorRestoreSerial ||
                (expectedScrollSerial !== undefined &&
                 expectedScrollSerial !== timelineScroll.userScrollSerial) ||
                messageList.moving) {
            // An obsolete retry must never clear the pending flag belonging
            // to a newer anchor restoration.
            timelineScroll.finishAnchorRestore(restoreSerial)
            return false
        }

        var index = -1
        for (var i = 0; i < messageModel.count; i++) {
            if (String(messageModel.get(i).eventId || "") === eventId) {
                index = i
                break
            }
        }
        if (index < 0 || attempt >= 8) {
            // If the original visible row is unavailable, leave the ListView
            // where it is. A content-height delta is not a reliable substitute:
            // rows can be inserted, removed, or remeasured above the viewport,
            // so applying it can jump to an unrelated position.
            timelineScroll.finishAnchorRestore(restoreSerial)
            return false
        }

        var delegate = messageList.itemAtIndex(index)
        if (!delegate) {
            // The visible anchor may briefly have no delegate while ListView
            // reconciles the newly inserted model rows. Retry after layout;
            // never reposition the ListView to instantiate it.
            Qt.callLater(function() {
                root.restoreTimelineAnchorAttempt(
                    eventId, viewportOffset, expectedScrollSerial,
                    restoreSerial, attempt + 1,
                    fallbackContentY, fallbackContentHeight
                )
            })
            return true
        }

        var position = delegate.mapToItem(messageList.contentItem, 0, 0)
        var maximumY = Math.max(
            0, messageList.contentHeight - messageList.height
        )
        messageList.contentY = Math.max(
            0, Math.min(maximumY, position.y - viewportOffset)
        )
        timelineScroll.finishAnchorRestore(restoreSerial)
        return true
    }

    function restoreTimelineAnchor(eventId, viewportOffset, expectedScrollSerial,
                                   fallbackContentY, fallbackContentHeight) {
        if (!eventId ||
                (expectedScrollSerial !== undefined &&
                 expectedScrollSerial !== timelineScroll.userScrollSerial))
            return false

        var restoreSerial = timelineScroll.beginAnchorRestore()
        if (restoreSerial < 0)
            return false
        return root.restoreTimelineAnchorAttempt(
            eventId, viewportOffset, expectedScrollSerial,
            restoreSerial, 0, fallbackContentY, fallbackContentHeight
        )
    }

    function roomMessageRowFromEvent(message) {
        var eventId = message.event_id || message.eventId || ""
        var date = new Date(Number(message.timestamp))
        var dateInfo = root.messageDateInfo(date)
        return {
            eventId: eventId,
            sender: message.sender || "",
            senderDisplayName: message.sender_display_name || message.senderDisplayName || "",
            senderAvatarUri: message.sender_avatar || message.senderAvatarUri || "",
            senderAvatarUrl: root.cachedSenderAvatar(message.sender_avatar || message.senderAvatarUri || ""),
            body: message.body || "",
            formattedBody: message.formatted_body || message.formattedBody || "",
            timestamp: root.formatMessageTime(date),
            timestampMs: Number(message.timestamp) || Number(message.timestampMs) || 0,
            dateKey: dateInfo.key,
            dateLabel: dateInfo.label,
            imageUrl: roomMedia.cachedMessageImage(root.roomId, eventId),
            mediaSourceJson: message.media_source ? JSON.stringify(message.media_source) : (message.mediaSourceJson || ""),
            mediaMimetype: message.media_mimetype || message.mediaMimetype || "",
            mediaFileName: message.media_file_name || message.mediaFileName || "",
            mediaFileSize: Number(message.media_file_size || message.mediaFileSize) || 0,
            pollJson: message.poll ? JSON.stringify(message.poll) : (message.pollJson || ""),
            mediaThumbnailSourceJson: message.media_thumbnail_source ? JSON.stringify(message.media_thumbnail_source) : (message.mediaThumbnailSourceJson || (message.media_source ? JSON.stringify(message.media_source) : "")),
            mediaThumbnailWidth: Number(message.media_thumbnail_width || message.mediaThumbnailWidth) || 480,
            mediaThumbnailHeight: Number(message.media_thumbnail_height || message.mediaThumbnailHeight) || 270,
            videoThumbnailUrl: roomMedia.cachedMessageThumbnail(root.roomId, eventId),
            msgtype: message.msgtype || "m.text",
            isOwn: message.is_own === true || message.isOwn === true,
            isEncrypted: message.is_encrypted === true || message.isEncrypted === true,
            reactionsJson: typeof message.reactionsJson === "string" ? message.reactionsJson : JSON.stringify(message.reactions || []),
            readReceiptsJson: typeof message.readReceiptsJson === "string" ? message.readReceiptsJson : root.prepareReceiptReaders(message.read_receipts || [])
        }
    }

    function requestRoomMessageRichContent(row) {
        if (!row)
            return
        root.requestSenderAvatar(row.sender || "", row.senderAvatarUri || "")
        if (row.msgtype === "m.image" || row.msgtype === "m.sticker") {
            try {
                var imageSource = row.mediaSourceJson ? JSON.parse(row.mediaSourceJson) : null
                roomMedia.requestMessageImage(row.eventId, imageSource)
            } catch (imageError) { }
        }
        if (row.msgtype === "m.video" && (row.mediaThumbnailSourceJson || row.mediaSourceJson)) {
            try {
                var thumbnailSource = JSON.parse(row.mediaThumbnailSourceJson || row.mediaSourceJson)
                roomMedia.requestMessageThumbnail(row.eventId, thumbnailSource, row.mediaThumbnailWidth || 480, row.mediaThumbnailHeight || 270)
            } catch (thumbnailError) { }
        }
    }

    function findRoomMessageIndex(eventId) {
        // Search pages are older than the current visible timeline. Keep the
        // lookup ID-based: event timestamps can be skewed and are not a safe
        // ordering key for binary search.
        for (var i = 0; i < messageModel.count; i++) {
            if (String(messageModel.get(i).eventId || "") === eventId)
                return i
        }
        return -1
    }

    function roomSearchResultAt(index) {
        if (index < 0 || index >= roomSearchResultCount)
            return ""
        return roomSearchMatchIds[roomSearchResultCount - 1 - index] || ""
    }

    function roomSearchIndexOfResult(eventId) {
        if (!eventId)
            return -1
        var discoveryIndex = roomSearchResultDiscoveryIndices[eventId]
        if (discoveryIndex === undefined)
            return -1
        return roomSearchResultCount - 1 - Number(discoveryIndex)
    }

    function startRoomSearch(query) {
        if (roomSearchSessionActive)
            clearRoomSearch()
        var cleaned = String(query || "").trim()
        roomSearchQuery = cleaned
        roomSearchMatchIds = []
        roomSearchResultDiscoveryIndices = ({})
        roomSearchResultCount = 0
        roomSearchResultRows = ({})
        roomSearchCurrentIndex = -1
        roomSearchScannedEventIds = ({})
        selectedMessageEventId = ""
        roomSearchScanning = cleaned.length > 0
        roomSearchSessionActive = roomSearchScanning
        roomSearchNavigatedEventId = ""
        if (cleaned.length === 0) {
            roomSearchStatus = ""
            return
        }

        roomSearchStatus = qsTranslate("RoomView", "Searching message history…")
        continueRoomSearch()
    }

    function scanRoomSearchRow(row, needle, pageMatches) {
        var eventId = String(row.eventId || "")
        if (eventId === "" || roomSearchScannedEventIds[eventId] === true)
            return
        roomSearchScannedEventIds[eventId] = true
        if (String(row.body || "").toLocaleLowerCase().indexOf(needle) === -1)
            return
        pageMatches.push(eventId)
        roomSearchResultRows[eventId] = row
    }

    function scanRoomSearchRows(rows, needle, pageMatches, newestFirst) {
        if (newestFirst) {
            for (var i = rows.length - 1; i >= 0; i--)
                scanRoomSearchRow(rows[i], needle, pageMatches)
        } else {
            for (var j = 0; j < rows.length; j++)
                scanRoomSearchRow(rows[j], needle, pageMatches)
        }
    }

    function continueRoomSearch(pageRows) {
        if (!roomSearchScanning || roomSearchQuery.length === 0 ||
                roomSearchWorkTimer.running)
            return

        var rows = []
        if (typeof pageRows === "undefined") {
            // Preserve newest-to-oldest discovery order, but process only a
            // small slice per event-loop turn rather than monopolising QML.
            for (var modelIndex = messageModel.count - 1; modelIndex >= 0; modelIndex--)
                rows.push(messageModel.get(modelIndex))
            for (var cacheIndex = roomSearchHistoryCache.length - 1; cacheIndex >= 0; cacheIndex--)
                rows.push(roomSearchHistoryCache[cacheIndex])
            for (var pageIndex = 0; pageIndex < roomSearchHistoryPages.length; pageIndex++) {
                var page = roomSearchHistoryPages[pageIndex]
                for (var rowIndex = page.length - 1; rowIndex >= 0; rowIndex--)
                    rows.push(page[rowIndex])
            }
        } else {
            for (var pageRowIndex = pageRows.length - 1; pageRowIndex >= 0; pageRowIndex--)
                rows.push(pageRows[pageRowIndex])
        }

        roomSearchPendingRows = rows
        roomSearchPendingRowIndex = 0
        roomSearchPendingMatches = []
        roomSearchPendingNeedle = roomSearchQuery.toLocaleLowerCase()
        roomSearchWorkTimer.start()
    }

    function processRoomSearchBatch() {
        if (!roomSearchScanning || roomSearchQuery.length === 0) {
            roomSearchPendingRows = []
            roomSearchPendingMatches = []
            return
        }

        // A dozen rows per frame keeps the UI responsive on lower-powered
        // devices while still making steady progress through large rooms.
        var batchEnd = Math.min(
            roomSearchPendingRowIndex + 12,
            roomSearchPendingRows.length
        )
        while (roomSearchPendingRowIndex < batchEnd) {
            scanRoomSearchRow(
                roomSearchPendingRows[roomSearchPendingRowIndex],
                roomSearchPendingNeedle,
                roomSearchPendingMatches
            )
            roomSearchPendingRowIndex++
        }

        if (roomSearchPendingRowIndex < roomSearchPendingRows.length) {
            roomSearchWorkTimer.start()
            return
        }

        var pageMatches = roomSearchPendingMatches
        roomSearchPendingRows = []
        roomSearchPendingMatches = []
        roomSearchPendingRowIndex = 0

        for (var matchIndex = 0; matchIndex < pageMatches.length; matchIndex++) {
            var matchId = pageMatches[matchIndex]
            roomSearchResultDiscoveryIndices[matchId] = roomSearchMatchIds.length
            roomSearchMatchIds.push(matchId)
        }
        roomSearchResultCount = roomSearchMatchIds.length

        var selectedIndex = roomSearchIndexOfResult(selectedMessageEventId)
        if (selectedIndex >= 0)
            roomSearchCurrentIndex = selectedIndex
        else if (roomSearchCurrentIndex < 0 && roomSearchResultCount > 0)
            navigateRoomSearchResult(0)

        if (hasMoreHistory) {
            roomSearchStatus = roomSearchResultCount +
                (roomSearchResultCount === 1 ? qsTranslate("RoomView", " match · searching older history…") :
                                                qsTranslate("RoomView", " matches · searching older history…"))
            if (!isLoadingOlder && backend && roomId !== "") {
                roomSearchOlderRequestPending = true
                // Give rendering/input another frame before requesting the next
                // SDK page; this prevents continuous search work starving UI.
                roomSearchNextPageTimer.start()
            }
            return
        }

        roomSearchScanning = false
        roomSearchScannedEventIds = ({})
        roomSearchStatus = roomSearchResultCount +
            (roomSearchResultCount === 1 ? qsTranslate("RoomView", " match found") : qsTranslate("RoomView", " matches found"))
        var finalSelectedIndex = roomSearchIndexOfResult(selectedMessageEventId)
        if (finalSelectedIndex >= 0)
            roomSearchCurrentIndex = finalSelectedIndex
        else if (roomSearchResultCount > 0)
            navigateRoomSearchResult(0)
    }

    Timer {
        id: olderPaginationCooldownTimer
        interval: 350
        repeat: false
    }

    Timer {
        id: roomSearchWorkTimer
        interval: 16
        repeat: false
        onTriggered: root.processRoomSearchBatch()
    }

    Timer {
        id: roomSearchNextPageTimer
        interval: 250
        repeat: false
        onTriggered: {
            if (!root.roomSearchScanning || !root.roomSearchSessionActive ||
                    !root.roomSearchOlderRequestPending || root.isLoadingOlder ||
                    !root.backend || root.roomId === "")
                return
            root.isLoadingOlder = true
            root.pendingOlderTimelineRequestId = root.backend.requestOlderRoomTimeline(root.roomId)
        }
    }

    function navigateRoomSearchResult(resultIndex) {
        if (roomSearchResultCount === 0)
            return
        var safeIndex = Math.max(0, Math.min(resultIndex, roomSearchResultCount - 1))
        var eventId = roomSearchResultAt(safeIndex)
        if (!eventId)
            return

        // Search pages are fetched strictly before the normal timeline
        // boundary. Keep at most one search-only row, at the front of the
        // model; timestamps are not a reliable ordering key for Matrix events.
        if (roomSearchNavigatedEventId !== "" &&
                roomSearchNavigatedEventId !== eventId) {
            var oldTransientIndex = findRoomMessageIndex(roomSearchNavigatedEventId)
            if (oldTransientIndex >= 0)
                messageModel.remove(oldTransientIndex)
            var retainedTransientIds = []
            for (var transientIndex = 0;
                 transientIndex < roomSearchTransientEventIds.length;
                 transientIndex++) {
                if (String(roomSearchTransientEventIds[transientIndex]) !==
                        roomSearchNavigatedEventId)
                    retainedTransientIds.push(roomSearchTransientEventIds[transientIndex])
            }
            roomSearchTransientEventIds = retainedTransientIds
            roomSearchNavigatedEventId = ""
        }

        var messageIndex = findRoomMessageIndex(eventId)
        if (messageIndex < 0) {
            var row = roomSearchResultRows[eventId]
            if (!row)
                return

            messageIndex = 0
            messageModel.insert(messageIndex, row)
            roomSearchTransientEventIds.push(eventId)
            roomSearchNavigatedEventId = eventId
            requestRoomMessageRichContent(row)
        }

        roomSearchCurrentIndex = safeIndex
        selectedMessageEventId = eventId
        // Search navigation owns the viewport until the user closes search.
        // Do not let live timeline growth or deferred layout changes restore
        // the normal "follow newest messages" behaviour.
        timelineScroll.userNavigationStarted()
        // The temporary row is inserted at the historical boundary. Wait for
        // ListView to process the mutation, then position exactly once.
        Qt.callLater(function() {
            if (root.selectedMessageEventId !== eventId)
                return
            var currentIndex = root.findRoomMessageIndex(eventId)
            if (currentIndex >= 0)
                messageList.positionViewAtIndex(currentIndex, ListView.Center)
        })
    }

    function scrollToRoomSearchResult(eventId, resultIndex) {
        if (roomSearchCurrentIndex !== resultIndex || roomSearchResultAt(resultIndex) !== eventId)
            return
        var messageIndex = findRoomMessageIndex(eventId)
        if (messageIndex >= 0) {
            timelineScroll.userNavigationStarted()
            messageList.positionViewAtIndex(messageIndex, ListView.Center)
        }
    }

    function moveRoomSearchResult(direction) {
        if (roomSearchResultCount === 0)
            return

        var next = roomSearchCurrentIndex + direction
        if (next < 0)
            next = roomSearchResultCount - 1
        else if (next >= roomSearchResultCount)
            next = 0
        navigateRoomSearchResult(next)
    }

    // Scroll state.
    // Auto-follow is a user-intent state, not merely a proximity calculation.
    // Once the user scrolls upwards, content remeasurement/new events must not
    // pull them back to the newest message until they deliberately return there.
    // Normal history pagination must be caused by a deliberate upward gesture.
    // Content growth or anchor restoration at y=0 must not drain the whole room.
    // Prevent a single drag/flick from cascading through multiple history pages.
    Connections {
        target: root.backend
        ignoreUnknownSignals: true

        function onStorageReadyChanged() {
            if (!root.backend || !root.backend.storageReady)
                root.discardVoiceRecording()
        }

        function onVoiceRecordingStateChanged(recording) {
            messageComposer.voiceRecording = recording
        }

        function onVoiceRecordingReady(fileUrl, durationMs) {
            if (root.voiceRecordingRoomId !== root.roomId ||
                root.roomId === "") {
                root.backend.cancelVoiceRecording()
                return
            }
            messageComposer.voiceRecording = false
            messageComposer.voiceRecordingFileUrl = fileUrl
            messageComposer.voiceRecordingDurationMs = durationMs
            messageComposer.statusText = ""
        }

        function onVoiceRecordingFailed(error) {
            messageComposer.voiceRecording = false
            messageComposer.statusText = error
            root.voiceRecordingRoomId = ""
        }

        function onMatrixRoomLeaveFinished(roomId, error) {
            if (roomId !== root.roomId)
                return

            root.leavingRoom = false
            if (error !== "") {
                root.roomLeaveError = error
                root.leaveConfirmationVisible = true
                console.warn("ASTRO: Could not leave room:", error)
                return
            }

            root.roomMenuVisible = false
            root.roomLeaveError = ""
            root.selectedMessageEventId = ""
            root.openMessageActionsId = ""
            root.reactionPickerVisible = false
            root.reactionPickerEventId = ""
            root.stopSharedVideo()
            root.roomLeft(roomId)
            root.backRequested()
        }
    }

    function leaveRoom() {
        if (root.roomId === "" || root.leavingRoom)
            return

        root.roomMenuVisible = false
        root.roomLeaveError = ""
        root.leaveConfirmationVisible = true
    }

    function confirmLeaveRoom() {
        if (!root.backend || root.roomId === "" || root.leavingRoom)
            return

        root.leaveConfirmationVisible = false
        root.roomLeaveError = ""
        root.leavingRoom = true
        messageComposer.dismissKeyboard()
        root.stopSharedVideo()
        root.backend.leaveMatrixRoom(root.roomId)
    }

    function refreshTimeline() {
        root.clearRoomSearch()
        if (
            !root.backend ||
            root.roomId === "" ||
            root.isLoadingInitial ||
            root.isLoadingOlder
        ) {
            return
        }

        root.roomMenuVisible = false

        messageComposer.dismissKeyboard()
        bottomScrollAnimation.stop()

        // Clear transient message UI and the visible history.
        root.selectedMessageEventId = ""
        root.openMessageActionsId = ""
        root.reactionPickerVisible = false
        root.reactionPickerEventId = ""

        root.stopSharedVideo()
      messageModel.clear()
        root.roomSearchHistoryCache = []
        root.roomSearchHistoryPages = []
        root.roomSearchSessionActive = false
        root.roomSearchOlderRequestPending = false
        messageList.contentY = 0

        // Prepare the initial timeline response path.
        root.hasMoreHistory = true
        root.isLoadingOlder = false
        root.isLoadingInitial = true
        timelineScroll.resetForRoom()
        root.pendingTargetEventId = ""
        root.targetPaginationStartCount = -1
        timelineScroll.showReturnToBottom = false
        root.timelineLoadError = ""

        console.log(
            "ASTRO: Refreshing room timeline:",
            root.roomId
        )

        // Purge this room's Matrix SDK event cache, then reload it.
        root.backend.requestRefreshRoomTimeline(root.roomId)
    }

    function tryNavigateToPendingEvent() {
        if (root.pendingTargetEventId === "")
            return

        if (root.roomId === "" ||
            root.isLoadingInitial ||
            root.isLoadingOlder)
            return

        // A notification/deep-link target is an explicit navigation request,
        // so it takes ownership from any pending follow or anchor operation.
        if (timelineScroll.strategy !== timelineScroll.strategyReading)
            timelineScroll.userNavigationStarted()

        // First search the messages already in the model.
        for (var i = 0; i < messageModel.count; i++) {
            if (messageModel.get(i).eventId !==
                root.pendingTargetEventId)
                continue

            var delegate = messageList.itemAtIndex(i)

            if (!delegate) {
                messageList.positionViewAtIndex(i, ListView.Center)
                Qt.callLater(root.tryNavigateToPendingEvent)
                return
            }

            var position = delegate.mapToItem(
                messageList.contentItem, 0, 0
            )

            var desiredY = position.y -
                (messageList.height - delegate.height) / 2

            var maximumY = Math.max(
                0,
                messageList.contentHeight - messageList.height
            )

            messageList.contentY = Math.max(
                0, Math.min(maximumY, desiredY)
            )

            // Reuse the existing message-selection highlight.
            root.selectedMessageEventId =
                root.pendingTargetEventId

            root.pendingTargetEventId = ""
            root.targetPaginationStartCount = -1
            root.updateBottomState()

            console.log(
                "ASTRO: Notification target located:",
                root.selectedMessageEventId
            )
            return
        }

        // The event is not in the loaded portion of the timeline.
        if (!root.hasMoreHistory) {
            console.warn(
                "ASTRO: Notification event is not present in room history:",
                root.pendingTargetEventId
            )
            root.pendingTargetEventId = ""
            root.targetPaginationStartCount = -1
            return
        }

        if (!root.backend || messageModel.count === 0)
            return

        // Each successful page must add messages. This prevents
        // endless requests if the server returns no usable overlap.
        if (root.targetPaginationStartCount >= 0 &&
            messageModel.count <= root.targetPaginationStartCount) {
            console.warn(
                "ASTRO: Stopping notification history search; no older messages were added"
            )
            root.pendingTargetEventId = ""
            root.targetPaginationStartCount = -1
            return
        }

        root.targetPaginationStartCount = messageModel.count
        root.isLoadingOlder = true

        console.log(
            "ASTRO: Loading older history to locate notification event:",
            root.pendingTargetEventId
        )

        root.pendingOlderTimelineRequestId =
            root.backend.requestOlderRoomTimeline(root.roomId)
    }

    onTargetRequestSerialChanged: {
        root.pendingTargetEventId = root.targetEventId
        root.targetPaginationStartCount = -1
        Qt.callLater(root.tryNavigateToPendingEvent)
    }

    signal backRequested()
    signal roomLeft(string roomId)
    signal roomInformationRequested()
    signal callRequested(string roomId, string roomName)
    signal joinCallRequested(string roomId, string roomName)
    signal sendMessageRequested(string roomId, string message)

    function formatVideoTime(milliseconds) {
        var totalSeconds = Math.floor(Math.max(0, milliseconds) / 1000)
        var minutes = Math.floor(totalSeconds / 60)
        var seconds = totalSeconds % 60

        return minutes + ":" +
               (seconds < 10 ? "0" : "") + seconds
    }

    function revealFullscreenControls() {
        fullscreenControlsVisible = true
        fullscreenControlsTimer.restart()
    }

    function seekFullscreenVideo(mouseX, trackWidth) {
        if (!fullscreenVideoPlayer ||
            fullscreenVideoPlayer.duration <= 0 ||
            trackWidth <= 0)
            return

        var fraction = Math.max(0, Math.min(1, mouseX / trackWidth))
        fullscreenVideoPlayer.seek(
            fraction * fullscreenVideoPlayer.duration
        )
    }

    function scheduleSharedVideoLoop() {
        if (!root.activeVideoKey ||
            !root.activeVideoOwner ||
            !root.activeVideoOutputHost ||
            !root.roomSharedVideoPlayer)
            return

        root.pendingSharedVideoKey = root.activeVideoKey
        root.pendingSharedVideoUrl =
            root.roomSharedVideoPlayer.source.toString()
        root.pendingSharedVideoHost = root.activeVideoOutputHost
        root.pendingSharedVideoOwner = root.activeVideoOwner

        sharedVideoLoopTimer.start()
    }

    Timer {
        id: sharedVideoLoopTimer
        interval: 120
        repeat: false

        onTriggered: {
            var requestKey = root.pendingSharedVideoKey
            var fileUrl = root.pendingSharedVideoUrl
            var outputHost = root.pendingSharedVideoHost
            var owner = root.pendingSharedVideoOwner

            root.pendingSharedVideoKey = ""
            root.pendingSharedVideoUrl = ""
            root.pendingSharedVideoHost = null
            root.pendingSharedVideoOwner = null

            if (!requestKey || !fileUrl || !outputHost || !owner ||
                root.activeVideoKey !== requestKey ||
                root.activeVideoOwner !== owner)
                return

            var wasFullscreen = root.fullscreenVideoOutput !== null
            var player = root.replaceSharedVideoPlayer()
            if (!player) {
                console.error("[AstroVideo] Could not recreate looping player")
                return
            }

            root.positionSharedVideoOutput(outputHost, wasFullscreen)
            if (wasFullscreen)
                root.fullscreenVideoPlayer = player

            player.source = fileUrl
            player.play()
            console.log("[AstroVideoDiag] restarted looping video",
                        "requestKey:", requestKey,
                        "fullscreen:", wasFullscreen)
        }
    }

    function replaceSharedVideoPlayer() {
        var oldPlayer = root.roomSharedVideoPlayer
        var output = root.roomSharedVideoOutput
        var newPlayer = sharedVideoPlayerComponent.createObject(root)

        if (!newPlayer)
            return null

        root.roomSharedVideoPlayer = newPlayer
        if (output)
            output.source = newPlayer

        if (oldPlayer) {
            oldPlayer.stop()
            oldPlayer.destroy()
        }

        console.log("[AstroVideoDiag] installed fresh MediaPlayer")
        return newPlayer
    }

    function playMessageVideo(requestKey, fileUrl, outputHost, owner) {
        if (root.composerGifPickerVisible) {
            root.stopSharedVideo()
            return
        }

        if (!requestKey || !fileUrl || !outputHost || !owner)
            return

        if (root.fullscreenVideoOutput)
            root.closeFullscreenVideo()

        var sameVideo = root.activeVideoKey === requestKey &&
                        root.activeVideoOwner === owner

        // Resuming an in-progress video can reuse its renderer. After
        // EndOfMedia, however, Ubuntu Touch's MediaHub tears down the
        // underlying video sink. Recreate the player/output session rather
        // than seeking and immediately replaying the completed player.
        if (sameVideo &&
                root.roomSharedVideoOutput &&
                root.roomSharedVideoPlayer &&
                root.roomSharedVideoPlayer.source.toString() === fileUrl) {
            root.activeVideoOutputHost = outputHost

            if (root.roomSharedVideoPlayer.status === MediaPlayer.EndOfMedia) {
                sharedVideoOutputRecreateTimer.stop()

                root.roomSharedVideoOutput.visible = false
                root.pendingSharedVideoKey = requestKey
                root.pendingSharedVideoUrl = fileUrl
                root.pendingSharedVideoHost = outputHost
                root.pendingSharedVideoOwner = owner
                sharedVideoOutputRecreateTimer.start()
                console.log("[AstroVideoDiag] recreating completed playback session",
                            "requestKey:", requestKey)
                return
            }

            root.positionSharedVideoOutput(outputHost, false)
            root.roomSharedVideoPlayer.play()
            return
        }

        // Cancel pending loop/recreation work before switching videos.
        sharedVideoLoopTimer.stop()
        sharedVideoOutputRecreateTimer.stop()

        // Hide the persistent output while the fresh player is prepared.
        if (root.roomSharedVideoOutput)
            root.roomSharedVideoOutput.visible = false

        root.activeVideoKey = requestKey
        root.activeVideoOwner = owner
        root.activeVideoOutputHost = outputHost

        root.pendingSharedVideoKey = requestKey
        root.pendingSharedVideoUrl = fileUrl
        root.pendingSharedVideoHost = outputHost
        root.pendingSharedVideoOwner = owner

        sharedVideoOutputRecreateTimer.start()
    }

    function releaseMessageVideo(requestKey, outputHost, owner) {
        if (root.activeVideoKey !== requestKey ||
                root.activeVideoOwner !== owner)
            return

        if (root.fullscreenVideoOutput)
            root.closeFullscreenVideo()

        sharedVideoLoopTimer.stop()
        sharedVideoOutputRecreateTimer.stop()

        root.pendingSharedVideoKey = ""
        root.pendingSharedVideoUrl = ""
        root.pendingSharedVideoHost = null
        root.pendingSharedVideoOwner = null

        if (root.roomSharedVideoPlayer)
            root.roomSharedVideoPlayer.pause()


        // Keep the room-owned VideoOutput alive and hide it while idle.
        if (root.roomSharedVideoOutput) {
            root.roomSharedVideoOutput.parent = root
            root.roomSharedVideoOutput.visible = false
        }

        root.activeVideoKey = ""
        root.activeVideoOwner = null
        root.activeVideoOutputHost = null
    }

    function stopSharedVideo() {
        var player = root.roomSharedVideoPlayer

        console.log(
            "[AstroVideo] stopSharedVideo",
            "visible:", root.visible,
            "activeKey:", root.activeVideoKey,
            "playerAvailable:", player !== null,
            "playbackState:", player ? player.playbackState : "unavailable",
            "status:", player ? player.status : "unavailable",
            "source:", player ? player.source : "unavailable"
        )

        if (root.fullscreenVideoOutput)
            root.closeFullscreenVideo()

        sharedVideoLoopTimer.stop()
        sharedVideoOutputRecreateTimer.stop()

        root.pendingSharedVideoKey = ""
        root.pendingSharedVideoUrl = ""
        root.pendingSharedVideoHost = null
        root.pendingSharedVideoOwner = null

        if (player) {
            player.pause()
            console.log(
                "[AstroVideo] player paused",
                "playbackState:", player.playbackState,
                "status:", player.status
            )
        } else {
            console.warn("[AstroVideo] Cannot stop shared video: player unavailable")
        }



        console.log(
            "[AstroVideo] playback paused; source retained",
            player ? player.source : "unavailable"
        )

        // Retain the VideoOutput; only detach and hide it when idle.
        if (root.roomSharedVideoOutput) {
            root.roomSharedVideoOutput.parent = root
            root.roomSharedVideoOutput.visible = false
        }

        root.activeVideoKey = ""
        root.activeVideoOwner = null
        root.activeVideoOutputHost = null
    }

    function openFullscreenVideo(
        output,
        originalParent,
        mediaPlayer,
        downloadItem
    ) {
        if (!output || !originalParent || !mediaPlayer)
            return

        if (root.fullscreenVideoOutput)
            closeFullscreenVideo()

        root.fullscreenVideoOutput = output
        root.fullscreenVideoOriginalParent = originalParent
        root.fullscreenVideoPlayer = mediaPlayer
        root.fullscreenVideoDownloadItem = downloadItem
        root.fullscreenControlsVisible = true

        fullscreenControlsTimer.restart()

        fullscreenVideoOverlay.visible = true
        root.positionSharedVideoOutput(root.activeVideoOutputHost, true)
    }

    function closeFullscreenVideo() {
        if (root.fullscreenVideoOutput && root.activeVideoOutputHost)
            root.positionSharedVideoOutput(root.activeVideoOutputHost, false)

        root.fullscreenVideoOutput = null
        root.fullscreenVideoOriginalParent = null
        root.fullscreenVideoPlayer = null
        root.fullscreenVideoDownloadItem = null
        root.fullscreenControlsVisible = true
        fullscreenControlsTimer.stop()
        fullscreenVideoOverlay.visible = false
    }

    // =====================================
    // Scroll to bottom
    // =====================================

    function formatMessageTime(date) {
        if (!date || isNaN(date.getTime()))
            return ""

        var format = root.generalPreferences
                ? root.generalPreferences.timeFormat : "24h"
        return format === "12h"
                ? Qt.formatTime(date, "h:mm AP")
                : Qt.formatTime(date, "HH:mm")
    }

    function refreshMessageDateTime() {
        for (var i = 0; i < messageModel.count; ++i) {
            var timestamp = Number(messageModel.get(i).timestampMs)
            if (!timestamp)
                continue
            var date = new Date(timestamp)
            var dateInfo = root.messageDateInfo(date)
            messageModel.setProperty(i, "timestamp", root.formatMessageTime(date))
            messageModel.setProperty(i, "dateLabel", dateInfo.label)
        }
    }

    Connections {
        target: root.generalPreferences
        onTimeFormatChanged: root.refreshMessageDateTime()
        onDateFormatChanged: root.refreshMessageDateTime()
        onCustomDateFormatChanged: root.refreshMessageDateTime()
    }

    function messageDateInfo(date) {
        if (!date || isNaN(date.getTime())) {
            return {
                key: "unknown",
                label: qsTranslate("RoomView", "Unknown date")
            }
        }

        function makeKey(value) {
            var month = ("0" + (value.getMonth() + 1)).slice(-2)
            var day = ("0" + value.getDate()).slice(-2)

            return value.getFullYear() + "-" + month + "-" + day
        }

        var key = makeKey(date)
        var today = new Date()

        var todayStart = new Date(
            today.getFullYear(),
            today.getMonth(),
            today.getDate()
        )

        var yesterday = new Date(
            today.getFullYear(),
            today.getMonth(),
            today.getDate() - 1
        )

        var dateFormat = root.generalPreferences
                ? root.generalPreferences.dateFormat : "locale"
        var datePattern = dateFormat === "custom"
                ? String(root.generalPreferences.customDateFormat || "d MMM yyyy")
                : dateFormat
        var label = dateFormat === "locale"
                ? Qt.formatDate(date, Qt.DefaultLocaleShortDate)
                : Qt.formatDate(date, datePattern)

        if (key === makeKey(todayStart)) {
            label = qsTranslate("RoomView", "Today")
        } else if (key === makeKey(yesterday)) {
            label = qsTranslate("RoomView", "Yesterday")
        }

        return {
            key: key,
            label: label
        }
    }

    function scrollToBottom(userInitiated) {
        if (messageModel.count === 0)
            return

        // Explicit navigation claims the viewport and invalidates any pending
        // history-anchor restore. Automatic initial/live updates do not count
        // as a new user gesture.
        timelineScroll.beginFollowingLatest(root.roomId, userInitiated !== false)
        bottomScrollAnimation.stop()

        // A single positionViewAtEnd() is not sufficient for a virtualised
        // timeline: delegates can still be created or resized after the
        // initial layout pass. Keep correcting until the end has settled.
        messageList.positionViewAtEnd()
        bottomScrollSettleTimer.start()
    }

    // Capture the first genuinely visible message before a batch mutates the
    // model. This protects the reader's viewport when decryption or live
    // timeline updates insert an older event ahead of the current position.
    function captureTimelineAnchor() {
        for (var i = 0; i < messageModel.count; i++) {
            var delegate = messageList.itemAtIndex(i)
            if (!delegate)
                continue
            var position = delegate.mapToItem(messageList.contentItem, 0, 0)
            if (position.y + delegate.height <= messageList.contentY ||
                    position.y >= messageList.contentY + messageList.height)
                continue
            var eventId = String(messageModel.get(i).eventId || "")
            if (eventId === "")
                continue
            return {
                eventId: eventId,
                offset: position.y - messageList.contentY,
                scrollSerial: timelineScroll.userScrollSerial
            }
        }
        return null
    }

    function updateBottomState() {
        var bottomPosition = Math.max(
            0,
            messageList.contentHeight - messageList.height
        )

        // Prefer Flickable's own edge state: ListView can adjust its
        // origin while delegates are inserted or resized, so contentY alone
        // is not always a reliable measure of whether the viewport is at end.
        // Keep a small proximity allowance for fractional delegate/layout
        // rounding on Ubuntu Touch.
        timelineScroll.isAtBottom = messageList.atYEnd ||
            messageList.contentY >= bottomPosition - units.gu(5)

        // Keep the navigation affordance independent from read-receipt and
        // auto-follow tolerance. A few GU of distance is still visibly away
        // from the newest messages, so use a much tighter threshold here.
        timelineScroll.showReturnToBottom = !messageList.atYEnd &&
            messageList.contentY < bottomPosition - units.gu(1)

        // ListView may settle its end-state one frame after a model/layout
        // change. Recheck after that layout pass so a newly reached bottom
        // reliably advances the room's read receipt.
        var receiptRoomId = root.roomId
        Qt.callLater(function() {
            if (root.roomId !== receiptRoomId)
                return
            var settledBottom = Math.max(
                0, messageList.contentHeight - messageList.height
            )
            timelineScroll.isAtBottom = messageList.atYEnd ||
                messageList.contentY >= settledBottom - units.gu(5)
            timelineScroll.showReturnToBottom = !messageList.atYEnd &&
                messageList.contentY < settledBottom - units.gu(1)
            root.markRoomReadIfAtBottom()
        })
    }

    function refreshReadReceiptPreference() {
        if (!root.backend || root.roomId === "") {
            root.sendReadReceiptsEnabled = false
            return
        }
        root.sendReadReceiptsEnabled =
            (!root.chatPreferences || root.chatPreferences.sendReadReceiptsEnabled) &&
            root.backend.roomSendsReadReceipts(root.roomId)
    }

    function toggleReadReceiptPreference() {
        if (!root.backend || root.roomId === "") return;
        var enabled = !root.sendReadReceiptsEnabled;
        if (!root.backend.setRoomSendReadReceipts(root.roomId, enabled)) return;
        root.sendReadReceiptsEnabled = enabled;
        root.readReceiptSent = false;
        if (enabled) Qt.callLater(root.markRoomReadIfAtBottom);
    }

    function markRoomReadIfAtBottom() {
        // Do not rely solely on a cached edge flag: ListView can update
        // contentY/atYEnd after the signal that originally changed the model.
        var bottomPosition = Math.max(
            0, messageList.contentHeight - messageList.height
        )
        timelineScroll.isAtBottom = messageList.atYEnd ||
            messageList.contentY >= bottomPosition - units.gu(5)

        if (!timelineScroll.isAtBottom) {
            root.readReceiptSent = false
            return
        }

        if (
            root.readReceiptSent ||
            root.isLoadingInitial ||
            timelineScroll.pendingInitialScroll ||
            !root.backend ||
            root.roomId === "" ||
            (root.chatPreferences && !root.chatPreferences.sendReadReceiptsEnabled)
        ) {
            return
        }

        root.readReceiptSent = true
        root.backend.markRoomAsRead(root.roomId)
    }

    function handleMessageSelection(selectionId) {
        if (!selectionId)
            return

        root.selectedMessageEventId = selectionId

        for (var i = 0; i < messageModel.count; i++) {
            var delegate = messageList.itemAtIndex(i)

            if (
                delegate &&
                delegate.messageSelectionId !== selectionId
            ) {
                delegate.clearMessageSelection()
            }
        }
    }

    function handleMessageSelectionCleared(selectionId) {
        if (root.selectedMessageEventId === selectionId)
            root.selectedMessageEventId = ""
    }

    function handleMessageTouched(selectionId) {
        if (
            !selectionId ||
            !root.selectedMessageEventId ||
            root.selectedMessageEventId === selectionId
        ) {
            return
        }

        var previousSelectionId = root.selectedMessageEventId

        for (var i = 0; i < messageModel.count; i++) {
            var delegate = messageList.itemAtIndex(i)

            if (
                delegate &&
                delegate.messageSelectionId === previousSelectionId
            ) {
                delegate.clearMessageSelection()
                break
            }
        }
    }

    function handleMessageTap(selectionId, wasAllowed) {
        if (!selectionId)
            return

        var currentSelectionId = root.selectedMessageEventId

        if (currentSelectionId !== "") {
            for (var i = 0; i < messageModel.count; i++) {
                var delegate = messageList.itemAtIndex(i)

                if (delegate &&
                        delegate.messageSelectionId === currentSelectionId) {
                    delegate.clearMessageSelection()
                    break
                }
            }

            return
        }

        if (wasAllowed)
            root.selectedMessageEventId = selectionId
    }

    // =====================================
    // Initial room scroll
    // =====================================

    function finishInitialScroll() {
        if (!timelineScroll.pendingInitialScroll)
            return

        if (root.isLoadingInitial)
            return

        // Initial layout must not override a scroll gesture made after this
        // room's timeline was requested. This can happen when the first batch
        // has rendered but delegate sizing is still settling.
        var userMovedDuringInitialLoad =
            timelineScroll.userScrollSerial !== timelineScroll.pendingInitialScrollSerial

        timelineScroll.finishInitialScroll(userMovedDuringInitialLoad)
        if (userMovedDuringInitialLoad) {
            timelineScroll.previousObservedContentY = messageList.contentY
            root.updateBottomState()
            return
        }

        // Use the same settling routine as the explicit "scroll to bottom"
        // action. Initial delegates can still acquire their final heights after
        // the first layout pass (media, rich text and asynchronous content), so
        // a one-shot positionViewAtEnd() can leave the room above its newest event.
        root.scrollToBottom(false)
        timelineScroll.previousObservedContentY = messageList.contentY

        root.updateBottomState()

        console.log(
            "ASTRO: Initial bottom positioning started. contentY:",
            messageList.contentY,
            "contentHeight:",
            messageList.contentHeight
        )

        // Do not automatically fetch older history here.
        // Pagination is triggered by user scrolling or the
        // Load older messages control.
    }

    // =====================================
    // Older-message pagination
    // =====================================

    function maybeLoadOlderMessages(userInitiated, force) {
        if (userInitiated !== true)
            return

        // Give the view a short settling window between automatic history
        // pages. Explicit button presses remain immediate.
        if (force !== true && olderPaginationCooldownTimer.running)
            return

        if (!root.backend)
            return

        if (root.roomId === "")
            return

        if (root.isLoadingInitial || timelineScroll.pendingInitialScroll)
            return

        if (root.isLoadingOlder)
            return

        if (force !== true && root.olderPaginationConsumedThisGesture)
            return

        if ((!root.hasMoreHistory && root.roomSearchHistoryCache.length === 0 && root.roomSearchHistoryPages.length === 0) ||
            messageModel.count === 0)
            return

        if (root.roomSearchScanning)
            return

        // A manual button press is an explicit request and must not depend
        // on the current scroll offset. Gesture-triggered pagination remains
        // restricted to the history edge.
        if (force === true || messageList.contentY <= units.gu(6)) {
            if (root.roomSearchHistoryCache.length > 0 || root.roomSearchHistoryPages.length > 0) {
                root.restoreCachedRoomHistory(60)
                return
            }
            // Snapshot the viewport immediately before requesting the page.
            // While the request is in flight, user-driven movement refreshes
            // this anchor so the eventual prepend preserves the latest position,
            // not the position where the gesture originally began.
            var requestAnchor = root.captureTimelineAnchor()
            root.pendingOlderAnchorEventId = requestAnchor ? requestAnchor.eventId : ""
            root.pendingOlderAnchorOffset = requestAnchor ? requestAnchor.offset : 0
            root.pendingOlderAnchorScrollSerial = timelineScroll.userScrollSerial
            root.isLoadingOlder = true
            if (force !== true)
                root.olderPaginationConsumedThisGesture = true

            console.log(
                "ASTRO: Requesting older messages for",
                root.roomId
            )

            root.pendingOlderTimelineRequestId =
            root.backend.requestOlderRoomTimeline(root.roomId)
        }
    }

    // =====================================
    // Sender avatars
    // =====================================

    function cachedSenderAvatar(uri) {
        if (!uri)
            return ""

        return root.senderAvatarCache[uri] || ""
    }

    function requestSenderAvatar(sender, uri) {
        if (!root.backend || !root.roomId || !sender || !uri)
            return

        if (root.cachedSenderAvatar(uri) !== "")
            return

        // Include the room, sender and URI so responses remain
        // identifiable even if the user changes rooms.
        var requestKey = JSON.stringify([
            root.roomId,
            sender,
            uri
        ])

        if (root.senderAvatarRequests[requestKey])
            return

        var requests = Object.assign({}, root.senderAvatarRequests)
        requests[requestKey] = {
            roomId: root.roomId,
            sender: sender,
            uri: uri
        }
        root.senderAvatarRequests = requests

        root.backend.requestSenderAvatar(requestKey, uri)
    }

    function requestRtcParticipantAvatars() {
        if (!root.backend || !root.roomId)
            return

        var memberships = root.rtcMemberships || []

        for (var i = 0; i < memberships.length; i++) {
            var participant = memberships[i]
            var sender = participant.sender || ""
            var uri = participant.avatar_url || ""

            if (sender !== "" && uri !== "" &&
                root.cachedSenderAvatar(uri) === "") {
                root.requestSenderAvatar(sender, uri)
            }
        }
    }

    // A read receipt may be attached by the Matrix SDK to a non-message
    // event (for example, a call or membership event). Those events are
    // rendered as compact RoomEventBubbles, so carry their receipts back to
    // the latest preceding message authored by us.
    function displayedReadReceiptsJson(messageIndex) {
        var revision = root.receiptPresentationRevision
        var target = messageModel.get(messageIndex)
        if (!target || !target.isOwn || target.msgtype === "m.room.event")
            return target ? (target.readReceiptsJson || "[]") : "[]"

        var readers = []
        var seen = ({})

        function addReaders(json) {
            var parsed = []
            try { parsed = JSON.parse(json || "[]") } catch (error) { parsed = [] }
            if (!Array.isArray(parsed))
                return
            for (var r = 0; r < parsed.length; r++) {
                var reader = parsed[r]
                var userId = String(reader.user_id || "")
                if (userId === "" || seen[userId])
                    continue
                seen[userId] = true
                readers.push(reader)
            }
        }

        addReaders(target.readReceiptsJson)

        // Timeline rows are chronological. For each receipt-bearing room
        // event, find the nearest preceding actual message from this account.
        for (var eventIndex = messageIndex + 1;
             eventIndex < messageModel.count; eventIndex++) {
            var eventRow = messageModel.get(eventIndex)
            if (eventRow.msgtype !== "m.room.event" || !eventRow.isOwn)
                continue

            var eventReaders = []
            try { eventReaders = JSON.parse(eventRow.readReceiptsJson || "[]") }
            catch (error) { eventReaders = [] }
            if (!Array.isArray(eventReaders) || eventReaders.length === 0)
                continue

            var latestOwnMessageIndex = -1
            for (var previous = eventIndex - 1; previous >= 0; previous--) {
                var previousRow = messageModel.get(previous)
                if (previousRow.isOwn && previousRow.msgtype !== "m.room.event") {
                    latestOwnMessageIndex = previous
                    break
                }
            }

            if (latestOwnMessageIndex === messageIndex)
                addReaders(eventRow.readReceiptsJson)
        }

        return JSON.stringify(readers)
    }

    function prepareReceiptReaders(receipts) {
        var readers = Array.isArray(receipts) ? receipts : []

        for (var i = 0; i < readers.length; i++) {
            var reader = readers[i]
            if (reader.avatar_uri) {
                if (root.cachedSenderAvatar(reader.avatar_uri) === "") {
                    root.requestSenderAvatar(
                        reader.user_id || "",
                        reader.avatar_uri
                    )
                }
                reader.avatar_url = root.cachedSenderAvatar(reader.avatar_uri)
            } else {
                reader.avatar_url = ""
            }
        }

        return JSON.stringify(readers)
    }

    function storeSenderAvatar(requestKey, dataUrl) {
        var request = root.senderAvatarRequests[requestKey]

        if (!request)
            return

        var requests = Object.assign({}, root.senderAvatarRequests)
        delete requests[requestKey]
        root.senderAvatarRequests = requests

        if (!dataUrl)
            return

        var cache = Object.assign({}, root.senderAvatarCache)
        cache[request.uri] = dataUrl
        root.senderAvatarCache = cache

        // Only update messages belonging to the room that
        // originally requested this avatar.
        if (root.roomId !== request.roomId)
            return

        for (var i = 0; i < messageModel.count; i++) {
            var item = messageModel.get(i)
            if (item.senderAvatarUri === request.uri) {
                messageModel.setProperty(i, "senderAvatarUrl", dataUrl)
            }

            try {
                var readers = JSON.parse(item.readReceiptsJson || "[]")
                var changed = false
                for (var j = 0; j < readers.length; j++) {
                    if (readers[j].avatar_uri === request.uri) {
                        readers[j].avatar_url = dataUrl
                        changed = true
                    }
                }
                if (changed) {
                    messageModel.setProperty(
                        i,
                        "readReceiptsJson",
                        JSON.stringify(readers)
                    )
                }
            } catch (error) {
                // Ignore malformed cached receipt data.
            }
        }
    }

    // =====================================
    // Message model
    // =====================================

    ListModel {
        id: messageModel
    }

    function applyRtcTimelineEvents() {
        var events = root.rtcTimelineEvents || []
        var rtcTimelineAnchor = root.captureTimelineAnchor()
        var insertedRtcEvent = false
        for (var eventIndex = 0; eventIndex < events.length; eventIndex++) {
            var rtcEvent = events[eventIndex]
            var eventId = String(rtcEvent.eventId || "")
            if (eventId === "")
                continue

            var alreadyPresent = false
            for (var existingIndex = 0;
                 existingIndex < messageModel.count;
                 existingIndex++) {
                if (messageModel.get(existingIndex).eventId === eventId) {
                    alreadyPresent = true
                    break
                }
            }
            if (alreadyPresent)
                continue

            var timestampMs = Number(rtcEvent.timestamp) || Date.now()
            var date = new Date(timestampMs)
            var dateInfo = root.messageDateInfo(date)
            var messageData = {
                eventId: eventId,
                sender: "",
                senderDisplayName: "",
                senderAvatarUri: "",
                senderAvatarUrl: "",
                body: String(rtcEvent.body || ""),
                formattedBody: "",
                timestamp: root.formatMessageTime(date),
                timestampMs: timestampMs,
                dateKey: dateInfo.key,
                dateLabel: dateInfo.label,
                imageUrl: "",
                mediaSourceJson: "",
                mediaMimetype: "",
                mediaFileName: "",
                mediaFileSize: 0,
                mediaThumbnailSourceJson: "",
                mediaThumbnailWidth: 0,
                mediaThumbnailHeight: 0,
                videoThumbnailUrl: "",
                msgtype: "m.room.event",
                isOwn: false,
                isEncrypted: false,
                reactionsJson: "[]",
                readReceiptsJson: "[]"
            }

            var insertionIndex = messageModel.count
            for (var position = 0; position < messageModel.count; position++) {
                if (Number(messageModel.get(position).timestampMs) > timestampMs) {
                    insertionIndex = position
                    break
                }
            }
            messageModel.insert(insertionIndex, messageData)
            insertedRtcEvent = true
        }

        if (insertedRtcEvent && rtcTimelineAnchor) {
            (function(anchor, expectedRoomId) {
                Qt.callLater(function() {
                    if (root.roomId === expectedRoomId &&
                            timelineScroll.userScrollSerial === anchor.scrollSerial) {
                        root.restoreTimelineAnchor(
                            anchor.eventId, anchor.offset, anchor.scrollSerial
                        )
                    }
                })
            })(rtcTimelineAnchor, root.roomId)
        }
    }

    onRtcTimelineEventsChanged: root.applyRtcTimelineEvents()

    // =====================================
    // Room switching
    // =====================================

    onVisibleChanged: {
        if (!visible) {
            messageComposer.dismissKeyboard()
            messageComposer.stopTypingNotice()
        }
        root.updateRoomTypingSubscription()

        console.log(
            "[AstroVideoDiag] RoomView visible changed:",
            visible,
            "activeKey:", root.activeVideoKey,
            "playbackState:",
            root.roomSharedVideoPlayer
                ? root.roomSharedVideoPlayer.playbackState
                : "unavailable"
        )

        if (!visible) {
            root.stopSharedVideo()
            root.collapseRtcParticipants()
            if (root.voiceRecordingRoomId !== "")
                root.discardVoiceRecording()
        }
    }

    onConversationActiveChanged: {
        if (root.conversationActive && root.roomId !== "") {
            root.isLoadingInitial = true
            root.isLoadingOlder = false
        } else if (!root.conversationActive) {
            root.isLoadingInitial = false
            root.isLoadingOlder = false
            if (root.voiceRecordingRoomId !== "")
                root.discardVoiceRecording()
        }
    }

    onRoomIdChanged: {
        // Do not carry a focused editor or its transient clipboard toolbar
        // into another conversation.
        messageComposer.dismissKeyboard()
        if (root.voiceRecordingRoomId !== "" &&
            root.voiceRecordingRoomId !== root.roomId) {
            if (root.backend)
                root.backend.cancelVoiceRecording()
            messageComposer.voiceRecording = false
            messageComposer.voiceRecordingFileUrl = ""
            messageComposer.voiceRecordingDurationMs = 0
            messageComposer.voiceRecordingElapsedMs = 0
            root.voiceRecordingRoomId = ""
        }

        root.pendingOlderTimelineRequestId = null
        timelineScroll.invalidateAnchorRestore()
        timelineScroll.userScrolledTowardHistory = false
        var previousTimelineRoomId = root.timelineRoomId
        if (previousTimelineRoomId !== "" && previousTimelineRoomId !== root.roomId
            && root.backend) {
            root.backend.releaseRoomTimeline(previousTimelineRoomId)
        }
        root.timelineRoomId = root.roomId

        root.refreshReadReceiptPreference()
        root.collapseRtcParticipants()
        root.requestRtcParticipantAvatars()

        root.roomMenuVisible = false
        root.roomSearchVisible = false
        root.clearRoomSearch()
        root.timelineLoadError = ""
        root.selectedMessageEventId = ""
        bottomScrollAnimation.stop()

        root.stopSharedVideo()
        root.roomMembers = []
      messageModel.clear()
        root.roomSearchHistoryCache = []
        root.roomSearchHistoryPages = []
        root.roomSearchSessionActive = false
        root.roomSearchOlderRequestPending = false
        messageComposer.clearInput()
        root.updateRoomTypingSubscription()
        messageComposer.sending = false
        messageComposer.statusText = ""
        messageComposer.contextMode = ""
        messageComposer.contextLabel = ""
        root.composerContextEventId = ""


        root.deleteConfirmationVisible = false
        root.deleteRequestInFlight = false
        root.pendingDeleteRoomId = ""
        root.pendingDeleteEventId = ""
        root.pendingDeleteBody = ""

        // Reset the old room's scroll position.
        messageList.contentY = 0

        hasMoreHistory = true
        isLoadingOlder = false
        isLoadingInitial = roomId !== ""
        timelineScroll.resetForRoom()
        readReceiptSent = false
    }

    // =====================================
    // Backend connections
    // =====================================

    Connections {
        target: root.backend

        // =====================================
        // Initial timeline response
        // =====================================

        onMatrixTypingUsersChanged: {
            if (roomId !== root.roomId)
                return
            root.typingUserIds = userIds || []
        }

        onMatrixTimelineRetrieved: {
            if (roomId !== root.roomId || !root.conversationActive)
                return

            if (error !== "") {
                root.isLoadingInitial = false
                timelineScroll.cancelInitialScroll()
                root.timelineLoadError = error
                root.pendingTargetEventId = ""
                root.targetPaginationStartCount = -1

                console.log(
                    "ASTRO: Timeline retrieval failed:",
                    error
                )
                return
            }

            try {
                var result = JSON.parse(json)
                var messages = result.messages || []
                var members = result.members || []
                members.sort(function(left, right) {
                    var leftName = String(left.display_name || left.user_id || "")
                    var rightName = String(right.display_name || right.user_id || "")
                    return leftName.localeCompare(rightName)
                })
                root.roomMembers = members

                root.timelineLoadError = ""
                root.stopSharedVideo()
      messageModel.clear()
                root.roomSearchHistoryCache = []
                root.roomSearchHistoryPages = []
                root.roomSearchSessionActive = false
                root.roomSearchOlderRequestPending = false

                root.hasMoreHistory =
                    result.reached_start !== true

                root.isLoadingOlder = false

                // Keep the initial-loading state active until
                // the message layout is ready for scrolling.
                timelineScroll.beginInitialScroll()

                for (var i = 0; i < messages.length; i++) {
                    var message = messages[i]

                console.log(
                    "STICKER DEBUG:",
                    "msgtype =", message.msgtype,
                    "body =", message.body,
                    "media =", !!message.media_source,
                    "mime =", message.media_mimetype
                )

                    var date = new Date(
                        Number(message.timestamp)
                    )
                    var dateInfo = root.messageDateInfo(date)

                    root.requestSenderAvatar(
                        message.sender || "",
                        message.sender_avatar || ""
                    )
                    if (
                        (message.msgtype || "m.text") === "m.image" ||
                        (message.msgtype || "m.text") === "m.sticker"
                    ) {
                        roomMedia.requestMessageImage(
                            message.event_id || "",
                            message.media_source || null
                        )
                    }
                    if ((message.msgtype || "m.text") === "m.video" && (message.media_thumbnail_source || message.media_source)) {
                        roomMedia.requestMessageThumbnail(
                            message.event_id || "",
                            message.media_thumbnail_source || message.media_source,
                            message.media_thumbnail_width || 480,
                            message.media_thumbnail_height || 270
                        )
                    }

                    messageModel.append({
                        eventId: message.event_id || "",
                        sender: message.sender || "",
                        senderDisplayName: message.sender_display_name || "",
                        senderAvatarUri: message.sender_avatar || "",
                        senderAvatarUrl: root.cachedSenderAvatar(
                            message.sender_avatar || ""
                        ),
                        body: message.body || "",
                        formattedBody: message.formatted_body || "",
                        timestamp: root.formatMessageTime(date),
                        timestampMs: Number(message.timestamp),
                        dateKey: dateInfo.key,
                        dateLabel: dateInfo.label,
                        imageUrl: roomMedia.cachedMessageImage(root.roomId, message.event_id || ""),
                        mediaSourceJson: message.media_source
                            ? JSON.stringify(message.media_source)
                            : "",
                        mediaMimetype: message.media_mimetype || "",
                        mediaFileName: message.media_file_name || message.mediaFileName || "",
                        mediaFileSize: Number(message.media_file_size || message.mediaFileSize) || 0,
                        pollJson: message.poll ? JSON.stringify(message.poll) : "",
                        mediaThumbnailSourceJson: message.media_thumbnail_source
                            ? JSON.stringify(message.media_thumbnail_source)
                            : "",
                        mediaThumbnailWidth: Number(message.media_thumbnail_width) || 480,
                        mediaThumbnailHeight: Number(message.media_thumbnail_height) || 270,
                        videoThumbnailUrl: roomMedia.cachedMessageThumbnail(root.roomId, message.event_id || ""),
                        msgtype: message.msgtype || "m.text",
                        isOwn: message.is_own === true,
                        isEncrypted: message.is_encrypted === true,
                        reactionsJson: JSON.stringify(message.reactions || []),
                        readReceiptsJson: root.prepareReceiptReaders(message.read_receipts || [])
                    })
                }

                root.receiptPresentationRevision++
                console.log(
                    "ASTRO: Loaded",
                    messageModel.count,
                    "messages for",
                    roomId
                )
                root.applyRtcTimelineEvents()

                // Allow the Flickable and delegates to finish
                // their initial layout before scrolling.
                Qt.callLater(function() {
                    if (root.roomId !== roomId)
                        return

                    root.isLoadingInitial = false
                    root.finishInitialScroll()
                    root.tryNavigateToPendingEvent()
                })

            } catch (parseError) {
                root.isLoadingInitial = false
                timelineScroll.cancelInitialScroll()
                root.timelineLoadError = "parse"

                console.log(
                    "ASTRO: Could not parse room timeline:",
                    parseError
                )
            }
        }

        // =====================================
        // Older timeline response
        // =====================================

        onMatrixOlderTimelineRetrieved: {
            if (roomId !== root.roomId || !root.conversationActive || root.isLoadingInitial ||
                    requestId !== root.pendingOlderTimelineRequestId)
                return
            root.pendingOlderTimelineRequestId = null

            if (error !== "") {
                root.isLoadingOlder = false
                root.roomSearchOlderRequestPending = false
                root.pendingTargetEventId = ""
                root.targetPaginationStartCount = -1
                if (root.roomSearchScanning) {
                    root.roomSearchScanning = false
                    root.roomSearchScannedEventIds = ({})
                    root.roomSearchStatus = qsTranslate("RoomView", "Search stopped: could not load older history")
                }
                console.log("ASTRO: Older timeline retrieval failed:", error)
                return
            }

            try {
                var result = JSON.parse(json)
                var messages = result.messages || []
                var searchRequestAfterClose =
                    root.roomSearchOlderRequestPending && !root.roomSearchSessionActive
                root.roomSearchOlderRequestPending = false

                // Search pages stay outside messageModel. Keep lightweight role
                // maps for matches and for later normal pagination, but do not
                // create delegates or start avatar/media downloads.
                if (root.roomSearchSessionActive && root.roomSearchScanning) {
                    var searchPageRows = []
                    var pageSeenIds = ({})
                    for (var searchIndex = 0; searchIndex < messages.length; searchIndex++) {
                        var searchEventId = String(messages[searchIndex].event_id || "")
                        if (searchEventId === "" ||
                                root.roomSearchScannedEventIds[searchEventId] === true ||
                                pageSeenIds[searchEventId] === true)
                            continue
                        pageSeenIds[searchEventId] = true
                        searchPageRows.push(root.roomMessageRowFromEvent(messages[searchIndex]))
                    }
                    if (searchPageRows.length > 0)
                        root.roomSearchHistoryPages.push(searchPageRows)
                    root.hasMoreHistory = result.reached_start !== true
                    root.isLoadingOlder = false
                    if (result.pagination_stalled === true) {
                        // Do not immediately request the same stalled page in
                        // an unbounded search loop. Leave normal pagination
                        // available so the user can retry explicitly.
                        root.roomSearchScanning = false
                        root.roomSearchScannedEventIds = ({})
                        root.roomSearchStatus = roomSearchResultCount +
                            (roomSearchResultCount === 1
                                ? qsTranslate("RoomView", " match · search paused (history page stalled)")
                                : qsTranslate("RoomView", " matches · search paused (history page stalled)"))
                        return
                    }
                    root.continueRoomSearch(searchPageRows)
                    return
                }

                // If the user closed search while a page was in flight, retain
                // that page for normal pagination without adding it to the view.
                if (searchRequestAfterClose) {
                    var deferredRows = []
                    var deferredSeenIds = ({})
                    for (var visibleIndex = 0; visibleIndex < messageModel.count; visibleIndex++) {
                        var visibleId = String(messageModel.get(visibleIndex).eventId || "")
                        if (visibleId !== "")
                            deferredSeenIds[visibleId] = true
                    }
                    for (var cachePageIndex = 0;
                         cachePageIndex < root.roomSearchHistoryPages.length;
                         cachePageIndex++) {
                        var cachePage = root.roomSearchHistoryPages[cachePageIndex]
                        for (var cacheRowIndex = 0; cacheRowIndex < cachePage.length; cacheRowIndex++)
                            deferredSeenIds[String(cachePage[cacheRowIndex].eventId || "")] = true
                    }
                    for (var legacyCacheIndex = 0;
                         legacyCacheIndex < root.roomSearchHistoryCache.length;
                         legacyCacheIndex++)
                        deferredSeenIds[String(root.roomSearchHistoryCache[legacyCacheIndex].eventId || "")] = true
                    for (var deferredIndex = 0; deferredIndex < messages.length; deferredIndex++) {
                        var deferredId = String(messages[deferredIndex].event_id || "")
                        if (deferredId === "" || deferredSeenIds[deferredId] === true)
                            continue
                        deferredSeenIds[deferredId] = true
                        deferredRows.push(root.roomMessageRowFromEvent(messages[deferredIndex]))
                    }
                    if (deferredRows.length > 0)
                        root.roomSearchHistoryPages.push(deferredRows)
                    root.hasMoreHistory = result.reached_start !== true
                    root.isLoadingOlder = false
                    root.pendingOlderAnchorEventId = ""
                    root.pendingOlderAnchorScrollSerial = -1
                    return
                }

                // Capture a real visible message before prepending history.
                // If no delegate is available, leave viewport positioning to
                // ListView rather than estimating it from total content height.
                var timelineAnchor = root.pendingOlderAnchorEventId !== ""
                    ? { eventId: root.pendingOlderAnchorEventId,
                        offset: root.pendingOlderAnchorOffset,
                        scrollSerial: root.pendingOlderAnchorScrollSerial }
                    : root.captureTimelineAnchor()
                var scrollSerialAtAnchor = timelineAnchor
                    ? timelineAnchor.scrollSerial : timelineScroll.userScrollSerial
                var scrollAnchorEventId = timelineAnchor ? timelineAnchor.eventId : ""
                var scrollAnchorOffset = timelineAnchor ? timelineAnchor.offset : 0
                root.pendingOlderAnchorEventId = ""
                root.pendingOlderAnchorScrollSerial = -1

                var isDeltaPage = result.is_delta === true
                var seenEventIds = ({})
                if (!isDeltaPage) {
                    for (var i = 0; i < messageModel.count; i++) {
                        var existingId = messageModel.get(i).eventId
                        if (existingId !== "")
                            seenEventIds[existingId] = true
                    }
                }

                // Delta pages contain only events before the known boundary.
                // A full snapshot (is_delta=false) may have no event-ID overlap
                // if the SDK timeline was rebuilt. In that case merge the whole
                // snapshot and rely on event-ID de-duplication below. Timestamps
                // are not a safe ordering/boundary key for Matrix events.
                var firstLoadedIndex = messages.length
                if (isDeltaPage) {
                    for (var j = 0; j < messages.length; j++) {
                        var candidateId = String(messages[j].event_id || "")
                        if (candidateId !== "" && seenEventIds[candidateId] === true) {
                            firstLoadedIndex = j
                            break
                        }
                    }
                } else {
                    for (var fullIndex = 0; fullIndex < messages.length; fullIndex++) {
                        var fullEventId = String(messages[fullIndex].event_id || "")
                        if (fullEventId !== "" && seenEventIds[fullEventId] === true) {
                            firstLoadedIndex = fullIndex
                            break
                        }
                    }
                }

                var insertedCount = 0

                if (firstLoadedIndex >= 0) {
                    for (var k = 0; k < firstLoadedIndex; k++) {
                        var message = messages[k]
                        var eventId = message.event_id || ""
                        if (eventId === "" || seenEventIds[eventId] === true)
                            continue

                        var date = new Date(Number(message.timestamp))
                        var dateInfo = root.messageDateInfo(date)
                        root.requestSenderAvatar(message.sender || "", message.sender_avatar || "")
                        if ((message.msgtype || "m.text") === "m.image" ||
                                (message.msgtype || "m.text") === "m.sticker") {
                            roomMedia.requestMessageImage(eventId, message.media_source || null)
                        }
                        if ((message.msgtype || "m.text") === "m.video" && message.media_thumbnail_source) {
                            roomMedia.requestMessageThumbnail(
                                eventId, message.media_thumbnail_source,
                                message.media_thumbnail_width || 480,
                                message.media_thumbnail_height || 270
                            )
                        }

                        var rowData = {
                            eventId: eventId,
                            sender: message.sender || "",
                            senderDisplayName: message.sender_display_name || "",
                            senderAvatarUri: message.sender_avatar || "",
                            senderAvatarUrl: root.cachedSenderAvatar(message.sender_avatar || ""),
                            body: message.body || "",
                            formattedBody: message.formatted_body || "",
                            timestamp: root.formatMessageTime(date),
                            timestampMs: Number(message.timestamp),
                            dateKey: dateInfo.key,
                            dateLabel: dateInfo.label,
                            imageUrl: roomMedia.cachedMessageImage(root.roomId, eventId),
                            mediaSourceJson: message.media_source ? JSON.stringify(message.media_source) : "",
                            mediaMimetype: message.media_mimetype || "",
                            mediaFileName: message.media_file_name || message.mediaFileName || "",
                            mediaFileSize: Number(message.media_file_size || message.mediaFileSize) || 0,
                            pollJson: message.poll ? JSON.stringify(message.poll) : "",
                            mediaThumbnailSourceJson: message.media_thumbnail_source
                                ? JSON.stringify(message.media_thumbnail_source) : "",
                            mediaThumbnailWidth: Number(message.media_thumbnail_width) || 480,
                            mediaThumbnailHeight: Number(message.media_thumbnail_height) || 270,
                            videoThumbnailUrl: roomMedia.cachedMessageThumbnail(root.roomId, eventId),
                            msgtype: message.msgtype || "m.text",
                            isOwn: message.is_own === true,
                            isEncrypted: message.is_encrypted === true,
                            reactionsJson: JSON.stringify(message.reactions || []),
                            readReceiptsJson: root.prepareReceiptReaders(message.read_receipts || [])
                        }
                        messageModel.insert(insertedCount, rowData)
                        seenEventIds[eventId] = true
                        insertedCount++
                    }
                }

                root.receiptPresentationRevision++
                root.hasMoreHistory = result.reached_start !== true
                console.log("ASTRO: Inserted", insertedCount, "older messages for", roomId)

                Qt.callLater(function() {
                    if (root.roomId !== roomId)
                        return
                    root.isLoadingOlder = false
                    olderPaginationCooldownTimer.start()
                    Qt.callLater(function() {
                        if (root.roomId !== roomId)
                            return
                        if (timelineScroll.userScrollSerial === scrollSerialAtAnchor &&
                                !messageList.moving) {
                            if (scrollAnchorEventId !== "") {
                                // Restore only against the same visible event.
                                // A total-height delta is not a safe substitute:
                                // asynchronous media/text sizing can change rows
                                // elsewhere and send the viewport to the wrong place.
                                root.restoreTimelineAnchor(
                                    scrollAnchorEventId, scrollAnchorOffset,
                                    scrollSerialAtAnchor
                                )
                            }
                        }
                        root.updateBottomState()
                        root.tryNavigateToPendingEvent()
                    })
                })
            } catch (parseError) {
                root.isLoadingOlder = false
                root.pendingTargetEventId = ""
                root.targetPaginationStartCount = -1
                console.log("ASTRO: Could not parse older timeline:", parseError)
            }
        }

        // =====================================
        // Live timeline updates
        // =====================================

        onMatrixLiveTimelineUpdated: {
            if (root.roomId === "" || !root.conversationActive)
                return

            try {
                var result = JSON.parse(json)
                var updates = result.updates || []
                // Keep a stable visible row across the complete live-update
                // batch. Some updates are decrypted historical events and are
                // inserted before the viewport rather than at the newest end.
                var liveTimelineAnchor = root.captureTimelineAnchor()

                // Only follow incoming messages automatically
                // when the user was already at the bottom.
                var shouldStickToBottom =
                    timelineScroll.followLatestMessages && timelineScroll.isAtBottom
                var addedLatestMessage = false

                for (var u = 0; u < updates.length; u++) {
                    var update = updates[u]

                    if (update.room_id !== root.roomId)
                        continue

                    if (update.operation === "remove") {
                        var redactedEventId = String(update.event_id || "")
                        if (redactedEventId === "")
                            continue

                        // A redaction is an event-level deletion, unlike an
                        // SDK live-window eviction. Preserve the first visible
                        // surviving event so removing a row above the viewport
                        // does not cause another apparent timeline jump.
                        var redactionAnchorEventId = ""
                        var redactionAnchorOffset = 0
                        var redactionScrollSerial = timelineScroll.userScrollSerial
                        for (var anchorIndex = 0;
                             anchorIndex < messageModel.count; anchorIndex++) {
                            var anchorDelegate = messageList.itemAtIndex(anchorIndex)
                            if (!anchorDelegate)
                                continue
                            var anchorPosition = anchorDelegate.mapToItem(
                                messageList.contentItem, 0, 0
                            )
                            if (anchorPosition.y + anchorDelegate.height
                                    <= messageList.contentY
                                    || anchorPosition.y >= messageList.contentY
                                        + messageList.height)
                                continue
                            var candidateAnchorId = String(
                                messageModel.get(anchorIndex).eventId || ""
                            )
                            if (candidateAnchorId === ""
                                    || candidateAnchorId === redactedEventId)
                                continue
                            redactionAnchorEventId = candidateAnchorId
                            redactionAnchorOffset =
                                anchorPosition.y - messageList.contentY
                            break
                        }

                        // Remove it from the visible model and any search-only
                        // history cached for restore.
                        for (var removeIndex = messageModel.count - 1;
                             removeIndex >= 0; removeIndex--) {
                            if (String(messageModel.get(removeIndex).eventId || "")
                                    === redactedEventId) {
                                messageModel.remove(removeIndex)
                            }
                        }

                        var retainedSearchHistory = []
                        for (var historyIndex = 0;
                             historyIndex < roomSearchHistoryCache.length;
                             historyIndex++) {
                            var cachedRow = roomSearchHistoryCache[historyIndex]
                            if (String(cachedRow.eventId || "") !== redactedEventId)
                                retainedSearchHistory.push(cachedRow)
                        }
                        roomSearchHistoryCache = retainedSearchHistory

                        var retainedSearchPages = []
                        for (var searchPageIndex = 0;
                             searchPageIndex < root.roomSearchHistoryPages.length;
                             searchPageIndex++) {
                            var retainedPage = []
                            var sourcePage = root.roomSearchHistoryPages[searchPageIndex]
                            for (var sourceRowIndex = 0;
                                 sourceRowIndex < sourcePage.length;
                                 sourceRowIndex++) {
                                if (String(sourcePage[sourceRowIndex].eventId || "") !== redactedEventId)
                                    retainedPage.push(sourcePage[sourceRowIndex])
                            }
                            retainedSearchPages.push(retainedPage)
                        }
                        root.roomSearchHistoryPages = retainedSearchPages
                        delete root.roomSearchResultRows[redactedEventId]

                        if (root.roomSearchSessionActive) {
                            var selectedSearchEventId = root.selectedMessageEventId
                            var redactedMatchIndex =
                                root.roomSearchResultDiscoveryIndices[redactedEventId]
                            if (redactedMatchIndex !== undefined) {
                                root.roomSearchMatchIds.splice(Number(redactedMatchIndex), 1)
                                delete root.roomSearchResultDiscoveryIndices[redactedEventId]
                                for (var remapIndex = Number(redactedMatchIndex);
                                     remapIndex < root.roomSearchMatchIds.length;
                                     remapIndex++) {
                                    root.roomSearchResultDiscoveryIndices[
                                        root.roomSearchMatchIds[remapIndex]
                                    ] = remapIndex
                                }
                                root.roomSearchResultCount = root.roomSearchMatchIds.length
                            }
                            var retainedSelectedIndex =
                                root.roomSearchIndexOfResult(selectedSearchEventId)
                            if (retainedSelectedIndex >= 0)
                                root.roomSearchCurrentIndex = retainedSelectedIndex
                            else if (root.roomSearchCurrentIndex >= root.roomSearchResultCount)
                                root.roomSearchCurrentIndex = root.roomSearchResultCount - 1
                        }
                        if (root.roomSearchNavigatedEventId === redactedEventId)
                            root.roomSearchNavigatedEventId = ""
                        if (root.selectedMessageEventId === redactedEventId)
                            root.selectedMessageEventId = ""
                        if (root.openMessageActionsId === redactedEventId)
                            root.openMessageActionsId = ""
                        if (root.reactionPickerEventId === redactedEventId) {
                            root.reactionPickerEventId = ""
                            root.reactionPickerVisible = false
                        }

                        if (redactionAnchorEventId !== "") {
                            (function(anchorId, anchorOffset, scrollSerial) {
                                Qt.callLater(function() {
                                    root.restoreTimelineAnchor(
                                        anchorId, anchorOffset, scrollSerial
                                    )
                                })
                            })(redactionAnchorEventId, redactionAnchorOffset,
                               redactionScrollSerial)
                        }

                        continue
                    }

                    if (update.operation !== "upsert" || !update.message)
                        continue

                    var message = update.message
                    var eventId = message.event_id || ""
                    var existingIndex = -1

                    // Check whether this event is already displayed.
                    // This also handles updates to existing events,
                    // such as an encrypted event being decrypted.
                    if (eventId !== "") {
                        for (
                            var i = 0;
                            i < messageModel.count;
                            i++
                        ) {
                            if (
                                messageModel.get(i).eventId === eventId
                            ) {
                                existingIndex = i
                                break
                            }
                        }
                    }

                    var date = new Date(
                        Number(message.timestamp)
                    )
                    var dateInfo = root.messageDateInfo(date)

                    root.requestSenderAvatar(
                        message.sender || "",
                        message.sender_avatar || ""
                    )
                    if (
                        (message.msgtype || "m.text") === "m.image" ||
                        (message.msgtype || "m.text") === "m.sticker"
                    ) {
                        roomMedia.requestMessageImage(
                            message.event_id || "",
                            message.media_source || null
                        )
                    }
                    if ((message.msgtype || "m.text") === "m.video" && message.media_thumbnail_source) {
                        roomMedia.requestMessageThumbnail(
                            message.event_id || "",
                            message.media_thumbnail_source,
                            message.media_thumbnail_width || 480,
                            message.media_thumbnail_height || 270
                        )
                    }

                    var messageData = {
                        eventId: eventId,
                        sender: message.sender || "",
                        senderDisplayName: message.sender_display_name || "",
                        senderAvatarUri: message.sender_avatar || "",
                        senderAvatarUrl: root.cachedSenderAvatar(
                            message.sender_avatar || ""
                        ),
                        body: message.body || "",
                        formattedBody: message.formatted_body || "",
                        timestamp: root.formatMessageTime(date),
                        timestampMs: Number(message.timestamp),
                        dateKey: dateInfo.key,
                        dateLabel: dateInfo.label,
                        imageUrl: roomMedia.cachedMessageImage(root.roomId, message.event_id || ""),
                        mediaSourceJson: message.media_source
                            ? JSON.stringify(message.media_source)
                            : "",
                        mediaMimetype: message.media_mimetype || "",
                        mediaFileName: message.media_file_name || message.mediaFileName || "",
                        mediaFileSize: Number(message.media_file_size || message.mediaFileSize) || 0,
                        pollJson: message.poll ? JSON.stringify(message.poll) : "",
                        mediaThumbnailSourceJson: message.media_thumbnail_source
                            ? JSON.stringify(message.media_thumbnail_source)
                            : "",
                        mediaThumbnailWidth: Number(message.media_thumbnail_width) || 480,
                        mediaThumbnailHeight: Number(message.media_thumbnail_height) || 270,
                        videoThumbnailUrl: roomMedia.cachedMessageThumbnail(root.roomId, message.event_id || ""),
                        msgtype: message.msgtype || "m.text",
                        isOwn: message.is_own === true,
                        isEncrypted: message.is_encrypted === true,
                        reactionsJson: JSON.stringify(message.reactions || []),
                        readReceiptsJson: root.prepareReceiptReaders(message.read_receipts || [])
                    }

                    if (existingIndex >= 0) {
                        // Update an existing event in place.
                        messageModel.set(
                            existingIndex,
                            messageData
                        )
                    } else {
                        // Insert unseen events by their original Matrix
                        // timestamp. Decryption can make older events
                        // appear after newer events have already loaded.
                        var insertionIndex = messageModel.count

                        if (isFinite(messageData.timestampMs)) {
                            for (
                                var position = 0;
                                position < messageModel.count;
                                position++
                            ) {
                                var existingTimestamp = Number(
                                    messageModel.get(position).timestampMs
                                )

                                if (
                                    isFinite(existingTimestamp) &&
                                    existingTimestamp > messageData.timestampMs
                                ) {
                                    insertionIndex = position
                                    break
                                }
                            }
                        }

                        messageModel.insert(
                            insertionIndex,
                            messageData
                        )

                        // Only follow the event automatically if it was
                        // inserted at the newest end of the timeline.
                        if (insertionIndex === messageModel.count - 1)
                            addedLatestMessage = true
                    }
                }

                root.receiptPresentationRevision++
                // Do not interrupt someone reading older messages.
                // Only scroll automatically if they were already
                // at the bottom before the new message arrived.
                if (addedLatestMessage && shouldStickToBottom) {
                    // A new event may need a new read receipt.
                    root.readReceiptSent = false

                    var updatedRoomId = root.roomId

                    // Capture the user's scroll generation before deferring.
                    // A gesture may begin between this live update and the
                    // callback; in that case the user's position takes priority.
                    var scrollSerialAtSchedule = timelineScroll.userScrollSerial
                    Qt.callLater(function() {
                        if (root.roomId === updatedRoomId &&
                                timelineScroll.userScrollSerial === scrollSerialAtSchedule &&
                                timelineScroll.followLatestMessages &&
                                !messageList.moving) {
                            root.scrollToBottom(false)
                        }
                    })
                } else if (liveTimelineAnchor) {
                    // Restore after ListView has processed the whole model
                    // batch, not once per inserted event. A user gesture that
                    // starts meanwhile always takes precedence.
                    (function(anchor) {
                        Qt.callLater(function() {
                            if (root.roomId === roomId &&
                                    timelineScroll.userScrollSerial === anchor.scrollSerial) {
                                root.restoreTimelineAnchor(
                                    anchor.eventId, anchor.offset, anchor.scrollSerial
                                )
                            }
                        })
                    })(liveTimelineAnchor)
                }

            } catch (parseError) {
                console.log(
                    "ASTRO: Could not process live timeline update:",
                    parseError
                )
            }
        }

        onMatrixReactionToggled: {
            if (error !== "") {
                console.log("ASTRO: Could not toggle reaction:", error)
            }
        }

        // =====================================
        // Sender avatar responses
        // =====================================

        onSenderAvatarRetrieved: {
            root.storeSenderAvatar(requestKey, dataUrl)
        }

        onSenderAvatarFailed: {
            // Remove failed requests so a later timeline update
            // can retry the download.
            var requests = Object.assign(
                {},
                root.senderAvatarRequests
            )
            delete requests[requestKey]
            root.senderAvatarRequests = requests

            console.log(
                "ASTRO: Sender avatar download failed:",
                error
            )
        }

        // =====================================
        // Message send response
        // =====================================

        onMatrixMessageSent: {
            if (roomId !== root.roomId)
                return

            messageComposer.sending = false

            if (error !== "") {
                console.warn(
                    "ASTRO: Message send failed:",
                    error
                )
                // The composer owns the visible status area. Logging alone
                // leaves the user with no indication that an encrypted send failed.
                messageComposer.statusText = error
                return
            }

            console.log(
                "ASTRO: Message sent successfully:",
                eventId
            )

            // Clear the composer only after Matrix confirms
            // that the message was sent.
            messageComposer.clearInput()

        }


        onMatrixMessageActionFinished: {
            if (action === "delete") {
                if (roomId !== root.pendingDeleteRoomId ||
                    eventId !== root.pendingDeleteEventId) {
                    return
                }

                root.deleteRequestInFlight = false

                if (error !== "") {
                    console.log(
                        "ASTRO: Message deletion failed:",
                        error
                    )
                    messageComposer.statusText = error
                    return
                }

                // Remove the deleted event from the currently displayed timeline.
                for (
                    var messageIndex = messageModel.count - 1;
                    messageIndex >= 0;
                    messageIndex--
                ) {
                    if (messageModel.get(messageIndex).eventId === eventId) {
                        messageModel.remove(messageIndex)
                        break
                    }
                }

                root.deleteConfirmationVisible = false
                root.pendingDeleteRoomId = ""
                root.pendingDeleteEventId = ""
                root.pendingDeleteBody = ""
                messageComposer.statusText = ""
                return
            }

            if (roomId !== root.roomId ||
                eventId !== root.composerContextEventId) {
                return
            }

            if (action !== "reply" && action !== "edit")
                return

            messageComposer.sending = false

            if (error !== "") {
                console.log(
                    "ASTRO: Message " + action + " failed:",
                    error
                )
                messageComposer.statusText = error
                return
            }

            messageComposer.clearInput()
            messageComposer.contextMode = ""
            messageComposer.contextLabel = ""
            root.composerContextEventId = ""
            messageComposer.statusText = ""
        }


        onMatrixAttachmentProgress: {
            var details = root.attachmentRequests[requestKey]

            if (!details ||
                details.roomId !== root.roomId ||
                total <= 0) {
                return
            }

            var percent = Math.min(
                100,
                Math.floor(current * 100 / total)
            )

            messageComposer.statusText =
                qsTranslate("RoomView", "Uploading ") + details.fileName +
                " (" + percent + "%)"
        }

        onMatrixAttachmentSent: {
            var details = root.attachmentRequests[requestKey]

            if (!details)
                return

            var requests = Object.assign(
                {},
                root.attachmentRequests
            )

            delete requests[requestKey]
            root.attachmentRequests = requests

            root.attachmentCompletedCount++

            if (error === "") {
                root.attachmentSuccessfulCount++

                if (details.isVoice) {
                    messageComposer.voiceRecordingFileUrl = ""
                    messageComposer.voiceRecordingDurationMs = 0
                    messageComposer.voiceRecordingElapsedMs = 0
                    root.voiceRecordingRoomId = ""
                }

                console.log(
                    "ASTRO: Attachment sent:",
                    details.fileName,
                    eventId
                )
            } else {
                root.attachmentLastError =
                    details.fileName + ": " + error

                console.warn(
                    "ASTRO: Attachment upload failed:",
                    root.attachmentLastError
                )
            }

            if (details.roomId === root.roomId &&
                root.attachmentCompletedCount <
                    root.attachmentPendingCount) {
                messageComposer.statusText =
                    qsTranslate("RoomView", "Uploaded ") +
                    root.attachmentCompletedCount +
                    " of " +
                    root.attachmentPendingCount +
                    " attachments…"
            }

            if (root.attachmentCompletedCount >=
                root.attachmentPendingCount) {

                var batchRoomId = root.attachmentBatchRoomId

                root.attachmentBatchActive = false
                messageComposer.attachmentBusy = false

                if (batchRoomId === root.roomId) {
                    if (root.attachmentSuccessfulCount ===
                        root.attachmentPendingCount) {
                        messageComposer.clearInput()
                        messageComposer.statusText = ""
                    } else {
                        messageComposer.statusText =
                            root.attachmentSuccessfulCount +
                            " of " +
                            root.attachmentPendingCount +
                            " attachments sent. " +
                            root.attachmentLastError
                    }
                }

                root.finishAttachmentTransfer()
            }
        }
    }

    Connections {
        target: roomMedia

        onImageReady: {
            if (targetRoomId !== root.roomId)
                return

            for (var i = 0; i < messageModel.count; i++) {
                if (messageModel.get(i).eventId === eventId) {
                    messageModel.setProperty(i, "imageUrl", dataUrl)
                    break
                }
            }
        }

        onThumbnailReady: {
            if (targetRoomId !== root.roomId)
                return

            for (var i = 0; i < messageModel.count; i++) {
                if (messageModel.get(i).eventId === eventId) {
                    messageModel.setProperty(i, "videoThumbnailUrl", dataUrl)
                    break
                }
            }
        }
    }

    // =====================================
    // Smooth scroll animation
    // =====================================

    NumberAnimation {
        id: bottomScrollAnimation

        target: messageList
        property: "contentY"

        duration: 250
        easing.type: Easing.OutCubic
    }

    Timer {
        id: bottomScrollSettleTimer
        interval: 80
        repeat: true

        onTriggered: {
            if (timelineScroll.strategy !== timelineScroll.strategyFollowing ||
                    root.roomId !== timelineScroll.bottomScrollRoomId ||
                    timelineScroll.userScrollSerial !== timelineScroll.bottomScrollUserSerial ||
                    messageModel.count === 0) {
                stop()
                return
            }

            timelineScroll.bottomScrollAttempts++
            messageList.positionViewAtEnd()

            var currentHeight = messageList.contentHeight
            var bottomPosition = Math.max(
                0, currentHeight - messageList.height
            )
            var atEnd = messageList.atYEnd ||
                messageList.contentY >= bottomPosition - 1

            if (atEnd &&
                    Math.abs(currentHeight -
                             timelineScroll.bottomScrollLastContentHeight) < 0.5) {
                timelineScroll.bottomScrollStablePasses++
            } else {
                timelineScroll.bottomScrollStablePasses = 0
            }
            timelineScroll.bottomScrollLastContentHeight = currentHeight

            root.updateBottomState()
            if (timelineScroll.bottomScrollStablePasses >= 2 ||
                    timelineScroll.bottomScrollAttempts >= 20)
                stop()
        }
    }

    // =====================================
    // Main conversation
    // =====================================

    Rectangle {
        id: conversation

        anchors.fill: parent
        color: root.themeManager ? root.themeManager.values["background.page"] : "#101820"


        Item {
            anchors.fill: parent
            clip: true

            Column {
                id: conversationContent

                anchors {
                    fill: parent

                    // Keep the composer above the Ubuntu Touch keyboard.
                    bottomMargin: Qt.inputMethod.visible
                                ? Qt.inputMethod.keyboardRectangle.height
                                : 0
                }

                spacing: 0

                // =====================================
                // Conversation header
                // =====================================

                Rectangle {
                    width: parent.width
                    height: units.gu(8)

                    color: root.themeManager ? root.themeManager.values["header.background"] : "#1B2935"
                    z: 10

                    // Back button on narrow layouts.
                    Rectangle {
                        anchors {
                            left: parent.left
                            leftMargin: units.gu(2)
                            verticalCenter: parent.verticalCenter
                        }

                        width: units.gu(5)
                        height: units.gu(5)

                        radius: units.gu(2.5)
                        color: root.themeManager ? root.themeManager.values["background.surface_raised"] : "#223342"

                        visible: !root.wideLayout

                        Text {

                            font.family: root.themeFontFamily
                            anchors.centerIn: parent

                            text: "‹"
                            color: root.themeManager ? root.themeManager.values["text.primary"] : "white"

                            font.pixelSize: units.gu(3 * root.themeTextScale)
                        }

                        MouseArea {
                            anchors.fill: parent

                            onClicked: {
                                console.log(
                                    "[AstroVideoDiag] Back button clicked",
                                    "visible:", root.visible,
                                    "activeKey:", root.activeVideoKey,
                                    "playbackState:",
                                    root.roomSharedVideoPlayer
                                        ? root.roomSharedVideoPlayer.playbackState
                                        : "unavailable"
                                )

                                messageComposer.dismissKeyboard()
                                root.stopSharedVideo()
                                root.backRequested()
                            }
                        }
                    }

                    Rectangle {
                        id: conversationAvatar

                        anchors {
                            left: parent.left
                            leftMargin: root.wideLayout
                                        ? units.gu(2)
                                        : units.gu(9)
                            verticalCenter: parent.verticalCenter
                        }

                        width: units.gu(5)
                        height: units.gu(5)
                        radius: root.avatarRadius(width)

                        color: root.themeManager ? root.themeManager.values["navigation.avatar_background"] : root.avatarFallbackColour
                        clip: true

                        Text {

                            font.family: root.themeFontFamily
                            anchors.centerIn: parent
                            text: root.roomName.length > 0
                                ? root.roomName.charAt(0).toUpperCase()
                                : "#"
                            color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                            font.pixelSize: units.gu(2.5 * root.themeTextScale)
                            font.bold: true
                            visible: conversationAvatarImage.status !== Image.Ready
                        }

                        Image {
                            id: conversationAvatarImage
                            anchors.fill: parent

                            source: root.avatarUrl
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            visible: status === Image.Ready
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                messageComposer.dismissKeyboard()
                                root.roomInformationRequested()
                            }
                        }
                    }

                    Text {
                        anchors {
                            left: conversationAvatar.right
                            leftMargin: units.gu(2)
                            verticalCenter: parent.verticalCenter
                            right: roomEncryptionLock.left
                            rightMargin: units.gu(1)
                        }

                        text: root.roomName
                        font.family: root.themeHeadingFontFamily
                        color: root.themeManager ? root.themeManager.values["header.text"] : "white"

                        font.pixelSize: units.gu(2 * root.themeTextScale)
                        font.bold: true

                        elide: Text.ElideRight
                    }

                    // A persistent lock marks rooms whose Matrix state
                    // confirms end-to-end encryption.
                    Text {
                        font.family: root.themeFontFamily
                        id: roomEncryptionLock
                        anchors {
                            right: callButton.left
                            rightMargin: units.gu(1.5)
                            verticalCenter: parent.verticalCenter
                        }
                        visible: root.isEncrypted
                        text: "🔒"
                        color: (root.themeManager ? root.themeManager.values["call.success_bright"] : "#8CF0AD")
                        font.pixelSize: units.gu(2.2 * root.themeTextScale)
                        verticalAlignment: Text.AlignVCenter
                    }

                    // A red glow marks this room when the logged-in
                    // Matrix user is currently joined to its call.
                    DropShadow {
                        anchors.fill: callButton
                        source: callButton
                        horizontalOffset: 0
                        verticalOffset: 0
                        radius: 12
                        samples: 25
                        spread: 0.18
                        color: (root.themeManager ? root.themeManager.values["call.success_bright"] : "#55F28A")
                        opacity: root.rtcCallState.joinedByMe === true ? 0.78 : 0
                        visible: opacity > 0
                        z: 9
                    }

                    // Open message search for this room.
                    Rectangle {
                        id: roomSearchButton
                        anchors {
                            right: roomMenuButton.left
                            rightMargin: units.gu(1)
                            verticalCenter: parent.verticalCenter
                        }
                        width: units.gu(5)
                        height: units.gu(5)
                        radius: root.avatarRadius(width)
                        color: roomSearchMouse.pressed
                               ? (root.themeManager ? root.themeManager.values["chat.control_hover"] : "#40596B")
                               : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: "⌕"
                            color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                            font.pixelSize: units.gu(3.2 * root.themeTextScale)
                        }
                        MouseArea {
                            id: roomSearchMouse
                            anchors.fill: parent
                            onClicked: {
                                root.roomMenuVisible = false
                                root.roomSearchVisible = !root.roomSearchVisible
                                if (!root.roomSearchVisible)
                                    root.clearRoomSearch()
                            }
                        }
                    }

                    // Open the dedicated audio call page.
                    Rectangle {
                        id: callButton

                        anchors {
                            right: roomSearchButton.left
                            rightMargin: units.gu(1)
                            verticalCenter: parent.verticalCenter
                        }

                        width: units.gu(5)
                        height: units.gu(5)
                        radius: root.avatarRadius(width)

                        color: root.rtcCallState.joinedByMe === true
                               ? (callButtonMouse.pressed ? (root.themeManager ? root.themeManager.values["call.action_joined"] : "#258449") : (root.themeManager ? root.themeManager.values["call.success"] : "#2E9D58"))
                               : (callButtonMouse.pressed ? (root.themeManager ? root.themeManager.values["chat.control_hover"] : "#40596B") : "transparent")
                        border.width: root.rtcCallState.joinedByMe === true
                                      ? units.dp(1) : 0
                        border.color: (root.themeManager ? root.themeManager.values["call.success_bright"] : "#8CF0AD")

                        visible: root.roomId.length > 0

                        Text {

                            font.family: root.themeFontFamily
                            anchors.centerIn: parent
                            text: "📞"
                            color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                            font.pixelSize: units.gu(2.5 * root.themeTextScale)
                        }

                        MouseArea {
                            id: callButtonMouse
                            anchors.fill: parent

                            onClicked: {
                                root.callRequested(root.roomId, root.roomName)
                            }
                        }
                    }

                    // Room options button.
                    Rectangle {
                        id: roomMenuButton

                        anchors {
                            right: parent.right
                            rightMargin: units.gu(1)
                            verticalCenter: parent.verticalCenter
                        }

                        width: units.gu(5)
                        height: units.gu(5)
                        radius: units.gu(1)

                        color: roomMenuMouse.pressed
                               ? (root.themeManager ? root.themeManager.values["chat.control_hover"] : "#40596B") : "transparent"

                        Text {

                            font.family: root.themeFontFamily
                            anchors.centerIn: parent
                            text: "⋮"
                            color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                            font.pixelSize: units.gu(3 * root.themeTextScale)
                        }

                        MouseArea {
                            id: roomMenuMouse
                            anchors.fill: parent
                            enabled: !root.isLoadingInitial &&
                                     !root.isLoadingOlder

                            onClicked: {
                                root.roomMenuVisible =
                                    !root.roomMenuVisible
                            }
                        }
                    }

                    // Room options dropdown.
                    Rectangle {
                        id: roomOptionsMenu

                        anchors {
                            right: parent.right
                            rightMargin: units.gu(1)
                            top: parent.bottom
                        }

                        width: units.gu(27)
                        height: units.gu(16)

                        radius: units.gu(1.5)
                        color: (root.themeManager ? root.themeManager.values["chat.control_background"] : "#354B5B")
                        border.color: (root.themeManager ? root.themeManager.values["chat.control_border"] : "#587184")

                        visible: root.roomMenuVisible
                        z: 100

                        Rectangle {
                            anchors {
                                left: parent.left
                                right: parent.right
                                top: parent.top
                                leftMargin: units.gu(0.5)
                                rightMargin: units.gu(0.5)
                                topMargin: units.gu(0.5)
                            }
                            height: units.gu(5)
                            radius: units.gu(1)
                            color: readReceiptsMouse.pressed ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82") : "transparent"
                            Text {
                                font.family: root.themeFontFamily
                                anchors {
                                    left: parent.left
                                    leftMargin: units.gu(2)
                                    verticalCenter: parent.verticalCenter
                                    verticalCenterOffset: -units.gu(0.7)
                                }
                                text: qsTranslate("RoomView", "Send read receipts")
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.pixelSize: units.gu(1.8 * root.themeTextScale)
                            }
                            Text {
                                font.family: root.themeFontFamily
                                anchors {
                                    left: parent.left
                                    leftMargin: units.gu(2)
                                    verticalCenter: parent.verticalCenter
                                    verticalCenterOffset: units.gu(1.0)
                                }
                                text: qsTranslate("RoomView", "Off uses private receipts")
                                color: root.themeManager ? root.themeManager.values["text.secondary"] : "#AAB7C2"
                                font.pixelSize: units.gu(1.25 * root.themeTextScale)
                            }
                            Text {
                                font.family: root.themeFontFamily
                                anchors {
                                    right: parent.right
                                    rightMargin: units.gu(2)
                                    verticalCenter: parent.verticalCenter
                                }
                                text: root.sendReadReceiptsEnabled ? "On" : "Off"
                                color: root.sendReadReceiptsEnabled
                                       ? (root.themeManager && root.themeManager.values &&
                                            root.themeManager.values["status_success"]
                                            ? root.themeManager.values["status_success"]
                                            : (root.themeManager && root.themeManager.values &&
                                               root.themeManager.values["call.status_success"]
                                               ? root.themeManager.values["call.status_success"] : "#75C995"))
                                       : (root.themeManager ? root.themeManager.values["text.secondary"] : "#AAB7C2")
                                font.pixelSize: units.gu(1.7 * root.themeTextScale)
                            }
                            MouseArea { id: readReceiptsMouse; anchors.fill: parent; onClicked: root.toggleReadReceiptPreference() }
                        }

                        Rectangle {
                            anchors {
                                left: parent.left
                                right: parent.right
                                top: parent.top
                                leftMargin: units.gu(0.5)
                                rightMargin: units.gu(0.5)
                                topMargin: units.gu(5.5)
                            }
                            height: units.gu(5)
                            radius: units.gu(1)
                            color: refreshTimelineMouse.pressed
                                   ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82")
                                   : "transparent"
                            opacity: root.isLoadingInitial ||
                                     root.isLoadingOlder ? 0.5 : 1

                            Text {
                                font.family: root.themeFontFamily
                                anchors {
                                    left: parent.left
                                    leftMargin: units.gu(2)
                                    verticalCenter: parent.verticalCenter
                                }
                                text: qsTranslate("RoomView", "Refresh timeline")
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.pixelSize: units.gu(1.8 * root.themeTextScale)
                            }

                            MouseArea {
                                id: refreshTimelineMouse
                                anchors.fill: parent
                                enabled: !root.isLoadingInitial &&
                                         !root.isLoadingOlder
                                onClicked: root.refreshTimeline()
                            }
                        }

                        Rectangle {
                            anchors {
                                left: parent.left
                                right: parent.right
                                top: parent.top
                                topMargin: units.gu(10.5)
                                leftMargin: units.gu(0.5)
                                rightMargin: units.gu(0.5)
                            }
                            height: units.gu(5)
                            radius: units.gu(1)
                            color: leaveRoomMouse.pressed
                                   ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82")
                                   : "transparent"
                            opacity: root.leavingRoom ? 0.5 : 1

                            Text {
                                font.family: root.themeFontFamily
                                anchors {
                                    left: parent.left
                                    leftMargin: units.gu(2)
                                    verticalCenter: parent.verticalCenter
                                }
                                text: root.leavingRoom ? qsTranslate("RoomView", "Leaving chat…") : qsTranslate("RoomView", "Leave chat")
                                color: root.themeManager && root.themeManager.values["status_error"]
                                       ? root.themeManager.values["status_error"]
                                       : "#FF8585"
                                font.pixelSize: units.gu(1.8 * root.themeTextScale)
                            }

                            MouseArea {
                                id: leaveRoomMouse
                                anchors.fill: parent
                                enabled: !root.leavingRoom
                                onClicked: root.leaveRoom()
                            }
                        }
                    }
                }

                // Search controls stay within the room, above its timeline.
                Rectangle {
                    id: roomSearchPanel
                    width: parent.width
                    height: root.roomSearchVisible ? units.gu(10) : 0
                    visible: root.roomSearchVisible
                    clip: true
                    color: root.themeManager ? root.themeManager.values["background.surface"] : "#172530"

                    Row {
                        anchors.fill: parent
                        anchors.margins: units.gu(1)
                        spacing: units.gu(1)

                        Rectangle {
                            width: parent.width - units.gu(18)
                            height: units.gu(5)
                            radius: units.gu(1)
                            color: root.themeManager ? root.themeManager.values["background.surface_raised"] : "#223342"
                            border.color: root.themeManager ? root.themeManager.values["chat.control_border"] : "#587184"

                            QQC2.TextField {
                                id: roomSearchInput
                                anchors {
                                    fill: parent
                                }
                                verticalAlignment: TextInput.AlignVCenter
                                leftPadding: units.gu(1.5)
                                rightPadding: units.gu(1.5)
                                topPadding: 0
                                bottomPadding: 0
                                background: Item {}
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                selectedTextColor: "white"
                                selectionColor: root.themeManager ? root.themeManager.values["accent"] : "#3978B8"
                                font.pixelSize: units.gu(1.7 * root.themeTextScale)
                                font.family: root.themeFontFamily
                                clip: true
                                focus: root.roomSearchVisible
                                selectByMouse: true
                                placeholderText: qsTranslate("RoomView", "Search messages")
                                placeholderTextColor: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"
                                onAccepted: root.startRoomSearch(text)
                            }
                        }

                        Rectangle {
                            width: units.gu(5)
                            height: units.gu(5)
                            radius: units.gu(1)
                            color: searchGoMouse.pressed
                                   ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82")
                                   : (root.themeManager ? root.themeManager.values["background.surface_raised"] : "#223342")
                            Text {
                                anchors.centerIn: parent
                                text: "⌕"
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.pixelSize: units.gu(2.4)
                            }
                            MouseArea {
                                id: searchGoMouse
                                anchors.fill: parent
                                onClicked: {
                                    root.startRoomSearch(roomSearchInput.text)
                                    roomSearchInput.focus = true
                                }
                            }
                        }

                        Rectangle {
                            width: units.gu(5)
                            height: units.gu(5)
                            radius: units.gu(1)
                            color: searchCloseMouse.pressed
                                   ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82")
                                   : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: "×"
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.pixelSize: units.gu(2.5)
                            }
                            MouseArea {
                                id: searchCloseMouse
                                anchors.fill: parent
                                onClicked: {
                                    root.roomSearchVisible = false
                                    root.clearRoomSearch()
                                    root.selectedMessageEventId = ""
                                }
                            }
                        }
                    }

                    Text {
                        anchors {
                            left: parent.left
                            leftMargin: units.gu(1.5)
                            right: roomSearchNextButton.left
                            rightMargin: units.gu(1)
                            bottom: parent.bottom
                            bottomMargin: units.gu(0.4)
                        }
                        height: units.gu(3)
                        verticalAlignment: Text.AlignVCenter
                        text: {
                            var hasSelection = root.roomSearchCurrentIndex >= 0 &&
                                root.roomSearchResultCount > 0
                            var counter = hasSelection
                                ? (root.roomSearchCurrentIndex + 1) + " of " +
                                  root.roomSearchResultCount
                                : (root.roomSearchResultCount > 0
                                   ? root.roomSearchResultCount + " matches"
                                   : "")
                            if (root.roomSearchScanning) {
                                if (counter !== "")
                                    return counter + "  ·  Searching older history…"
                                return qsTranslate("RoomView", "Searching message history…")
                            }
                            return counter !== "" ? counter : root.roomSearchStatus
                        }
                        color: root.roomSearchScanning
                               ? (root.themeManager ? root.themeManager.values["components.accent"] : "#83B8E8")
                               : (root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5")
                        font.bold: root.roomSearchScanning
                        font.pixelSize: units.gu(1.3 * root.themeTextScale)
                        elide: Text.ElideRight
                    }

                    Rectangle {
                        id: roomSearchPreviousButton
                        anchors {
                            right: roomSearchNextButton.left
                            rightMargin: units.gu(0.5)
                            bottom: parent.bottom
                            bottomMargin: units.gu(0.5)
                        }
                        width: units.gu(4)
                        height: units.gu(3)
                        radius: units.gu(0.7)
                        color: roomSearchPreviousMouse.pressed
                               ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82")
                               : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: "↑"
                            color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                            font.pixelSize: units.gu(1.8)
                        }
                        MouseArea {
                            id: roomSearchPreviousMouse
                            anchors.fill: parent
                            enabled: root.roomSearchResultCount > 0
                            onClicked: root.moveRoomSearchResult(-1)
                        }
                    }

                    Rectangle {
                        id: roomSearchNextButton
                        anchors {
                            right: parent.right
                            rightMargin: units.gu(1)
                            bottom: parent.bottom
                            bottomMargin: units.gu(0.5)
                        }
                        width: units.gu(4)
                        height: units.gu(3)
                        radius: units.gu(0.7)
                        color: roomSearchNextMouse.pressed
                               ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82")
                               : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: "↓"
                            color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                            font.pixelSize: units.gu(1.8)
                        }
                        MouseArea {
                            id: roomSearchNextMouse
                            anchors.fill: parent
                            enabled: root.roomSearchResultCount > 0
                            onClicked: root.moveRoomSearchResult(1)
                        }
                    }
                }

                // MatrixRTC participant strip and expandable list.
                RtcParticipants {
                    id: rtcParticipants
                    themeManager: root.themeManager
                    width: parent.width
                    memberships: root.rtcMemberships
                    avatarCache: root.senderAvatarCache
                    backend: root.backend
                    roomId: root.roomId
                    callState: root.rtcCallState
                    onJoinCallRequested: {
                        root.joinCallRequested(root.roomId, root.roomName)
                    }
                }

                // =====================================
                // Message history
                // =====================================

                Item {
                    width: parent.width

                    height: parent.height -
                            units.gu(8) -
                            roomSearchPanel.height -
                            rtcParticipants.height -
                            messageComposer.height

                    ListView {
                        id: messageList

                        anchors.fill: parent
                        model: messageModel
                        // Prevent overshoot beyond the first or last message.
                        boundsBehavior: Flickable.StopAtBounds
                        // Prepare one viewport of delegates ahead of the visible
                        // area so fast flicks do not create every message row
                        // synchronously as it enters the viewport.
                        cacheBuffer: height
                        // Keep the active search match inside a narrow central
                        // viewport band. Unlike a one-shot positionViewAtIndex(),
                        // this remains valid when delegates resize or the model
                        // inserts/removes the transient row used for navigation.
                        currentIndex: root.roomSearchSessionActive
                                      ? root.findRoomMessageIndex(root.selectedMessageEventId)
                                      : -1
                        highlightFollowsCurrentItem: true
                        preferredHighlightBegin: height * 0.4
                        preferredHighlightEnd: height * 0.6
                        highlightRangeMode: root.roomSearchSessionActive
                                            ? ListView.StrictlyEnforceRange
                                            : ListView.NoHighlightRange
                        delegate: Item {
                                    id: messageDelegate

                                    property string messageSelectionId:
                                        model.eventId !== ""
                                        ? model.eventId
                                        : "message-" + index

                                    function clearMessageSelection() {
                                        messageBubbleItem.clearTextSelection()
                                    }

                                    width: messageList.width
                                    height: messageDelegateColumn.height

                                    // ListView delegates are sibling items. A high
                                    // z on MessageBubble alone cannot raise its
                                    // action tray above neighbouring delegates;
                                    // raise the entire active row in the content
                                    // item's stacking order while its menu is open.
                                    z: root.openMessageActionsId !== "" &&
                                       root.openMessageActionsId === messageDelegate.messageSelectionId
                                       ? 1000 : 0

                                    // A message can resize after it has entered
                                    // the model (formatted text, media metadata,
                                    // reactions, etc.). If that happens entirely
                                    // above the viewport, compensate contentY by
                                    // the same height delta so the visible anchor
                                    // stays at the same screen position.
                                    property real previousMeasuredHeight: 0

                                    Component.onCompleted: {
                                        previousMeasuredHeight = height
                                    }

                                    onHeightChanged: {
                                        var oldHeight = previousMeasuredHeight
                                        previousMeasuredHeight = height
                                        if (oldHeight <= 0)
                                            return

                                        var heightDelta = height - oldHeight
                                        if (Math.abs(heightDelta) < 0.5)
                                            return

                                        // When following the newest messages,
                                        // the ListView's bottom-follow logic owns
                                        // content growth. Do not apply a second
                                        // correction in that case.
                                        if (timelineScroll.followLatestMessages &&
                                                timelineScroll.isAtBottom)
                                            return

                                        // A direct anchor restore owns viewport
                                        // positioning until its target delegate
                                        // has been measured. Avoid applying a
                                        // second, competing height correction.
                                        if (!timelineScroll.canCompensateDelegateHeight(
                                                    messageList.moving
                                                ) ||
                                                timelineScroll.timelineAnchorRestorePending)
                                            return

                                        // Only rows wholly above the viewport can
                                        // move the visible content when they
                                        // change height. A partially visible row
                                        // keeps its own top edge fixed.
                                        if (messageDelegate.y + oldHeight <=
                                                messageList.contentY + 1) {
                                            messageList.contentY = Math.max(
                                                0,
                                                messageList.contentY + heightDelta
                                            )
                                        }
                                    }

                                    Column {
                                        id: messageDelegateColumn

                                        width: parent.width
                                        spacing: units.gu(0.5)

                                        Item {
                                            width: parent.width
                                            height: visible ? units.gu(4.5) : 0
                                            visible: index === 0 ||
                                                messageModel.get(index - 1).dateKey !== model.dateKey

                                            Row {
                                                anchors.fill: parent
                                                anchors.leftMargin: units.gu(2)
                                                anchors.rightMargin: units.gu(2)
                                                spacing: units.gu(1)

                                                Rectangle {
                                                    width: Math.max(units.gu(2),
                                                        (parent.width - datePill.width - units.gu(2)) / 2)
                                                    height: units.gu(0.12)
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    color: root.themeManager
                                                        ? root.themeManager.values["components.border"]
                                                        : "#405362"
                                                }

                                                Rectangle {
                                                    id: datePill
                                                    width: dateLabel.implicitWidth + units.gu(3)
                                                    height: units.gu(3)
                                                    radius: height / 2
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    color: root.themeManager
                                                        ? root.themeManager.values["background.surface"]
                                                        : "#1B2935"
                                                    border.width: units.gu(0.1)
                                                    border.color: root.themeManager
                                                        ? root.themeManager.values["components.border"]
                                                        : "#405362"

                                                    Text {
                                                        id: dateLabel
                                                        anchors.centerIn: parent
                                                        text: model.dateLabel
                                                        color: root.themeManager
                                                            ? root.themeManager.values["text.secondary"]
                                                            : "#A8B7C5"
                                                        font.family: root.themeFontFamily
                                                        font.pixelSize: units.gu(1.4 * root.themeTextScale)
                                                        font.bold: true
                                                    }
                                                }

                                                Rectangle {
                                                    width: Math.max(units.gu(2),
                                                        (parent.width - datePill.width - units.gu(2)) / 2)
                                                    height: units.gu(0.12)
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    color: root.themeManager
                                                        ? root.themeManager.values["components.border"]
                                                        : "#405362"
                                                }
                                            }
                                        }

                                        RoomEventBubble {
                                            themeManager: root.themeManager
                                            width: messageList.width
                                            visible: model.msgtype === "m.room.event"
                                            body: model.body
                                            timestamp: model.timestamp
                                        }

                                        PollCard {
                                            width: messageList.width
                                            visible: model.msgtype === "m.poll"
                                            themeManager: root.themeManager
                                            backend: root.backend
                                            roomId: root.roomId
                                            eventId: model.eventId
                                            sender: model.senderDisplayName || model.sender
                                            timestamp: model.timestamp
                                            isOwn: model.isOwn === true
                                            pollJson: model.pollJson || ""
                                        }

                                        MessageBubble {
                                            id: messageBubbleItem
                                            themeManager: root.themeManager
                                            mediaPreferences: root.mediaPreferences

                                            visible: model.msgtype !== "m.room.event" && model.msgtype !== "m.poll"
                                            collapsed: model.msgtype === "m.room.event" || model.msgtype === "m.poll"

                                            width: messageList.width
                                            imageInViewport: messageDelegate.y + messageDelegate.height > messageList.contentY &&
                                                messageDelegate.y < messageList.contentY + messageList.height
                                            selectionId: messageDelegate.messageSelectionId
                                            actionTrayVisible: root.openMessageActionsId !== "" && root.openMessageActionsId === messageDelegate.messageSelectionId
                                            tapSelectionAllowed: root.selectedMessageEventId === "" || root.selectedMessageEventId === messageDelegate.messageSelectionId
                                            messageSelected: !messageBubbleItem.isImage && !messageBubbleItem.isVideo && root.selectedMessageEventId === messageDelegate.messageSelectionId

                                            onUserProfileRequested: {
                                                root.userProfileRequested(userId, displayName, avatarUrl)
                                            }

                                            onMessageActionTrayToggled: {
                                                root.openMessageActionsId = visible ? selectionId : ""
                                                root.activeMessageBubble = visible ? messageBubbleItem : null
                                            }

                                            onMessageActionRequested: {
                                                if (!model.eventId)
                                                    return

                                                root.openMessageActionsId = ""
                                                root.activeMessageBubble = null

                                                if (action === "reply") {
                                                    root.composerContextEventId = model.eventId
                                                    messageComposer.contextMode = "reply"

                                                    var replyName =
                                                        model.senderDisplayName ||
                                                        model.sender

                                                    messageComposer.contextLabel =
                                                        "replying to: " + replyName

                                                    messageComposer.forceActiveFocus()
                                                } else if (action === "edit") {
                                                    if (!model.isOwn ||
                                                        model.msgtype !== "m.text") {
                                                        return
                                                    }

                                                    root.composerContextEventId = model.eventId
                                                    messageComposer.contextMode = "edit"
                                                    messageComposer.contextLabel = "(edit)"
                                                    messageComposer.setInputText(model.body || "")
                                                } else if (action === "delete") {
                                                    if (!model.isOwn)
                                                        return

                                                    root.pendingDeleteRoomId = root.roomId
                                                    root.pendingDeleteEventId = model.eventId
                                                    root.pendingDeleteBody = model.body || ""
                                                    root.deleteRequestInFlight = false
                                                    root.deleteConfirmationVisible = true
                                                }
                                            }

                                            onReactionPickerRequested: {
                                                var anchor = messageBubbleItem.mapToItem(
                                                    root,
                                                    anchorX,
                                                    anchorY
                                                )

                                                root.reactionPickerEventId = eventId
                                                root.reactionPickerX = anchor.x
                                                root.reactionPickerY = anchor.y
                                                root.reactionPickerVisible = true
                                            }

                                            onReactionRequested: {
                                                if (root.backend) {
                                                    root.backend.toggleRoomReaction(
                                                        root.roomId,
                                                        eventId,
                                                        reactionKey
                                                    )
                                                }
                                            }

                                            onSelectionRequested: {
                                                root.handleMessageSelection(selectionId)
                                            }

                                            onSelectionCleared: {
                                                root.handleMessageSelectionCleared(selectionId)
                                            }

                                            onMessageTouched: {
                                                messageComposer.dismissKeyboard()
                                                 if (root.openMessageActionsId !== "" &&
                                                        root.openMessageActionsId !== selectionId) {
                                                    root.openMessageActionsId = ""
                                                    root.activeMessageBubble = null
                                                }
                                            }

                                            onMessageTapRequested: {
                                                root.handleMessageTap(selectionId, wasAllowed)
                                            }

                                            sender: model.sender
                                            senderDisplayName: model.senderDisplayName
                                            msgtype: model.msgtype
                                            avatarUrl: model.senderAvatarUrl
                                            showAvatar: !root.chatPreferences ||
                                                root.chatPreferences.messageAvatarDisplayMode === "all" ||
                                                (root.chatPreferences.messageAvatarDisplayMode !== "none" &&
                                                 ((!root.chatPreferences.groupConsecutiveMessages) ||
                                                  index === 0 ||
                                                  messageModel.get(index - 1).dateKey !== model.dateKey ||
                                                  messageModel.get(index - 1).sender !== model.sender ||
                                                  messageModel.get(index - 1).msgtype === "m.room.event" ||
                                                  model.msgtype === "m.room.event"))
                                            showSenderName: (!root.chatPreferences || !root.chatPreferences.groupConsecutiveMessages) ||
                                                index === 0 ||
                                                messageModel.get(index - 1).dateKey !== model.dateKey ||
                                                messageModel.get(index - 1).sender !== model.sender ||
                                                messageModel.get(index - 1).msgtype === "m.room.event" ||
                                                model.msgtype === "m.room.event"
                                            imageUrl: model.imageUrl
                                            isImage: model.msgtype === "m.image" ||
                                                model.msgtype === "m.sticker"
                                            isSticker: model.msgtype === "m.sticker"

                                            isVideo: model.msgtype === "m.video"
                                            isFile: model.msgtype === "m.file" || model.msgtype === "m.audio"
                                            isAudio: model.msgtype === "m.audio" ||
                                                String(model.mediaMimetype || "").toLowerCase().indexOf("audio/") === 0
                                            audioController: roomMedia
                                            audioEventId: model.eventId
                                            fileName: model.mediaFileName || model.body || "Attachment"
                                            fileMimeType: model.mediaMimetype || ""
                                            mediaSourceJson: model.mediaSourceJson || ""
                                            fileSize: model.mediaFileSize || 0
                                            backend: root.backend
                                            videoRequestKey: JSON.stringify([
                                                root.roomId,
                                                model.eventId
                                            ])
                                            videoMediaSourceJson: model.mediaSourceJson
                                            videoThumbnailUrl: model.videoThumbnailUrl
                                            videoMimeType: model.mediaMimetype
                                            fullscreenHost: fullscreenVideoOverlay
                                            sharedVideoPlayer: root.roomSharedVideoPlayer
                                            sharedVideoOutput: roomSharedVideoOutput
                                            sharedPlaybackKey: root.activeVideoKey

                                            onVideoPlaybackRequested: {
                                                root.playMessageVideo(
                                                    requestKey,
                                                    fileUrl,
                                                    outputHost,
                                                    owner
                                                )
                                            }

                                            onVideoPlaybackReleased: {
                                                root.releaseMessageVideo(
                                                    requestKey,
                                                    outputHost,
                                                    owner
                                                )
                                            }

                                            onVideoFullscreenRequested: {
                                                root.openFullscreenVideo(
                                                    output,
                                                    originalParent,
                                                    mediaPlayer,
                                                    downloadItem
                                                )
                                            }
                                            onExternalLinkRequested: root.externalLinkRequested(url)
                                            onImageClicked: {
                                                messageComposer.dismissKeyboard()
                                                 roomMedia.openImageViewer(
                                                    imageUrl,
                                                    model.eventId,
                                                    model.mediaSourceJson,
                                                    model.mediaMimetype,
                                                    model.body
                                                )
                                            }
                                            onAudioPlaybackRequested: {
                                                messageComposer.dismissKeyboard()
                                                try {
                                                    var audioSource = mediaSourceJson
                                                        ? JSON.parse(mediaSourceJson) : null
                                                    roomMedia.toggleAudio(eventId, audioSource, mimeType)
                                                } catch (audioError) {
                                                    console.log("ASTRO: Invalid audio media source:", audioError)
                                                }
                                            }
                                            onFileClicked: {
                                                messageComposer.dismissKeyboard()
                                                try {
                                                    var pdfSource = mediaSourceJson
                                                        ? JSON.parse(mediaSourceJson) : null
                                                    roomMedia.requestMessagePdf(
                                                        model.eventId, pdfSource,
                                                        fileName || model.body || "document.pdf"
                                                    )
                                                } catch (pdfError) {
                                                    console.log("ASTRO: Invalid PDF media source:", pdfError)
                                                }
                                            }

                                            onPasteRequested: {
                                                messageComposer.pasteFromClipboard()
                                            }

                                            body: model.body
                                            formattedBody: model.formattedBody || ""
                                            searchHighlight: root.roomSearchQuery
                                            searchResultSelected: root.roomSearchCurrentIndex >= 0 &&
                                                model.eventId === root.roomSearchResultAt(root.roomSearchCurrentIndex)
                                            timestamp: model.timestamp
                                            reactionsJson: model.reactionsJson
                                            readReceiptsJson: root.displayedReadReceiptsJson(index)

                                            isOwn: model.isOwn
                                            isEncrypted: model.isEncrypted
                                        }
                                    }
                                }

                        header: Component {
                            Item {
                                width: messageList.width
                                height: messageHeaderColumn.implicitHeight + units.gu(1)
                                Column {
                                    id: messageHeaderColumn
                                    width: parent.width
                                    spacing: units.gu(1)
                                    // =====================================
                            // Older-history loading indicator
                            // =====================================

                            Item {
                                width: parent.width

                                // Search pagination must not add/remove a
                                // header row above the visible messages: that
                                // changes every delegate's y-position on each
                                // page and produces a visible jump before the
                                // viewport anchor can be restored.
                                height: root.isLoadingOlder &&
                                        !root.roomSearchScanning
                                        ? units.gu(7)
                                        : 0

                                visible: root.isLoadingOlder &&
                                         !root.roomSearchScanning

                                LoadingIndicator {
                                    themeManager: root.themeManager
                                    anchors.fill: parent

                                    label: qsTranslate("RoomView", "Loading older messages…")
                                    spinnerSize: units.gu(3)
                                    labelSize: units.gu(1.5)

                                    active: root.isLoadingOlder
                                }
                            }

                            // Manual history loading. This is particularly
                            // useful when the initial five messages do not
                            // fill the screen and cannot be scrolled.
                            Rectangle {
                                width: parent.width
                                // Keep the manual pagination control out
                                // of the layout for the whole search scan.
                                // Toggling its height around each request moves
                                // the message repeater even when no messages
                                // above the viewport have changed.
                                height: root.hasMoreHistory &&
                                        !root.isLoadingOlder &&
                                        !root.roomSearchScanning
                                        ? units.gu(5)
                                        : 0

                                visible: root.hasMoreHistory &&
                                         !root.isLoadingOlder &&
                                         !root.roomSearchScanning

                                radius: units.gu(1)
                                color: root.themeManager ? root.themeManager.values["background.surface_raised"] : "#223342"

                                Text {

                                    font.family: root.themeFontFamily
                                    anchors.centerIn: parent
                                    text: qsTranslate("RoomView", "Load older messages")
                                    color: root.themeManager ? root.themeManager.values["text.primary"] : "#F4F6F8"
                                    font.pixelSize: units.gu(1.6 * root.themeTextScale)
                                }

                                MouseArea {
                                    anchors.fill: parent

                                    onClicked: {
                                        root.maybeLoadOlderMessages(true, true)
                                    }
                                }
                            }

                            Item {
                                width: parent.width
                                height: units.gu(2)
                            }

                            Text {

                                font.family: root.themeFontFamily
                                visible: messageModel.count === 0 &&
                                         !root.isLoadingInitial

                                width: parent.width

                                text: root.timelineLoadError !== ""
                                      ? "Couldn't load messages. Use the menu to retry."
                                      : qsTranslate("RoomView", "No messages to display")
                                color: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"

                                horizontalAlignment: Text.AlignHCenter
                                font.pixelSize: units.gu(1.8 * root.themeTextScale)
                            }

                            // =====================================
                            // Message list
                            // =====================================
                                }
                            }
                        }

                        footer: Component {
                            Item {
                                width: messageList.width
                                height: units.gu(3)
                            }
                        }

                        clip: true
                        maximumFlickVelocity: 2500
                        flickDeceleration: 1500
                        spacing: 0
                        // Keep one viewport of delegates ready ahead of the
                        // user's scroll position without retaining full history.

                        // Wheel/trackpad input does not reliably set
                        // Flickable.dragging or flicking. Invalidate deferred
                        // viewport restores as soon as a wheel gesture arrives.
                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: timelineScroll.userNavigationStarted()
                        }

                        QQC2.ScrollBar.vertical: QQC2.ScrollBar {
                            id: messageListScrollBar
                            policy: (root.desktopBuild || root.wideLayout)
                                    ? QQC2.ScrollBar.AlwaysOn
                                    : QQC2.ScrollBar.AlwaysOff
                            interactive: true
                            onPressedChanged: {
                                if (pressed)
                                    timelineScroll.userNavigationStarted()
                            }
                            width: units.dp(10)
                            z: 20
                            background: Rectangle {
                                implicitWidth: units.dp(10)
                                radius: width / 2
                                color: root.themeManager
                                       ? root.themeManager.values["scrollbar.track"]
                                       : "#26FFFFFF"
                            }
                            contentItem: Rectangle {
                                implicitWidth: units.dp(6)
                                radius: width / 2
                                color: (messageListScrollBar.hovered ||
                                        messageListScrollBar.pressed)
                                       ? (root.themeManager
                                          ? root.themeManager.values["scrollbar.thumb_hover"]
                                          : "#FFFFFF")
                                       : (root.themeManager
                                          ? root.themeManager.values["scrollbar.thumb"]
                                          : "#D0D0D0")
                            }
                        }

                        onContentYChanged: {
                            var currentContentY = messageList.contentY
                            var userDrivenScroll = messageList.dragging ||
                                messageList.flicking || messageListScrollBar.pressed

                            if (userDrivenScroll &&
                                    Math.abs(currentContentY -
                                             timelineScroll.previousObservedContentY) > 0.5) {
                                timelineScroll.userContentMoved(
                                    currentContentY, timelineScroll.previousObservedContentY
                                )
                                if (root.isLoadingOlder) {
                                    var movingAnchor = root.captureTimelineAnchor()
                                    if (movingAnchor) {
                                        root.pendingOlderAnchorEventId = movingAnchor.eventId
                                        root.pendingOlderAnchorOffset = movingAnchor.offset
                                        root.pendingOlderAnchorScrollSerial = timelineScroll.userScrollSerial
                                    }
                                }
                            }

                            if (userDrivenScroll &&
                                    currentContentY < timelineScroll.previousObservedContentY - 0.5)
                                timelineScroll.userScrolledTowardHistory = true

                            timelineScroll.previousObservedContentY = currentContentY
                            root.updateBottomState()

                            // Pagination is deferred until onMovementEnded.
                            // Starting a request mid-drag changes the model
                            // under the finger and can make ListView restore
                            // an earlier content position.
                        }
                        onHeightChanged: {
                            // A viewport resize must not fight an active drag or
                            // flick. The user may be deliberately reading history.
                            var shouldStayAtBottom = timelineScroll.followLatestMessages &&
                                !root.roomSearchSessionActive &&
                                timelineScroll.isAtBottom && !messageList.moving &&
                                !root.roomSearchScanning && !root.isLoadingOlder
                            var scrollSerialAtSchedule = timelineScroll.userScrollSerial
                            Qt.callLater(function() {
                                if (shouldStayAtBottom &&
                                        timelineScroll.userScrollSerial === scrollSerialAtSchedule &&
                                        timelineScroll.canFollowContentGrowth(
                                            messageList.moving,
                                            root.roomSearchSessionActive || root.roomSearchScanning,
                                            root.isLoadingOlder
                                        ) &&
                                        !bottomScrollSettleTimer.running) {
                                    messageList.positionViewAtEnd()
                                }
                                root.updateBottomState()
                            })
                        }
                        onContentHeightChanged: {
                            var oldHeight = timelineScroll.previousMessageContentHeight
                            var wasAtBottom = timelineScroll.followLatestMessages &&
                                !root.roomSearchSessionActive &&
                                oldHeight > 0 &&
                                messageList.contentHeight > oldHeight &&
                                messageList.contentY >= Math.max(
                                    0, oldHeight - messageList.height
                                ) - 1
                            timelineScroll.previousMessageContentHeight = messageList.contentHeight
                            if (timelineScroll.pendingInitialScroll && !root.isLoadingInitial) {
                                Qt.callLater(function() { root.finishInitialScroll() })
                            } else if (wasAtBottom &&
                                       timelineScroll.canFollowContentGrowth(
                                           messageList.moving,
                                           root.roomSearchSessionActive || root.roomSearchScanning,
                                           root.isLoadingOlder
                                       ) &&
                                       !bottomScrollSettleTimer.running) {
                                // Follow-latest is the only strategy allowed to
                                // react to content growth. An active settle timer
                                // retains exclusive viewport ownership.
                                messageList.positionViewAtEnd()
                                root.updateBottomState()
                            } else {
                                root.updateBottomState()
                            }
                        }
                        onDraggingChanged: {
                            if (messageList.dragging) {
                                // A fresh user drag may request one new page;
                                // content changes during this drag cannot retrigger it.
                                if (!root.isLoadingOlder)
                                    root.olderPaginationConsumedThisGesture = false
                                // Give the gesture exclusive ownership of
                                // viewport position and invalidate deferred work.
                                timelineScroll.userNavigationStarted()
                            }
                        }
                        onMovementEnded: {
                            timelineScroll.previousObservedContentY = messageList.contentY
                            root.updateBottomState()
                            if (!root.roomSearchSessionActive &&
                                    timelineScroll.isAtBottom &&
                                    messageList.contentY >= Math.max(
                                        0, messageList.contentHeight - messageList.height
                                    ) - 1) {
                                timelineScroll.userMovementEnded(true)
                            }

                            // Paginate only after a real upward gesture reaches
                            // the top. Model insertions, delegate remeasurement,
                            // and anchor restoration can no longer trigger a
                            // chain of automatic requests while contentY is zero.
                            var reachedHistoryEdge = timelineScroll.userScrolledTowardHistory &&
                                messageList.contentY <= units.gu(6)
                            timelineScroll.userScrolledTowardHistory = false
                            if (reachedHistoryEdge)
                                root.maybeLoadOlderMessages(true)
                        }

                        // Preserve the old blank-space tap behaviour without
                        // putting a full-size MouseArea over virtualised rows.
                        TapHandler {
                            onTapped: {
                                var index = messageList.indexAt(
                                    point.position.x,
                                    point.position.y + messageList.contentY
                                )
                                if (index >= 0)
                                    return

                                for (var i = 0; i < messageModel.count; i++) {
                                    var delegate = messageList.itemAtIndex(i)
                                    if (delegate)
                                        delegate.clearMessageSelection()
                                }
                                messageComposer.dismissKeyboard()
                            }
                        }
                    }
                    // =====================================
                    // Scroll-to-bottom button
                    // =====================================

                    Rectangle {
                        id: scrollBottomButton

                        anchors {
                            right: parent.right
                            bottom: parent.bottom
                            rightMargin: units.gu(2)
                            bottomMargin: units.gu(2)
                        }

                        width: units.gu(6)
                        height: units.gu(6)

                        radius: units.gu(3)

                        color: (root.themeManager ? root.themeManager.values["media.button_background"] : "#245B78")

                        visible: messageModel.count > 0 &&
                                 timelineScroll.showReturnToBottom &&
                                 !root.isLoadingInitial

                        z: 5

                        opacity: visible ? 1 : 0

                        Behavior on opacity {
                            NumberAnimation {
                                duration: 150
                            }
                        }

                        Text {

                            font.family: root.themeFontFamily
                            anchors.centerIn: parent

                            text: "↓"
                            color: root.themeManager ? root.themeManager.values["text.primary"] : "white"

                            font.pixelSize: units.gu(3 * root.themeTextScale)
                            font.bold: true
                        }

                        MouseArea {
                            anchors.fill: parent

                            onClicked: {
                                messageComposer.dismissKeyboard()
                                 root.scrollToBottom()
                            }
                        }
                    }

                    // =====================================
                    // Initial room-startup loading overlay
                    // =====================================

                    Rectangle {
                        anchors.fill: parent

                        z: 10

                        visible: root.isLoadingInitial
                        // This is a conversation loading surface, not a media
                        // viewer. Keep it aligned with the active app theme so
                        // switching rooms does not flash the dark media canvas.
                        color: root.themeManager ? root.themeManager.values["background.page"] : "#101820"

                        LoadingIndicator {
                            themeManager: root.themeManager
                            anchors.fill: parent

                            label: qsTranslate("RoomView", "Loading messages…")
                            spinnerSize: units.gu(5)
                            labelSize: units.gu(1.8)

                            active: root.isLoadingInitial
                        }
                    }
                }

                // =====================================
                // Message composer
                // =====================================

                MessageComposer {
                    id: messageComposer
                    themeManager: root.themeManager
                    gifSupportEnabled: root.gifSupportEnabled
                    typingText: root.typingIndicatorText()
                    roomMembers: root.roomMembers

                    width: parent.width

                    onTypingChanged: {
                        if (root.backend && root.typingRoomId !== "" &&
                                (!root.chatPreferences || root.chatPreferences.typingIndicatorsEnabled))
                            root.backend.setRoomTyping(root.typingRoomId, typing)
                    }

                    onContextCancelRequested: {
                        contextMode = ""
                        contextLabel = ""
                        root.composerContextEventId = ""
                        clearInput()
                    }

                    onSendRequested: {
                        if (root.roomId === "")
                            return

                        if (!root.backend || sending)
                            return

                        // Clear the previous failure only when the user retries.
                        statusText = ""
                        sending = true

                        if (contextMode === "edit") {
                            root.backend.editRoomMessage(
                                root.roomId,
                                root.composerContextEventId,
                                message
                            )
                        } else if (contextMode === "reply") {
                            root.backend.sendRoomReply(
                                root.roomId,
                                root.composerContextEventId,
                                message,
                                mentionUserIds || []
                            )
                        } else {
                            console.log(
                                "ASTRO: Sending message to room",
                                root.roomId
                            )

                            root.backend.sendRoomMessage(
                                root.roomId,
                                message,
                                mentionUserIds || []
                            )
                        }
                    }

                    onPollRequested: pollComposerDialog.open()

                    onAttachRequested: {
                        root.openAttachmentPicker(caption)
                    }
                    onVoiceRecordRequested: {
                        if (!root.backend || root.roomId === "")
                            return
                        root.voiceRecordingRoomId = root.roomId
                        messageComposer.stopTypingNotice()
                        messageComposer.attachmentMenuVisible = false
                        messageComposer.pasteVisible = false
                        messageComposer.statusText = ""
                        root.backend.startVoiceRecording()
                    }
                    onVoiceStopRequested: {
                        if (root.backend)
                            root.backend.stopVoiceRecording()
                    }
                    onVoiceDiscardRequested: root.discardVoiceRecording()
                    onVoiceSendRequested: root.sendVoiceRecording(fileUrl, durationMs)
                    onEmojiRequested: {
                        messageComposer.attachmentMenuVisible = false
                        messageComposer.pasteVisible = false
                        root.composerEmojiPickerVisible = true
                    }
                    onGifRequested: root.openGifPicker()
                }
            }
        }
    }

    // =====================================
    // =====================================
    // =====================================
    // =====================================
    // Attachment-menu outside-tap dismissal.
    // This overlay is at RoomView level, outside the clipped
    // conversation container.
    MouseArea {
        anchors.fill: parent
        z: 900

        visible: messageComposer.attachmentMenuVisible
        enabled: visible

        onClicked: {
            messageComposer.attachmentMenuVisible = false
        }
    }

    // Attachment submenu, rendered outside the clipped
    // conversation hierarchy.
    // Attachment submenu. File is functional; the other entries
    // are placeholders for later implementation.
    Rectangle {
        id: attachmentMenu

        x: Math.max(
            units.gu(1),
            Math.min(
                root.width - width - units.gu(1),
                messageComposer.attachmentButtonItem.mapToItem(
                    root, 0, 0
                ).x + messageComposer.attachmentButtonItem.width - width
            )
        )

        width: units.gu(27)
        height: units.gu(29.5)
        radius: units.gu(1.5)
        color: (root.themeManager ? root.themeManager.values["chat.control_background"] : "#354B5B")
        border.color: (root.themeManager ? root.themeManager.values["chat.control_border"] : "#587184")

        //complex but works...
        // Keep the known-good position, adjusting for the open keyboard.
        y: root.height
   - height
   - units.gu(2)
   - messageComposer.height
   - (Qt.inputMethod.visible
      ? Math.min(
            Qt.inputMethod.keyboardRectangle.height,
            root.height - messageComposer.height - height
        )
      : 0)

        visible: messageComposer.attachmentMenuVisible
        z: 901

        Column {
            anchors.fill: parent
            anchors.margins: units.gu(0.5)
            spacing: 0

            Rectangle {
                width: parent.width
                height: units.gu(5.5)
                radius: units.gu(1)
                color: pollOptionMouse.pressed
                    ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82")
                    : "transparent"

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: units.gu(1.5)
                    spacing: units.gu(1.5)

                    Text {
                        width: units.gu(3)
                        height: parent.height
                        text: "▤"
                        color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                        font.pixelSize: units.gu(2.1 * root.themeTextScale)
                        verticalAlignment: Text.AlignVCenter
                    }

                    Text {
                        height: parent.height
                        text: qsTranslate("RoomView", "Create poll")
                        color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                        font.family: root.themeFontFamily
                        font.pixelSize: units.gu(1.8 * root.themeTextScale)
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                MouseArea {
                    id: pollOptionMouse
                    anchors.fill: parent
                    enabled: !messageComposer.sending && !messageComposer.attachmentBusy
                    onClicked: {
                        messageComposer.attachmentMenuVisible = false
                        messageComposer.pasteVisible = false
                        pollComposerDialog.open()
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: units.gu(5.5)
                radius: units.gu(1)
                color: fileOptionMouse.pressed
                       ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82") : "transparent"

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: units.gu(1.5)
                    spacing: units.gu(1.5)

                    Text {

                        font.family: root.themeFontFamily
                        width: units.gu(3)
                        height: parent.height
                        text: "📎"
                        color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                        font.pixelSize: units.gu(2 * root.themeTextScale)
                        verticalAlignment: Text.AlignVCenter
                    }

                    Text {

                        font.family: root.themeFontFamily
                        height: parent.height
                        text: qsTranslate("RoomView", "File")
                        color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                        font.pixelSize: units.gu(1.8 * root.themeTextScale)
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                MouseArea {
                    id: fileOptionMouse
                    anchors.fill: parent
                    enabled: !messageComposer.sending && !messageComposer.attachmentBusy

                    onClicked: {
                        messageComposer.attachmentMenuVisible = false
                        messageComposer.attachRequested(
                            messageComposer.currentMessage().trim()
                        )
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: units.gu(5.5)
                radius: units.gu(1)
                color: emojiOptionMouse.pressed
                       ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82") : "transparent"

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: units.gu(1.5)
                    spacing: units.gu(1.5)

                    Text {

                        font.family: root.themeFontFamily
                        width: units.gu(3)
                        height: parent.height
                        text: "☺"
                        color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                        font.pixelSize: units.gu(2.2 * root.themeTextScale)
                        verticalAlignment: Text.AlignVCenter
                    }

                    Text {

                        font.family: root.themeFontFamily
                        height: parent.height
                        text: qsTranslate("RoomView", "Emoji")
                        color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                        font.pixelSize: units.gu(1.8 * root.themeTextScale)
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                MouseArea {
                    id: emojiOptionMouse
                    anchors.fill: parent
                    enabled: !messageComposer.sending &&
                             !messageComposer.attachmentBusy

                    onClicked: {
                        messageComposer.attachmentMenuVisible = false
                        messageComposer.pasteVisible = false
                        root.composerEmojiPickerVisible = true
                    }
                }
            }

            Rectangle {
                visible: root.gifSupportEnabled
                width: parent.width
                height: units.gu(5.5)
                radius: units.gu(1)
                color: gifOptionMouse.pressed ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82") : "transparent"

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: units.gu(1.5)
                    spacing: units.gu(1.5)

                    Text {

                        font.family: root.themeFontFamily
                        width: units.gu(3)
                        height: parent.height
                        text: "GIF"
                        color: root.themeManager ? root.themeManager.values["text.secondary"] : "#B8CBD8"
                        font.bold: true
                        font.pixelSize: units.gu(1.35 * root.themeTextScale)
                        verticalAlignment: Text.AlignVCenter
                    }

                    Text {

                        font.family: root.themeFontFamily
                        height: parent.height
                        text: qsTranslate("RoomView", "Find GIF")
                        color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                        font.pixelSize: units.gu(1.8 * root.themeTextScale)
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                MouseArea {
                    id: gifOptionMouse
                    anchors.fill: parent
                    enabled: !messageComposer.sending && !messageComposer.attachmentBusy
                    onClicked: {
                        messageComposer.attachmentMenuVisible = false
                        messageComposer.pasteVisible = false
                        root.openGifPicker()
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: units.gu(5.5)
                radius: units.gu(1)
                color: formattingOptionMouse.pressed
                    ? (root.themeManager
                        ? root.themeManager.values["chat.control_pressed"] : "#526E82")
                    : "transparent"

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: units.gu(1.5)
                    spacing: units.gu(1.5)
                    Text {
                        width: units.gu(3)
                        height: parent.height
                        text: qsTranslate("RoomView", "B")
                        font.bold: true
                        color: root.themeManager
                            ? root.themeManager.values["text.primary"] : "white"
                        font.pixelSize: units.gu(2.2)
                        verticalAlignment: Text.AlignVCenter
                    }
                    Text {
                        height: parent.height
                        text: qsTranslate("RoomView", "Show Formatting")
                        color: root.themeManager
                            ? root.themeManager.values["text.primary"] : "white"
                        font.pixelSize: units.gu(1.8)
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                MouseArea {
                    id: formattingOptionMouse
                    anchors.fill: parent
                    onClicked: {
                        messageComposer.attachmentMenuVisible = false
                        messageComposer.pasteVisible = false
                        messageComposer.formattingVisible =
                            !messageComposer.formattingVisible
                    }
                }
            }
        }
    }
    // Room media
    // =====================================

    Timer {
        id: fullscreenControlsTimer

        interval: 3500
        repeat: false

        onTriggered: {
            if (root.fullscreenVideoPlayer &&
                root.fullscreenVideoPlayer.playbackState ===
                    MediaPlayer.PlayingState) {
                root.fullscreenControlsVisible = false
            }
        }
    }

    Rectangle {
        id: fullscreenVideoOverlay

        anchors.fill: parent
        z: 2000
        visible: false
        color: (root.themeManager ? root.themeManager.values["media.background"] : "#080D12")

        MouseArea {
            anchors.fill: parent
            z: 1

            onDoubleClicked: root.closeFullscreenVideo()

            onClicked: {
                if (!root.fullscreenVideoPlayer)
                    return

                if (root.fullscreenVideoPlayer.playbackState ===
                        MediaPlayer.PlayingState) {
                    root.fullscreenVideoPlayer.pause()
                } else {
                    if (root.fullscreenVideoPlayer.status ===
                            MediaPlayer.EndOfMedia) {
                        root.fullscreenVideoPlayer.seek(0)
                    }

                    root.fullscreenVideoPlayer.play()
                }

                root.revealFullscreenControls()
            }
        }

        // Close button.
        Rectangle {
            anchors {
                top: parent.top
                right: parent.right
                margins: units.gu(2)
            }

            width: units.gu(6)
            height: units.gu(6)
            radius: width / 2
            z: 10
            color: (root.themeManager ? root.themeManager.values["media.control_background"] : "#BB263744")
            opacity: root.fullscreenControlsVisible ? 1 : 0

            Behavior on opacity {
                NumberAnimation { duration: 180 }
            }

            Text {

                font.family: root.themeFontFamily
                anchors.centerIn: parent
                text: "×"
                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                font.pixelSize: units.gu(4 * root.themeTextScale)
            }

            MouseArea {
                anchors.fill: parent
                onClicked: root.closeFullscreenVideo()
            }
        }

        // Playback controls and seek bar.
        Rectangle {
            id: fullscreenPlaybackControls

            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
                margins: units.gu(2)
            }

            height: units.gu(15)
            radius: units.gu(1)
            color: (root.themeManager ? root.themeManager.values["media.caption_background"] : "#DD101820")
            z: 5
            opacity: root.fullscreenControlsVisible ? 1 : 0
            visible: opacity > 0

            Behavior on opacity {
                NumberAnimation { duration: 180 }
            }

            Column {
                anchors.fill: parent
                anchors.margins: units.gu(1.5)
                spacing: units.gu(1)

                // Seek track.
                Item {
                    id: seekTrack

                    width: parent.width
                    height: units.gu(2)

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        height: units.gu(0.6)
                        radius: height / 2
                        color: (root.themeManager ? root.themeManager.values["media.progress_track"] : "#657580")
                    }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: root.fullscreenVideoPlayer &&
                               root.fullscreenVideoPlayer.duration > 0
                               ? parent.width *
                                 root.fullscreenVideoPlayer.position /
                                 root.fullscreenVideoPlayer.duration
                               : 0
                        height: units.gu(0.6)
                        radius: height / 2
                        color: (root.themeManager ? root.themeManager.values["media.accent"] : "#55B8E8")
                    }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        x: root.fullscreenVideoPlayer &&
                           root.fullscreenVideoPlayer.duration > 0
                           ? Math.max(0, Math.min(
                               parent.width - width,
                               parent.width *
                               root.fullscreenVideoPlayer.position /
                               root.fullscreenVideoPlayer.duration - width / 2
                             ))
                           : 0
                        width: units.gu(2)
                        height: units.gu(2)
                        radius: width / 2
                        color: (root.themeManager ? root.themeManager.values["media.control_text"] : "#FFFFFF")
                    }

                    MouseArea {
                        anchors.fill: parent
                        onPressed: {
                            root.seekFullscreenVideo(mouse.x, width)
                            root.revealFullscreenControls()
                        }
                        onPositionChanged: {
                            if (pressed) {
                                root.seekFullscreenVideo(mouse.x, width)
                                root.revealFullscreenControls()
                            }
                        }
                    }
                }

                Row {
                    width: parent.width
                    height: units.gu(7)
                    spacing: units.gu(1)

                    Rectangle {
                        width: units.gu(7)
                        height: units.gu(7)
                        radius: width / 2
                        color: (root.themeManager ? root.themeManager.values["media.control_background"] : "#BB263744")

                        Canvas {
                            anchors.centerIn: parent
                            width: units.gu(2)
                            height: units.gu(2.5)
                            visible: !root.fullscreenVideoPlayer ||
                                     root.fullscreenVideoPlayer.playbackState !==
                                         MediaPlayer.PlayingState

                            onPaint: {
                                var ctx = getContext("2d")
                                ctx.clearRect(0, 0, width, height)
                                ctx.fillStyle = (root.themeManager ? root.themeManager.values["media.control_text"] : "#FFFFFF")
                                ctx.beginPath()
                                ctx.moveTo(0, 0)
                                ctx.lineTo(width, height / 2)
                                ctx.lineTo(0, height)
                                ctx.closePath()
                                ctx.fill()
                            }
                        }

                        Text {

                            font.family: root.themeFontFamily
                            anchors.centerIn: parent
                            text: "Ⅱ"
                            color: (root.themeManager ? root.themeManager.values["media.control_text"] : "#FFFFFF")
                            font.pixelSize: units.gu(3 * root.themeTextScale)
                            visible: root.fullscreenVideoPlayer &&
                                     root.fullscreenVideoPlayer.playbackState ===
                                         MediaPlayer.PlayingState
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                if (!root.fullscreenVideoPlayer)
                                    return

                                if (root.fullscreenVideoPlayer.playbackState ===
                                    MediaPlayer.PlayingState) {
                                    root.fullscreenVideoPlayer.pause()
                                } else {
                                    if (root.fullscreenVideoPlayer.status ===
                                        MediaPlayer.EndOfMedia) {
                                        root.fullscreenVideoPlayer.seek(0)
                                    }

                                    root.fullscreenVideoPlayer.play()
                                }

                                root.revealFullscreenControls()
                            }
                        }
                    }

                    Text {

                        font.family: root.themeFontFamily
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.fullscreenVideoPlayer
                              ? root.formatVideoTime(
                                    root.fullscreenVideoPlayer.position
                                ) + " / " +
                                root.formatVideoTime(
                                    root.fullscreenVideoPlayer.duration
                                )
                              : "0:00 / 0:00"
                        color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                        font.pixelSize: units.gu(1.8 * root.themeTextScale)
                    }

                    Item {
                        width: Math.max(0, parent.width - units.gu(27))
                        height: 1
                    }

                    Rectangle {
                        width: units.gu(7)
                        height: units.gu(7)
                        radius: width / 2
                        color: (root.themeManager ? root.themeManager.values["media.button_background"] : "#245B78")

                        Text {

                            font.family: root.themeFontFamily
                            anchors.centerIn: parent
                            text: "↓"
                            color: root.themeManager ? root.themeManager.values["media.control_text"] : "#FFFFFF"
                            font.pixelSize: units.gu(3.5 * root.themeTextScale)
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: root.fullscreenVideoDownloadItem !== null &&
                                     !root.fullscreenVideoDownloadItem.exporting

                            onClicked: {
                                if (root.fullscreenVideoDownloadItem)
                                    root.fullscreenVideoDownloadItem.exportVideo()
                            }
                        }
                    }
                }
            }

        }
    }

    // Observe taps outside the composer without taking the pointer
    // grab from message delegates, controls, or the timeline. This also
    // dismisses the IME when the user taps an otherwise empty room background.
    TapHandler {
        acceptedButtons: Qt.LeftButton

        onTapped: {
            var point = messageComposer.mapFromItem(
                root, centroid.position.x, centroid.position.y
            )
            if (point.x < 0 || point.y < 0 ||
                    point.x > messageComposer.width ||
                    point.y > messageComposer.height) {
                messageComposer.dismissKeyboard()
            }
        }
    }

    MouseArea {
        id: dismissMessageActionsArea
        anchors.fill: parent
        z: 900
        visible: root.openMessageActionsId !== ""
        enabled: visible
        propagateComposedEvents: true

        onPressed: {
            var insideActiveMessage = false

            if (root.activeMessageBubble) {
                var point = root.activeMessageBubble.mapFromItem(
                    root, mouse.x, mouse.y
                )
                insideActiveMessage =
                    point.x >= 0 &&
                    point.y >= 0 &&
                    point.x <= root.activeMessageBubble.width &&
                    point.y <= root.activeMessageBubble.height
            }

            if (!insideActiveMessage) {
                root.openMessageActionsId = ""
                root.activeMessageBubble = null
            }

            mouse.accepted = false
        }

        onClicked: mouse.accepted = false
    }

    RoomMedia {
        id: roomMedia
        themeManager: root.themeManager

        anchors.fill: parent
        z: 1000

        backend: root.backend
        roomId: root.roomId
    }


    // Block gestures from reaching the timeline while a media viewer is open.
    // RoomMedia is deliberately stacked above this blocker so viewer controls
    // remain usable; message delegates and their swipe/reaction handlers do not.
    MouseArea {
        id: mediaViewerInputBlocker
        anchors.fill: parent
        z: 999
        visible: root.modalMediaViewerOpen
        enabled: visible
        preventStealing: true
        acceptedButtons: Qt.AllButtons
        onPressed: mouse.accepted = true
        onClicked: mouse.accepted = true
        onDoubleClicked: mouse.accepted = true
        onPressAndHold: mouse.accepted = true
        onWheel: wheel.accepted = true
    }


    // Room-wide reaction picker overlay. Kept outside the clipped message list.
    MouseArea {
        anchors.fill: parent
        z: 2999
        visible: root.reactionPickerVisible
        enabled: visible
        preventStealing: true

        onClicked: root.reactionPickerVisible = false
    }

    EmojiReactionPicker {
        id: roomEmojiReactionPicker
        themeManager: root.themeManager

        z: 3000
        visible: root.reactionPickerVisible

        x: Math.max(
            units.gu(1),
            Math.min(
                root.width - width - units.gu(1),
                root.reactionPickerX - width + units.gu(4)
            )
        )

        y: root.reactionPickerY >= height + units.gu(2)
           ? root.reactionPickerY - height - units.gu(1)
           : Math.min(
                 root.height - height - units.gu(1),
                 root.reactionPickerY + units.gu(5)
             )

        onReactionSelected: {
            root.reactionPickerVisible = false

            if (root.backend && root.reactionPickerEventId !== "") {
                root.backend.toggleRoomReaction(
                    root.roomId,
                    root.reactionPickerEventId,
                    reactionKey
                )
            }
        }

        onDismissed: root.reactionPickerVisible = false
    }

    // Composer emoji picker overlay.
    MouseArea {
        anchors.fill: parent
        z: 3100
        visible: root.composerEmojiPickerVisible
        enabled: visible
        preventStealing: true

        onClicked: root.composerEmojiPickerVisible = false
    }

    EmojiReactionPicker {
        id: composerEmojiPicker
        themeManager: root.themeManager

        pickerTitle: qsTranslate("RoomView", "Insert emoji")
        continuousInsertEnabled: true
        z: 3101
        visible: root.composerEmojiPickerVisible

        x: Math.max(
            units.gu(1),
            (root.width - width) / 2
        )

        y: Math.max(
            units.gu(1),
            root.height
                - height
                - units.gu(2)
                - messageComposer.height
                - (Qt.inputMethod.visible
                ? Math.min(
                        Qt.inputMethod.keyboardRectangle.height,
                        root.height - messageComposer.height - height
                    )
                : 0)
        )

        onReactionSelected: {
            root.composerEmojiPickerVisible = false
            messageComposer.insertEmoji(reactionKey)
        }

        onEmojiRepeatRequested: messageComposer.insertEmoji(emoji)

        onDismissed: root.composerEmojiPickerVisible = false
    }



    MouseArea {
        anchors.fill: parent
        z: 3200
        visible: root.composerGifPickerVisible
        enabled: visible
        preventStealing: true
        onClicked: root.composerGifPickerVisible = false
    }

    GifSearchPicker {
        id: composerGifPicker
        themeManager: root.themeManager
        mediaPreferences: root.mediaPreferences
        z: 3201
        visible: root.composerGifPickerVisible
        x: Math.max(units.gu(1), (root.width - width) / 2)
        y: Math.max(units.gu(1), root.height - height - units.gu(2) - messageComposer.height -
                    (Qt.inputMethod.visible ? Math.min(Qt.inputMethod.keyboardRectangle.height,
                    root.height - messageComposer.height - height) : 0))
        onGifSelected: root.selectOpenGif(url, title, attribution, mediaKind, allowNsfw)
        onDismissed: root.composerGifPickerVisible = false
    }

    Connections {
        target: root.backend
        onGifDownloadFinished: {
            if (requestKey !== root.pendingGifDownloadKey)
                return
            root.pendingGifDownloadKey = ""
            if (error !== "") {
                messageComposer.attachmentBusy = false
                messageComposer.statusText = error
                return
            }
            if (!fileUrl || root.pendingGifRoomId !== root.roomId) {
                messageComposer.attachmentBusy = false
                messageComposer.statusText = qsTranslate("RoomView", "GIF download cancelled because the room changed")
                return
            }
            // GIF inference is local and asynchronous. When adult content is
            // disabled, unsupported media (including GIFV/MP4) receives an
            // "unknown" verdict and is not allowed through as if it were safe.
            if (!root.pendingGifAllowNsfw) {
                root.pendingGifClassificationKey = requestKey
                root.pendingGifLocalUrl = fileUrl
                messageComposer.statusText = qsTranslate("RoomView", "Checking animated media safety…")
                root.backend.classifyGifFile(requestKey, fileUrl)
                return
            }
            root.uploadPendingGif(fileUrl)
        }

        onGifClassificationFinished: {
            if (requestKey !== root.pendingGifClassificationKey)
                return
            root.pendingGifClassificationKey = ""
            var classifiedUrl = root.pendingGifLocalUrl
            root.pendingGifLocalUrl = ""
            if (status !== "safe") {
                messageComposer.attachmentBusy = false
                messageComposer.statusText = status === "unsafe"
                    ? qsTranslate("RoomView", "This animated media was blocked by the adult-content filter.")
                    : "Could not verify this GIF's safety; it was not sent. " + error
                return
            }
            if (!classifiedUrl || root.pendingGifRoomId !== root.roomId) {
                messageComposer.attachmentBusy = false
                messageComposer.statusText = qsTranslate("RoomView", "Animated media upload cancelled because the room changed")
                return
            }
            root.uploadPendingGif(classifiedUrl)
        }
    }

    // Ubuntu Touch uses Content Hub; Linux desktop uses the XDG portal chooser.
    Loader {
        id: ubuntuContentTransferLoader
        anchors.fill: parent
        active: !(BuildInfo.isDesktop)
        source: "Components/Rooms/UbuntuRoomContentTransfer.qml"
        z: 10000
        onLoaded: item.page = root
    }

    Connections {
        target: root.backend

        onDesktopFileDialogFinished: {
            if (requestId !== "room-attachments")
                return

            root.attachmentPickerOpen = false

            if (!accepted) {
                if (error !== "")
                    messageComposer.statusText = qsTranslate("RoomView", "Could not open file chooser: ") + error
                return
            }

            var selected = []
            for (var i = 0; i < fileUrls.length; ++i) {
                var url = String(fileUrls[i] || "")
                var path = url.split("/")
                var encodedName = path[path.length - 1] || ("Attachment " + (i + 1))
                var name = encodedName
                try {
                    name = decodeURIComponent(encodedName)
                } catch (decodeError) {
                    name = encodedName
                }
                selected.push({
                    "url": url,
                    "text": name
                })
            }

            if (selected.length > 0)
                root.startAttachmentUploads(selected)
        }
    }

    // =====================================
    // Leave room confirmation
    // =====================================

    Rectangle {
        id: leaveConfirmationOverlay
        anchors.fill: parent
        color: root.themeManager
               ? root.themeManager.values["overlay.scrim"]
               : "#99000000"
        visible: root.leaveConfirmationVisible
        z: 11999

        MouseArea {
            anchors.fill: parent
            onClicked: {
                // Keep taps on the backdrop from reaching the room.
            }
        }

        Rectangle {
            width: Math.min(parent.width - units.gu(4), units.gu(38))
            height: Math.min(parent.height - units.gu(4),
                             leaveDialogContent.implicitHeight + units.gu(4))
            anchors.centerIn: parent
            radius: units.gu(1.5)
            color: root.themeManager
                   ? root.themeManager.values["background.surface_raised"]
                   : "#263744"
            border.color: root.themeManager
                          ? root.themeManager.values["settings.dialog_border"]
                          : "#7890A2"

            Column {
                id: leaveDialogContent
                anchors.fill: parent
                anchors.margins: units.gu(2)
                spacing: units.gu(1.2)

                Text {
                    width: parent.width
                    text: qsTranslate("RoomView", "Leave chat?")
                    color: root.themeManager
                           ? root.themeManager.values["text.primary"]
                           : "white"
                    font.family: root.themeFontFamily
                    font.bold: true
                    font.pixelSize: units.gu(2.2 * root.themeTextScale)
                }

                Text {
                    width: parent.width
                    text: qsTranslate("RoomView", "Are you sure you want to leave ")
                          + (root.roomName !== "" ? root.roomName : qsTranslate("RoomView", "this chat"))
                          + qsTranslate("RoomView", "? You will no longer receive messages from this room.")
                    color: root.themeManager
                           ? root.themeManager.values["text.secondary"]
                           : "#A8B7C5"
                    font.family: root.themeFontFamily
                    font.pixelSize: units.gu(1.6 * root.themeTextScale)
                    wrapMode: Text.Wrap
                }

                Text {
                    width: parent.width
                    visible: root.roomLeaveError !== ""
                    text: root.roomLeaveError
                    color: root.themeManager && root.themeManager.values["status_error"]
                           ? root.themeManager.values["status_error"]
                           : "#FF8585"
                    font.family: root.themeFontFamily
                    font.pixelSize: units.gu(1.4 * root.themeTextScale)
                    wrapMode: Text.Wrap
                }

                Row {
                    width: parent.width
                    height: units.gu(4.5)
                    spacing: units.gu(1)

                    Rectangle {
                        width: (parent.width - units.gu(1)) / 2
                        height: parent.height
                        radius: units.gu(0.8)
                        color: cancelLeaveMouse.pressed
                               ? (root.themeManager
                                  ? root.themeManager.values["chat.control_pressed"]
                                  : "#526E82")
                               : (root.themeManager
                                  ? root.themeManager.values["chat.control_background"]
                                  : "#354957")

                        Text {
                            anchors.centerIn: parent
                            text: qsTranslate("RoomView", "Cancel")
                            color: root.themeManager
                                   ? root.themeManager.values["text.primary"]
                                   : "white"
                            font.family: root.themeFontFamily
                            font.pixelSize: units.gu(1.6 * root.themeTextScale)
                        }

                        MouseArea {
                            id: cancelLeaveMouse
                            anchors.fill: parent
                            onClicked: {
                                root.leaveConfirmationVisible = false
                                root.roomLeaveError = ""
                            }
                        }
                    }

                    Rectangle {
                        width: (parent.width - units.gu(1)) / 2
                        height: parent.height
                        radius: units.gu(0.8)
                        color: confirmLeaveMouse.pressed
                               ? (root.themeManager
                                  ? root.themeManager.values["chat.swipe_error"]
                                  : "#A34F55")
                               : (root.themeManager
                                  ? root.themeManager.values["chat.swipe_error_background"]
                                  : "#803D43")
                        opacity: root.leavingRoom ? 0.5 : 1

                        Text {
                            anchors.centerIn: parent
                            text: root.leavingRoom ? "Leaving…" : qsTranslate("RoomView", "Leave chat")
                            color: root.themeManager
                                   ? root.themeManager.values["text.primary"]
                                   : "white"
                            font.family: root.themeFontFamily
                            font.bold: true
                            font.pixelSize: units.gu(1.6 * root.themeTextScale)
                        }

                        MouseArea {
                            id: confirmLeaveMouse
                            anchors.fill: parent
                            enabled: !root.leavingRoom
                            onClicked: root.confirmLeaveRoom()
                        }
                    }
                }
            }
        }
    }

    // =====================================
    // Message deletion confirmation
    // =====================================

    Rectangle {
        id: deleteConfirmationOverlay

        anchors.fill: parent
        color: (root.themeManager ? root.themeManager.values["overlay.scrim"] : "#99000000")
        visible: root.deleteConfirmationVisible
        z: 12000

        MouseArea {
            anchors.fill: parent
            onClicked: {
                // Keep taps on the backdrop from reaching the room.
            }
        }

        Rectangle {
            width: Math.min(
                parent.width - units.gu(4),
                units.gu(38)
            )
            height: Math.min(parent.height - units.gu(4), deleteDialogContent.implicitHeight + units.gu(4))
            anchors.centerIn: parent

            radius: units.gu(1.5)
            color: root.themeManager ? root.themeManager.values["background.surface_raised"] : "#263744"
            border.color: (root.themeManager ? root.themeManager.values["settings.dialog_border"] : "#7890A2")

            Column {
                id: deleteDialogContent
                anchors.fill: parent
                anchors.margins: units.gu(2)
                spacing: units.gu(1.2)

                Text {

                    font.family: root.themeFontFamily
                    width: parent.width
                    text: qsTranslate("RoomView", "Delete message?")
                    color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                    font.bold: true
                    font.pixelSize: units.gu(2.2 * root.themeTextScale)
                }

                Text {

                    font.family: root.themeFontFamily
                    width: parent.width
                    height: units.gu(5.5)
                    text: root.pendingDeleteBody
                    color: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"
                    font.pixelSize: units.gu(1.6 * root.themeTextScale)
                    wrapMode: Text.Wrap
                    elide: Text.ElideRight
                    maximumLineCount: 4
                    verticalAlignment: Text.AlignTop
                }

                Text {

                    font.family: root.themeFontFamily
                    width: parent.width
                    text: qsTranslate("RoomView", "This will remove the message for room participants.")
                    color: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"
                    font.pixelSize: units.gu(1.4 * root.themeTextScale)
                    wrapMode: Text.Wrap
                }

                Item {
                    width: parent.width
                    height: units.gu(4.5)

                    Row {
                        width: parent.width
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: units.gu(1)

                        Rectangle {
                            width: (parent.width - units.gu(1)) / 2
                            height: units.gu(4.5)
                            radius: units.gu(0.8)
                            color: cancelDeleteMouse.pressed
                                   ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#526E82") : "#354957"

                            Text {

                                font.family: root.themeFontFamily
                                anchors.centerIn: parent
                                text: qsTranslate("RoomView", "Cancel")
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.pixelSize: units.gu(1.6 * root.themeTextScale)
                            }

                            MouseArea {
                                id: cancelDeleteMouse
                                anchors.fill: parent
                                enabled: !root.deleteRequestInFlight

                                onClicked: {

                                    root.deleteConfirmationVisible = false
                                    root.pendingDeleteRoomId = ""
                                    root.pendingDeleteEventId = ""
                                    root.pendingDeleteBody = ""
                                }
                            }
                        }

                        Rectangle {
                            width: (parent.width - units.gu(1)) / 2
                            height: units.gu(4.5)
                            radius: units.gu(0.8)
                            color: confirmDeleteMouse.pressed
                                   ? (root.themeManager ? root.themeManager.values["chat.swipe_error"] : "#A34F55") : (root.themeManager ? root.themeManager.values["chat.swipe_error_background"] : "#803D43")
                            opacity: root.deleteRequestInFlight ? 0.5 : 1

                            Text {

                                font.family: root.themeFontFamily
                                anchors.centerIn: parent
                                text: root.deleteRequestInFlight
                                      ? "Deleting…" : "Delete"
                                color: root.themeManager ? root.themeManager.values["text.primary"] : "white"
                                font.bold: true
                                font.pixelSize: units.gu(1.6 * root.themeTextScale)
                            }

                            MouseArea {
                                id: confirmDeleteMouse
                                anchors.fill: parent
                                enabled: !root.deleteRequestInFlight

                                onClicked: {
                                    if (!root.backend ||
                                        root.pendingDeleteRoomId === "" ||
                                        root.pendingDeleteEventId === "") {
                                        return
                                    }

                                    root.deleteRequestInFlight = true
                                    root.backend.redactRoomEvent(
                                        root.pendingDeleteRoomId,
                                        root.pendingDeleteEventId
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }


    PollComposer {
        id: pollComposerDialog
        themeManager: root.themeManager
        backend: root.backend
        roomId: root.roomId
        onPollCreated: {
            messageComposer.statusText = qsTranslate("RoomView", "Poll created")
        }
    }

}

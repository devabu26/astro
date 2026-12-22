import QtQuick 2.7
import QtMultimedia 5.8
import Lomiri.Components 1.3

Item {
    id: root


    // Boolean state
    property bool imageViewerOpen: false
    property bool pdfViewerOpen: false
    property bool pdfLoading: false

    // String state
    property string roomId: ""
    property string viewedEventId: ""
    property string viewedFileName: "media"
    property string viewedImageUrl: ""
    property string viewedMediaSourceJson: ""
    property string viewedMimeType: "application/octet-stream"
    property string viewedPdfUrl: ""
    property string viewedPdfName: ""
    property string viewedPdfRequestKey: ""
    property string viewedPdfPageImage: ""
    property string pdfErrorMessage: ""
    property string activeAudioEventId: ""
    property string activeAudioRequestKey: ""
    property string activeAudioMimeType: ""
    property bool audioUsesPcmWavPlayer: false
    property bool wavAudioLoaded: false
    property bool wavAudioPlaying: false
    property string audioErrorMessage: ""
    property bool audioLoading: false
    property int audioPosition: 0
    property int audioDuration: 0
    property var audioWaveformLevels: []

    // Object and collection references
    property var backend
    property var imageCache: ({})
    property var imageRequests: ({})
    property var thumbnailCache: ({})
    property var thumbnailRequests: ({})
    property var pdfRequests: ({})
    property var themeManager

    onRoomIdChanged: {
        if (root.pdfViewerOpen)
            root.closePdfViewer()
        root.stopAudio()
    }

    Component.onDestruction: {
        root.stopAudio()
        if (root.backend)
            root.backend.closePdfDocument()
    }

    signal imageReady(string targetRoomId, string eventId, string dataUrl)
    signal thumbnailReady(string targetRoomId, string eventId, string dataUrl)
    signal audioPlaybackStateChanged()


    function toggleAudio(eventId, mediaSource, mimeType) {
        if (!root.backend || !root.roomId || !eventId || !mediaSource)
            return
        var normalizedMime = String(mimeType || "audio/ogg").toLowerCase().split(";")[0]
        var usePcmWavPlayer = normalizedMime === "audio/wav" ||
                             normalizedMime === "audio/x-wav" ||
                             normalizedMime === "audio/wave"

        if (root.activeAudioEventId === eventId) {
            if (root.audioUsesPcmWavPlayer) {
                if (root.wavAudioPlaying) {
                    root.backend.pauseWavPlayback()
                } else if (root.wavAudioLoaded) {
                    root.backend.resumeWavPlayback()
                } else if (!root.audioLoading) {
                    root.requestAudio(eventId, mediaSource, mimeType)
                }
            } else if (audioPlayer.playbackState === MediaPlayer.PlayingState) {
                audioPlayer.pause()
            } else if (audioPlayer.source.toString() !== "") {
                audioPlayer.play()
            } else if (!root.audioLoading) {
                root.requestAudio(eventId, mediaSource, mimeType)
            }
            return
        }

        if (root.backend) {
            root.backend.cancelAudioWaveform()
            root.backend.stopWavPlayback()
        }
        audioPlayer.stop()
        audioPlayer.source = ""
        root.wavAudioLoaded = false
        root.wavAudioPlaying = false
        root.activeAudioEventId = eventId
        root.activeAudioRequestKey = root.messageImageKey(root.roomId, eventId)
        root.activeAudioMimeType = normalizedMime
        root.audioUsesPcmWavPlayer = true
        root.audioPosition = 0
        root.audioDuration = 0
        root.audioWaveformLevels = []
        root.audioErrorMessage = ""
        root.audioLoading = true
        root.backend.requestMessageVideo(
            root.activeAudioRequestKey,
            JSON.stringify(mediaSource),
            mimeType || "audio/ogg"
        )
    }

    function requestAudio(eventId, mediaSource, mimeType) {
        root.audioLoading = true
        root.audioErrorMessage = ""
        root.backend.requestMessageVideo(
            root.activeAudioRequestKey,
            JSON.stringify(mediaSource),
            mimeType || "audio/ogg"
        )
    }

    function audioIsPlaying(eventId) {
        if (root.activeAudioEventId !== eventId)
            return false
        return root.audioUsesPcmWavPlayer
            ? root.wavAudioPlaying
            : audioPlayer.playbackState === MediaPlayer.PlayingState
    }

    function audioIsLoading(eventId) {
        return root.activeAudioEventId === eventId && root.audioLoading
    }

    function seekAudio(eventId, fraction) {
        if (root.activeAudioEventId !== eventId || root.audioDuration <= 0)
            return
        var targetPosition = Math.max(0, Math.min(1, fraction)) * root.audioDuration
        if (root.audioUsesPcmWavPlayer)
            root.backend.seekWavPlayback(targetPosition)
        else
            audioPlayer.seek(targetPosition)
    }

    function stopAudio() {
        if (root.backend) {
            root.backend.cancelAudioWaveform()
            root.backend.stopWavPlayback()
        }
        audioPlayer.stop()
        audioPlayer.source = ""
        root.wavAudioLoaded = false
        root.wavAudioPlaying = false
        root.audioUsesPcmWavPlayer = false
        root.activeAudioEventId = ""
        root.activeAudioRequestKey = ""
        root.activeAudioMimeType = ""
        root.audioLoading = false
        root.audioPosition = 0
        root.audioDuration = 0
        root.audioWaveformLevels = []
        root.audioErrorMessage = ""
    }

    function formatAudioTime(milliseconds) {
        var seconds = Math.max(0, Math.floor(Number(milliseconds || 0) / 1000))
        var minutes = Math.floor(seconds / 60)
        return minutes + ":" + ("0" + (seconds % 60)).slice(-2)
    }

    // =====================================
    // Image cache and requests
    // =====================================

    function messageImageKey(targetRoomId, eventId) {
        if (!targetRoomId || !eventId)
            return ""

        return JSON.stringify([targetRoomId, eventId])
    }

    function cachedMessageImage(targetRoomId, eventId) {
        var key = root.messageImageKey(targetRoomId, eventId)
        return key !== "" ? (root.imageCache[key] || "") : ""
    }

    function cachedMessageThumbnail(targetRoomId, eventId) {
        var key = root.messageImageKey(targetRoomId, eventId)
        return key !== "" ? (root.thumbnailCache[key] || "") : ""
    }

    function requestMessageThumbnail(eventId, mediaSource, width, height) {
        if (!root.backend || !root.roomId || !eventId || !mediaSource)
            return

        var key = root.messageImageKey(root.roomId, eventId)

        if (root.thumbnailCache[key] || root.thumbnailRequests[key])
            return

        var sourceJson = JSON.stringify(mediaSource)
        if (!sourceJson)
            return

        var requests = Object.assign({}, root.thumbnailRequests)
        requests[key] = {
            roomId: root.roomId,
            eventId: eventId
        }
        root.thumbnailRequests = requests

        var targetWidth = Number(width) || 480
        var targetHeight = Number(height) || 270

        targetWidth = Math.max(1, Math.min(1024, Math.round(targetWidth)))
        targetHeight = Math.max(1, Math.min(1024, Math.round(targetHeight)))

        root.backend.requestMessageThumbnail(
            key,
            sourceJson,
            targetWidth,
            targetHeight
        )
    }

    function storeMessageThumbnail(requestKey, dataUrl) {
        var request = root.thumbnailRequests[requestKey]
        if (!request)
            return

        var requests = Object.assign({}, root.thumbnailRequests)
        delete requests[requestKey]
        root.thumbnailRequests = requests

        if (!dataUrl)
            return

        var key = root.messageImageKey(request.roomId, request.eventId)
        var cache = Object.assign({}, root.thumbnailCache)
        cache[key] = dataUrl
        root.thumbnailCache = cache

        root.thumbnailReady(request.roomId, request.eventId, dataUrl)
    }

    function requestMessageImage(eventId, mediaSource) {
        if (!root.backend || !root.roomId || !eventId || !mediaSource)
            return

        var key = root.messageImageKey(root.roomId, eventId)

        if (root.imageCache[key] || root.imageRequests[key])
            return

        var sourceJson = JSON.stringify(mediaSource)
        if (!sourceJson)
            return

        var requests = Object.assign({}, root.imageRequests)
        requests[key] = {
            roomId: root.roomId,
            eventId: eventId
        }
        root.imageRequests = requests

        root.backend.requestMessageImage(key, sourceJson)
    }

    function storeMessageImage(requestKey, dataUrl) {
        var request = root.imageRequests[requestKey]
        if (!request)
            return

        var requests = Object.assign({}, root.imageRequests)
        delete requests[requestKey]
        root.imageRequests = requests

        if (!dataUrl)
            return

        var key = root.messageImageKey(
            request.roomId,
            request.eventId
        )

        var cache = Object.assign({}, root.imageCache)
        cache[key] = dataUrl
        root.imageCache = cache

        root.imageReady(
            request.roomId,
            request.eventId,
            dataUrl
        )
    }

    MediaPlayer {
        id: audioPlayer
        audioRole: MediaPlayer.MusicRole
        onPositionChanged: {
            root.audioPosition = position
            root.audioPlaybackStateChanged()
        }
        onDurationChanged: {
            root.audioDuration = duration
            root.audioPlaybackStateChanged()
        }
        onPlaybackStateChanged: root.audioPlaybackStateChanged()
        onStatusChanged: {
            if (status === MediaPlayer.EndOfMedia) {
                root.audioPosition = 0
                audioPlayer.seek(0)
            }
            if (status === MediaPlayer.InvalidMedia) {
                root.audioLoading = false
                root.audioErrorMessage = errorString || i18n.tr("This audio file could not be played.")
            }
        }
        onError: {
            if (error !== MediaPlayer.NoError) {
                root.audioLoading = false
                root.audioErrorMessage = errorString ||
                    i18n.tr("The audio playback service reported an error.")
                console.warn("ASTRO_AUDIO_PLAYBACK: MediaPlayer error",
                             error, root.audioErrorMessage,
                             "source:", audioPlayer.source)
            }
        }
    }

    Connections {
        target: root.backend

        onMessageImageRetrieved: {
            root.storeMessageImage(requestKey, dataUrl)
        }

        onMessageImageFailed: {
            var requests = Object.assign({}, root.imageRequests)
            delete requests[requestKey]
            root.imageRequests = requests

            console.log(
                "ASTRO: Message image download failed:",
                error
            )
        }

        onMessageThumbnailRetrieved: {
            root.storeMessageThumbnail(requestKey, dataUrl)
        }

        onMessageVideoRetrieved: {
            if (requestKey !== root.activeAudioRequestKey || !root.activeAudioEventId)
                return
            root.audioLoading = false
            console.info("ASTRO_AUDIO_PLAYBACK: downloaded media",
                         "url:", fileUrl,
                         "mime:", root.activeAudioMimeType)
            root.audioWaveformLevels = []
            root.backend.requestAudioWaveform(requestKey, fileUrl, 40)
            if (root.audioUsesPcmWavPlayer) {
                var isWav = root.activeAudioMimeType === "audio/wav" ||
                            root.activeAudioMimeType === "audio/x-wav" ||
                            root.activeAudioMimeType === "audio/wave"
                root.wavAudioLoaded = isWav
                    ? root.backend.startWavPlayback(fileUrl)
                    : root.backend.startDecodedAudioPlayback(fileUrl)
                if (!root.wavAudioLoaded)
                    root.audioLoading = false
            } else {
                audioPlayer.source = fileUrl
                audioPlayer.play()
            }
        }

        onMessageVideoFailed: {
            if (requestKey !== root.activeAudioRequestKey)
                return
            root.audioLoading = false
            root.audioErrorMessage = error
        }

        onAudioWaveformReady: {
            if (requestKey !== root.activeAudioRequestKey ||
                !root.activeAudioEventId)
                return
            root.audioWaveformLevels = levels
        }

        onAudioWaveformFailed: {
            if (requestKey !== root.activeAudioRequestKey)
                return
            root.audioWaveformLevels = []
            console.warn("ASTRO_AUDIO_WAVEFORM: could not decode waveform:", error)
        }

        onWavPlaybackUpdated: {
            if (!root.audioUsesPcmWavPlayer || !root.activeAudioEventId)
                return
            root.audioPosition = positionMs
            root.audioDuration = durationMs
            root.wavAudioPlaying = playing
            root.audioLoading = false
            root.audioPlaybackStateChanged()
        }

        onWavPlaybackFinished: {
            if (!root.audioUsesPcmWavPlayer || !root.activeAudioEventId)
                return
            root.wavAudioPlaying = false
            root.audioPosition = 0
            root.audioPlaybackStateChanged()
        }

        onWavPlaybackFailed: {
            if (!root.audioUsesPcmWavPlayer || !root.activeAudioEventId)
                return
            root.wavAudioLoaded = false
            root.wavAudioPlaying = false
            root.audioLoading = false
            root.audioErrorMessage = error
            root.audioPlaybackStateChanged()
        }

        onMessagePdfRetrieved: {
            var request = root.pdfRequests[requestKey]
            if (!request)
                return
            var requests = Object.assign({}, root.pdfRequests)
            delete requests[requestKey]
            root.pdfRequests = requests
            if (request.roomId === root.roomId)
                root.openPdfViewer(fileUrl, request.fileName)
        }

        onMessagePdfFailed: {
            var requests = Object.assign({}, root.pdfRequests)
            delete requests[requestKey]
            root.pdfRequests = requests
            root.pdfErrorMessage = error
            console.log("ASTRO: PDF download failed:", error)
        }

        onMessageThumbnailFailed: {
            var requests = Object.assign({}, root.thumbnailRequests)
            delete requests[requestKey]
            root.thumbnailRequests = requests

            console.log(
                "ASTRO: Message thumbnail download failed:",
                error
            )
        }
    }

    function openImageViewer(
        imageUrl,
        eventId,
        mediaSourceJson,
        mimeType,
        fileName
    ) {
        if (!imageUrl)
            return

        root.viewedImageUrl = imageUrl
        root.viewedEventId = eventId || ""
        root.viewedMediaSourceJson = mediaSourceJson || ""
        root.viewedMimeType = mimeType || "application/octet-stream"
        root.viewedFileName = fileName || "media"

        root.imageViewerOpen = true
        imageViewer.resetView()
    }

    function closeImageViewer() {
        root.imageViewerOpen = false
        root.viewedImageUrl = ""
        root.viewedEventId = ""
        root.viewedMediaSourceJson = ""
        root.viewedMimeType = "application/octet-stream"
        root.viewedFileName = "media"

        imageViewer.resetView()
    }


    function requestMessagePdf(eventId, mediaSource, fileName) {
        if (!root.backend || !root.roomId || !eventId || !mediaSource)
            return
        var key = root.messageImageKey(root.roomId, eventId)
        if (root.pdfRequests[key])
            return
        var sourceJson = JSON.stringify(mediaSource)
        if (!sourceJson)
            return
        var requests = Object.assign({}, root.pdfRequests)
        requests[key] = { roomId: root.roomId, eventId: eventId,
                          fileName: fileName || "document.pdf" }
        root.pdfRequests = requests
        root.backend.requestMessagePdf(key, sourceJson)
    }

    function openPdfViewer(fileUrl, fileName) {
        // Clear the previous raster before opening. Reopening the same cached
        // PDF can produce the exact same data URL; clearing first ensures the
        // Image element observes a fresh source transition on every open.
        root.viewedPdfPageImage = ""
        root.viewedPdfUrl = fileUrl || ""
        root.viewedPdfName = fileName || "document.pdf"
        root.pdfLoading = true
        root.pdfErrorMessage = ""
        root.pdfViewerOpen = true

        var count = root.backend ? root.backend.openPdfDocument(root.viewedPdfUrl) : 0
        if (count <= 0) {
            root.pdfLoading = false
            root.pdfErrorMessage = i18n.tr("This PDF could not be opened.")
            console.warn("ASTRO_PDF: could not open document", root.viewedPdfUrl)
            return
        }

        pdfReader.pageCount = count
        pdfReader.currentPage = 0
        // Let the modal reader complete its open/layout transition before
        // asking Poppler for the first page. This also avoids racing a previous
        // asynchronous Image load when the same document is reopened.
        Qt.callLater(function() {
            if (root.pdfViewerOpen && root.viewedPdfUrl === fileUrl)
                root.renderPdfPage(0, 2.5)
        })
    }

    function renderPdfPage(pageNumber, scaleFactor) {
        if (!root.pdfViewerOpen || !root.backend)
            return
        root.pdfLoading = true
        var image = root.backend.renderPdfPage(pageNumber, scaleFactor)
        if (!image) {
            root.pdfErrorMessage = i18n.tr("Could not render this PDF page.")
            root.pdfLoading = false
            return
        }
        root.pdfErrorMessage = ""
        root.viewedPdfPageImage = image
        pdfReader.currentPage = pageNumber
        pdfReader.renderedScale = scaleFactor
        root.pdfLoading = false
    }

    function closePdfViewer() {
        root.pdfViewerOpen = false
        root.pdfLoading = false
        root.viewedPdfUrl = ""
        root.viewedPdfPageImage = ""
        root.pdfErrorMessage = ""
        if (root.backend)
            root.backend.closePdfDocument()
        pdfReader.pageCount = 0
        pdfReader.currentPage = 0
    }

    // =====================================
    // Image viewer presentation
    // =====================================

    DocumentReader {
        id: pdfReader
        anchors.fill: parent
        z: 1100
        opened: root.pdfViewerOpen
        documentName: root.viewedPdfName
        themeManager: root.themeManager
        documentUrl: root.viewedPdfUrl
        pageImageUrl: root.viewedPdfPageImage
        loading: root.pdfLoading
        errorMessage: root.pdfErrorMessage
        onCloseRequested: root.closePdfViewer()
        onPreviousRequested: root.renderPdfPage(currentPage - 1, renderedScale)
        onNextRequested: root.renderPdfPage(currentPage + 1, renderedScale)
        onRenderRequested: root.renderPdfPage(pageNumber, scaleFactor)
    }

    ImageViewer {
        id: imageViewer
        themeManager: root.themeManager

        anchors.fill: parent
        z: 1000

        imageUrl: root.viewedImageUrl
        opened: root.imageViewerOpen
        backend: root.backend

        mediaSourceJson: root.viewedMediaSourceJson
        mediaMimeType: root.viewedMimeType
        mediaFileName: root.viewedFileName

        onCloseRequested: root.closeImageViewer()
    }

}

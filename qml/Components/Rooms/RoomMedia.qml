import QtQuick 2.7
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
    }

    Component.onDestruction: {
        if (root.backend)
            root.backend.closePdfDocument()
    }

    signal imageReady(string targetRoomId, string eventId, string dataUrl)
    signal thumbnailReady(string targetRoomId, string eventId, string dataUrl)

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
        root.viewedPdfUrl = fileUrl || ""
        root.viewedPdfName = fileName || "document.pdf"
        root.pdfLoading = true
        root.pdfErrorMessage = ""
        root.pdfViewerOpen = true
        var count = root.backend ? root.backend.openPdfDocument(root.viewedPdfUrl) : 0
        if (count <= 0) {
            root.pdfLoading = false
            root.pdfErrorMessage = i18n.tr("This PDF could not be opened.")
            return
        }
        pdfReader.pageCount = count
        pdfReader.currentPage = 0
        root.renderPdfPage(0, 2.5)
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
        pdfReader.pageImageUrl = image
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
        pdfReader.pageImageUrl = ""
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

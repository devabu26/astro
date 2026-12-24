import QtQuick 2.7
import Lomiri.Components 1.3
import Qt.labs.settings 1.0

Item {
    id: root


    // Boolean state
    readonly property bool desktopBuild:
        typeof astroDesktopBuild !== "undefined" && astroDesktopBuild
    property bool destinationPickerOpen: false
    property bool exporting: false
    property bool isFavouriteGif: false
    property bool infoVisible: false
    readonly property bool isGifMedia:
        String(mediaMimeType || "").toLowerCase().indexOf("image/gif") === 0 ||
        String(imageUrl || "").toLowerCase().split("?")[0].split("#")[0].indexOf(".gif") >= 0
    property bool opened: false

    // String state
    property string exportRequestKey: ""
    property string exportStatus: ""
    property string imageUrl: ""
    property string mediaFileName: "media"
    property string mediaMimeType: "application/octet-stream"
    property string mediaSourceJson: ""
    property string pendingExportUrl: ""

    // Object references
    property var activeTransfer: null
    property var backend
    property var themeManager


    signal closeRequested()

    function loadFavouriteState() {
        isFavouriteGif = false
        try {
            var saved = JSON.parse(gifFavouriteSettings.favouriteGifsJson || "[]")
            if (!(saved instanceof Array))
                saved = []
            for (var i = 0; i < saved.length; ++i) {
                if (String(saved[i].url || "") === String(imageUrl || "")) {
                    isFavouriteGif = true
                    break
                }
            }
            console.log("[AstroGIF] Media viewer favourite state:",
                        isFavouriteGif, "items:", saved.length)
        } catch (e) {
            console.warn("[AstroGIF] Could not read favourites in media viewer:", String(e))
        }
    }

    function toggleFavouriteGif() {
        if (!isGifMedia || !imageUrl)
            return
        var saved = []
        try {
            saved = JSON.parse(gifFavouriteSettings.favouriteGifsJson || "[]")
            if (!(saved instanceof Array))
                saved = []
        } catch (e) {
            saved = []
        }
        var updated = []
        var found = false
        for (var i = 0; i < saved.length; ++i) {
            var entry = saved[i]
            if (String(entry.url || "") === String(imageUrl)) {
                found = true
                continue
            }
            updated.push(entry)
        }
        if (!found) {
            updated.unshift({
                "url": String(imageUrl),
                "preview": String(imageUrl),
                "title": String(mediaFileName || "GIF"),
                "attribution": "",
                "license": "Licence details",
                "licenseUrl": "",
                "pageUrl": "",
                "provider": "Saved from chat",
                "mediaKind": "gif",
                "frameCount": 0
            })
        }
        // The picker and viewer deliberately use the same Settings
        // category/key. Re-read the persisted value after writing so the
        // viewer's star state is based on the exact list written to disk.
        gifFavouriteSettings.favouriteGifsJson = JSON.stringify(updated)
        isFavouriteGif = !found
        console.log("[AstroGIF] Media viewer favourite",
                    isFavouriteGif ? "saved:" : "removed:", imageUrl,
                    "total:", updated.length)
    }

    Settings {
        id: gifFavouriteSettings
        category: "AstroGIFs"
        property string favouriteGifsJson: "[]"
    }

    function resetView() {
        viewerImage.scale = 1
        viewerImage.x = 0
        viewerImage.y = 0
    }

    onImageUrlChanged: {
        infoVisible = false
        loadFavouriteState()
    }
    onMediaMimeTypeChanged: loadFavouriteState()
    onOpenedChanged: {
        if (!opened)
            infoVisible = false
    }

    function exportMedia() {
        if (!root.backend ||
            !root.mediaSourceJson ||
            root.exporting) {
            return
        }

        root.exporting = true
        root.exportStatus = "Preparing media…"

        root.exportRequestKey =
            "media-export-" + Date.now().toString()

        root.backend.exportMessageImage(
            root.exportRequestKey,
            root.mediaSourceJson,
            root.mediaMimeType,
            root.mediaFileName
        )
    }

    Connections {
        target: root.backend

        onMessageImageExported: {
            if (requestKey !== root.exportRequestKey)
                return

            root.exporting = false
            root.pendingExportUrl = fileUrl
            root.exportStatus = "Choose where to save the file"
            root.destinationPickerOpen = true
        }

        onMessageImageExportFailed: {
            if (requestKey !== root.exportRequestKey)
                return

            root.exporting = false
            root.exportStatus = "Download failed: " + error
        }
    }

    Rectangle {
        id: imageViewerOverlay

        anchors.fill: parent
        z: 1000
        visible: root.opened
        color: root.themeManager ? root.themeManager.values["overlay.media_scrim"] : "#E6101720"

        PinchArea {
            id: imagePinchArea

            anchors.fill: parent

            pinch.minimumScale: 1.0
            pinch.maximumScale: 5.0
            pinch.dragAxis: Pinch.XAndYAxis

            // Zoom around the moving midpoint between the fingers.
            onPinchUpdated: {
                var oldScale = viewerImage.scale
                var newScale = Math.max(
                    1.0,
                    Math.min(
                        5.0,
                        oldScale * pinch.scale / pinch.previousScale
                    )
                )

                if (newScale <= 1.001) {
                    viewerImage.scale = 1.0
                    viewerImage.x = 0
                    viewerImage.y = 0
                } else {
                    var ratio = newScale / oldScale

                    var previousX = pinch.previousCenter.x
                    var previousY = pinch.previousCenter.y
                    var currentX = pinch.center.x
                    var currentY = pinch.center.y

                    viewerImage.x +=
                        (currentX - previousX) +
                        (1.0 - ratio) *
                        (previousX - viewerImage.x -
                         viewerImage.width / 2)

                    viewerImage.y +=
                        (currentY - previousY) +
                        (1.0 - ratio) *
                        (previousY - viewerImage.y -
                         viewerImage.height / 2)

                    viewerImage.scale = newScale
                }
            }

            // Taps outside the image close the viewer.
            MouseArea {
                anchors.fill: parent
                z: 0

                onClicked: root.closeRequested()
            }

            // Freely movable image transform container.
            Item {
                id: viewerImage

                width: imagePinchArea.width
                height: imagePinchArea.height
                x: 0
                y: 0
                z: 1

                transformOrigin: Item.Center
                scale: 1.0

                AnimatedImage {
                    id: viewerImageContent

                    anchors.centerIn: parent

                    // Keep media comfortably large without cropping it:
                    // target two-thirds of the viewer in each dimension,
                    // with a practical minimum on smaller phone screens.
                    readonly property real maxDisplayWidth:
                        Math.min(parent.width,
                                 Math.max(parent.width * 2 / 3, units.gu(30)))
                    readonly property real maxDisplayHeight:
                        Math.min(parent.height,
                                 Math.max(parent.height * 2 / 3, units.gu(24)))

                    width: sourceSize.width > 0 && sourceSize.height > 0
                           ? Math.min(maxDisplayWidth,
                                      maxDisplayHeight *
                                      sourceSize.width / sourceSize.height)
                           : maxDisplayWidth

                    height: sourceSize.width > 0 && sourceSize.height > 0
                            ? Math.min(maxDisplayHeight,
                                       maxDisplayWidth *
                                       sourceSize.height / sourceSize.width)
                            : maxDisplayHeight

                    source: root.imageUrl
                    playing: root.opened &&
                             Qt.application.state === Qt.ApplicationActive
                    // Qt 5's Ubuntu Touch AnimatedImage does not expose a
                    // loops property. Restart at the final frame instead,
                    // overriding finite or missing loop metadata in the GIF.
                    onCurrentFrameChanged: {
                        if (playing && frameCount > 1 &&
                            currentFrame >= frameCount - 1) {
                            currentFrame = 0
                        }
                    }
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    cache: true

                    MouseArea {
                        anchors.fill: parent

                        drag.target: viewerImage.scale > 1.01
                                     ? viewerImage : null
                        drag.axis: Drag.XAndYAxis
                        drag.minimumX: -viewerImage.width
                        drag.maximumX: viewerImage.width
                        drag.minimumY: -viewerImage.height
                        drag.maximumY: viewerImage.height

                        onDoubleClicked: {
                            if (viewerImage.scale > 1.0) {
                                viewerImage.scale = 1.0
                                viewerImage.x = 0
                                viewerImage.y = 0
                            } else {
                                var tapX =
                                    viewerImageContent.x + mouse.x
                                var tapY =
                                    viewerImageContent.y + mouse.y

                                var oldScale = viewerImage.scale
                                var newScale = 2.5

                                viewerImage.x +=
                                    (oldScale - newScale) *
                                    (tapX - viewerImage.width / 2)

                                viewerImage.y +=
                                    (oldScale - newScale) *
                                    (tapY - viewerImage.height / 2)

                                viewerImage.scale = newScale
                            }
                        }
                    }
                }
            }
        }


        // =====================================
        // Content Hub media export
        // =====================================

        Loader {
            id: ubuntuImageTransfer
            anchors.fill: parent
            active: !root.desktopBuild
            source: active ? "UbuntuImageViewerTransfer.qml" : ""
            onLoaded: item.owner = root
        }

        Loader {
            id: desktopImageExport
            active: root.desktopBuild
            sourceComponent: Component {
                DesktopImageViewerExport {
                    sourceUrl: root.pendingExportUrl
                    openRequested: root.destinationPickerOpen
                    backend: root.backend
                    onCompleted: {
                        root.destinationPickerOpen = false
                        root.exporting = false
                        root.pendingExportUrl = ""
                        root.exportStatus = message
                    }
                }
            }
        }


        // Download original Matrix media.
        Rectangle {
            id: mediaDownloadButton

            anchors {
                top: parent.top
                left: parent.left
                topMargin: units.gu(2)
                leftMargin: units.gu(2)
            }

            width: units.gu(13)
            height: units.gu(6)
            radius: units.gu(1)
            color: root.themeManager ? root.themeManager.values["overlay.control_surface"] : "#BB263744"
            z: 3

            opacity: 1

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                anchors.centerIn: parent
                text: root.exporting ? "Preparing…" : "↓ Download"
                color: root.themeManager ? root.themeManager.values["overlay.control_text"] : "#FFFFFF"
                font.pixelSize: units.gu(1.7)
            }

            MouseArea {
                anchors.fill: parent

                enabled: root.mediaSourceJson !== "" &&
                         !root.exporting

                onClicked: root.exportMedia()
            }
        }

        // Save animated GIFs from the media preview to the shared favourites list.
        Rectangle {
            anchors {
                top: parent.top
                left: mediaDownloadButton.right
                topMargin: units.gu(2)
                leftMargin: units.gu(1)
            }
            width: units.gu(6)
            height: units.gu(6)
            radius: width / 2
            color: root.themeManager ? root.themeManager.values["overlay.control_surface"] : "#BB263744"
            visible: root.isGifMedia
            z: 3
            Text {
                anchors.centerIn: parent
                text: root.isFavouriteGif ? "★" : "☆"
                color: "#FFD76A"
                font.pixelSize: units.gu(3.5)
            }
            MouseArea {
                anchors.fill: parent
                onClicked: root.toggleFavouriteGif()
            }
        }

        // Show the original media metadata on demand.
        Rectangle {
            id: mediaInfoButton
            anchors {
                top: parent.top
                right: closeMediaButton.left
                topMargin: units.gu(2)
                rightMargin: units.gu(1)
            }
            width: units.gu(6)
            height: units.gu(6)
            radius: width / 2
            color: root.themeManager ? root.themeManager.values["overlay.control_surface"] : "#BB263744"
            z: 4

            Text {
                anchors.centerIn: parent
                text: "ⓘ"
                color: root.themeManager ? root.themeManager.values["overlay.control_text"] : "#FFFFFF"
                font.pixelSize: units.gu(3)
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
            }

            MouseArea {
                anchors.fill: parent
                onClicked: root.infoVisible = !root.infoVisible
            }
        }

        Rectangle {
            id: mediaInfoPanel
            anchors {
                top: mediaInfoButton.bottom
                right: parent.right
                topMargin: units.gu(1)
                rightMargin: units.gu(2)
            }
            width: Math.min(parent.width - units.gu(4), units.gu(34))
            height: mediaInfoContent.implicitHeight + units.gu(3)
            radius: units.gu(1.5)
            color: root.themeManager ? root.themeManager.values["overlay.control_surface"] : "#E6263744"
            border.width: 1
            border.color: root.themeManager ? root.themeManager.values["overlay.control_border"] : "#587184"
            visible: root.infoVisible
            z: 4

            Column {
                id: mediaInfoContent
                anchors.fill: parent
                anchors.margins: units.gu(1.5)
                spacing: units.gu(1)

                Text {
                    text: qsTranslate("ImageViewer", "File information")
                    color: root.themeManager ? root.themeManager.values["overlay.control_text"] : "#FFFFFF"
                    font.family: root.themeManager ? root.themeManager.values["text.heading_font_family"] : "Ubuntu"
                    font.pixelSize: units.gu(1.8)
                    font.bold: true
                }

                Text {
                    text: qsTranslate("ImageViewer", "File type")
                    color: root.themeManager ? root.themeManager.values["overlay.control_icon"] : "#D0FFFFFF"
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    font.pixelSize: units.gu(1.5)
                }

                Text {
                    width: parent.width
                    text: root.mediaMimeType || "Unknown"
                    color: root.themeManager ? root.themeManager.values["overlay.control_text"] : "#FFFFFF"
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    font.pixelSize: units.gu(1.7)
                    wrapMode: Text.WrapAnywhere
                }

                Text {
                    text: qsTranslate("ImageViewer", "Filename")
                    color: root.themeManager ? root.themeManager.values["overlay.control_icon"] : "#D0FFFFFF"
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    font.pixelSize: units.gu(1.5)
                }

                Text {
                    width: parent.width
                    text: root.mediaFileName || "Unknown"
                    color: root.themeManager ? root.themeManager.values["overlay.control_text"] : "#FFFFFF"
                    font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                    font.pixelSize: units.gu(1.7)
                    wrapMode: Text.WrapAnywhere
                }
            }
        }

        // Close button.
        Rectangle {
            id: closeMediaButton
            anchors {
                top: parent.top
                right: parent.right
                topMargin: units.gu(2)
                rightMargin: units.gu(2)
            }

            width: units.gu(6)
            height: units.gu(6)
            radius: width / 2
            color: root.themeManager ? root.themeManager.values["overlay.control_surface"] : "#BB263744"
            z: 3

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                anchors.centerIn: parent
                text: "×"
                color: root.themeManager ? root.themeManager.values["overlay.control_text"] : "#FFFFFF"
                font.pixelSize: units.gu(4)
            }

            MouseArea {
                anchors.fill: parent
                onClicked: root.closeRequested()
            }
        }

        Text {
            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
            anchors {
                bottom: parent.bottom
                horizontalCenter: parent.horizontalCenter
                bottomMargin: units.gu(6)
            }

            z: 4
            visible: root.exportStatus !== ""
            text: root.exportStatus
            color: root.themeManager ? root.themeManager.values["overlay.control_text"] : "#FFFFFF"
            font.pixelSize: units.gu(1.7)
            horizontalAlignment: Text.AlignHCenter
        }

        Text {
            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
            anchors {
                bottom: parent.bottom
                horizontalCenter: parent.horizontalCenter
                bottomMargin: units.gu(3)
            }

            z: 3
            text: qsTranslate("ImageViewer", "Double-tap or pinch to zoom · Drag to move · Tap outside to close")
            color: root.themeManager ? root.themeManager.values["overlay.control_icon"] : "#D0FFFFFF"
            font.pixelSize: units.gu(1.6)
        }
    }
}

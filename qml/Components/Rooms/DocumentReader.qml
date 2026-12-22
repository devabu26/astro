/*
 * Astro's standalone PDF document reader.
 * Copyright (C) 2026 madabu
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import QtQuick 2.7
import Lomiri.Components 1.3

Item {
    id: reader

    property bool opened: false
    property string documentName: ""
    property string pageImageUrl: ""
    property string documentUrl: ""
    property bool loading: false
    property string errorMessage: ""
    property int pageCount: 0
    property int currentPage: 0
    property var themeManager
    function themeValue(key, fallback) {
        return reader.themeManager && reader.themeManager.values && reader.themeManager.values[key] !== undefined ? reader.themeManager.values[key] : fallback
    }

    signal closeRequested()
    signal previousRequested()
    signal nextRequested()
    signal renderRequested(int pageNumber, real scaleFactor)

    // The first raster is preloaded at 2.5x, which makes the common double-tap
    // zoom sharp without waiting for another Poppler render. Higher zoom levels
    // can still request additional detail, subject to the backend's pixel cap.
    property real renderedScale: 2.5

    // Keep PDF pages on the same gesture model as the full-screen image viewer:
    // pinch to zoom, double-tap to toggle 2.5x, and drag to pan while enlarged.
    function resetZoomPosition() {
        pageTransform.scale = 1.0
        pageTransform.x = 0
        pageTransform.y = 0
    }

    // A page change or close discards the remembered raster density. A simple
    // zoom reset keeps the sharper image already rendered for the current page.
    function resetView() {
        renderTimer.stop()
        resetZoomPosition()
        renderedScale = 2.5
    }

    // Wait until a pinch or series of button taps settles before asking Poppler
    // for a larger raster; this avoids repeatedly rendering during a gesture.
    function scheduleHighResolutionRender() {
        if (pageTransform.scale > renderedScale + 0.1)
            renderTimer.restart()
    }

    function zoomIn() {
        pageTransform.scale = Math.min(5.0, pageTransform.scale + 0.25)
        scheduleHighResolutionRender()
    }

    function zoomOut() {
        pageTransform.scale = Math.max(1.0, pageTransform.scale - 0.25)
        if (pageTransform.scale <= 1.001)
            resetZoomPosition()
    }

    onOpenedChanged: {
        if (!opened)
            resetView()
    }

    Timer {
        id: renderTimer
        interval: 250
        repeat: false
        onTriggered: {
            if (reader.opened && pageTransform.scale > reader.renderedScale + 0.1)
                reader.renderRequested(reader.currentPage, pageTransform.scale)
        }
    }

    Rectangle {
        anchors.fill: parent
        visible: reader.opened
        color: reader.themeValue("overlay.media_scrim", "#E6101720")
        z: 1002

        // Consume pointer and touch input across the entire modal viewer so
        // controls in the underlying library (for example Create Folder) can
        // never receive taps while a PDF is open. Later viewer children sit
        // above this blocker and keep their own controls and gestures active.
        MouseArea {
            anchors.fill: parent
            z: 0
            acceptedButtons: Qt.AllButtons
            preventStealing: false
        }

        Rectangle {
            id: loadingOverlay
            anchors.fill: parent
            visible: reader.loading || reader.errorMessage.length > 0
            color: reader.themeValue("overlay.scrim", "#CC141A20")
            z: 5
            Label {
                anchors.centerIn: parent
                width: parent.width - units.gu(6)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                color: reader.themeValue("overlay.control_text", "#FFFFFF")
                text: reader.errorMessage.length > 0
                      ? reader.errorMessage
                      : i18n.tr("Loading document…")
            }
        }

        Rectangle {
            id: header
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: units.gu(7)
            color: reader.themeValue("overlay.control_surface", "#BB263744")

            Label {
                anchors.left: parent.left
                anchors.right: zoomOutButton.left
                anchors.leftMargin: units.gu(2)
                anchors.rightMargin: units.gu(1)
                anchors.verticalCenter: parent.verticalCenter
                text: reader.documentName
                color: reader.themeValue("overlay.control_text", "#FFFFFF")
                elide: Text.ElideMiddle
            }

            Rectangle {
                id: zoomOutButton
                anchors.right: zoomResetButton.left
                anchors.verticalCenter: parent.verticalCenter
                width: units.gu(4)
                height: units.gu(5)
                color: reader.themeValue("overlay.control_surface", "#BB263744")
                radius: units.gu(1)
                Label {
                    anchors.centerIn: parent
                    text: "−"
                    color: reader.themeValue("overlay.control_text", "#FFFFFF")
                    fontSize: "large"
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: pageTransform.scale > 1.0
                    onClicked: reader.zoomOut()
                }
                opacity: pageTransform.scale > 1.0 ? 1.0 : 0.55
            }

            Rectangle {
                id: zoomResetButton
                anchors.right: zoomInButton.left
                anchors.verticalCenter: parent.verticalCenter
                width: units.gu(5)
                height: units.gu(5)
                color: reader.themeValue("overlay.control_surface", "#BB263744")
                radius: units.gu(1)
                Label {
                    anchors.centerIn: parent
                    text: Math.round(pageTransform.scale * 100) + "%"
                    color: reader.themeValue("overlay.control_text", "#FFFFFF")
                    fontSize: "small"
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: reader.resetView()
                }
            }

            Rectangle {
                id: zoomInButton
                anchors.right: closeButton.left
                anchors.verticalCenter: parent.verticalCenter
                width: units.gu(4)
                height: units.gu(5)
                color: reader.themeValue("overlay.control_surface", "#BB263744")
                radius: units.gu(1)
                Label {
                    anchors.centerIn: parent
                    text: "+"
                    color: reader.themeValue("overlay.control_text", "#FFFFFF")
                    fontSize: "large"
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: pageTransform.scale < 5.0
                    onClicked: reader.zoomIn()
                }
                opacity: pageTransform.scale < 5.0 ? 1.0 : 0.55
            }

            Rectangle {
                id: closeButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.rightMargin: units.gu(1)
                width: units.gu(5)
                height: units.gu(5)
                radius: width / 2
                color: reader.themeValue("overlay.control_surface", "#BB263744")

                Label {
                    anchors.centerIn: parent
                    text: "×"
                    color: reader.themeValue("overlay.control_text", "#FFFFFF")
                    fontSize: "x-large"
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: reader.closeRequested()
                }
            }
        }

        // The page viewport deliberately uses the same PinchArea + movable
        // transform structure as ImageViewer. A background tap closes the
        // reader; the page's own MouseArea handles double-tap and panning.
        Item {
            id: pageArea
            anchors.top: header.bottom
            anchors.bottom: controls.top
            anchors.left: parent.left
            anchors.right: parent.right
            clip: true

            PinchArea {
                id: pinchArea
                anchors.fill: parent
                pinch.minimumScale: 1.0
                pinch.maximumScale: 5.0
                pinch.dragAxis: Pinch.XAndYAxis

                onPinchUpdated: {
                    var oldScale = pageTransform.scale
                    var nextScale = Math.max(1.0, Math.min(
                        5.0, oldScale * pinch.scale / pinch.previousScale))
                    if (nextScale <= 1.001) {
                        reader.resetZoomPosition()
                    } else {
                        // Keep the point between the user's fingers stationary
                        // while zooming, matching the image viewer's behaviour.
                        var ratio = nextScale / oldScale
                        pageTransform.x +=
                            (pinch.center.x - pinch.previousCenter.x) +
                            (1.0 - ratio) *
                            (pinch.previousCenter.x - pageTransform.x -
                             pageTransform.width / 2)
                        pageTransform.y +=
                            (pinch.center.y - pinch.previousCenter.y) +
                            (1.0 - ratio) *
                            (pinch.previousCenter.y - pageTransform.y -
                             pageTransform.height / 2)
                        pageTransform.scale = nextScale
                    }
                }

                onPinchFinished: reader.scheduleHighResolutionRender()

                MouseArea {
                    anchors.fill: parent
                    z: 0
                    onClicked: reader.closeRequested()
                }

                Item {
                    id: pageTransform
                    width: pinchArea.width
                    height: pinchArea.height
                    transformOrigin: Item.Center
                    scale: 1.0
                    z: 1

                    Image {
                        id: pageImage
                        anchors.centerIn: parent
                        readonly property real maxWidth:
                            Math.min(parent.width,
                                     Math.max(parent.width * 2 / 3, units.gu(30)))
                        readonly property real maxHeight:
                            Math.min(parent.height,
                                     Math.max(parent.height * 2 / 3, units.gu(24)))

                        width: sourceSize.width > 0 && sourceSize.height > 0
                               ? Math.min(maxWidth,
                                          maxHeight * sourceSize.width / sourceSize.height)
                               : maxWidth
                        height: sourceSize.width > 0 && sourceSize.height > 0
                                ? Math.min(maxHeight,
                                           maxWidth * sourceSize.height / sourceSize.width)
                                : maxHeight
                        source: reader.opened ? reader.pageImageUrl : ""
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        cache: false

                        MouseArea {
                            anchors.fill: parent
                            drag.target: pageTransform.scale > 1.01
                                         ? pageTransform : null
                            drag.axis: Drag.XAndYAxis
                            drag.minimumX: -pageTransform.width
                            drag.maximumX: pageTransform.width
                            drag.minimumY: -pageTransform.height
                            drag.maximumY: pageTransform.height

                            onDoubleClicked: {
                                if (pageTransform.scale > 1.0) {
                                    reader.resetZoomPosition()
                                } else {
                                    pageTransform.scale = 2.5
                                    reader.scheduleHighResolutionRender()
                                }
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            id: controls
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: units.gu(9)
            color: reader.themeValue("overlay.control_surface", "#BB263744")

            Row {
                anchors.centerIn: parent
                spacing: units.gu(3)

                Button {
                    text: i18n.tr("Previous")
                    enabled: reader.currentPage > 0
                    onClicked: reader.previousRequested()
                }

                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: (reader.currentPage + 1) + " / " + reader.pageCount
                    color: reader.themeValue("overlay.control_text", "#FFFFFF")
                    font.bold: true
                }

                Button {
                    text: i18n.tr("Next")
                    enabled: reader.currentPage + 1 < reader.pageCount
                    onClicked: reader.nextRequested()
                }
            }
        }
    }
}

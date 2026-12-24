import QtQuick 2.7
import QtGraphicalEffects 1.0
import Lomiri.Components 1.3

Item {
    id: root

    // Boolean state
    property bool inViewport: true

    // Real-valued dimensions
    property real cornerRadius: units.gu(1.5)
    property real imageHeightLimit: units.gu(32)

    // Colour values
    property color outlineColor: "#40515D"

    // String state
    property string source: ""

    signal imageClicked(string imageUrl)
    signal swipeStarted()
    signal swipeMoved(real dx, real dy)
    signal swipeEnded(bool cancelled)

    height: messageImage.status === Image.Ready &&
            messageImage.implicitWidth > 0
            ? Math.min(
                  width * messageImage.implicitHeight /
                  messageImage.implicitWidth,
                    root.imageHeightLimit
              )
            : 0

            AnimatedImage {
                id: messageImage

                anchors.fill: parent
                source: root.source
                playing: Qt.application.state === Qt.ApplicationActive && root.inViewport
                // Restart finite-loop remote GIFs while they remain displayed.
                onCurrentFrameChanged: {
                    if (status === AnimatedImage.Ready &&
                            frameCount > 1 &&
                            currentFrame >= frameCount - 1)
                        currentFrame = 0
                }
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: true
                layer.enabled: root.cornerRadius > 0
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: messageImage.width
                        height: messageImage.height
                        radius: root.cornerRadius
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: root.source !== ""

                    property real swipePressX: 0
                    property real swipePressY: 0
                    property bool swipeClaimed: false

                    onPressed: {
                        swipePressX = mouse.x
                        swipePressY = mouse.y
                        swipeClaimed = false
                        root.swipeStarted()
                    }

                    onPositionChanged: {
                        if (!pressed)
                            return

                        var dx = mouse.x - swipePressX
                        var dy = mouse.y - swipePressY

                        if (!swipeClaimed &&
                            Math.abs(dx) > units.gu(0.65) &&
                            Math.abs(dx) > Math.abs(dy) * 1.05) {
                            swipeClaimed = true
                            preventStealing = true
                        }

                        if (swipeClaimed)
                            root.swipeMoved(dx, dy)
                    }

                    onReleased: {
                        if (swipeClaimed)
                            root.swipeEnded(false)

                        preventStealing = false
                    }

                    onCanceled: {
                        if (swipeClaimed)
                            root.swipeEnded(true)

                        swipeClaimed = false
                        preventStealing = false
                    }

                    onClicked: {
                        if (!swipeClaimed)
                            root.imageClicked(root.source)

                        swipeClaimed = false
                    }
                }
            }

    // A restrained edge keeps transparent/bright image and GIF content
    // distinct from the chat background without adding another card surface.
    Rectangle {
        anchors.fill: parent
        radius: root.cornerRadius
        color: "transparent"
        border.width: 1
        border.color: root.outlineColor
        z: 2
    }
}


import QtQuick 2.7

// =============================================================
// Matrix loading animation
//
// A small diamond appears in the centre of the ChatPage,
// travels to the sidebar loading strip, and pulses there
// until Matrix room synchronisation finishes.
// =============================================================

Item {
    id: root


    // The parent controls when the animation starts and stops.
    property bool active: false
    property bool exitPending: false
    property bool resetting: false

    // Destination is the centre point of the diamond,
    // expressed in this component's coordinates.
    property real targetX: units.gu(4)
    property real targetY: units.gu(12)

    // Object references
    property var themeManager

    // Keep the animation above the rest of the ChatPage.
    anchors.fill: parent
    z: 100

    visible: false
    opacity: 1

    // =========================================================
    // Diamond artwork
    // =========================================================

    Item {
        id: diamond

        width: units.gu(7)
        height: units.gu(7)

        // The diamond starts in the centre of the screen.
        x: (root.width - width) / 2
        y: (root.height - height) / 2

        // Soft outer glow.
        Rectangle {
            anchors.centerIn: parent

            width: units.gu(6)
            height: units.gu(6)

            rotation: 45
            color: root.themeManager ? root.themeManager.values["loading.animation_glow"] : "#397D88"
            opacity: 0.35
            radius: units.gu(0.5)
        }

        // Main four-pointed diamond.
        Rectangle {
            anchors.centerIn: parent

            width: units.gu(3.5)
            height: units.gu(3.5)

            rotation: 45
            color: root.themeManager ? root.themeManager.values["loading.animation_core"] : "#8CCAE6"
            radius: units.gu(0.3)
        }
    }

    // =========================================================
    // Centre-to-sidebar travel animation
    // =========================================================

    ParallelAnimation {
        id: travelAnimation

        PropertyAnimation {
            target: diamond
            property: "x"
            to: root.targetX - diamond.width / 2
            duration: 1000
            easing.type: Easing.InOutCubic
        }

        PropertyAnimation {
            target: diamond
            property: "y"
            to: root.targetY - diamond.height / 2
            duration: 1000
            easing.type: Easing.InOutCubic
        }

        PropertyAnimation {
            target: diamond
            property: "scale"
            to: 0.65
            duration: 1000
            easing.type: Easing.InOutCubic
        }

        onStopped: {
            if (root.resetting)
                return

            if (root.active) {
                pulseAnimation.start()
            } else if (root.exitPending) {
                root.exitPending = false
                exitAnimation.start()
            }
        }
    }

    // =========================================================
    // Gentle pulse while Matrix synchronises
    // =========================================================

    SequentialAnimation {
        id: pulseAnimation

        loops: Animation.Infinite

        PropertyAnimation {
            target: diamond
            property: "scale"
            to: 0.78
            duration: 700
            easing.type: Easing.InOutSine
        }

        PropertyAnimation {
            target: diamond
            property: "scale"
            to: 0.65
            duration: 700
            easing.type: Easing.InOutSine
        }
    }

    // =========================================================
    // Fade away when synchronisation finishes
    // =========================================================

    ParallelAnimation {
        id: exitAnimation

        PropertyAnimation {
            target: root
            property: "opacity"
            to: 0
            duration: 350
            easing.type: Easing.InOutQuad
        }

        PropertyAnimation {
            target: diamond
            property: "scale"
            to: 0.2
            duration: 350
            easing.type: Easing.InOutQuad
        }

        onStopped: {
            if (!root.resetting && !root.active)
                root.visible = false
        }
    }

    // =========================================================
    // =========================================================
    // Animation recovery after page navigation
    // =========================================================

    // Stop every animation when its page or the application is suspended.
    // This prevents a paused/interrupted animation from resuming at stale
    // coordinates after the page stack changes its geometry.
    function suspendForInterruption() {
        resetting = true
        travelAnimation.stop()
        pulseAnimation.stop()
        exitAnimation.stop()
        exitPending = false
        visible = false
        opacity = 1
        resetting = false
    }

    function resumeIfNeeded() {
        if (!root.active || !root.parent || !root.parent.visible ||
                Qt.application.state !== Qt.ApplicationActive)
            return

        // Wait until the page stack has restored valid geometry.
        if (root.width <= 0 || root.height <= 0)
            return

        // Always restart from a known centre position. Do not trust the
        // running state: an animation may have been interrupted mid-flight.
        suspendForInterruption()
        scheduleTravelStart()
    }

    function scheduleTravelStart() {
        if (!root.active)
            return

        Qt.callLater(function() {
            if (!root.active || !root.parent || !root.parent.visible ||
                    Qt.application.state !== Qt.ApplicationActive)
                return

            // Anchors and the page stack can settle after active changes.
            // Wait for valid geometry rather than animating from (0, 0).
            if (root.width <= 0 || root.height <= 0)
                return

            if (travelAnimation.running || pulseAnimation.running ||
                exitAnimation.running)
                return

            resetting = true
            travelAnimation.stop()
            pulseAnimation.stop()
            exitAnimation.stop()
            exitPending = false

            visible = true
            opacity = 1
            diamond.x = (root.width - diamond.width) / 2
            diamond.y = (root.height - diamond.height) / 2
            diamond.scale = 1
            resetting = false

            travelAnimation.start()
        })
    }

    // Page-stack transitions can briefly report zero dimensions. Width/height
    // change signals are not guaranteed to fire again after that transient
    // state, so keep checking while this animation is active and its page is
    // visible. This prevents the diamond being stranded at (0, 0).
    Timer {
        id: geometryRecoveryTimer
        interval: 250
        repeat: true
        running: root.active && Qt.application.state === Qt.ApplicationActive &&
                 root.parent && root.parent.visible &&
                 (root.width <= 0 || root.height <= 0 ||
                  (!travelAnimation.running && !pulseAnimation.running &&
                   !exitAnimation.running))
        onTriggered: {
            if (root.active && Qt.application.state === Qt.ApplicationActive &&
                root.parent && root.parent.visible &&
                root.width > 0 && root.height > 0 &&
                !travelAnimation.running && !pulseAnimation.running &&
                !exitAnimation.running) {
                root.scheduleTravelStart()
            }
        }
    }

    onWidthChanged: {
        if (active && Qt.application.state === Qt.ApplicationActive &&
                width > 0 && height > 0)
            scheduleTravelStart()
    }

    onHeightChanged: {
        if (active && Qt.application.state === Qt.ApplicationActive &&
                width > 0 && height > 0)
            scheduleTravelStart()
    }

    Component.onCompleted: {
        if (active && Qt.application.state === Qt.ApplicationActive)
            scheduleTravelStart()
    }

    Connections {
        target: root.parent
        onVisibleChanged: {
            if (!root.parent)
                return

            if (root.parent.visible && root.active) {
                // Let the page stack finish its layout pass first.
                Qt.callLater(root.resumeIfNeeded)
            } else if (!root.parent.visible) {
                root.suspendForInterruption()
            }
        }
    }

    Connections {
        target: Qt.application
        onStateChanged: {
            if (Qt.application.state === Qt.ApplicationActive) {
                Qt.callLater(root.resumeIfNeeded)
            } else {
                root.suspendForInterruption()
            }
        }
    }

    // Animation state control
    // =========================================================

    onActiveChanged: {
        if (active) {
            // Invalidate callbacks from any interrupted animation before
            // scheduling a fresh centre-to-sidebar journey.
            resetting = true
            travelAnimation.stop()
            pulseAnimation.stop()
            exitAnimation.stop()
            exitPending = false

            visible = true
            opacity = 1
            resetting = false

            scheduleTravelStart()
        } else {
            resetting = true
            pulseAnimation.stop()
            resetting = false

            if (travelAnimation.running) {
                exitPending = true
            } else if (visible) {
                exitPending = false
                exitAnimation.start()
            }
        }
    }
}

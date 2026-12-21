import QtQuick 2.7
import Astro.Backend 1.0

// Theme-specific click/tap decoration. The native monitor observes input
// at the window level but never accepts it, leaving all controls and
// scrolling gestures untouched.
Item {
    id: root

    // String state
    property string effect: "none"

    // Colour values
    property color primaryColour: "#E58EAC"
    property color secondaryColour: "#F6C5D5"

    anchors.fill: parent
    z: 60

    GlobalClickMonitor {
        id: clickMonitor
        anchors.fill: parent

        onClicked: {
            if (root.effect !== "sakura" ||
                    Qt.application.state !== Qt.ApplicationActive)
                return

            var burst = burstComponent.createObject(root, {
                "x": clickX,
                "y": clickY
            })

            if (!burst)
                console.warn("ASTRO_THEME: Could not create click particle burst")
        }
    }

    Component {
        id: burstComponent

        Item {
            id: burst
            width: 1
            height: 1

            Repeater {
                model: 12

                delegate: Rectangle {
                    id: petal

                    property real angle:
                        (index * Math.PI * 2 / 12) + ((index % 3) - 1) * 0.13
                    property real distance: units.gu(2.5 + (index % 4) * 0.9)

                    width: units.gu(0.65 + (index % 3) * 0.12)
                    height: width * 1.45
                    radius: width / 2
                    x: -width / 2
                    y: -height / 2
                    color: index % 3 === 0
                           ? root.secondaryColour : root.primaryColour
                    opacity: 0.95
                    rotation: index * 30

                    NumberAnimation on x {
                        running: Qt.application.state === Qt.ApplicationActive
                        to: Math.cos(petal.angle) * petal.distance
                        duration: 850 + (index % 4) * 100
                        easing.type: Easing.OutCubic
                    }

                    NumberAnimation on y {
                        running: Qt.application.state === Qt.ApplicationActive
                        to: Math.sin(petal.angle) * petal.distance
                           + units.gu(1.5)
                        duration: 950 + (index % 4) * 90
                        easing.type: Easing.OutCubic
                    }

                    NumberAnimation on opacity {
                        running: Qt.application.state === Qt.ApplicationActive
                        from: 0.95
                        to: 0
                        duration: 1050
                        easing.type: Easing.InQuad
                    }

                    NumberAnimation on rotation {
                        running: Qt.application.state === Qt.ApplicationActive
                        to: petal.rotation + (index % 2 === 0 ? 190 : -190)
                        duration: 1000
                        easing.type: Easing.OutQuad
                    }
                }
            }

            Timer {
                interval: 1200
                running: Qt.application.state === Qt.ApplicationActive
                onTriggered: burst.destroy()
            }
        }
    }
}

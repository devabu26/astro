import QtQuick 2.7

// Decorative background effects for the login and storage screens.
// Effects are selected by the active theme through login.animation.
Item {
    id: root

    // Boolean state
    property bool fallingLeavesEnabled: false

    // String state
    property string animationStyle: "none"

    // Colour values
    property color accentColour: "#C34E78"
    property color secondaryColour: "#E58EAC"

    anchors.fill: parent
    visible: animationStyle !== "none"
    clip: true

    // Christmas snowfall. Keep it sparse and understated: tiny flakes,
    // slow movement, low contrast and plenty of clear space for the UI.
    Item {
        id: snowfall
        anchors.fill: parent
        visible: root.animationStyle === "snow"
        clip: true

        Repeater {
            model: 30

            delegate: Item {
                id: snowflake

                property real phase: ((index * 37) % 19) / 19
                property real startX: ((index * 47 + 13) % 101) / 101
                                      * Math.max(0, root.width - width)
                property real drift: ((index % 5) - 2) * units.gu(0.45)
                property real flakeSize: units.dp(2.0 + (index % 3) * 0.8)
                property int fallDuration: 15500 + (index % 7) * 1250

                width: flakeSize * 2.4
                height: flakeSize * 2.4
                x: startX
                // Every flake starts above the viewport. Stagger only
                // their timing and a small off-screen vertical offset so
                // flakes enter naturally from the top instead of appearing
                // halfway down the screen.
                y: -height - (((index * 29 + 7) % 97) / 97) * units.gu(8)

                Rectangle {
                    anchors.centerIn: parent
                    width: snowflake.flakeSize
                    height: width
                    radius: width / 2
                    color: "#F4F7F2"
                    opacity: 0.22 + (index % 4) * 0.055
                }

                SequentialAnimation {
                    running: root.visible && snowfall.visible &&
                             Qt.application.state === Qt.ApplicationActive
                    loops: Animation.Infinite

                    PauseAnimation {
                        duration: snowflake.phase * 2600
                    }

                    ParallelAnimation {
                        NumberAnimation {
                            target: snowflake
                            property: "y"
                            from: snowflake.y
                            to: snowfall.height + snowflake.height + units.gu(4)
                            duration: snowflake.fallDuration
                            easing.type: Easing.Linear
                        }
                        NumberAnimation {
                            target: snowflake
                            property: "x"
                            to: snowflake.startX + snowflake.drift
                            duration: snowflake.fallDuration
                            easing.type: Easing.InOutSine
                        }
                        NumberAnimation {
                            target: snowflake
                            property: "rotation"
                            to: index % 2 === 0 ? 12 : -12
                            duration: snowflake.fallDuration
                            easing.type: Easing.Linear
                        }
                    }

                    ScriptAction {
                        script: {
                            snowflake.x = snowflake.startX
                            snowflake.y = -snowflake.height
                            snowflake.rotation = 0
                        }
                    }
                }
            }
        }
    }

    // Cherry blossom particles. Each delegate has a stable, staggered
    // starting position and a gentle falling/sideways drift.
    Repeater {
        model: root.animationStyle === "particles" ? 22 : 0

        delegate: Item {
            id: particle

            property real phase: (index * 0.61803398875) % 1
            property real drift: ((index % 5) - 2) * units.gu(1.2)
            property real size: units.gu(0.65 + (index % 4) * 0.18)

            width: size * 2.4
            height: size * 2.4
            x: phase * (root.width - width)
            y: -height - (index * root.height / 22)

            Item {
                anchors.centerIn: parent
                width: particle.size * 2
                height: particle.size * 2
                rotation: 45

                Rectangle {
                    anchors.centerIn: parent
                    width: particle.size * 0.8
                    height: particle.size * 0.8
                    radius: width / 2
                    color: index % 3 === 0 ? root.secondaryColour : root.accentColour
                    opacity: 0.55
                }

                Repeater {
                    model: 4
                    delegate: Rectangle {
                        width: particle.size * 0.72
                        height: particle.size * 1.05
                        radius: width / 2
                        color: index % 3 === 0 ? root.secondaryColour : root.accentColour
                        opacity: 0.42
                        x: parent.width / 2 - width / 2
                        y: index === 0 ? 0
                           : index === 1 ? parent.height - height
                           : parent.height / 2 - height / 2
                        rotation: index * 90
                    }
                }
            }

            SequentialAnimation {
                running: root.visible &&
                         Qt.application.state === Qt.ApplicationActive
                loops: Animation.Infinite

                PauseAnimation {
                    duration: particle.phase * 4200
                }

                ParallelAnimation {
                    NumberAnimation {
                        target: particle
                        property: "y"
                        from: -particle.height
                        to: root.height + particle.height
                        duration: 9500 + (index % 6) * 1100
                        easing.type: Easing.Linear
                    }
                    NumberAnimation {
                        target: particle
                        property: "x"
                        from: particle.phase * (root.width - particle.width)
                        to: particle.phase * (root.width - particle.width) + particle.drift
                        duration: 9500 + (index % 6) * 1100
                        easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                        target: particle
                        property: "rotation"
                        from: 0
                        to: (index % 2 === 0 ? 1 : -1) * (100 + index * 13)
                        duration: 9500 + (index % 6) * 1100
                        easing.type: Easing.Linear
                    }
                }

                ScriptAction {
                    script: {
                        particle.x = particle.phase * (root.width - particle.width)
                        particle.y = -particle.height
                    }
                }
            }
        }
    }

    // Gothic loading leaves also appear on the encrypted-storage and
    // Matrix login screens. This layer is independent of the selected
    // background animation, so Gothic can keep its monochrome stripes.
    Item {
        id: fallingLeaves
        anchors.fill: parent
        visible: root.fallingLeavesEnabled
        clip: true

        Repeater {
            model: 9

            delegate: Item {
                id: leaf
                width: units.gu(2.1)
                height: units.gu(3.0)
                x: ((index * 37 + 11) % 100) / 100 * Math.max(0, root.width - width)
                y: -height - (index * root.height / 9)
                opacity: 0.82 - (index % 3) * 0.08
                rotation: index * 41

                Canvas {
                    anchors.fill: parent
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.beginPath()
                        ctx.moveTo(width * 0.5, 0)
                        ctx.bezierCurveTo(width * 0.10, height * 0.20,
                                          width * 0.06, height * 0.76,
                                          width * 0.5, height)
                        ctx.bezierCurveTo(width * 0.94, height * 0.76,
                                          width * 0.90, height * 0.20,
                                          width * 0.5, 0)
                        ctx.closePath()
                        ctx.fillStyle = "#24212A"
                        ctx.fill()
                        ctx.beginPath()
                        ctx.moveTo(width * 0.5, height * 0.08)
                        ctx.lineTo(width * 0.5, height * 0.92)
                        ctx.strokeStyle = "#77717F"
                        ctx.lineWidth = 1.1
                        ctx.stroke()
                    }
                }

                SequentialAnimation {
                    running: root.visible && root.fallingLeavesEnabled &&
                             Qt.application.state === Qt.ApplicationActive
                    loops: Animation.Infinite
                    PauseAnimation { duration: index * 430 }
                    ParallelAnimation {
                        NumberAnimation {
                            target: leaf
                            property: "y"
                            from: -leaf.height
                            to: root.height + leaf.height
                            duration: 8200 + (index % 5) * 720
                            easing.type: Easing.Linear
                        }
                        NumberAnimation {
                            target: leaf
                            property: "x"
                            from: leaf.x
                            to: leaf.x + ((index % 2) ? units.gu(3) : -units.gu(3))
                            duration: 8200 + (index % 5) * 720
                            easing.type: Easing.InOutSine
                        }
                        NumberAnimation {
                            target: leaf
                            property: "rotation"
                            to: leaf.rotation + (index % 2 ? 150 : -150)
                            duration: 8200 + (index % 5) * 720
                            easing.type: Easing.Linear
                        }
                    }
                    ScriptAction {
                        script: {
                            leaf.x = ((index * 37 + 11) % 100) / 100 * Math.max(0, root.width - leaf.width)
                            leaf.y = -leaf.height
                            leaf.rotation = index * 41
                        }
                    }
                }
            }
        }
    }

    // A seamless moving stripe field. Rather than animating each stripe
    // across the whole screen (which leaves gaps and visibly restarts),
    // move a repeating set by exactly one stripe interval. Since the
    // pattern repeats at that interval, the loop boundary is invisible.
    Item {
        id: stripeField
        anchors.fill: parent
        visible: root.animationStyle === "stripes"
        clip: true

        property real stripeSpacing: units.gu(5.5)
        property real stripeThickness: units.gu(0.8)
        property real offset: 0
        // Rotated stripes extend beyond the top and bottom of their
        // unrotated rectangles. Keep enough extra rows outside the viewport
        // so the pattern never exposes an empty edge while moving.
        property int stripeMargin: Math.ceil(
            (root.width * 1.8 * 0.31 + stripeThickness) /
            (2 * stripeSpacing)
        ) + 2
        property int stripeCount:
            Math.ceil(root.height / stripeSpacing) + stripeMargin * 2 + 1

        NumberAnimation on offset {
            from: 0
            to: stripeField.stripeSpacing
            duration: 2600
            loops: Animation.Infinite
            running: stripeField.visible &&
                     Qt.application.state === Qt.ApplicationActive
            easing.type: Easing.Linear
        }

        Repeater {
            model: stripeField.stripeCount

            delegate: Rectangle {
                width: root.width * 1.8
                height: stripeField.stripeThickness
                x: (root.width - width) / 2
                y: index * stripeField.stripeSpacing
                   - stripeField.stripeSpacing * stripeField.stripeMargin
                   - stripeField.offset
                rotation: -18
                transformOrigin: Item.Center
                color: index % 2 === 0
                       ? root.accentColour : root.secondaryColour
                opacity: 0.24
            }
        }
    }

}

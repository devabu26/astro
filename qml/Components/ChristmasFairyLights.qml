import QtQuick 2.7
import Lomiri.Components 1.3

// Lightweight Christmas fairy lights. The simple layered circles avoid
// per-bulb shader effects, keeping the decoration inexpensive on mobile.
Item {
    id: root

    // Boolean state
    property bool active: false

    // Object and collection values
    readonly property var bulbColours: [
        "#F06B68", "#FFD477", "#80C98D", "#8CCEF0",
        "#F06B68", "#FFD477", "#80C98D", "#8CCEF0",
        "#F06B68", "#FFD477", "#80C98D", "#8CCEF0"
    ]

    visible: active
    height: units.gu(3.2)
    clip: false

    // A fine, slightly warm wire along the top edge.
    Rectangle {
        x: 0
        y: units.gu(0.55)
        width: parent.width
        height: units.dp(1)
        color: "#A9A27E"
        opacity: 0.78
    }

    Repeater {
        model: 12

        delegate: Item {
            id: light
            width: root.width / 12
            height: root.height
            x: index * width

            property color lightColour: root.bulbColours[index]

            // Short hanging wire and socket.
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: units.gu(0.52)
                width: units.dp(1)
                height: units.gu(0.45)
                color: "#A9A27E"
            }

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: units.gu(0.88)
                width: units.dp(5)
                height: units.dp(3)
                radius: units.dp(1)
                color: "#C5B78B"
            }

            // A restrained halo, animated independently for a natural twinkle.
            Rectangle {
                id: halo
                anchors.horizontalCenter: parent.horizontalCenter
                y: units.gu(0.88)
                width: units.dp(19)
                height: units.dp(19)
                radius: width / 2
                color: light.lightColour
                opacity: 0.17

                SequentialAnimation on opacity {
                    running: root.active &&
                             Qt.application.state === Qt.ApplicationActive
                    loops: Animation.Infinite
                    NumberAnimation {
                        to: 0.34
                        duration: 1700 + index * 190
                        easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                        to: 0.14
                        duration: 2100 + index * 150
                        easing.type: Easing.InOutSine
                    }
                }
            }

            // Small glass bulb with a warm highlight.
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: units.gu(0.94)
                width: units.dp(7)
                height: units.dp(11)
                radius: width / 2
                border.width: units.dp(0.5)
                border.color: "#FFF1D0"
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#FFFFE7" }
                    GradientStop { position: 0.28; color: light.lightColour }
                    GradientStop { position: 1.0; color: Qt.darker(light.lightColour, 1.35) }
                }

                SequentialAnimation on opacity {
                    running: root.active &&
                             Qt.application.state === Qt.ApplicationActive
                    loops: Animation.Infinite
                    NumberAnimation {
                        to: 0.96
                        duration: 1850 + index * 160
                        easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                        to: 0.72
                        duration: 1950 + index * 130
                        easing.type: Easing.InOutSine
                    }
                }

                Rectangle {
                    x: units.dp(1.5)
                    y: units.dp(2)
                    width: units.dp(2)
                    height: units.dp(3)
                    radius: width / 2
                    color: "#DFFFFFFF"
                }
            }
        }
    }
}

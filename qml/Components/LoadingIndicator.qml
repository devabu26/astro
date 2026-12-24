
import QtQuick 2.7
import Lomiri.Components 1.3

Item {
    id: root


    // Boolean state
    property bool active: true
    readonly property bool blackLeavesEnabled: themeManager && themeManager.values["loading.leaves"] === "black"

    // Real-valued dimensions
    property real labelSize: units.gu(1.5)
    property real spinnerSize: units.gu(3)

    // String state
    property string label: qsTranslate("LoadingIndicator", "Loading…")

    // Object references
    property var themeManager

    // Gothic theme: a small drift of black leaves behind the spinner.
    Item {
        anchors.fill: parent
        visible: root.blackLeavesEnabled
        clip: true
        z: 0

        Repeater {
            model: 7

            delegate: Item {
                id: fallingLeaf
                width: units.gu(2.0)
                height: units.gu(3.0)
                x: root.width > width
                   ? ((index * 37 + 13) % 100) / 100 * (root.width - width)
                   : 0
                y: -height
                opacity: 0.95 - (index % 3) * 0.08
                rotation: index * 47

                Canvas {
                    anchors.fill: parent
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.beginPath()
                        ctx.moveTo(width * 0.5, 0)
                        ctx.bezierCurveTo(width * 0.12, height * 0.22,
                                          width * 0.04, height * 0.72,
                                          width * 0.5, height)
                        ctx.bezierCurveTo(width * 0.96, height * 0.72,
                                          width * 0.88, height * 0.22,
                                          width * 0.5, 0)
                        ctx.closePath()
                        // Silver-charcoal leaves remain visible against Gothic's
                        // near-black loading background.
                        ctx.fillStyle = "#555555"
                        ctx.fill()
                        ctx.beginPath()
                        ctx.moveTo(width * 0.5, height * 0.08)
                        ctx.lineTo(width * 0.5, height * 0.91)
                        ctx.strokeStyle = "#B0B0B0"
                        ctx.lineWidth = 1.0
                        ctx.stroke()
                    }
                }

                SequentialAnimation {
                    running: root.active && root.blackLeavesEnabled &&
                             Qt.application.state === Qt.ApplicationActive
                    loops: Animation.Infinite
                    PauseAnimation { duration: index * 360 }
                    NumberAnimation {
                        target: fallingLeaf
                        property: "y"
                        from: -fallingLeaf.height
                        to: root.height + fallingLeaf.height
                        duration: 4200 + index * 310
                        easing.type: Easing.Linear
                    }
                }

                NumberAnimation on rotation {
                    from: index * 47
                    to: index * 47 + 180
                    duration: 5200 + index * 280
                    loops: Animation.Infinite
                    running: root.active && root.blackLeavesEnabled &&
                             Qt.application.state === Qt.ApplicationActive
                }
            }
        }
    }

    Column {
        anchors.centerIn: parent
        spacing: units.gu(0.3)

        Text {
            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
            id: spinner

            anchors.horizontalCenter: parent.horizontalCenter

            text: "⟳"
            color: root.themeManager ? root.themeManager.values["loading.spinner"] : "#80B9E8"

            font.pixelSize: root.spinnerSize

            RotationAnimation on rotation {
                from: 0
                to: 360
                duration: 900
                loops: Animation.Infinite
                running: root.active &&
                         Qt.application.state === Qt.ApplicationActive
            }
        }

        Text {
            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
            text: root.label
            color: root.themeManager ? root.themeManager.values["loading.label"] : "#9AABBA"

            font.pixelSize: root.labelSize
            horizontalAlignment: Text.AlignHCenter
        }
    }
}

import QtQuick 2.7

// Lightweight, theme-aware side ornaments. All artwork is drawn locally;
// no images or external assets are needed.
Item {
    id: root

    // Boolean state
    property bool active: false

    // Integer state
    readonly property int repeatCount: density === "dense" ? 13 : density === "sparse" ? 5 : 8

    // Real-valued state
    property real bannerWidth: units.gu(2.4)
    property real decorationOpacity: 0.82

    // String state
    property string density: "normal"
    property string style: "minimal"

    // Colour values
    property color primaryColour: "#38234F"
    property color secondaryColour: "#B58A32"

    visible: active && style !== "none"
    clip: true

    Repeater {
        model: 2
        delegate: Item {
            id: banner
            property bool onLeft: index === 0
            width: root.bannerWidth
            height: root.height
            anchors.left: onLeft ? parent.left : undefined
            anchors.right: onLeft ? undefined : parent.right
            clip: true
            opacity: root.decorationOpacity

            Rectangle {
                anchors.fill: parent
                color: root.primaryColour
            }

            // Quiet inset frame used by the framed and ornamental styles.
            Rectangle {
                anchors.fill: parent
                anchors.margins: units.gu(0.35)
                color: "transparent"
                border.width: root.style === "minimal" ? units.gu(0.08) : units.gu(0.12)
                border.color: root.secondaryColour
                opacity: root.style === "minimal" || root.style === "deco"
                         || root.style === "gothic" ? 0.72 : 0
            }

            Canvas {
                anchors.fill: parent
                visible: root.style !== "none"
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                Connections {
                    target: root
                    onStyleChanged: canvas.requestPaint()
                    onDensityChanged: canvas.requestPaint()
                    onPrimaryColourChanged: canvas.requestPaint()
                    onSecondaryColourChanged: canvas.requestPaint()
                }
                id: canvas
                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    var mid = width / 2
                    var gold = root.secondaryColour
                    var step = height / root.repeatCount
                    ctx.lineWidth = Math.max(1, units.gu(0.10))
                    ctx.strokeStyle = gold
                    ctx.fillStyle = gold

                    if (root.style === "minimal") {
                        ctx.globalAlpha = 0.55
                        ctx.beginPath()
                        ctx.moveTo(mid, 0)
                        ctx.lineTo(mid, height)
                        ctx.stroke()
                    } else if (root.style === "deco") {
                        ctx.globalAlpha = 0.78
                        for (var d = -1; d < root.repeatCount + 1; d++) {
                            var y = d * step
                            ctx.beginPath()
                            ctx.moveTo(mid, y + step * 0.12)
                            ctx.lineTo(width * 0.82, y + step * 0.5)
                            ctx.lineTo(mid, y + step * 0.88)
                            ctx.lineTo(width * 0.18, y + step * 0.5)
                            ctx.closePath()
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.arc(mid, y + step * 0.5, Math.max(1, width * 0.055), 0, Math.PI * 2)
                            ctx.fill()
                        }
                    } else if (root.style === "gothic" || root.style === "glass") {
                        ctx.globalAlpha = root.style === "glass" ? 0.9 : 0.7
                        for (var g = -1; g < root.repeatCount + 1; g++) {
                            var gy = g * step
                            var archW = width * 0.72
                            var archH = step * 0.78
                            ctx.beginPath()
                            ctx.moveTo(mid - archW / 2, gy + step)
                            ctx.lineTo(mid - archW / 2, gy + archH * 0.55)
                            ctx.quadraticCurveTo(mid, gy - step * 0.05, mid + archW / 2, gy + archH * 0.55)
                            ctx.lineTo(mid + archW / 2, gy + step)
                            ctx.stroke()
                            if (root.style === "glass") {
                                ctx.globalAlpha = 0.18
                                ctx.fillStyle = gold
                                ctx.fill()
                                ctx.globalAlpha = 0.9
                            }
                            ctx.beginPath()
                            ctx.moveTo(mid, gy + step * 0.12)
                            ctx.lineTo(mid, gy + step)
                            ctx.stroke()
                        }
                    } else if (root.style === "botanical") {
                        ctx.globalAlpha = 0.75
                        for (var b = -1; b < root.repeatCount + 1; b++) {
                            var by = b * step
                            ctx.beginPath()
                            ctx.moveTo(mid, by)
                            ctx.quadraticCurveTo(width * 0.12, by + step * 0.5, mid, by + step)
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.moveTo(mid, by + step * 0.34)
                            ctx.quadraticCurveTo(width * 0.08, by + step * 0.08, width * 0.34, by + step * 0.34)
                            ctx.quadraticCurveTo(width * 0.08, by + step * 0.58, mid, by + step * 0.34)
                            ctx.moveTo(mid, by + step * 0.72)
                            ctx.quadraticCurveTo(width * 0.92, by + step * 0.46, width * 0.66, by + step * 0.72)
                            ctx.quadraticCurveTo(width * 0.92, by + step * 0.98, mid, by + step * 0.72)
                            ctx.stroke()
                        }
                    } else if (root.style === "circuit") {
                        ctx.globalAlpha = 0.8
                        for (var c = -1; c < root.repeatCount + 1; c++) {
                            var cy = c * step
                            var side = c % 2 === 0 ? 1 : -1
                            ctx.beginPath()
                            ctx.moveTo(mid, cy)
                            ctx.lineTo(mid, cy + step * 0.28)
                            ctx.lineTo(mid + side * width * 0.28, cy + step * 0.28)
                            ctx.lineTo(mid + side * width * 0.28, cy + step * 0.78)
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.arc(mid + side * width * 0.28, cy + step * 0.78, Math.max(1, width * 0.06), 0, Math.PI * 2)
                            ctx.fill()
                        }
                    } else {
                        // Legacy stripe appearance, retained as an option.
                        ctx.globalAlpha = 0.75
                        for (var st = 0; st < root.repeatCount; st++) {
                            ctx.fillRect(0, st * step, width, step * 0.48)
                        }
                    }
                }
            }

            // A restrained outer highlight gives the decoration a clean edge.
            Rectangle {
                width: units.gu(0.08)
                height: parent.height
                anchors.left: parent.left
                color: root.secondaryColour
                opacity: 0.65
            }
        }
    }
}

import QtQuick 2.7

// Optional full-height side decorations, enabled by the active theme.
// The app page reserves the same width so these remain decorative only.
Item {
    id: root

    property bool enabled: false
    property real bannerWidth: units.gu(3.2)
    property color primaryColour: "#38234F"
    property color secondaryColour: "#B58A32"
    property real stripeHeight: units.gu(1.2)

    visible: enabled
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

            Rectangle {
                anchors.fill: parent
                color: root.primaryColour
            }

            Repeater {
                model: Math.ceil(root.height / Math.max(1, root.stripeHeight))

                delegate: Rectangle {
                    width: banner.width
                    height: root.stripeHeight
                    x: 0
                    y: index * root.stripeHeight
                    color: index % 2 === 0
                        ? root.secondaryColour
                        : root.primaryColour
                }
            }

            Rectangle {
                width: units.gu(0.22)
                height: parent.height
                anchors.left: parent.left
                color: root.secondaryColour
                opacity: 0.9
            }

            Rectangle {
                width: units.gu(0.22)
                height: parent.height
                anchors.right: parent.right
                color: root.secondaryColour
                opacity: 0.9
            }
        }
    }
}

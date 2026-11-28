import QtQuick 2.7
import Lomiri.Components 1.3

Item {
    id: root

    property var themeManager

    property string body: ""

    width: parent ? parent.width : 0
    height: eventText.implicitHeight + units.gu(1.5)

    Text {
        id: eventText
        font.family: root.themeManager ? root.themeManager.value("text.font_family", "Ubuntu") : "Ubuntu"

        anchors {
            left: parent.left
            right: parent.right
            verticalCenter: parent.verticalCenter
        }

        text: "[" + root.body + "]"
        color: root.themeManager ? root.themeManager.value("text.secondary", "#A8B7C5") : "#91a3af"
        font.pixelSize: units.gu(1.5 * (root.themeManager ? root.themeManager.value("text.body_size", 1.8) / 1.8 : 1.0))
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.Wrap
    }
}

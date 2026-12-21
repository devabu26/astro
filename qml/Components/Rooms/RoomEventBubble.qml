import QtQuick 2.7
import Lomiri.Components 1.3

Item {
    id: root

    // String state
    property string body: ""
    property string timestamp: ""

    // Object references
    property var themeManager

    width: parent ? parent.width : 0
    height: eventText.implicitHeight + units.gu(1.5)

    Text {
        id: eventText
        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"

        anchors {
            left: parent.left
            right: parent.right
            verticalCenter: parent.verticalCenter
        }

        text: "[" + root.body + "]" +
              (root.timestamp !== "" ? " · " + root.timestamp : "")
        color: root.themeManager ? root.themeManager.values["text.secondary"] : "#91a3af"
        font.pixelSize: units.gu(1.5 * (root.themeManager ? root.themeManager.values["text.body_size"] / 1.8 : 1.0))
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.Wrap
    }
}

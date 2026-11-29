
import QtQuick 2.7
import Lomiri.Components 1.3

Item {
    id: root


    property var themeManager
    property string label: "Loading…"
    property real spinnerSize: units.gu(3)
    property real labelSize: units.gu(1.5)
    property bool active: true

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
                running: root.active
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

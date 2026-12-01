import QtQuick 2.7
import QtQuick.Controls 2.12 as Controls

Controls.Button {
    id: control

    // Lomiri.Components.Button exposes a colour property. Preserve that
    // interface for the desktop compatibility layer.
    property color color: "#3B82A0"
    property color textColor: "white"

    implicitHeight: Math.max(40, contentItem.implicitHeight + 18)
    implicitWidth: Math.max(100, contentItem.implicitWidth + 28)

    contentItem: Text {
        text: control.text
        font: control.font
        color: control.enabled ? control.textColor : "#99FFFFFF"
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    background: Rectangle {
        radius: 6
        color: !control.enabled ? Qt.darker(control.color, 1.35)
             : control.down ? Qt.darker(control.color, 1.2)
             : control.hovered ? Qt.lighter(control.color, 1.12)
             : control.color
        border.width: control.visualFocus ? 2 : 0
        border.color: Qt.lighter(control.color, 1.5)
    }
}

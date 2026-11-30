import QtQuick 2.7
import QtQuick.Controls 2.12 as Controls

Controls.Switch {
    id: control

    // Keep the common Lomiri switch sizing and property surface.
    implicitWidth: Math.max(implicitContentWidth + indicator.width + spacing, 72)
    implicitHeight: Math.max(40, implicitContentHeight, indicator.height)
}

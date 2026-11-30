import QtQuick 2.7
import QtQuick.Controls 2.12 as Controls

Controls.TextField {
    id: control

    // Match the common Lomiri TextField API used by Astro's settings pages.
    implicitHeight: Math.max(40, contentHeight + topPadding + bottomPadding)
    selectByMouse: true
}
import QtQuick 2.7
import QtQuick.Controls 2.12 as Controls

Controls.BusyIndicator {
    id: indicator

    // Lomiri ActivityIndicator exposes the same running/visible contract
    // used by Astro's media loading states.
    implicitWidth: units.gu(4)
    implicitHeight: units.gu(4)
}

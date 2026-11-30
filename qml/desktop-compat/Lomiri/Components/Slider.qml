import QtQuick 2.7
import QtQuick.Controls 2.12 as Controls

Controls.Slider {
    id: control

    // Lomiri.Components.Slider uses minimumValue / maximumValue;
    // Qt Quick Controls 2 uses from / to.
    property real minimumValue: 0
    property real maximumValue: 1

    from: minimumValue
    to: maximumValue
}

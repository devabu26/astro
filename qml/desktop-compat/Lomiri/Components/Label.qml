import QtQuick 2.7
import QtQuick.Controls 2.12 as Controls

Controls.Label {
    id: control

    // Lomiri Label uses fontSize as a named-size alias in several pages.
    property string fontSize: "medium"

    font.pixelSize: fontSize === "small" ? 12
                    : fontSize === "large" ? 20
                    : fontSize === "x-large" ? 24
                    : 16
}

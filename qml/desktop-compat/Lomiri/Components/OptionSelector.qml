import QtQuick 2.7
import QtQuick.Controls 2.12 as Controls

// Desktop-only counterpart to Lomiri's OptionSelector. Keep the public
// properties used by Astro's shared settings pages while using the native
// Qt Quick Controls dropdown on desktop.
Item {
    id: control

    property alias model: comboBox.model
    property alias selectedIndex: comboBox.currentIndex
    property alias delegate: comboBox.delegate

    signal delegateClicked(int index)

    implicitWidth: comboBox.implicitWidth
    implicitHeight: comboBox.implicitHeight

    Controls.ComboBox {
        id: comboBox
        anchors.fill: parent
        textRole: model && model.length > 0 && typeof model[0] === "object" ? "label" : ""

        onActivated: control.delegateClicked(index)
    }
}

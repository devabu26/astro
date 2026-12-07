import QtQuick 2.7
import Lomiri.Components 1.3

Item {
    id: root

    property alias text: input.text
    property alias echoMode: input.echoMode
    property alias inputMethodHints: input.inputMethodHints
    property alias validator: input.validator
    property string placeholderText: ""
    property color fieldBackground: themeManager
        ? themeManager.values["login.input_background"] : "#F5F7F9"
    property color fieldText: themeManager
        ? themeManager.values["text.primary"] : "#17232E"
    property color placeholderColor: themeManager
        ? themeManager.values["text.secondary"] : "#5F7180"
    property color fieldBorder: themeManager
        ? themeManager.values["components.border"] : "#D5DEE5"
    property var themeManager
    property string fontFamily: themeManager
        ? themeManager.values["text.font_family"] : "Ubuntu"
    property real fontScale: themeManager
        ? themeManager.values["text.body_size"] / 1.8 : 1.0

    signal accepted()

    implicitHeight: units.gu(5.5)

    function forceActiveFocus() {
        input.forceActiveFocus()
    }

    Rectangle {
        anchors.fill: parent
        radius: units.gu(0.8)
        color: root.fieldBackground
        border.width: input.activeFocus ? units.gu(0.2) : units.gu(0.1)
        border.color: input.activeFocus
            ? (root.themeManager ? root.themeManager.values["components.accent"] : "#356F9A")
            : root.fieldBorder
    }

    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: units.gu(1.2)
        anchors.rightMargin: units.gu(1.2)
        verticalAlignment: TextInput.AlignVCenter
        color: root.fieldText
        selectionColor: root.themeManager
            ? root.themeManager.values["components.selection"] : "#A9C9DD"
        selectedTextColor: root.fieldText
        font.family: root.fontFamily
        font.pixelSize: units.gu(1.8 * root.fontScale)
        clip: true
        onAccepted: root.accepted()
    }

    Text {
        anchors.fill: input
        verticalAlignment: Text.AlignVCenter
        text: root.placeholderText
        color: root.placeholderColor
        font.family: root.fontFamily
        font.pixelSize: units.gu(1.8 * root.fontScale)
        visible: input.text.length === 0 && input.preeditText.length === 0
        elide: Text.ElideRight
    }
}

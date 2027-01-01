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
    property var themeManager: typeof astroThemeManager !== "undefined" ? astroThemeManager : null

    readonly property color primaryText: themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color surfaceColor: themeManager ? themeManager.values["background.surface_raised"] : "#263B4D"
    readonly property color borderColor: themeManager ? themeManager.values["components.border"] : "#30414E"
    readonly property color accentColor: themeManager ? themeManager.values["components.accent"] : "#A78BFA"
    readonly property color accentText: themeManager ? themeManager.values["components.accent_text"] : "#FFFFFF"

    signal delegateClicked(int index)

    implicitWidth: comboBox.implicitWidth
    implicitHeight: comboBox.implicitHeight

    Controls.ComboBox {
        id: comboBox
        anchors.fill: parent
        textRole: model && model.length > 0 && typeof model[0] === "object" ? "label" : ""

        palette.window: control.surfaceColor
        palette.base: control.surfaceColor
        palette.button: control.surfaceColor
        palette.text: control.primaryText
        palette.buttonText: control.primaryText
        palette.highlight: control.accentColor
        palette.highlightedText: control.accentText

        background: Rectangle {
            color: control.surfaceColor
            border.color: control.borderColor
            border.width: 1
            radius: 4
        }

        contentItem: Text {
            leftPadding: 8
            rightPadding: comboBox.indicator.width + 8
            text: comboBox.displayText
            font: comboBox.font
            color: control.primaryText
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }

        popup.background: Rectangle {
            color: control.surfaceColor
            border.color: control.borderColor
            border.width: 1
            radius: 4
        }

        onActivated: control.delegateClicked(index)
    }
}

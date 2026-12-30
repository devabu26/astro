import QtQuick 2.7
import QtQuick.Controls 2.12 as Controls

// Desktop delegate matching the text/subText interface used by Astro's
// language selector. ItemDelegate preserves ComboBox popup selection and
// keyboard navigation behaviour.
Controls.ItemDelegate {
    id: control

    property string subText: ""
    property var themeManager: typeof astroThemeManager !== "undefined" ? astroThemeManager : null
    readonly property color primaryText: themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color secondaryText: themeManager ? themeManager.values["text.secondary"] : "#A8B7C5"
    readonly property color surfaceColor: themeManager ? themeManager.values["background.surface_raised"] : "#263B4D"
    readonly property color borderColor: themeManager ? themeManager.values["components.border"] : "#30414E"
    readonly property color accentColor: themeManager ? themeManager.values["components.accent"] : "#A78BFA"
    readonly property color accentText: themeManager ? themeManager.values["components.accent_text"] : "#FFFFFF"

    implicitHeight: Math.max(44, contentItem.implicitHeight + topPadding + bottomPadding)

    background: Rectangle {
        color: control.highlighted ? control.accentColor : control.surfaceColor
        border.color: control.borderColor
        border.width: 1
    }

    contentItem: Column {
        spacing: 2
        width: parent ? parent.width : implicitWidth

        Text {
            width: parent.width
            text: control.text
            color: control.highlighted ? control.accentText : control.primaryText
            font: control.font
            elide: Text.ElideRight
        }

        Text {
            width: parent.width
            visible: control.subText.length > 0 && control.subText !== " "
            text: control.subText
            textFormat: Text.RichText
            color: control.highlighted ? control.accentText : control.secondaryText
            font.pixelSize: Math.max(10, control.font.pixelSize * 0.85)
            elide: Text.ElideRight
        }
    }
}

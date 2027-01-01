import QtQuick 2.7
import Lomiri.Components 1.3

// A platform-independent, Astro-themed dropdown. The option list expands
// inline so it is not clipped by the settings page's Flickable on Ubuntu Touch.
Item {
    id: root

    property var model: []
    property int selectedIndex: 0
    property var themeManager
    property bool expanded: false

    readonly property color surfaceColor: themeManager
        ? themeManager.values["background.surface_raised"] : "#263B4D"
    readonly property color popupColor: themeManager
        ? themeManager.values["background.surface"] : "#1B2935"
    readonly property color primaryText: themeManager
        ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color secondaryText: themeManager
        ? themeManager.values["text.secondary"] : "#A8B7C5"
    readonly property color borderColor: themeManager
        ? themeManager.values["components.border"] : "#30414E"
    readonly property color accentColor: themeManager
        ? themeManager.values["components.accent"] : "#A78BFA"
    readonly property color accentText: themeManager
        ? themeManager.values["components.accent_text"] : "#FFFFFF"
    readonly property real rowHeight: units.gu(5.5)
    readonly property int visibleRows: Math.min(model ? model.length : 0, 6)

    signal activated(int index)

    implicitHeight: rowHeight + (expanded && visibleRows > 0
        ? units.gu(0.5) + visibleRows * rowHeight : 0)
    height: implicitHeight

    function optionLabel(option) {
        if (option === null || option === undefined)
            return ""
        return typeof option === "object" ? (option.label || "") : String(option)
    }

    function progressColor(percent) {
        if (percent < 20)
            return "#F44336"
        if (percent >= 90)
            return "#4CAF50"
        var amount = (percent - 20) / 70
        return Qt.rgba(
            (244 + (76 - 244) * amount) / 255,
            (67 + (175 - 67) * amount) / 255,
            (54 + (80 - 54) * amount) / 255, 1)
    }

    Rectangle {
        id: selector
        anchors.left: parent.left
        anchors.right: parent.right
        height: root.rowHeight
        radius: units.gu(0.8)
        color: root.surfaceColor
        border.width: units.gu(0.1)
        border.color: root.expanded ? root.accentColor : root.borderColor

        Row {
            anchors.fill: parent
            anchors.leftMargin: units.gu(1.2)
            anchors.rightMargin: units.gu(1.2)
            spacing: units.gu(1)

            Text {
                width: parent.width - arrow.width - units.gu(1)
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                text: root.model && root.selectedIndex >= 0
                    && root.selectedIndex < root.model.length
                    ? root.optionLabel(root.model[root.selectedIndex]) : ""
                color: root.primaryText
                font.family: root.themeManager
                    ? root.themeManager.values["text.font_family"] : "Ubuntu"
                font.pixelSize: units.gu(root.themeManager
                    ? root.themeManager.values["text.body_size"] : 1.8)
                elide: Text.ElideRight
            }

            Text {
                id: arrow
                anchors.verticalCenter: parent.verticalCenter
                text: root.expanded ? "▴" : "▾"
                color: root.secondaryText
                font.pixelSize: units.gu(2)
            }
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.expanded = !root.expanded
        }
    }

    Rectangle {
        id: optionPanel
        anchors.top: selector.bottom
        anchors.topMargin: units.gu(0.5)
        anchors.left: parent.left
        anchors.right: parent.right
        height: root.expanded && root.visibleRows > 0
            ? root.visibleRows * root.rowHeight : 0
        visible: root.expanded && root.visibleRows > 0
        clip: true
        radius: units.gu(0.8)
        color: root.popupColor
        border.width: units.gu(0.1)
        border.color: root.borderColor

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: optionsColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: optionsColumn
                width: parent.width

                Repeater {
                    model: root.model || []

                    delegate: Rectangle {
                        width: optionsColumn.width
                        height: root.rowHeight
                        color: optionMouse.pressed
                            ? root.surfaceColor : root.popupColor

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: units.gu(1.2)
                            anchors.rightMargin: units.gu(1.2)
                            spacing: units.gu(1)

                            Text {
                                width: parent.width - progress.width - units.gu(1)
                                height: parent.height
                                verticalAlignment: Text.AlignVCenter
                                text: root.optionLabel(modelData)
                                color: root.primaryText
                                font.family: root.themeManager
                                    ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                font.pixelSize: units.gu(root.themeManager
                                    ? root.themeManager.values["text.body_size"] : 1.8)
                                elide: Text.ElideRight
                            }

                            Text {
                                id: progress
                                anchors.verticalCenter: parent.verticalCenter
                                visible: modelData && typeof modelData === "object"
                                    && modelData.percent >= 0 && modelData.percent < 100
                                text: visible ? modelData.percent + "%" : ""
                                color: visible
                                    ? root.progressColor(modelData.percent)
                                    : root.secondaryText
                                font.family: root.themeManager
                                    ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                font.pixelSize: units.gu(root.themeManager
                                    ? root.themeManager.values["text.small_size"] : 1.3)
                            }
                        }

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: 1
                            color: root.borderColor
                            opacity: 0.45
                        }

                        MouseArea {
                            id: optionMouse
                            anchors.fill: parent
                            onClicked: {
                                root.expanded = false
                                root.activated(index)
                            }
                        }
                    }
                }
            }
        }
    }
}

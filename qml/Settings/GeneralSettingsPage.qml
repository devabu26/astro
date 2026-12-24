import QtQuick 2.7
import Lomiri.Components 1.3
import QtQuick.Layouts 1.3
import "../Components"

Item {
    id: root

    property var generalPreferences
    property var themeManager
    property var translationManager
    property var searchManager

    readonly property real bodyTextSize: themeManager ? themeManager.values["text.body_size"] : 1.8
    readonly property string themeFont: themeManager ? themeManager.values["text.font_family"] : "Ubuntu"
    readonly property real smallTextSize: themeManager ? themeManager.values["text.small_size"] : 1.3
    readonly property color accentColor: themeManager ? themeManager.values["components.accent"] : "#a78bfa"
    readonly property color primaryText: themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color secondaryText: themeManager ? themeManager.values["text.secondary"] : "#A8B7C5"

                            Column {
                            width: parent.width
                            spacing: units.gu(1)

                            SearchableSetting {
                                width: parent.width
                                searchManager: root.searchManager
                                registerDefinition: false
                                settingId: "general.language"

                                Rectangle {
                                    width: parent.width
                                    height: languageColumn.implicitHeight + units.gu(3)
                                    radius: units.gu(root.themeManager
                                        ? root.themeManager.values["components.corner_radius"] : 1.5)
                                    color: root.themeManager
                                        ? root.themeManager.values["background.surface"] : "#1B2935"
                                    border.color: root.themeManager
                                        ? root.themeManager.values["components.border"] : "#30414E"
                                    border.width: units.gu(0.1)

                                    Column {
                                        id: languageColumn
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: units.gu(1.5)
                                        spacing: units.gu(1)

                                        Column {
                                            width: parent.width
                                            spacing: units.gu(0.3)

                                            Text {
                                                text: qsTranslate("SettingsPage", "Language")
                                                color: root.primaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(root.bodyTextSize)
                                                font.bold: true
                                            }

                                            Text {
                                                width: parent.width
                                                text: qsTranslate("SettingsPage", "Choose the language used by Astro, or follow your device language.")
                                                color: root.secondaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(root.smallTextSize)
                                                wrapMode: Text.WordWrap
                                            }
                                        }

                                        function languageProgressColor(percent) {
                                            if (percent < 20)
                                                return "#F44336"
                                            if (percent >= 90)
                                                return "#4CAF50"

                                            var amount = (percent - 20) / 70
                                            return Qt.rgba(
                                                (244 + (76 - 244) * amount) / 255,
                                                (67 + (175 - 67) * amount) / 255,
                                                (54 + (80 - 54) * amount) / 255,
                                                1
                                            )
                                        }

                                        // Match the date and clock controls: each option's
                                        // selected state is derived directly from the persisted
                                        // Settings property, rather than an OptionSelector index.
                                        Flow {
                                            width: parent.width
                                            spacing: units.gu(0.6)

                                            Repeater {
                                                model: root.translationManager
                                                    ? root.translationManager.languageOptions : []

                                                delegate: Rectangle {
                                                    property bool selected: root.generalPreferences
                                                        && root.generalPreferences.language === modelData.code

                                                    width: Math.max(
                                                        languageOptionLabel.implicitWidth,
                                                        languageOptionProgress.visible
                                                            ? languageOptionProgress.implicitWidth : 0
                                                    ) + units.gu(2)
                                                    height: units.gu(5.2)
                                                    radius: units.gu(0.8)
                                                    color: selected ? root.accentColor :
                                                        (root.themeManager
                                                            ? root.themeManager.values["background.surface_raised"]
                                                            : "#263B4D")
                                                    border.color: selected ? root.accentColor :
                                                        (root.themeManager
                                                            ? root.themeManager.values["components.border"]
                                                            : "#30414E")

                                                    Column {
                                                        anchors.centerIn: parent
                                                        spacing: units.gu(0.1)

                                                        Text {
                                                            id: languageOptionLabel
                                                            anchors.horizontalCenter: parent.horizontalCenter
                                                            text: modelData.label
                                                            color: selected ? "#FFFFFF" : root.primaryText
                                                            font.family: root.themeFont
                                                            font.pixelSize: units.gu(root.smallTextSize)
                                                        }

                                                        Text {
                                                            id: languageOptionProgress
                                                            anchors.horizontalCenter: parent.horizontalCenter
                                                            visible: modelData.percent >= 0
                                                                && modelData.percent < 100
                                                            text: visible ? modelData.percent + "%" : ""
                                                            color: languageColumn.languageProgressColor(
                                                                modelData.percent
                                                            )
                                                            font.family: root.themeFont
                                                            font.pixelSize: units.gu(root.smallTextSize * 0.85)
                                                        }
                                                    }

                                                    MouseArea {
                                                        anchors.fill: parent
                                                        onClicked: {
                                                            if (!root.generalPreferences)
                                                                return

                                                            root.generalPreferences.language = modelData.code
                                                            root.generalPreferences.sync()
                                                            console.log(
                                                                "ASTRO_LANGUAGE: saved preference",
                                                                modelData.code
                                                            )
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Text {
                                            width: parent.width
                                            text: root.generalPreferences
                                                && root.generalPreferences.language !== ""
                                                ? qsTranslate("SettingsPage", "Astro uses your selected language.")
                                                : qsTranslate("SettingsPage", "Astro follows the language configured on your device.")
                                            color: root.secondaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(root.smallTextSize)
                                            wrapMode: Text.WordWrap
                                        }
                                    }
                                }
                            }

                            SearchableSetting {
                                width: parent.width
                                searchManager: root.searchManager
                                registerDefinition: false
                                settingId: "general.dateFormat"

                                Rectangle {
                                    width: parent.width
                                    height: dateFormatColumn.implicitHeight + units.gu(3)
                                    radius: units.gu(root.themeManager
                                        ? root.themeManager.values["components.corner_radius"] : 1.5)
                                    color: root.themeManager
                                        ? root.themeManager.values["background.surface"] : "#1B2935"
                                    border.color: root.themeManager
                                        ? root.themeManager.values["components.border"] : "#30414E"
                                    border.width: units.gu(0.1)

                                    Column {
                                        id: dateFormatColumn
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: units.gu(1.5)
                                        spacing: units.gu(1)

                                        Column {
                                            width: parent.width
                                            spacing: units.gu(0.3)
                                            Text {
                                                text: qsTranslate("SettingsPage", "Date format")
                                                color: root.primaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(root.bodyTextSize)
                                                font.bold: true
                                            }
                                            Text {
                                                text: qsTranslate("SettingsPage", "Choose how dates appear in conversation timelines.")
                                                color: root.secondaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(root.smallTextSize)
                                                wrapMode: Text.WordWrap
                                                width: parent.width
                                            }
                                        }

                                        Flow {
                                            width: parent.width
                                            spacing: units.gu(0.6)
                                            Repeater {
                                                model: [
                                                    { label: qsTranslate("SettingsPage", "System"), value: "locale" },
                                                    { label: "DD/MM/YYYY", value: "dd/MM/yyyy" },
                                                    { label: "MM/DD/YYYY", value: "MM/dd/yyyy" },
                                                    { label: "YYYY-MM-DD", value: "yyyy-MM-dd" },
                                                    { label: "D MMM YYYY", value: "d MMM yyyy" },
                                                    { label: qsTranslate("SettingsPage", "Custom"), value: "custom" }
                                                ]
                                                delegate: Rectangle {
                                                    property bool selected: root.generalPreferences &&
                                                        root.generalPreferences.dateFormat === modelData.value
                                                    width: dateFormatOptionText.implicitWidth + units.gu(2)
                                                    height: units.gu(4)
                                                    radius: units.gu(0.8)
                                                    color: selected ? root.accentColor :
                                                        (root.themeManager ? root.themeManager.values["background.surface_raised"] : "#263B4D")
                                                    border.color: selected ? root.accentColor :
                                                        (root.themeManager ? root.themeManager.values["components.border"] : "#30414E")
                                                    Text {
                                                        id: dateFormatOptionText
                                                        anchors.centerIn: parent
                                                        text: modelData.label
                                                        color: selected ? "#FFFFFF" : root.primaryText
                                                        font.family: root.themeFont
                                                        font.pixelSize: units.gu(root.smallTextSize)
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        onClicked: if (root.generalPreferences)
                                                            root.generalPreferences.dateFormat = modelData.value
                                                    }
                                                }
                                            }
                                        }

                                        ThemedTextField {
                                            width: parent.width
                                            visible: root.generalPreferences &&
                                                root.generalPreferences.dateFormat === "custom"
                                            themeManager: root.themeManager
                                            placeholderText: qsTranslate("SettingsPage", "Custom format, e.g. d MMM yyyy")
                                            text: root.generalPreferences
                                                ? root.generalPreferences.customDateFormat : "d MMM yyyy"
                                            onTextChanged: if (root.generalPreferences)
                                                root.generalPreferences.customDateFormat = text
                                        }

                                        Text {
                                            width: parent.width
                                            visible: root.generalPreferences &&
                                                root.generalPreferences.dateFormat === "custom"
                                            text: qsTranslate("SettingsPage", "Preview: ") + Qt.formatDate(new Date(2026, 11, 22),
                                                root.generalPreferences
                                                    ? (root.generalPreferences.customDateFormat || "d MMM yyyy")
                                                    : "d MMM yyyy")
                                            color: root.secondaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(root.smallTextSize)
                                        }
                                    }
                                }
                            }

                            SearchableSetting {
                                width: parent.width
                                searchManager: root.searchManager
                                registerDefinition: false
                                settingId: "general.clockFormat"

                                Rectangle {
                                    width: parent.width
                                    height: clockFormatColumn.implicitHeight + units.gu(3)
                                    radius: units.gu(root.themeManager
                                        ? root.themeManager.values["components.corner_radius"] : 1.5)
                                    color: root.themeManager
                                        ? root.themeManager.values["background.surface"] : "#1B2935"
                                    border.color: root.themeManager
                                        ? root.themeManager.values["components.border"] : "#30414E"
                                    border.width: units.gu(0.1)

                                    Column {
                                        id: clockFormatColumn
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: units.gu(1.5)
                                        spacing: units.gu(1)

                                        Column {
                                            width: parent.width
                                            spacing: units.gu(0.3)
                                            Text {
                                                text: qsTranslate("SettingsPage", "Clock format")
                                                color: root.primaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(root.bodyTextSize)
                                                font.bold: true
                                            }
                                            Text {
                                                text: qsTranslate("SettingsPage", "Choose between a 12-hour or 24-hour clock.")
                                                color: root.secondaryText
                                                font.family: root.themeFont
                                                font.pixelSize: units.gu(root.smallTextSize)
                                                wrapMode: Text.WordWrap
                                                width: parent.width
                                            }
                                        }

                                        Flow {
                                            width: parent.width
                                            spacing: units.gu(0.6)
                                            Repeater {
                                                model: [
                                                    { label: qsTranslate("SettingsPage", "12-hour (AM/PM)"), value: "12h" },
                                                    { label: qsTranslate("SettingsPage", "24-hour"), value: "24h" }
                                                ]
                                                delegate: Rectangle {
                                                    property bool selected: root.generalPreferences &&
                                                        root.generalPreferences.timeFormat === modelData.value
                                                    width: clockFormatOptionText.implicitWidth + units.gu(2)
                                                    height: units.gu(4)
                                                    radius: units.gu(0.8)
                                                    color: selected ? root.accentColor :
                                                        (root.themeManager ? root.themeManager.values["background.surface_raised"] : "#263B4D")
                                                    border.color: selected ? root.accentColor :
                                                        (root.themeManager ? root.themeManager.values["components.border"] : "#30414E")
                                                    Text {
                                                        id: clockFormatOptionText
                                                        anchors.centerIn: parent
                                                        text: modelData.label
                                                        color: selected ? "#FFFFFF" : root.primaryText
                                                        font.family: root.themeFont
                                                        font.pixelSize: units.gu(root.smallTextSize)
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        onClicked: if (root.generalPreferences)
                                                            root.generalPreferences.timeFormat = modelData.value
                                                    }
                                                }
                                            }
                                        }

                                        Text {
                                            text: qsTranslate("SettingsPage", "Preview: ") + (root.generalPreferences &&
                                                root.generalPreferences.timeFormat === "12h"
                                                ? Qt.formatTime(new Date(2026, 11, 22, 13, 5), "h:mm AP")
                                                : Qt.formatTime(new Date(2026, 11, 22, 13, 5), "HH:mm"))
                                            color: root.secondaryText
                                            font.family: root.themeFont
                                            font.pixelSize: units.gu(root.smallTextSize)
                                        }
                                    }
                                }
                            }
                        }
}

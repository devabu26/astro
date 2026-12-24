import QtQuick 2.7
import Lomiri.Components 1.3

Column {
    id: root

    width: parent ? parent.width : 0
    spacing: 0

    // String state
    readonly property string themeFont: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"

    // Colour values
    readonly property color borderColor: root.themeManager ? root.themeManager.values["settings.card_border"] : "#344653"
    readonly property color panelColor: root.themeManager ? root.themeManager.values["header.background"] : "#1B2935"
    readonly property color primaryText: root.themeManager ? root.themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color secondaryText: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"

    // Object references
    property var audioPreferences
    property var themeManager
    property var searchManager

    function preference(key, fallback) {
        return root.audioPreferences ? root.audioPreferences[key] : fallback
    }

    function setPreference(key, value) {
        if (root.audioPreferences)
            root.audioPreferences[key] = value
    }

    Column {
        id: contentColumn
        width: root.width
        spacing: units.gu(1.5)

        Text {
            width: parent.width
            text: qsTranslate("CallAudioProcessingSettingsPage", "AUDIO PROCESSING")
            color: root.themeManager ? root.themeManager.values["components.accent"] : "#A78BFA"
            font.family: root.themeFont
            font.pixelSize: units.gu(1.35)
            font.bold: true
        }

        Text {
            width: parent.width
            text: qsTranslate("CallAudioProcessingSettingsPage", "Choose which audio enhancements Astro should use during calls. Each option can be controlled independently.")
            color: root.secondaryText
            font.family: root.themeFont
            font.pixelSize: units.gu(1.5)
            wrapMode: Text.WordWrap
        }

        Repeater {
            model: [
                {
                    key: "echoCancellationEnabled",
                    title: qsTranslate("CallAudioProcessingSettingsPage", "Echo cancellation"),
                    description: qsTranslate("CallAudioProcessingSettingsPage", "Reduces the sound of other participants coming back through your microphone."),
                    fallback: true
                },
                {
                    key: "noiseSuppressionEnabled",
                    title: qsTranslate("CallAudioProcessingSettingsPage", "Noise suppression"),
                    description: qsTranslate("CallAudioProcessingSettingsPage", "Reduces background noise such as fans, traffic and room noise."),
                    fallback: true
                },
                {
                    key: "highPassFilterEnabled",
                    title: qsTranslate("CallAudioProcessingSettingsPage", "High-pass filter"),
                    description: qsTranslate("CallAudioProcessingSettingsPage", "Reduces low-frequency rumble, handling noise and microphone vibration."),
                    fallback: true
                },
                {
                    key: "automaticMicrophoneGainEnabled",
                    title: qsTranslate("CallAudioProcessingSettingsPage", "Automatic microphone gain"),
                    description: qsTranslate("CallAudioProcessingSettingsPage", "Automatically adjusts microphone sensitivity as your speaking volume changes. Disable this to keep using the manual microphone volume control."),
                    fallback: false
                }
            ]

            delegate: SearchableSetting {
                width: contentColumn.width
                searchManager: root.searchManager
                registerDefinition: false
                settingId: "calls.audio." + modelData.key

                Rectangle {
                    width: parent.width
                    height: optionContent.implicitHeight + units.gu(3)
                radius: units.gu(1)
                color: root.panelColor
                border.width: units.dp(1)
                border.color: root.borderColor

                Column {
                    id: optionContent
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: units.gu(1.5)
                    spacing: units.gu(0.6)

                    Row {
                        width: parent.width
                        spacing: units.gu(1)

                        Column {
                            width: parent.width - processingSwitch.width - units.gu(1)
                            spacing: units.gu(0.3)

                            Text {
                                width: parent.width
                                text: modelData.title
                                color: root.primaryText
                                font.family: root.themeFont
                                font.pixelSize: units.gu(1.8)
                                font.bold: true
                                wrapMode: Text.WordWrap
                            }

                            Text {
                                width: parent.width
                                text: modelData.description
                                color: root.secondaryText
                                font.family: root.themeFont
                                font.pixelSize: units.gu(1.5)
                                wrapMode: Text.WordWrap
                            }
                        }

                        Switch {
                            id: processingSwitch
                            checked: root.preference(modelData.key, modelData.fallback)

                            onCheckedChanged: {
                                if (root.preference(modelData.key, modelData.fallback) !== checked)
                                    root.setPreference(modelData.key, checked)
                            }
                        }
                    }
                }
            }
            }
        }

        Rectangle {
            width: parent.width
            height: noteText.implicitHeight + units.gu(3)
            radius: units.gu(1)
            color: root.themeManager ? root.themeManager.values["background.surface"] : "#192630"

            Text {
                id: noteText
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: units.gu(1.5)
                width: parent.width - units.gu(3)
                text: qsTranslate("CallAudioProcessingSettingsPage", "These preferences are saved on this device and applied to new calls. Changes during a call are applied immediately; the echo canceller may need a short moment to adapt after its settings change.")
                color: root.secondaryText
                font.family: root.themeFont
                font.pixelSize: units.gu(1.4)
                wrapMode: Text.WordWrap
            }
        }
    }
}

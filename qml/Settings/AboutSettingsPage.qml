import QtQuick 2.7
import Lomiri.Components 1.3
import "../Components/Settings"
import "../BuildInfo.js" as BuildInfo

Flickable {
    id: root

    contentWidth: width
    contentHeight: aboutContent.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    // Boolean state
    property bool wideLayout: false
    property bool developerInfoExpanded: false
    property var backend

    // String state
    property string aboutDocument: ""

    // Colour values
    readonly property color accentColor: root.themeManager ? root.themeManager.values["components.accent"] : "#A78BFA"
    readonly property color panelColor: root.themeManager ? root.themeManager.values["background.surface"] : "#1B2935"
    readonly property color primaryText: root.themeManager ? root.themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color raisedColor: root.themeManager ? root.themeManager.values["background.surface_raised"] : "#223342"
    readonly property color secondaryText: root.themeManager ? root.themeManager.values["text.secondary"] : "#A8B7C5"

    // Object references
    property var themeManager

    // Called by the parent Settings header and the About page back button.
    // Returns true if a document was closed.
    function goBack() {
        if (aboutDocument !== "") {
            aboutDocument = ""
            return true
        }

        return false
    }

    Column {
        id: aboutContent
        width: root.width
        spacing: units.gu(1)



    // On wide layouts, the parent header does not show a back button
    // while a category is selected, so provide one here.
    Row {
        width: parent.width
        spacing: units.gu(1)
        visible: root.wideLayout && root.aboutDocument !== ""

        Rectangle {
            width: units.gu(5)
            height: units.gu(5)
            radius: units.gu(2.5)
            color: aboutBackMouse.pressed
                   ? root.raisedColor : "transparent"

            Text {
                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                anchors.centerIn: parent
                text: "‹"
                color: root.primaryText
                font.pixelSize: units.gu(3.2)
            }

            MouseArea {
                id: aboutBackMouse
                anchors.fill: parent
                onClicked: root.goBack()
            }
        }

        Text {
            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
            anchors.verticalCenter: parent.verticalCenter
            text: root.aboutDocument
            color: root.primaryText
            font.pixelSize: units.gu(2.2)
            font.bold: true
        }
    }

                        // ABOUT ASTRO
                        Column {
                            width: parent.width
                            spacing: units.gu(1)
                            visible: root.aboutDocument === ""
                            height: visible ? implicitHeight : 0

                            Rectangle {
                                width: parent.width
                                height: units.gu(14)
                                radius: units.gu(2)
                                color: root.panelColor

                                Column {
                                    anchors.centerIn: parent
                                    spacing: units.gu(1)

                                    Text {
                                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: "✦"
                                        color: root.accentColor
                                        font.pixelSize: units.gu(4)
                                    }

                                    Text {
                                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: qsTranslate("AboutSettingsPage", "Astro")
                                        color: root.primaryText
                                        font.pixelSize: units.gu(2.4)
                                        font.bold: true
                                    }

                                    Text {
                                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: qsTranslate("AboutSettingsPage", "Matrix client for Ubuntu Touch")
                                        color: root.secondaryText
                                        font.pixelSize: units.gu(1.4)
                                    }

                                    Text {
                                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: qsTranslate("AboutSettingsPage", "Version ") + BuildInfo.version
                                        color: root.secondaryText
                                        font.pixelSize: units.gu(1.3)
                                    }
                                }
                            }

                            Text {
                                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                text: qsTranslate("AboutSettingsPage", "PROJECT INFORMATION")
                                color: root.accentColor
                                font.pixelSize: units.gu(1.4)
                                font.bold: true
                            }

                            Rectangle {
                                width: parent.width
                                height: units.gu(9)
                                radius: units.gu(1.5)
                                color: readmeMouse.pressed
                                       ? root.raisedColor : root.panelColor

                                Row {
                                    anchors.fill: parent
                                    anchors.leftMargin: units.gu(2)
                                    anchors.rightMargin: units.gu(2)
                                    spacing: units.gu(2)

                                    Text {
                                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "▤"
                                        color: root.accentColor
                                        font.pixelSize: units.gu(2.8)
                                    }

                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - units.gu(8)
                                        spacing: units.gu(0.4)

                                        Text {
                                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                            text: qsTranslate("AboutSettingsPage", "README")
                                            color: root.primaryText
                                            font.pixelSize: units.gu(1.8)
                                            font.bold: true
                                        }

                                        Text {
                                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                            text: qsTranslate("AboutSettingsPage", "Project overview and documentation")
                                            color: root.secondaryText
                                            font.pixelSize: units.gu(1.35)
                                        }
                                    }

                                    Text {
                                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "›"
                                        color: root.secondaryText
                                        font.pixelSize: units.gu(3)
                                    }
                                }

                                MouseArea {
                                    id: readmeMouse
                                    anchors.fill: parent
                                    onClicked: root.aboutDocument = "README"
                                }
                            }

                            Rectangle {
                                width: parent.width
                                height: units.gu(9)
                                radius: units.gu(1.5)
                                color: licenseMouse.pressed
                                       ? root.raisedColor : root.panelColor

                                Row {
                                    anchors.fill: parent
                                    anchors.leftMargin: units.gu(2)
                                    anchors.rightMargin: units.gu(2)
                                    spacing: units.gu(2)

                                    Text {
                                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "⚖"
                                        color: root.accentColor
                                        font.pixelSize: units.gu(2.8)
                                    }

                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - units.gu(8)
                                        spacing: units.gu(0.4)

                                        Text {
                                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                            text: qsTranslate("AboutSettingsPage", "License")
                                            color: root.primaryText
                                            font.pixelSize: units.gu(1.8)
                                            font.bold: true
                                        }

                                        Text {
                                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                            text: qsTranslate("AboutSettingsPage", "GNU General Public License v3 or later")
                                            color: root.secondaryText
                                            font.pixelSize: units.gu(1.35)
                                        }
                                    }

                                    Text {
                                        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "›"
                                        color: root.secondaryText
                                        font.pixelSize: units.gu(3)
                                    }
                                }

                                MouseArea {
                                    id: licenseMouse
                                    anchors.fill: parent
                                    onClicked: root.aboutDocument = "License"
                                }
                            }

                            Repeater {
                                model: [
                                    {
                                        title: qsTranslate("AboutSettingsPage", "Third-party notices"),
                                        detail: "Licences, bundled fonts and data attribution",
                                        document: "Third-party notices",
                                        icon: "©"
                                    },
                                    {
                                        title: qsTranslate("AboutSettingsPage", "Support projects"),
                                        detail: "Support the independent projects Astro relies on",
                                        document: "Support projects",
                                        icon: "♡"
                                    }
                                ]

                                delegate: Rectangle {
                                    width: parent.width
                                    height: units.gu(9)
                                    radius: units.gu(1.5)
                                    color: aboutInfoMouse.pressed
                                           ? root.raisedColor : root.panelColor

                                    Row {
                                        anchors.fill: parent
                                        anchors.leftMargin: units.gu(2)
                                        anchors.rightMargin: units.gu(2)
                                        spacing: units.gu(2)

                                        Text {
                                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: modelData.icon
                                            color: root.accentColor
                                            font.pixelSize: units.gu(2.8)
                                        }

                                        Column {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - units.gu(8)
                                            spacing: units.gu(0.4)

                                            Text {
                                                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                                text: modelData.title
                                                color: root.primaryText
                                                font.pixelSize: units.gu(1.8)
                                                font.bold: true
                                            }

                                            Text {
                                                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                                text: modelData.detail
                                                color: root.secondaryText
                                                font.pixelSize: units.gu(1.35)
                                                wrapMode: Text.WordWrap
                                            }
                                        }

                                        Text {
                                            font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "›"
                                            color: root.secondaryText
                                            font.pixelSize: units.gu(3)
                                        }
                                    }

                                    MouseArea {
                                        id: aboutInfoMouse
                                        anchors.fill: parent
                                        onClicked: root.aboutDocument = modelData.document
                                    }
                                }
                            }
                        }

                        // DEVELOPER INFORMATION
                        Column {
                            width: parent.width
                            spacing: units.gu(1)
                            visible: root.aboutDocument === ""
                            height: visible ? implicitHeight : 0

                            Text {
                                font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
                                text: qsTranslate("AboutSettingsPage", "DEVELOPER INFORMATION")
                                color: root.accentColor
                                font.pixelSize: units.gu(1.4)
                                font.bold: true
                            }

                            Rectangle {
                                width: parent.width
                                radius: units.gu(1.5)
                                color: root.panelColor
                                height: developerDetails.visible ? developerDetails.implicitHeight + units.gu(9) : units.gu(8)

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: units.gu(1.5)
                                    spacing: units.gu(1)

                                    Row {
                                        width: parent.width
                                        height: units.gu(5)
                                        spacing: units.gu(1)

                                        Text { anchors.verticalCenter: parent.verticalCenter; text: "⌘"; color: root.accentColor; font.pixelSize: units.gu(2.5) }
                                        Text { anchors.verticalCenter: parent.verticalCenter; width: parent.width - units.gu(8); text: qsTranslate("AboutSettingsPage", "Build and dependency details"); color: root.primaryText; font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"; font.pixelSize: units.gu(1.7); font.bold: true }
                                        Text { anchors.verticalCenter: parent.verticalCenter; text: root.developerInfoExpanded ? "⌃" : "⌄"; color: root.secondaryText; font.pixelSize: units.gu(2.4) }
                                        MouseArea { anchors.fill: parent; onClicked: root.developerInfoExpanded = !root.developerInfoExpanded }
                                    }

                                    Column {
                                        id: developerDetails
                                        width: parent.width
                                        visible: root.developerInfoExpanded
                                        spacing: units.gu(0.8)

                                        Repeater {
                                            model: [
                                                { label: qsTranslate("AboutSettingsPage", "Astro application"), value: BuildInfo.version },
                                                { label: qsTranslate("AboutSettingsPage", "Rust backend"), value: BuildInfo.rustBackendVersion },
                                                { label: qsTranslate("AboutSettingsPage", "Matrix Rust SDK"), value: BuildInfo.matrixSdkVersion },
                                                { label: qsTranslate("AboutSettingsPage", "LiveKit"), value: BuildInfo.livekitVersion },
                                                { label: qsTranslate("AboutSettingsPage", "LiveKit Signaling"), value: BuildInfo.livekitSignalingVersion },
                                                { label: qsTranslate("AboutSettingsPage", "Rust compiler"), value: BuildInfo.rustCompiler },
                                                { label: qsTranslate("AboutSettingsPage", "C++ compiler (build host)"), value: BuildInfo.cxxCompiler },
                                                { label: qsTranslate("AboutSettingsPage", "Build type"), value: BuildInfo.buildType },
                                                { label: qsTranslate("AboutSettingsPage", "Target architecture"), value: BuildInfo.buildArchitecture },
                                                { label: qsTranslate("AboutSettingsPage", "Git commit"), value: BuildInfo.gitCommit }
                                            ].concat(root.backend ? (function() {
                                                var info = root.backend.developerInformation()
                                                return [
                                                    { label: qsTranslate("AboutSettingsPage", "Qt runtime"), value: info["Qt runtime"] },
                                                    { label: qsTranslate("AboutSettingsPage", "Operating system"), value: info["Operating system"] },
                                                    { label: qsTranslate("AboutSettingsPage", "Kernel"), value: info["Kernel"] },
                                                    { label: qsTranslate("AboutSettingsPage", "Runtime architecture"), value: info["Runtime architecture"] },
                                                    { label: qsTranslate("AboutSettingsPage", "C++ compiler (runtime)"), value: info["C++ compiler"] }
                                                ]
                                            })() : [])

                                            delegate: Row {
                                                width: developerDetails.width
                                                spacing: units.gu(1)
                                                Text { width: parent.width * 0.43; text: modelData.label; color: root.secondaryText; font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"; font.pixelSize: units.gu(1.25); wrapMode: Text.WordWrap }
                                                Text { width: parent.width - units.gu(1) - parent.width * 0.43; text: modelData.value && modelData.value.length ? modelData.value : qsTranslate("AboutSettingsPage", "Unavailable"); color: root.primaryText; font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"; font.pixelSize: units.gu(1.25); wrapMode: Text.WrapAnywhere }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // README AND LICENCE DOCUMENT VIEWER
                        DocumentViewer {
                            themeManager: root.themeManager
                            width: parent.width
                            visible: root.aboutDocument !== ""
                            height: visible ? implicitHeight : 0

                            documentTitle: root.aboutDocument
                            documentUrl: root.aboutDocument === "README"
                                          ? Qt.resolvedUrl("../../README.md")
                                          : root.aboutDocument === "Third-party notices"
                                            ? Qt.resolvedUrl("../../THIRD_PARTY_NOTICES.md")
                                            : root.aboutDocument === "Support projects"
                                              ? Qt.resolvedUrl("../../SUPPORT.md")
                                              : Qt.resolvedUrl("../../LICENSE")
                        }


    }

}

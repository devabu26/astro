import QtQuick 2.12
import Lomiri.Components 1.3

Rectangle {
    id: root

    property var themeManager
    property var backend
    property string roomId: ""
    property string eventId: ""
    property string sender: ""
    property string timestamp: ""
    property bool isOwn: false
    property string pollJson: ""
    property var selectedAnswerIds: []
    property bool submitting: false
    property string statusText: ""

    readonly property var pollData: {
        try {
            return pollJson ? JSON.parse(pollJson) : ({ question: "", answers: [], max_selections: 1, kind: "undisclosed", ended: false, total_votes: 0 })
        } catch (error) {
            return ({ question: "", answers: [], max_selections: 1, kind: "undisclosed", ended: false, total_votes: 0 })
        }
    }
    readonly property bool hasVoted: {
        var answers = pollData.answers || []
        for (var i = 0; i < answers.length; i++) {
            if (answers[i].voted_by_me)
                return true
        }
        return false
    }
    readonly property bool showResults: pollData.ended === true || pollData.kind === "disclosed"
    readonly property color surfaceColor: themeManager ? themeManager.values["chat.composer_background"] : "#263746"
    readonly property color textColor: themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color secondaryColor: themeManager ? themeManager.values["text.secondary"] : "#A8B7C5"
    readonly property color accentColor: themeManager ? themeManager.values["components.accent"] : "#6AA9D6"

    radius: units.gu(themeManager ? themeManager.values["components.corner_radius"] : 1.5)
    color: surfaceColor
    border.width: units.dp(1)
    border.color: themeManager ? themeManager.values["components.border"] : "#405362"
    height: pollColumn.implicitHeight + units.gu(3)

    function refreshSelectedAnswers() {
        var selected = []
        var answers = pollData.answers || []
        for (var i = 0; i < answers.length; i++) {
            if (answers[i].voted_by_me)
                selected.push(String(answers[i].id))
        }
        selectedAnswerIds = selected
        statusText = ""
    }

    function toggleAnswer(answerId) {
        if (pollData.ended || submitting)
            return
        var selected = selectedAnswerIds.slice(0)
        var index = selected.indexOf(answerId)
        if (index >= 0) {
            selected.splice(index, 1)
        } else if (Number(pollData.max_selections || 1) <= 1) {
            selected = [answerId]
        } else if (selected.length < Number(pollData.max_selections)) {
            selected.push(answerId)
        }
        selectedAnswerIds = selected
        statusText = ""
    }

    onPollJsonChanged: refreshSelectedAnswers()
    Component.onCompleted: refreshSelectedAnswers()

    Column {
        id: pollColumn
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: units.gu(1.5)
        }
        spacing: units.gu(1)

        Text {
            width: parent.width
            text: root.sender
            color: root.secondaryColor
            font.pixelSize: units.gu(1.35)
            elide: Text.ElideRight
        }

        Text {
            width: parent.width
            text: root.pollData.question || qsTranslate("PollCard", "Poll")
            color: root.textColor
            font.bold: true
            font.pixelSize: units.gu(2)
            wrapMode: Text.WordWrap
        }

        Text {
            width: parent.width
            text: Number(root.pollData.max_selections || 1) > 1
                  ? qsTranslate("PollCard", "Choose up to %1 answers").arg(root.pollData.max_selections)
                  : qsTranslate("PollCard", "Choose one answer")
            color: root.secondaryColor
            font.pixelSize: units.gu(1.3)
        }

        Repeater {
            model: root.pollData.answers || []
            delegate: Rectangle {
                width: pollColumn.width
                height: units.gu(5.5)
                radius: units.gu(0.8)
                color: answerMouse.pressed
                       ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#40566A")
                       : (root.selectedAnswerIds.indexOf(String(modelData.id)) >= 0
                          ? (root.themeManager ? root.themeManager.values["chat.control_hover"] : "#354F63")
                          : "transparent")
                border.width: units.dp(1)
                border.color: root.selectedAnswerIds.indexOf(String(modelData.id)) >= 0
                              ? root.accentColor
                              : (root.themeManager ? root.themeManager.values["components.border"] : "#405362")

                Rectangle {
                    anchors {
                        left: parent.left
                        top: parent.top
                        bottom: parent.bottom
                    }
                    width: root.showResults && Number(root.pollData.total_votes) > 0
                           ? Math.max(0, parent.width * Number(modelData.count || 0) / Number(root.pollData.total_votes))
                           : 0
                    radius: units.gu(0.8)
                    color: root.accentColor
                    opacity: 0.16
                }

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: units.gu(1.2)
                    anchors.rightMargin: units.gu(1.2)
                    spacing: units.gu(0.8)

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.selectedAnswerIds.indexOf(String(modelData.id)) >= 0 ? "●" : "○"
                        color: root.accentColor
                        font.pixelSize: units.gu(1.8)
                    }

                    Text {
                        width: parent.width - units.gu(6)
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.text || ""
                        color: root.textColor
                        font.pixelSize: units.gu(1.6)
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.showResults
                        text: Number(modelData.count || 0)
                        color: root.secondaryColor
                        font.pixelSize: units.gu(1.4)
                    }
                }

                MouseArea {
                    id: answerMouse
                    anchors.fill: parent
                    enabled: !root.pollData.ended && !root.submitting
                    onClicked: root.toggleAnswer(String(modelData.id))
                }
            }
        }

        Row {
            width: parent.width
            spacing: units.gu(1)

            Rectangle {
                width: units.gu(10)
                height: units.gu(4)
                radius: units.gu(0.8)
                visible: !root.pollData.ended
                color: root.submitting || root.selectedAnswerIds.length === 0 || root.pollData.ended
                       ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#53616B")
                       : root.accentColor
                Text {
                    anchors.centerIn: parent
                    text: root.submitting
                          ? qsTranslate("PollCard", "Sending…")
                          : (root.hasVoted ? qsTranslate("PollCard", "Change vote") : qsTranslate("PollCard", "Vote"))
                    color: "#FFFFFF"
                    font.bold: true
                    font.pixelSize: units.gu(1.4)
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: !root.submitting && !root.pollData.ended && root.selectedAnswerIds.length > 0
                    onClicked: {
                        if (!root.backend)
                            return
                        root.submitting = true
                        root.statusText = ""
                        root.backend.voteRoomPoll(root.roomId, root.eventId, root.selectedAnswerIds)
                    }
                }
            }

            Rectangle {
                width: units.gu(9)
                height: units.gu(4)
                radius: units.gu(0.8)
                visible: root.isOwn && !root.pollData.ended
                color: root.submitting
                       ? (root.themeManager ? root.themeManager.values["chat.control_pressed"] : "#53616B")
                       : "transparent"
                border.width: units.dp(1)
                border.color: root.accentColor
                Text {
                    anchors.centerIn: parent
                    text: qsTranslate("PollCard", "End poll")
                    color: root.accentColor
                    font.pixelSize: units.gu(1.35)
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: !root.submitting && !root.pollData.ended
                    onClicked: {
                        if (!root.backend)
                            return
                        root.submitting = true
                        root.statusText = ""
                        root.backend.endRoomPoll(root.roomId, root.eventId)
                    }
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.showResults
                text: root.pollData.ended
                      ? qsTranslate("PollCard", "Poll ended")
                      : qsTranslate("PollCard", "%1 votes").arg(root.pollData.total_votes || 0)
                color: root.secondaryColor
                font.pixelSize: units.gu(1.35)
            }
        }

        Text {
            width: parent.width
            visible: root.statusText !== "" ||
                     (!root.showResults && !root.pollData.ended)
            text: root.statusText !== ""
                  ? root.statusText
                  : qsTranslate("PollCard", "Results will be shown when the poll ends")
            color: root.secondaryColor
            font.pixelSize: units.gu(1.25)
            wrapMode: Text.WordWrap
        }
    }

    Connections {
        target: root.backend
        ignoreUnknownSignals: true
        onMatrixPollActionFinished: {
            if (roomId !== root.roomId)
                return
            root.submitting = false
            root.statusText = error || ""
        }
    }
}

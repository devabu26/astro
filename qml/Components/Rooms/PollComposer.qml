import QtQuick 2.12
import Lomiri.Components 1.3

Rectangle {
    id: root

    property var themeManager
    property var backend
    property string roomId: ""
    property bool submitting: false
    property bool multipleChoice: false
    property bool disclosedResults: true
    property string errorText: ""

    signal pollCreated()

    visible: false
    anchors.fill: parent
    z: 10000
    color: "#99000000"

    readonly property color panelColor: themeManager ? themeManager.values["chat.composer_background"] : "#1B2935"
    readonly property color textColor: themeManager ? themeManager.values["text.primary"] : "#F4F6F8"
    readonly property color secondaryColor: themeManager ? themeManager.values["text.secondary"] : "#A8B7C5"
    readonly property color accentColor: themeManager ? themeManager.values["components.accent"] : "#6AA9D6"

    function open() {
        questionField.text = ""
        answerModel.clear()
        answerModel.append({ answer: "" })
        answerModel.append({ answer: "" })
        multipleChoice = false
        disclosedResults = true
        errorText = ""
        submitting = false
        visible = true
        questionField.forceActiveFocus()
    }

    function addAnswer() {
        if (answerModel.count >= 20)
            return
        answerModel.append({ answer: "" })
    }

    function collectAnswers() {
        var values = []
        for (var i = 0; i < answerModel.count; i++)
            values.push(String(answerModel.get(i).answer || "").trim())
        return values
    }

    function submitPoll() {
        if (submitting || !backend || roomId === "")
            return
        var question = questionField.text.trim()
        var answers = collectAnswers()
        if (question.length === 0) {
            errorText = qsTranslate("PollComposer", "Enter a poll question")
            return
        }
        if (question.length > 255) {
            errorText = qsTranslate("PollComposer", "The question must be 255 characters or fewer")
            return
        }
        if (answers.length < 2 || answers.length > 20 ||
                answers.some(function(answer) { return answer.length === 0 || answer.length > 255 })) {
            errorText = qsTranslate("PollComposer", "Add 2–20 answers, each with 255 characters or fewer")
            return
        }
        var normalized = {}
        for (var i = 0; i < answers.length; i++) {
            var key = answers[i].toLocaleLowerCase()
            if (normalized[key]) {
                errorText = qsTranslate("PollComposer", "Answer options must be unique")
                return
            }
            normalized[key] = true
        }

        submitting = true
        errorText = ""
        backend.createRoomPoll(
            roomId,
            question,
            answers,
            multipleChoice ? answers.length : 1,
            disclosedResults
        )
    }

    ListModel {
        id: answerModel
        ListElement { answer: "" }
        ListElement { answer: "" }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: {}
    }

    Rectangle {
        id: panel
        width: Math.min(parent.width - units.gu(4), units.gu(54))
        height: Math.min(parent.height - units.gu(6), units.gu(68))
        anchors.centerIn: parent
        radius: units.gu(root.themeManager ? root.themeManager.values["components.corner_radius"] : 1.5)
        color: root.panelColor
        border.width: units.dp(1)
        border.color: root.themeManager ? root.themeManager.values["components.border"] : "#405362"

        Column {
            anchors.fill: parent
            anchors.margins: units.gu(2)
            spacing: units.gu(1)

            Row {
                width: parent.width
                height: units.gu(4)

                Text {
                    width: parent.width - closeButton.width
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTranslate("PollComposer", "Create poll")
                    color: root.textColor
                    font.bold: true
                    font.pixelSize: units.gu(2.2)
                }

                Rectangle {
                    id: closeButton
                    width: units.gu(4)
                    height: units.gu(4)
                    radius: units.gu(1)
                    color: closeMouse.pressed ? "#40566A" : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: "×"
                        color: root.textColor
                        font.pixelSize: units.gu(2.8)
                    }
                    MouseArea {
                        id: closeMouse
                        anchors.fill: parent
                        onClicked: root.visible = false
                    }
                }
            }

            Flickable {
                id: formScroll
                width: parent.width
                height: parent.height - units.gu(10)
                contentWidth: width
                contentHeight: formColumn.implicitHeight
                clip: true
                flickableDirection: Flickable.VerticalFlick

                Column {
                    id: formColumn
                    width: formScroll.width
                    spacing: units.gu(1)

                    Text {
                        text: qsTranslate("PollComposer", "Question")
                        color: root.secondaryColor
                        font.pixelSize: units.gu(1.4)
                    }

                    TextField {
                        id: questionField
                        width: parent.width
                        placeholderText: qsTranslate("PollComposer", "Ask a question…")
                        color: root.textColor
                        font.pixelSize: units.gu(1.7)
                        maximumLength: 255
                    }

                    Text {
                        text: qsTranslate("PollComposer", "Answer options")
                        color: root.secondaryColor
                        font.pixelSize: units.gu(1.4)
                    }

                    Repeater {
                        model: answerModel
                        delegate: Row {
                            width: formColumn.width
                            height: units.gu(5)
                            spacing: units.gu(0.7)

                            TextField {
                                width: parent.width - removeOption.width - units.gu(1)
                                height: parent.height
                                placeholderText: qsTranslate("PollComposer", "Option %1").arg(index + 1)
                                text: model.answer
                                color: root.textColor
                                font.pixelSize: units.gu(1.6)
                                maximumLength: 255
                                onTextChanged: answerModel.setProperty(index, "answer", text)
                            }

                            Rectangle {
                                id: removeOption
                                width: units.gu(4.5)
                                height: units.gu(5)
                                radius: units.gu(0.8)
                                color: removeMouse.pressed ? "#40566A" : "transparent"
                                visible: answerModel.count > 2
                                Text {
                                    anchors.centerIn: parent
                                    text: "−"
                                    color: root.secondaryColor
                                    font.pixelSize: units.gu(2.4)
                                }
                                MouseArea {
                                    id: removeMouse
                                    anchors.fill: parent
                                    onClicked: answerModel.remove(index)
                                }
                            }
                        }
                    }

                    Rectangle {
                        width: units.gu(17)
                        height: units.gu(4)
                        radius: units.gu(0.8)
                        color: addMouse.pressed ? "#40566A" : "transparent"
                        border.width: units.dp(1)
                        border.color: root.accentColor
                        visible: answerModel.count < 20
                        Text {
                            anchors.centerIn: parent
                            text: qsTranslate("PollComposer", "+ Add answer")
                            color: root.accentColor
                            font.pixelSize: units.gu(1.4)
                        }
                        MouseArea {
                            id: addMouse
                            anchors.fill: parent
                            onClicked: root.addAnswer()
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: units.gu(0.12)
                        color: root.themeManager ? root.themeManager.values["components.border"] : "#405362"
                    }

                    Text {
                        text: qsTranslate("PollComposer", "Poll settings")
                        color: root.secondaryColor
                        font.pixelSize: units.gu(1.4)
                    }

                    Row {
                        width: parent.width
                        height: units.gu(5)
                        spacing: units.gu(1)
                        Rectangle {
                            width: units.gu(5)
                            height: units.gu(3)
                            anchors.verticalCenter: parent.verticalCenter
                            radius: height / 2
                            color: root.multipleChoice ? root.accentColor : "#53616B"
                            Rectangle {
                                width: units.gu(2.2)
                                height: width
                                radius: width / 2
                                anchors.verticalCenter: parent.verticalCenter
                                x: root.multipleChoice ? parent.width - width - units.gu(0.4) : units.gu(0.4)
                                color: "white"
                            }
                            MouseArea { anchors.fill: parent; onClicked: root.multipleChoice = !root.multipleChoice }
                        }
                        Text {
                            width: parent.width - units.gu(6)
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTranslate("PollComposer", "Allow multiple answers")
                            color: root.textColor
                            font.pixelSize: units.gu(1.5)
                        }
                    }

                    Row {
                        width: parent.width
                        height: units.gu(5)
                        spacing: units.gu(1)
                        Rectangle {
                            width: units.gu(5)
                            height: units.gu(3)
                            anchors.verticalCenter: parent.verticalCenter
                            radius: height / 2
                            color: root.disclosedResults ? root.accentColor : "#53616B"
                            Rectangle {
                                width: units.gu(2.2)
                                height: width
                                radius: width / 2
                                anchors.verticalCenter: parent.verticalCenter
                                x: root.disclosedResults ? parent.width - width - units.gu(0.4) : units.gu(0.4)
                                color: "white"
                            }
                            MouseArea { anchors.fill: parent; onClicked: root.disclosedResults = !root.disclosedResults }
                        }
                        Column {
                            width: parent.width - units.gu(6)
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                text: qsTranslate("PollComposer", "Show results while voting")
                                color: root.textColor
                                font.pixelSize: units.gu(1.5)
                            }
                            Text {
                                text: root.disclosedResults
                                      ? qsTranslate("PollComposer", "Votes are visible as they arrive")
                                      : qsTranslate("PollComposer", "Results stay hidden until the poll ends")
                                color: root.secondaryColor
                                font.pixelSize: units.gu(1.2)
                                wrapMode: Text.WordWrap
                            }
                        }
                    }

                    Text {
                        width: parent.width
                        text: qsTranslate("PollComposer", "Preview: %1 answer options").arg(answerModel.count)
                        color: root.secondaryColor
                        font.pixelSize: units.gu(1.3)
                    }

                    Text {
                        width: parent.width
                        text: questionField.text.trim() || qsTranslate("PollComposer", "Your question will appear here")
                        color: root.textColor
                        font.bold: true
                        font.pixelSize: units.gu(1.6)
                        wrapMode: Text.WordWrap
                    }
                }
            }

            Text {
                width: parent.width
                visible: root.errorText !== ""
                text: root.errorText
                color: "#E58B8B"
                font.pixelSize: units.gu(1.3)
                wrapMode: Text.WordWrap
            }

            Row {
                width: parent.width
                height: units.gu(5)
                spacing: units.gu(1)
                Rectangle {
                    width: (parent.width - units.gu(1)) / 2
                    height: parent.height
                    radius: units.gu(0.8)
                    color: cancelMouse.pressed ? "#40566A" : "transparent"
                    border.width: units.dp(1)
                    border.color: root.themeManager ? root.themeManager.values["components.border"] : "#405362"
                    Text {
                        anchors.centerIn: parent
                        text: qsTranslate("PollComposer", "Cancel")
                        color: root.textColor
                        font.pixelSize: units.gu(1.5)
                    }
                    MouseArea { id: cancelMouse; anchors.fill: parent; onClicked: root.visible = false }
                }
                Rectangle {
                    width: (parent.width - units.gu(1)) / 2
                    height: parent.height
                    radius: units.gu(0.8)
                    color: root.submitting ? "#53616B" : root.accentColor
                    Text {
                        anchors.centerIn: parent
                        text: root.submitting ? qsTranslate("PollComposer", "Creating…") : qsTranslate("PollComposer", "Create poll")
                        color: "#FFFFFF"
                        font.bold: true
                        font.pixelSize: units.gu(1.5)
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: !root.submitting
                        onClicked: root.submitPoll()
                    }
                }
            }
        }
    }

    Connections {
        target: root.backend
        ignoreUnknownSignals: true
        onMatrixPollActionFinished: {
            if (roomId !== root.roomId || !root.visible)
                return
            root.submitting = false
            if (error) {
                root.errorText = error
            } else {
                root.visible = false
                root.pollCreated()
            }
        }
    }
}

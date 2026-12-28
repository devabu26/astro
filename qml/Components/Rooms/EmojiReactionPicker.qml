import QtQuick 2.7
import Lomiri.Components 1.3
import Qt.labs.settings 1.0
import "emoji-data.js" as EmojiData

Rectangle {
    id: picker
    property string pickerTitle: "React to message"
    property string searchText: ""
    property string selectedCategory: "recent"
    property var categories: [
        { key: "recent", icon: "🕘", label: qsTranslate("EmojiReactionPicker", "Recent") },
        { key: "all", icon: "✨", label: qsTranslate("EmojiReactionPicker", "All") },
        { key: "faces", icon: "😀", label: qsTranslate("EmojiReactionPicker", "Faces") },
        { key: "people", icon: "🧑", label: qsTranslate("EmojiReactionPicker", "People") },
        { key: "hands", icon: "👋", label: qsTranslate("EmojiReactionPicker", "Hands") },
        { key: "hearts", icon: "❤️", label: qsTranslate("EmojiReactionPicker", "Hearts") },
        { key: "animals", icon: "🐱", label: qsTranslate("EmojiReactionPicker", "Animals") },
        { key: "nature", icon: "🌿", label: qsTranslate("EmojiReactionPicker", "Nature") },
        { key: "food", icon: "🍕", label: qsTranslate("EmojiReactionPicker", "Food") },
        { key: "travel", icon: "🚀", label: qsTranslate("EmojiReactionPicker", "Travel") },
        { key: "activities", icon: "⚽", label: qsTranslate("EmojiReactionPicker", "Activities") },
        { key: "objects", icon: "💡", label: qsTranslate("EmojiReactionPicker", "Objects") },
        { key: "symbols", icon: "🔣", label: qsTranslate("EmojiReactionPicker", "Symbols") },
        { key: "flags", icon: "🏳️", label: qsTranslate("EmojiReactionPicker", "Flags") }
    ]
    property var emojiList: EmojiData.emojiList
    readonly property var recentEmojiList: {
        try {
            var values = JSON.parse(emojiPickerSettings.recentEmojisJson || "[]")
            return Array.isArray(values) ? values.slice(0, 10) : []
        } catch (error) {
            return []
        }
    }
    property var themeManager
    // Repeated insertion is enabled only by the composer picker, not the
    // room-reaction picker. A deliberate three-second hold avoids accidental repeats.
    property bool continuousInsertEnabled: false
    property string heldEmoji: ""
    property bool longPressActive: false
    property bool suppressNextClick: false
    property bool holdPreviewVisible: false
    property real holdPreviewX: 0
    property real holdPreviewY: 0

    // String state
    // Object references
    signal reactionSelected(string reactionKey)
    signal emojiRepeatRequested(string emoji)
    signal dismissed()

    // Shared across the reaction and composer pickers, and persisted between
    // app launches. Re-selecting an emoji moves it to the front.
    Settings {
        id: emojiPickerSettings
        category: "AstroEmojiPicker"
        property string recentEmojisJson: "[]"
    }

    function recordRecentEmoji(emoji) {
        if (!emoji)
            return

        var recent = recentEmojiList.slice(0)
        var existingIndex = recent.indexOf(emoji)
        if (existingIndex >= 0)
            recent.splice(existingIndex, 1)

        recent.unshift(emoji)
        if (recent.length > 10)
            recent = recent.slice(0, 10)

        emojiPickerSettings.recentEmojisJson = JSON.stringify(recent)
        refreshEmojiModel()
    }

    width: Math.min(units.gu(38), parent ? parent.width - units.gu(2) : units.gu(38))
    height: units.gu(32)

    radius: units.gu(2)
    color: (picker.themeManager ? picker.themeManager.values["emoji.panel_background"] : "#1E303D")
    border.width: 1
    border.color: (picker.themeManager ? picker.themeManager.values["emoji.panel_border"] : "#587184")
    clip: true

    // Use a real Qt ListModel for the GridView. Qt 5.12's handling of
    // JavaScript object arrays as visual models is inconsistent across
    // platforms; explicit roles make the desktop and Ubuntu Touch paths
    // behave identically.
    function refreshEmojiModel() {
        emojiModel.clear()

        var query = searchText.toLowerCase()
        var sourceItems = emojiList

        if (selectedCategory === "recent") {
            sourceItems = []
            for (var recentIndex = 0; recentIndex < recentEmojiList.length; recentIndex++) {
                for (var emojiIndex = 0; emojiIndex < emojiList.length; emojiIndex++) {
                    if (emojiList[emojiIndex].emoji === recentEmojiList[recentIndex]) {
                        sourceItems.push(emojiList[emojiIndex])
                        break
                    }
                }
            }
        }

        for (var i = 0; i < sourceItems.length; i++) {
            var item = sourceItems[i]

            if (selectedCategory !== "all" &&
                    selectedCategory !== "recent" &&
                    item.category !== selectedCategory)
                continue

            if (query !== "" &&
                    item.name.toLowerCase().indexOf(query) < 0 &&
                    item.emoji.indexOf(query) < 0)
                continue

            emojiModel.append({
                "emoji": item.emoji,
                "name": item.name,
                "category": item.category
            })
        }
    }

    onSearchTextChanged: refreshEmojiModel()
    onSelectedCategoryChanged: refreshEmojiModel()

    Component.onCompleted: refreshEmojiModel()

    ListModel {
        id: emojiModel
    }

    Column {
        anchors.fill: parent
        anchors.margins: units.gu(1)
        spacing: units.gu(0.8)

        Row {
            width: parent.width
            height: units.gu(4)

            Text {
                font.family: picker.themeManager ? picker.themeManager.values["text.font_family"] : "Ubuntu"
                width: parent.width - units.gu(5)
                anchors.verticalCenter: parent.verticalCenter
                text: picker.pickerTitle
                color: (picker.themeManager ? picker.themeManager.values["emoji.primary_text"] : "#FFFFFF")
                font.bold: true
                font.pixelSize: units.gu(1.8)
            }

            Text {
                font.family: picker.themeManager ? picker.themeManager.values["text.font_family"] : "Ubuntu"
                width: units.gu(5)
                height: parent.height
                text: "×"
                color: (picker.themeManager ? picker.themeManager.values["emoji.secondary_text"] : "#A9BAC6")
                font.pixelSize: units.gu(3)
                horizontalAlignment: Text.AlignRight
                verticalAlignment: Text.AlignVCenter

                MouseArea {
                    anchors.fill: parent
                    onClicked: picker.dismissed()
                }
            }
        }

        Rectangle {
            width: parent.width
            height: units.gu(4)
            radius: units.gu(1)
            color: (picker.themeManager ? picker.themeManager.values["emoji.surface"] : "#263744")

            TextInput {
                font.family: picker.themeManager ? picker.themeManager.values["text.font_family"] : "Ubuntu"
                id: searchInput
                anchors.fill: parent
                anchors.margins: units.gu(1)

                color: (picker.themeManager ? picker.themeManager.values["emoji.primary_text"] : "#FFFFFF")
                font.pixelSize: units.gu(1.7)
                verticalAlignment: TextInput.AlignVCenter
                clip: true

                onTextChanged: picker.searchText = text
                Keys.onReturnPressed: Qt.inputMethod.hide()
                Keys.onEnterPressed: Qt.inputMethod.hide()

                Text {
                    font.family: picker.themeManager ? picker.themeManager.values["text.font_family"] : "Ubuntu"
                    anchors.fill: parent
                    text: qsTranslate("EmojiReactionPicker", "Search emoji")
                    color: (picker.themeManager ? picker.themeManager.values["emoji.muted_text"] : "#91A5B3")
                    font.pixelSize: units.gu(1.7)
                    verticalAlignment: Text.AlignVCenter
                    visible: searchInput.text.length === 0 && !searchInput.inputMethodComposing
                }
            }
        }

        Flickable {
            width: parent.width
            height: units.gu(4.5)
            contentWidth: categoryRow.width
            contentHeight: height
            clip: true

            Row {
                id: categoryRow
                height: parent.height
                spacing: units.gu(0.5)

                Repeater {
                    model: picker.categories

                    delegate: Rectangle {
                        width: units.gu(5)
                        height: units.gu(4)
                        visible: true
                        radius: units.gu(1)
                        color: picker.selectedCategory === modelData.key
                               ? (picker.themeManager ? picker.themeManager.values["emoji.selected_background"] : "#315F78") : (picker.themeManager ? picker.themeManager.values["emoji.surface"] : "#263744")

                        Text {
                            font.family: picker.themeManager ? picker.themeManager.values["emoji.font_family"] : "Noto Color Emoji [GOOG]"
                            anchors.centerIn: parent
                            text: modelData.icon
                            font.pixelSize: units.gu(2.3)
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: picker.selectedCategory = modelData.key
                        }
                    }
                }
            }
        }

        GridView {
            id: emojiScroll

            width: parent.width
            height: parent.height - units.gu(14)

            cellWidth: width / 7
            cellHeight: units.gu(4.5)

            clip: true
            model: emojiModel

            Text {
                anchors.centerIn: parent
                width: parent.width - units.gu(3)
                text: picker.searchText.length > 0
                      ? qsTranslate("EmojiReactionPicker", "No matching emoji")
                      : (picker.selectedCategory === "recent"
                         ? qsTranslate("EmojiReactionPicker", "Your recently used emoji will appear here")
                         : qsTranslate("EmojiReactionPicker", "No emoji available"))
                color: picker.themeManager
                       ? picker.themeManager.values["emoji.muted_text"]
                       : "#91A5B3"
                font.family: picker.themeManager
                             ? picker.themeManager.values["text.font_family"]
                             : "Ubuntu"
                font.pixelSize: units.gu(1.5)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                visible: emojiModel.count === 0
            }

            delegate: Rectangle {
                width: emojiScroll.cellWidth
                height: emojiScroll.cellHeight

                radius: units.gu(0.8)
                color: emojiMouse.pressed
                       ? (picker.themeManager ? picker.themeManager.values["emoji.hover_background"] : "#526E82") : "transparent"

                Text {
                    font.family: picker.themeManager ? picker.themeManager.values["emoji.font_family"] : "Noto Color Emoji [GOOG]"
                    anchors.centerIn: parent
                    text: emoji
                    font.pixelSize: units.gu(2.7)
                }

                MouseArea {
                    id: emojiMouse
                    anchors.fill: parent
                    onPressed: {
                        picker.suppressNextClick = false
                        picker.longPressActive = false
                        picker.heldEmoji = emoji
                        var point = mapToItem(picker, mouse.x, mouse.y)
                        picker.holdPreviewX = point.x
                        picker.holdPreviewY = point.y
                        if (picker.continuousInsertEnabled)
                            holdThresholdTimer.start()
                    }

                    onPositionChanged: {
                        if (picker.continuousInsertEnabled && mouse.pressed) {
                            var point = mapToItem(picker, mouse.x, mouse.y)
                            picker.holdPreviewX = point.x
                            picker.holdPreviewY = point.y
                        }
                    }

                    onReleased: {
                        holdThresholdTimer.stop()
                        repeatEmojiTimer.stop()
                        picker.holdPreviewVisible = false
                        picker.heldEmoji = ""
                        if (picker.longPressActive)
                            picker.recordRecentEmoji(emoji)
                        picker.longPressActive = false
                    }

                    onCanceled: {
                        holdThresholdTimer.stop()
                        repeatEmojiTimer.stop()
                        picker.holdPreviewVisible = false
                        picker.heldEmoji = ""
                        picker.longPressActive = false
                    }

                    onClicked: {
                        if (picker.suppressNextClick) {
                            picker.suppressNextClick = false
                            return
                        }
                        // Deliver the selection before refreshing the ListModel.
                        // If the picker is showing Recent, recordRecentEmoji()
                        // rebuilds that model and can destroy this delegate while
                        // its click handler is still running.
                        var selectedEmoji = emoji
                        picker.reactionSelected(selectedEmoji)
                        picker.recordRecentEmoji(selectedEmoji)
                    }
                }
            }
        }
    }

    // QtQuick 2.7 does not expose MouseArea.pressAndHoldInterval.
    // Use a single-shot timer for the composer-only three-second threshold.
    Timer {
        id: holdThresholdTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (!picker.continuousInsertEnabled || picker.heldEmoji === "")
                return
            picker.longPressActive = true
            picker.suppressNextClick = true
            picker.holdPreviewVisible = true
            picker.emojiRepeatRequested(picker.heldEmoji)
            repeatEmojiTimer.start()
        }
    }

    // Once the three-second hold threshold is crossed, keep inserting at a
    // steady cadence until the finger is released or the press is cancelled.
    Timer {
        id: repeatEmojiTimer
        interval: 130
        repeat: true
        onTriggered: {
            if (picker.continuousInsertEnabled && picker.longPressActive &&
                    picker.heldEmoji !== "")
                picker.emojiRepeatRequested(picker.heldEmoji)
        }
    }

    // Floating preview follows the held touch point and stays above it.
    Rectangle {
        z: 20
        width: units.gu(7)
        height: units.gu(7)
        radius: units.gu(1.5)
        x: Math.max(0, Math.min(picker.width - width,
                                picker.holdPreviewX - width / 2))
        y: Math.max(0, picker.holdPreviewY - height - units.gu(1))
        visible: picker.continuousInsertEnabled && picker.holdPreviewVisible
        color: picker.themeManager
               ? picker.themeManager.values["emoji.selected_background"] : "#315F78"
        border.width: 1
        border.color: picker.themeManager
                      ? picker.themeManager.values["emoji.panel_border"] : "#587184"

        Text {
            anchors.centerIn: parent
            text: picker.heldEmoji
            font.family: picker.themeManager
                         ? picker.themeManager.values["emoji.font_family"]
                         : "Noto Color Emoji [GOOG]"
            font.pixelSize: units.gu(5)
        }
    }
}

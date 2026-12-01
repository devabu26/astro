import QtQuick 2.7
import Lomiri.Components 1.3

Rectangle {
    id: picker
    property var themeManager
    property string source: "wikimedia"
    property string searchText: ""
    property string errorText: ""
    property bool loading: false
    property int requestSerial: 0
    signal gifSelected(string url, string title, string attribution)
    signal dismissed()

    width: Math.min(units.gu(42), parent ? parent.width - units.gu(2) : units.gu(42))
    height: Math.min(units.gu(43), parent ? parent.height - units.gu(2) : units.gu(43))
    radius: units.gu(2)
    color: themeManager ? themeManager.values["emoji.panel_background"] : "#1E303D"
    border.width: 1
    border.color: themeManager ? themeManager.values["emoji.panel_border"] : "#587184"
    clip: true

    function buildAttribution(item) {
        var title = String(item.name || "Animated GIF")
        var author = item.creator && item.creator.name
                     ? String(item.creator.name) : ""
        var license = item.license ? String(item.license.name || "") : ""
        var licenseUrl = item.license && item.license.url
                         ? String(item.license.url) : ""
        var page = String(item.acquireLicensePage || item.url || "")
        var provider = item.provider ? String(item.provider.name || "") : ""
        var line = title
        if (author !== "")
            line += " by " + author
        if (license !== "")
            line += ", " + license
        if (licenseUrl !== "")
            line += " (" + licenseUrl + ")"
        if (provider !== "")
            line += ", via " + provider
        if (page !== "")
            line += ": " + page
        return line
    }

    function requestGifs(query) {
        var q = String(query || "").trim()
        if (q.length < 2) {
            errorText = "Enter at least two characters to search."
            return
        }

        requestSerial++
        var serial = requestSerial
        loading = true
        errorText = ""
        resultsModel.clear()

        var xhr = new XMLHttpRequest()
        xhr.open("POST", "https://gifs.vikram-gorla.com/mcp")
        xhr.setRequestHeader("Content-Type", "application/json")
        xhr.setRequestHeader("Accept", "application/json, text/event-stream")
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE || serial !== requestSerial)
                return
            loading = false
            if (xhr.status < 200 || xhr.status >= 300) {
                errorText = "GIF search is temporarily unavailable (" + xhr.status + ")."
                return
            }

            var payload = null
            try {
                var raw = xhr.responseText
                if (raw.indexOf("data:") >= 0) {
                    var chunks = raw.split("\n")
                    for (var i = 0; i < chunks.length; i++) {
                        if (chunks[i].indexOf("data:") === 0) {
                            payload = JSON.parse(chunks[i].substring(5).trim())
                            break
                        }
                    }
                } else {
                    payload = JSON.parse(raw)
                }
            } catch (e) {
                errorText = "Could not read the GIF search response."
                return
            }

            var result = payload && payload.result ? payload.result : payload
            var data = result && result.structuredContent
                         ? result.structuredContent
                         : null
            var items = data && data.results ? data.results : []
            for (var j = 0; j < items.length; j++) {
                var item = items[j]
                if (!item || !item.contentUrl || !item.thumbnailUrl ||
                    !item.license || !item.provider)
                    continue
                if (item.encodingFormat !== "image/gif")
                    continue
                resultsModel.append({
                    "url": String(item.contentUrl),
                    "preview": String(item.thumbnailUrl),
                    "title": String(item.name || "Animated GIF"),
                    "attribution": buildAttribution(item),
                    "license": String(item.license.name || ""),
                    "licenseUrl": String(item.license.url || ""),
                    "pageUrl": String(item.acquireLicensePage || item.url || ""),
                    "provider": String(item.provider.name || "")
                })
            }
            if (resultsModel.count === 0) {
                var notes = data && data.notes ? data.notes.join(" ") : ""
                errorText = notes || "No animated GIFs found. Try different keywords."
            }
        }
        xhr.send(JSON.stringify({
            jsonrpc: "2.0",
            id: serial,
            method: "tools/call",
            params: {
                name: "search_gifs",
                arguments: {
                    query: q,
                    limit: 20,
                    safety: "safe",
                    source: picker.source,
                    max_size_mb: 10
                }
            }
        }))
    }

    ListModel { id: resultsModel }

    Column {
        anchors.fill: parent
        anchors.margins: units.gu(1)
        spacing: units.gu(0.8)

        Row {
            width: parent.width
            height: units.gu(4)
            Text {
                width: parent.width - units.gu(5)
                anchors.verticalCenter: parent.verticalCenter
                text: "Find an open-licence GIF"
                color: picker.themeManager ? picker.themeManager.values["emoji.primary_text"] : "white"
                font.family: picker.themeManager ? picker.themeManager.values["text.font_family"] : "Ubuntu"
                font.bold: true
                font.pixelSize: units.gu(1.8)
            }
            Text {
                width: units.gu(5)
                height: parent.height
                text: "×"
                color: picker.themeManager ? picker.themeManager.values["emoji.secondary_text"] : "#A9BAC6"
                font.pixelSize: units.gu(3)
                horizontalAlignment: Text.AlignRight
                verticalAlignment: Text.AlignVCenter
                MouseArea { anchors.fill: parent; onClicked: picker.dismissed() }
            }
        }

        Row {
            width: parent.width
            height: units.gu(4)
            spacing: units.gu(0.5)
            Repeater {
                model: [
                    { key: "wikimedia", label: "Wikimedia" },
                    { key: "openverse", label: "Openverse" }
                ]
                delegate: Rectangle {
                    width: (parent.width - units.gu(0.5)) / 2
                    height: parent.height
                    radius: units.gu(1)
                    color: picker.source === modelData.key
                           ? (picker.themeManager ? picker.themeManager.values["emoji.selected_background"] : "#315F78")
                           : (picker.themeManager ? picker.themeManager.values["emoji.surface"] : "#263744")
                    Text {
                        anchors.centerIn: parent
                        text: modelData.label
                        color: picker.themeManager ? picker.themeManager.values["emoji.primary_text"] : "white"
                        font.pixelSize: units.gu(1.5)
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (picker.source !== modelData.key) {
                                picker.source = modelData.key
                                if (picker.searchText.trim().length >= 2)
                                    picker.requestGifs(picker.searchText)
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            width: parent.width
            height: units.gu(4)
            radius: units.gu(1)
            color: picker.themeManager ? picker.themeManager.values["emoji.surface"] : "#263744"
            Row {
                anchors.fill: parent
                anchors.margins: units.gu(0.7)
                spacing: units.gu(0.5)
                TextInput {
                    id: searchInput
                    width: parent.width - searchButton.width - units.gu(0.5)
                    height: parent.height
                    color: picker.themeManager ? picker.themeManager.values["emoji.primary_text"] : "white"
                    font.pixelSize: units.gu(1.6)
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    onTextChanged: picker.searchText = text
                    Keys.onReturnPressed: picker.requestGifs(text)
                    Text {
                        anchors.fill: parent
                        text: "Search openly licensed GIFs"
                        color: picker.themeManager ? picker.themeManager.values["emoji.muted_text"] : "#91A5B3"
                        font.pixelSize: units.gu(1.5)
                        verticalAlignment: Text.AlignVCenter
                        visible: searchInput.text.length === 0
                    }
                }
                Rectangle {
                    id: searchButton
                    width: units.gu(5)
                    height: parent.height
                    radius: units.gu(0.8)
                    color: picker.themeManager ? picker.themeManager.values["emoji.selected_background"] : "#315F78"
                    Text {
                        anchors.centerIn: parent
                        text: "⌕"
                        color: "white"
                        font.pixelSize: units.gu(2.5)
                    }
                    MouseArea { anchors.fill: parent; onClicked: picker.requestGifs(searchInput.text) }
                }
            }
        }

        Text {
            width: parent.width
            height: units.gu(2.5)
            text: picker.loading ? "Searching…" :
                  (picker.errorText !== "" ? picker.errorText :
                   "Results are openly licensed. Check the credit before sharing.")
            color: picker.errorText !== ""
                   ? (picker.themeManager ? picker.themeManager.values["components.warning"] : "#E7B45A")
                   : (picker.themeManager ? picker.themeManager.values["emoji.secondary_text"] : "#A9BAC6")
            font.pixelSize: units.gu(1.25)
            wrapMode: Text.WordWrap
            elide: Text.ElideRight
        }

        GridView {
            id: gifGrid
            width: parent.width
            height: parent.height - units.gu(15)
            clip: true
            cellWidth: width / 2
            cellHeight: units.gu(13)
            model: resultsModel
            delegate: Rectangle {
                width: gifGrid.cellWidth - units.gu(0.5)
                height: gifGrid.cellHeight - units.gu(0.5)
                radius: units.gu(1)
                color: picker.themeManager ? picker.themeManager.values["emoji.surface"] : "#263744"
                clip: true
                Column {
                    anchors.fill: parent
                    spacing: units.gu(0.3)
                    AnimatedImage {
                        width: parent.width
                        height: units.gu(9)
                        source: preview
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        cache: false
                        playing: true
                    }
                    Text {
                        width: parent.width - units.gu(1)
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: title
                        color: picker.themeManager ? picker.themeManager.values["emoji.primary_text"] : "white"
                        font.pixelSize: units.gu(1.2)
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width - units.gu(1)
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: license
                        color: picker.themeManager ? picker.themeManager.values["emoji.secondary_text"] : "#A9BAC6"
                        font.pixelSize: units.gu(1)
                        elide: Text.ElideRight
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: picker.gifSelected(url, title, attribution)
                }
            }
        }

        Text {
            width: parent.width
            height: units.gu(2)
            text: "Search powered by Wikimedia Commons / Openverse"
            color: picker.themeManager ? picker.themeManager.values["emoji.secondary_text"] : "#A9BAC6"
            font.pixelSize: units.gu(1.05)
            horizontalAlignment: Text.AlignHCenter
        }
    }
}

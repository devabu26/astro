import QtQuick 2.7
import Lomiri.Components 1.3

Rectangle {
    id: picker
    property var themeManager
    property var mediaPreferences
    property int requestedSourceCount: 0
    property string searchText: ""
    property string errorText: ""
    property bool loading: false
    property int requestSerial: 0
    property int pendingSourceRequests: 0
    property var failedSources: []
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
        var license = item.license && item.license.name
                      ? String(item.license.name) : ""
        var licenseUrl = item.license && item.license.url
                         ? String(item.license.url) : ""
        var page = String(item.acquireLicensePage || item.url || "")
        var provider = item.provider && item.provider.name
                       ? String(item.provider.name) : ""
        var credit = String(item.creditText || "")

        var line = title
        if (author !== "")
            line += " by " + author
        if (license !== "")
            line += ", " + license
        if (licenseUrl !== "")
            line += " (" + licenseUrl + ")"
        if (credit !== "" && credit !== author && credit !== license)
            line += ". " + credit
        if (provider !== "")
            line += ", via " + provider
        if (page !== "")
            line += ": " + page
        return line
    }

    function parseSearchResponse(raw) {
        var payload = JSON.parse(raw)
        if (payload && payload.result)
            payload = payload.result
        if (payload && payload.structuredContent)
            return payload.structuredContent
        if (payload && payload.results)
            return payload
        if (payload && payload.content) {
            for (var i = 0; i < payload.content.length; ++i) {
                var part = payload.content[i]
                if (part.type === "text" && part.text) {
                    var text = String(part.text)
                    var start = text.indexOf("{")
                    var end = text.lastIndexOf("}")
                    if (start >= 0 && end > start) {
                        var parsed = JSON.parse(text.substring(start, end + 1))
                        if (parsed.results)
                            return parsed
                    }
                }
            }
        }
        return null
    }

    function appendResults(data, sourceName) {
        var items = data && data.results ? data.results : []
        for (var i = 0; i < items.length; ++i) {
            var item = items[i]
            if (!item || !item.contentUrl || !item.thumbnailUrl ||
                !item.license || !item.provider ||
                item.encodingFormat !== "image/gif")
                continue

            var gifUrl = String(item.contentUrl)
            var exists = false
            for (var j = 0; j < resultsModel.count; ++j) {
                if (resultsModel.get(j).url === gifUrl) {
                    exists = true
                    break
                }
            }
            if (exists)
                continue

            resultsModel.append({
                "url": gifUrl,
                "preview": String(item.thumbnailUrl || gifUrl),
                "title": String(item.name || "Animated GIF"),
                "attribution": buildAttribution(item),
                "license": String(item.license.name || "Licence details"),
                "licenseUrl": String(item.license.url || ""),
                "pageUrl": String(item.acquireLicensePage || item.url || ""),
                "provider": String(item.provider.name || sourceName),
                "frameCount": item.frameCount === null || item.frameCount === undefined
                              ? 0 : Number(item.frameCount)
            })
        }
    }

    // GifCities is the Internet Archive's public GeoCities GIF search.
    // Its API returns archive-relative GIF paths rather than schema.org objects.
    // Copyright/licence status varies by original GeoCities contributor, so
    // these results are labelled as archived material, not CC-licensed.
    function appendGifCitiesResults(items) {
        if (!items || !items.length)
            return

        for (var i = 0; i < items.length; ++i) {
            var item = items[i]
            if (!item || !item.gif)
                continue

            var gifUrl = "https://web.archive.org/web/" + String(item.gif)
            var exists = false
            for (var j = 0; j < resultsModel.count; ++j) {
                if (resultsModel.get(j).url === gifUrl) {
                    exists = true
                    break
                }
            }
            if (exists)
                continue

            var sourcePage = String(item.page || "")
            resultsModel.append({
                "url": gifUrl,
                "preview": gifUrl,
                "title": String(item.url_text || "GeoCities GIF"),
                "attribution": "GifCities / Internet Archive. Archived from GeoCities. Original page: " +
                               (sourcePage !== "" ? sourcePage : "not supplied") +
                               ". Copyright and reuse licence may vary.",
                "license": "Archived · licence varies",
                "licenseUrl": "",
                "pageUrl": sourcePage,
                "provider": "GifCities",
                "frameCount": 0
            })
        }
    }

    function finishGifCitiesRequest(serial, xhr) {
        if (serial !== requestSerial)
            return

        if (xhr.status >= 200 && xhr.status < 300) {
            try {
                appendGifCitiesResults(JSON.parse(xhr.responseText))
            } catch (e) {
                failedSources.push("GifCities")
            }
        } else {
            failedSources.push("GifCities")
        }

        pendingSourceRequests--
        if (pendingSourceRequests <= 0) {
            loading = false
            if (resultsModel.count === 0) {
                errorText = failedSources.length === requestedSourceCount
                        ? "All selected GIF sources are temporarily unavailable. Please try again."
                        : "No GIFs found. Try different keywords."
            } else if (failedSources.length > 0) {
                errorText = "Some results could not be loaded; showing the available GIFs."
            }
        }
    }

    function requestGifCities(query, serial) {
        var xhr = new XMLHttpRequest()
        xhr.open("GET", "https://gifcities.archive.org/api/v1/gifsearch?q=" +
                       encodeURIComponent(query))
        xhr.setRequestHeader("Accept", "application/json")
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return
            picker.finishGifCitiesRequest(serial, xhr)
        }
        xhr.send()
    }

    function finishSourceRequest(serial, sourceName, xhr) {
        if (serial !== requestSerial)
            return

        if (xhr.status >= 200 && xhr.status < 300) {
            try {
                var data = parseSearchResponse(xhr.responseText)
                if (data)
                    appendResults(data, sourceName)
                else
                    failedSources.push(sourceName)
            } catch (e) {
                failedSources.push(sourceName)
            }
        } else {
            failedSources.push(sourceName)
        }

        pendingSourceRequests--
        if (pendingSourceRequests <= 0) {
            loading = false
            if (resultsModel.count === 0) {
                errorText = failedSources.length === requestedSourceCount
                        ? "All selected GIF sources are temporarily unavailable. Please try again."
                        : "No GIFs found. Try different keywords."
            } else if (failedSources.length > 0) {
                errorText = "Some results could not be loaded; showing the available GIFs."
            }
        }
    }

    function requestSource(query, sourceName, serial) {
        var xhr = new XMLHttpRequest()
        xhr.open("POST", "https://gifs.vikram-gorla.com/mcp")
        xhr.setRequestHeader("Content-Type", "application/json")
        xhr.setRequestHeader("Accept", "application/json, text/event-stream")
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return
            picker.finishSourceRequest(serial, sourceName, xhr)
        }
        xhr.send(JSON.stringify({
            jsonrpc: "2.0",
            id: serial,
            method: "tools/call",
            params: {
                name: "search_gifs",
                arguments: {
                    query: query,
                    limit: 20,
                    safety: "safe",
                    source: sourceName === "Wikimedia Commons" ? "wikimedia" : "openverse",
                    max_size_mb: 10
                }
            }
        }))
    }

    function enabledSourceNames() {
        var names = []
        if (!mediaPreferences || mediaPreferences.gifWikimediaEnabled !== false)
            names.push("Wikimedia Commons")
        if (!mediaPreferences || mediaPreferences.gifOpenverseEnabled !== false)
            names.push("Openverse")
        if (!mediaPreferences || mediaPreferences.gifCitiesEnabled !== false)
            names.push("GifCities")
        return names.join(" · ")
    }

    function requestGifs(query) {
        var q = String(query || "").trim()
        if (q.length < 2) {
            errorText = "Enter at least two characters to search."
            return
        }

        var sources = []
        if (!mediaPreferences || mediaPreferences.gifWikimediaEnabled !== false)
            sources.push("Wikimedia Commons")
        if (!mediaPreferences || mediaPreferences.gifOpenverseEnabled !== false)
            sources.push("Openverse")
        if (!mediaPreferences || mediaPreferences.gifCitiesEnabled !== false)
            sources.push("GifCities")

        if (sources.length === 0) {
            loading = false
            errorText = "No GIF sources are enabled. Choose at least one in Settings → Media & Storage."
            return
        }

        requestSerial++
        var serial = requestSerial
        loading = true
        pendingSourceRequests = sources.length
        requestedSourceCount = sources.length
        failedSources = []
        errorText = ""
        resultsModel.clear()

        // Ask only the sources enabled in Media & Storage. The MCP server is
        // called with explicit Wikimedia/Openverse source names so KLIPY is
        // never included implicitly.
        for (var i = 0; i < sources.length; ++i) {
            if (sources[i] === "GifCities")
                requestGifCities(q, serial)
            else
                requestSource(q, sources[i], serial)
        }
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
                text: "Find a GIF"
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
                        text: "Search GIFs"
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
            text: picker.loading ? "Searching " + picker.requestedSourceCount +
                      (picker.requestedSourceCount === 1 ? " GIF source…" : " GIF sources…") :
                  (picker.errorText !== "" ? picker.errorText :
                   "Results from your enabled GIF sources appear together.")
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
            height: parent.height - units.gu(12)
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
                        id: gifPreview
                        width: parent.width
                        height: units.gu(9)
                        source: provider === "Openverse" ? url : preview
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        cache: false
                        playing: true
                        onStatusChanged: {
                            if (status === Image.Error && source !== url)
                                source = url
                            else if (status === Image.Ready &&
                                     currentFrame === 0 &&
                                     frameCount <= 1 &&
                                     source !== url)
                                source = url
                        }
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
                        text: provider + " · " + license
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
            text: "Sources: " + picker.enabledSourceNames()
            color: picker.themeManager ? picker.themeManager.values["emoji.secondary_text"] : "#A9BAC6"
            font.pixelSize: units.gu(1.05)
            horizontalAlignment: Text.AlignHCenter
        }
    }
}

import QtQuick 2.12
import Lomiri.Components 1.3

Item {
    id: root

    // Integer limits
    property int maximumHtmlLength: 524288

    // String state
    property string description: ""
    property string imageUrl: ""
    property string lastRequestedUrl: ""
    property string siteName: ""
    property string title: ""
    property string url: ""

    // Colour values
    readonly property color borderColor: themeManager ? themeManager.values["components.border"] : "#405665"
    readonly property color primaryText: themeManager ? themeManager.values["text.primary"] : "#FFFFFF"
    readonly property color secondaryText: themeManager ? themeManager.values["text.secondary"] : "#A9BAC6"
    readonly property color surfaceColor: themeManager ? themeManager.values["background.surface"] : "#1B2935"

    // Object references
    property var activeRequest: null
    signal externalLinkRequested(string url)
    property var themeManager

    function safePageUrl(value) {
        var candidate = String(value || "").trim()
        if (!/^https:\/\//i.test(candidate) || candidate.length > 2048)
            return false
        var match = candidate.match(/^https:\/\/([^\/?#]+)/i)
        if (!match || match[1].indexOf("@") !== -1)
            return false
        var authority = match[1].toLowerCase()
        var host = authority.split(":")[0]
        return authority.charAt(0) !== "[" &&
               host !== "localhost" && host.indexOf(".") !== -1 &&
               host.indexOf(".local") === -1 &&
               host.indexOf(".internal") === -1 &&
               !/^\d+(\.\d+){3}$/.test(host)
    }

    function decodeEntities(value) {
        return String(value || "")
            .replace(/&amp;/gi, "&")
            .replace(/&quot;/gi, '"')
            .replace(/&#39;|&apos;/gi, "'")
            .replace(/&lt;/gi, "<")
            .replace(/&gt;/gi, ">")
            .replace(/&nbsp;/gi, " ")
            .replace(/&#(\d+);/g, function(match, code) {
                var number = parseInt(code, 10)
                return number > 0 && number <= 65535 ? String.fromCharCode(number) : match
            })
    }

    function metaContent(html, key) {
        var tags = html.match(/<meta\b[^>]*>/gi) || []
        for (var i = 0; i < tags.length; i++) {
            var tag = tags[i]
            var propertyMatch = tag.match(/(?:property|name)\s*=\s*["']([^"']+)["']/i)
            if (!propertyMatch || propertyMatch[1].toLowerCase() !== key.toLowerCase())
                continue
            var contentMatch = tag.match(/\bcontent\s*=\s*["']([^"']*)["']/i)
            if (contentMatch)
                return root.decodeEntities(contentMatch[1]).trim()
        }
        return ""
    }

    function absoluteImageUrl(value) {
        var candidate = String(value || "").trim()
        if (candidate.indexOf("//") === 0)
            candidate = "https:" + candidate
        if (/^https:\/\//i.test(candidate))
            return root.safePageUrl(candidate) ? candidate : ""
        if (candidate.indexOf("/") === 0 && candidate.indexOf("//") !== 0) {
            var origin = root.url.match(/^https:\/\/[^\/?#]+/i)
            var resolved = origin ? origin[0] + candidate : ""
            return root.safePageUrl(resolved) ? resolved : ""
        }
        return ""
    }

    function loadPreview() {
        if (url === lastRequestedUrl)
            return
        if (activeRequest) {
            activeRequest.abort()
            activeRequest = null
        }
        requestTimeout.stop()
        lastRequestedUrl = url
        title = ""
        description = ""
        siteName = ""
        imageUrl = ""
        if (!safePageUrl(url))
            return

        var requestedUrl = url
        var request = new XMLHttpRequest()
        request.open("GET", requestedUrl)
        request.setRequestHeader("Accept", "text/html,application/xhtml+xml")
        activeRequest = request
        requestTimeout.start()
        request.onreadystatechange = function() {
            if (request.readyState !== XMLHttpRequest.DONE)
                return
            if (root.activeRequest === request) {
                root.activeRequest = null
                requestTimeout.stop()
            }
            if (requestedUrl !== root.url)
                return
            if (request.status < 200 || request.status >= 300 ||
                    request.responseText.length === 0 ||
                    request.responseText.length > root.maximumHtmlLength)
                return

            var html = request.responseText
            var pageTitle = root.metaContent(html, "og:title") || root.metaContent(html, "twitter:title")
            var pageDescription = root.metaContent(html, "og:description") ||
                                  root.metaContent(html, "description") ||
                                  root.metaContent(html, "twitter:description")
            var pageImage = root.metaContent(html, "og:image") ||
                            root.metaContent(html, "og:image:url") ||
                            root.metaContent(html, "twitter:image")
            var pageSite = root.metaContent(html, "og:site_name")

            if (!pageTitle) {
                var titleMatch = html.match(/<title\b[^>]*>([\s\S]*?)<\/title>/i)
                if (titleMatch)
                    pageTitle = root.decodeEntities(titleMatch[1].replace(/<[^>]*>/g, " ")).trim()
            }

            root.title = pageTitle.substring(0, 240)
            root.description = pageDescription.substring(0, 400)
            root.siteName = pageSite.substring(0, 100)
            root.imageUrl = root.absoluteImageUrl(pageImage)
        }
        request.send()
    }

    onUrlChanged: loadPreview()
    Component.onCompleted: loadPreview()

    Timer {
        id: requestTimeout
        interval: 6000
        repeat: false
        onTriggered: {
            if (root.activeRequest) {
                root.activeRequest.abort()
                root.activeRequest = null
            }
        }
    }

    visible: title !== "" || imageUrl !== ""
    height: visible ? (previewImage.status === Image.Ready ? units.gu(31) : units.gu(13)) : 0
    clip: true

    Rectangle {
        id: previewCard
        width: parent.width
        height: parent.height
        radius: units.gu(1)
        color: root.surfaceColor
        border.width: 1
        border.color: root.borderColor
        clip: true

        Image {
            id: previewImage
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: units.gu(21)
            source: root.imageUrl
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            visible: status === Image.Ready
        }

        Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: units.gu(1)
            spacing: units.gu(0.3)

            Text {
                width: parent.width
                text: root.title
                color: root.primaryText
                font.bold: true
                font.pixelSize: units.gu(1.7)
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }

            Text {
                width: parent.width
                text: root.description
                color: root.secondaryText
                font.pixelSize: units.gu(1.35)
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                visible: text !== ""
            }

            Text {
                width: parent.width
                text: root.siteName || root.url
                color: root.secondaryText
                font.pixelSize: units.gu(1.2)
                elide: Text.ElideRight
            }
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.externalLinkRequested(root.url)
        }
    }
}

import QtQuick 2.7
import Lomiri.Components 1.3
import "MarkdownRenderer.js" as MarkdownRenderer

Column {
    id: root


    // Boolean state
    property bool loading: false
    readonly property bool isMarkdown: documentTitle !== "License"

    // String state
    property string documentText: ""
    property string documentTitle: ""
    property string errorMessage: ""
    readonly property string renderedDocument: isMarkdown
            ? MarkdownRenderer.markdownToHtml(documentText)
            : documentText

    // URL state
    property url documentUrl: ""

    // Object references
    property var activeRequest: null
    property var themeManager: null

    width: parent ? parent.width : units.gu(40)
    spacing: units.gu(1)

    function loadDocument() {
        if (!documentUrl || documentUrl.toString() === "")
            return

        if (activeRequest)
            activeRequest.abort()

        loading = true
        errorMessage = ""
        documentText = ""

        var request = new XMLHttpRequest()
        activeRequest = request

        request.onreadystatechange = function() {
            if (request.readyState !== 4)
                return

            if (activeRequest !== request)
                return

            loading = false

            if (request.status === 0
                    || (request.status >= 200 && request.status < 300)) {
                documentText = request.responseText
            } else {
                errorMessage = qsTranslate("DocumentViewer", "Unable to load this document.")
            }

            activeRequest = null
        }

        request.open("GET", documentUrl)
        request.send()
    }

    onDocumentUrlChanged: loadDocument()

    Component.onCompleted: loadDocument()

    Component.onDestruction: {
        if (activeRequest)
            activeRequest.abort()
    }

    Text {
        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
        width: parent.width
        text: root.documentTitle
        color: root.themeManager ? root.themeManager.values["document.primary_text"] : "#F4F6F8"
        font.pixelSize: units.gu(2.4)
        font.bold: true
        visible: root.documentTitle !== ""
    }

    Text {
        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
        width: parent.width
        text: root.loading ? qsTranslate("DocumentViewer", "Loading document...") : root.errorMessage
        color: root.errorMessage !== "" ? root.themeManager ? root.themeManager.values["document.error_text"] : "#E58B91" : root.themeManager ? root.themeManager.values["document.secondary_text"] : "#A8B7C5"
        font.pixelSize: units.gu(1.5)
        wrapMode: Text.WordWrap
        visible: root.loading || root.errorMessage !== ""
    }

    Text {
        id: documentContent

        width: parent.width
        text: root.renderedDocument
        color: root.themeManager ? root.themeManager.values["document.primary_text"] : "#F4F6F8"
        font.family: root.themeManager ? root.themeManager.values["text.font_family"] : "Ubuntu"
        font.pixelSize: units.gu(1.55)
        wrapMode: Text.Wrap
        textFormat: root.isMarkdown ? Text.RichText : Text.PlainText
        linkColor: root.themeManager ? root.themeManager.values["document.link"] : "#B9A6FF"
        visible: !root.loading && root.errorMessage === ""
        onLinkActivated: {
            if (link.indexOf("https://") === 0
                    || link.indexOf("http://") === 0) {
                Qt.openUrlExternally(link)
            }
        }
    }
}

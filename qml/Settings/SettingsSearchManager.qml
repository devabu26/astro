import QtQuick 2.7

QtObject {
    id: root

    property var entries: []
    signal entriesChanged()

    function registerSetting(settingId, title, description, keywords, category, pageKey) {
        if (!settingId || !title || !category)
            return

        var next = entries.slice(0)
        var record = {
            id: String(settingId),
            title: String(title),
            description: description ? String(description) : "",
            keywords: keywords ? String(keywords) : "",
            category: String(category),
            pageKey: pageKey ? String(pageKey) : String(category)
        }

        var replaced = false
        for (var i = 0; i < next.length; ++i) {
            if (next[i].id === record.id) {
                next[i] = record
                replaced = true
                break
            }
        }
        if (!replaced)
            next.push(record)

        entries = next
        entriesChanged()
    }

    function unregisterSetting(settingId) {
        if (!settingId)
            return

        var next = []
        var changed = false
        for (var i = 0; i < entries.length; ++i) {
            if (entries[i].id === String(settingId)) {
                changed = true
            } else {
                next.push(entries[i])
            }
        }

        if (changed) {
            entries = next
            entriesChanged()
        }
    }

    function search(query) {
        var needle = String(query || "").trim().toLowerCase()
        if (needle.length === 0)
            return []

        var terms = needle.split(/\\s+/)
        var results = []
        for (var i = 0; i < entries.length; ++i) {
            var entry = entries[i]
            var searchable = (entry.title + " " + entry.description + " " +
                              entry.keywords + " " + entry.category).toLowerCase()
            var matches = true
            for (var j = 0; j < terms.length; ++j) {
                if (searchable.indexOf(terms[j]) === -1) {
                    matches = false
                    break
                }
            }
            if (matches)
                results.push(entry)
        }
        return results
    }
}

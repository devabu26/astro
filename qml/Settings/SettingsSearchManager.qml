import QtQuick 2.7

QtObject {
    id: root

    property var entries: []

    // Each live wrapper owns its registration. This prevents one instance from
    // unregistering a newer instance that happens to use the same stable ID.
    function registerSetting(record, owner) {
        if (!record || !record.id || !record.title || !record.category)
            return

        var next = entries.slice(0)
        var normalized = {
            id: String(record.id),
            title: String(record.title),
            description: record.description ? String(record.description) : "",
            keywords: record.keywords ? String(record.keywords) : "",
            synonyms: record.synonyms ? String(record.synonyms) : "",
            category: String(record.category),
            pageKey: record.pageKey ? String(record.pageKey) : String(record.category),
            sectionId: record.sectionId ? String(record.sectionId) : "",
            groupId: record.groupId ? String(record.groupId) : "",
            groupTitle: record.groupTitle ? String(record.groupTitle) : "",
            groupDescription: record.groupDescription ? String(record.groupDescription) : "",
            available: record.available !== false,
            availabilityDescription: record.availabilityDescription
                                   ? String(record.availabilityDescription) : "",
            owner: owner
        }

        var replaced = false
        for (var i = 0; i < next.length; ++i) {
            if (next[i].id === normalized.id) {
                next[i] = normalized
                replaced = true
                break
            }
        }
        if (!replaced)
            next.push(normalized)

        entries = next
    }

    function unregisterSetting(settingId, owner) {
        if (!settingId)
            return

        var next = []
        var changed = false
        for (var i = 0; i < entries.length; ++i) {
            var entry = entries[i]
            if (entry.id === String(settingId) &&
                    (!owner || entry.owner === owner)) {
                changed = true
            } else {
                next.push(entry)
            }
        }
        if (changed)
            entries = next
    }

    function search(query, categoryFilter) {
        var needle = String(query || "").trim().toLowerCase()
        if (needle.length === 0)
            return []

        var terms = needle.split(/\\s+/)
        var results = []
        for (var i = 0; i < entries.length; ++i) {
            var entry = entries[i]
            if (categoryFilter && entry.category !== categoryFilter)
                continue

            var title = entry.title.toLowerCase()
            var description = (entry.description + " " +
                               entry.groupTitle + " " +
                               entry.groupDescription).toLowerCase()
            var keywords = (entry.keywords + " " + entry.synonyms + " " +
                            entry.category + " " + entry.sectionId).toLowerCase()
            var searchable = title + " " + description + " " + keywords
            var score = 0
            var matches = true

            for (var j = 0; j < terms.length; ++j) {
                var term = terms[j]
                if (searchable.indexOf(term) === -1) {
                    matches = false
                    break
                }
                if (title === term)
                    score += 100
                else if (title.indexOf(term) === 0)
                    score += 50
                else if (title.indexOf(term) !== -1)
                    score += 30
                else if (keywords.indexOf(term) !== -1)
                    score += 10
                else
                    score += 5
            }

            if (matches) {
                var result = {}
                for (var key in entry) {
                    if (key !== "owner")
                        result[key] = entry[key]
                }
                result.score = score
                results.push(result)
            }
        }

        results.sort(function(a, b) {
            if (a.score !== b.score)
                return b.score - a.score
            return a.title.localeCompare(b.title)
        })
        return results
    }
}

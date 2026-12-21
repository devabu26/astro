import QtQuick 2.7

QtObject {
    id: root

    // Definitions are independent of page lifetime. Targets exist only while
    // the corresponding visual setting is instantiated.
    property var entries: []
    property var liveTargets: []

    function normalize(record) {
        if (!record || !record.id || !record.title || !record.category)
            return null

        return {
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
                                   ? String(record.availabilityDescription) : ""
        }
    }

    // Register searchable metadata. The owner check prevents an older
    // definition from unregistering a replacement with the same stable ID.
    function registerDefinition(record, owner) {
        var normalized = normalize(record)
        if (!normalized)
            return

        var next = entries.slice(0)
        var found = false
        for (var i = 0; i < next.length; ++i) {
            if (next[i].id === normalized.id) {
                next[i] = { record: normalized, owner: owner }
                found = true
                break
            }
        }
        if (!found)
            next.push({ record: normalized, owner: owner })
        entries = next
    }

    function unregisterDefinition(settingId, owner) {
        if (!settingId)
            return
        var next = []
        for (var i = 0; i < entries.length; ++i) {
            var item = entries[i]
            if (item.record.id !== String(settingId) || item.owner !== owner)
                next.push(item)
        }
        entries = next
    }

    // Live targets are deliberately separate from searchable definitions.
    function registerTarget(settingId, target) {
        if (!settingId || !target)
            return
        var next = liveTargets.slice(0)
        for (var i = 0; i < next.length; ++i) {
            if (next[i].id === String(settingId)) {
                next[i] = { id: String(settingId), target: target }
                liveTargets = next
                return
            }
        }
        next.push({ id: String(settingId), target: target })
        liveTargets = next
    }

    function unregisterTarget(settingId, target) {
        if (!settingId)
            return
        var next = []
        for (var i = 0; i < liveTargets.length; ++i) {
            var item = liveTargets[i]
            if (item.id !== String(settingId) || item.target !== target)
                next.push(item)
        }
        liveTargets = next
    }

    function targetFor(settingId) {
        for (var i = 0; i < liveTargets.length; ++i) {
            if (liveTargets[i].id === String(settingId))
                return liveTargets[i].target
        }
        return null
    }

    // Compatibility for wrappers using the original registration API.
    function registerSetting(record, owner) {
        registerDefinition(record, owner)
        if (record && record.id)
            registerTarget(record.id, owner)
    }

    function unregisterSetting(settingId, owner) {
        unregisterDefinition(settingId, owner)
        unregisterTarget(settingId, owner)
    }

    function search(query, categoryFilter) {
        var needle = String(query || "").trim().toLowerCase()
        if (needle.length === 0)
            return []

        var terms = needle.split(/\\s+/)
        var results = []
        for (var i = 0; i < entries.length; ++i) {
            var entry = entries[i].record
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
                for (var key in entry)
                    result[key] = entry[key]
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

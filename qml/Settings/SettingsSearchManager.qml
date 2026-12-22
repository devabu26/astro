import QtQuick 2.7

QtObject {
    id: root

    // Search definitions and live visual targets have separate lifetimes.
    // Each stable setting ID has one definition and may have multiple owners.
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

    function registerDefinition(record, owner) {
        var normalized = normalize(record)
        if (!normalized)
            return

        var next = entries.slice(0)
        for (var i = 0; i < next.length; ++i) {
            if (next[i].record.id !== normalized.id)
                continue

            var owners = next[i].owners.slice(0)
            var foundOwner = false
            for (var j = 0; j < owners.length; ++j) {
                if (owners[j] === owner) {
                    foundOwner = true
                    break
                }
            }
            if (!foundOwner)
                owners.push(owner)

            next[i] = { record: normalized, owners: owners }
            entries = next
            return
        }

        next.push({ record: normalized, owners: [owner] })
        entries = next
    }

    function unregisterDefinition(settingId, owner) {
        if (!settingId)
            return

        var next = []
        for (var i = 0; i < entries.length; ++i) {
            var item = entries[i]
            if (item.record.id !== String(settingId)) {
                next.push(item)
                continue
            }

            var owners = []
            for (var j = 0; j < item.owners.length; ++j) {
                if (item.owners[j] !== owner)
                    owners.push(item.owners[j])
            }
            if (owners.length > 0)
                next.push({ record: item.record, owners: owners })
        }
        entries = next
    }

    function registerTarget(settingId, target) {
        if (!settingId || !target)
            return

        var next = liveTargets.slice(0)
        for (var i = 0; i < next.length; ++i) {
            if (next[i].id !== String(settingId))
                continue

            var targets = next[i].targets.slice(0)
            for (var j = 0; j < targets.length; ++j) {
                if (targets[j] === target)
                    return
            }
            targets.push(target)
            next[i] = { id: String(settingId), targets: targets }
            liveTargets = next
            return
        }

        next.push({ id: String(settingId), targets: [target] })
        liveTargets = next
    }

    function unregisterTarget(settingId, target) {
        if (!settingId)
            return

        var next = []
        for (var i = 0; i < liveTargets.length; ++i) {
            var item = liveTargets[i]
            if (item.id !== String(settingId)) {
                next.push(item)
                continue
            }

            var targets = []
            for (var j = 0; j < item.targets.length; ++j) {
                if (item.targets[j] !== target)
                    targets.push(item.targets[j])
            }
            if (targets.length > 0)
                next.push({ id: item.id, targets: targets })
        }
        liveTargets = next
    }

    function targetFor(settingId) {
        for (var i = 0; i < liveTargets.length; ++i) {
            if (liveTargets[i].id === String(settingId)
                    && liveTargets[i].targets.length > 0)
                return liveTargets[i].targets[0]
        }
        return null
    }

    // Clear transient search navigation state from every live setting before
    // the user browses to another category or starts a different search.
    function clearHighlights() {
        for (var i = 0; i < liveTargets.length; ++i) {
            var targets = liveTargets[i].targets
            for (var j = 0; j < targets.length; ++j) {
                if (targets[j] && targets[j].clearHighlight)
                    targets[j].clearHighlight()
            }
        }
    }

    // Compatibility with the original wrapper registration API.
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

        // Split on whitespace, not on the literal characters "\\s".
        var terms = needle.split(/\s+/)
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

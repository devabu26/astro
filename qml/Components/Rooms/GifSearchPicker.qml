import QtQuick 2.7
import QtMultimedia 5.8
import Lomiri.Components 1.3
import Qt.labs.settings 1.0
import "GifSearchSynonyms.js" as GifSearchSynonyms

Rectangle {
    id: picker
    // Boolean state
    readonly property bool applicationActive:
        Qt.application.state === Qt.ApplicationActive
    property bool fediversePaginationActive: false
    property bool gifCitiesPaginationActive: false
    property bool iaPaginationActive: false
    property bool loading: false
    property bool loadingMoreResults: false
    property bool popularLoading: false
    property bool rankingAdditionalBatchActive: false
    property bool showingFavourites: false
    property bool showingPopular: true
    property bool showingRecent: false
    property bool videoPlaybackConfirmed: false
    property bool viewerAnimationPaused: false

    // Integer counters and limits
    property int fediverseFailedRequests: 0
    property int fediversePendingRequests: 0
    property int fediverseTotalRequests: 0
    property int gifCitiesNextOffset: 0
    property int iaMetadataInFlight: 0
    property int iaMetadataMaxConcurrent: 2
    property int iaNextPage: 0
    property int iaPendingMetadata: 0
    property int paginationPendingProviders: 0
    property int pendingSourceRequests: 0
    property int popularPendingRequests: 0
    property int previewWindowStart: Math.max(0,
        Math.floor(gifGrid.contentY / Math.max(1, gifGrid.cellHeight)) * 2 - 2)
    property int rankingAdditionalBatchStart: 0
    property int requestSerial: 0
    property double lastPopularRefreshMs: 0
    property int requestedSourceCount: 0
    property int resultPageSize: 60
    property int visibleResultLimit: 60

    // String state
    property string currentSearchQuery: ""
    property string errorText: ""
    property string openverseNextUrl: ""
    property string searchText: ""
    property string videoPlaybackError: ""

    // Object and collection references
    property var activeXhrs: []
    property var failedPreviewUrls: ({})
    property var failedSources: []

    readonly property var explicitNsfwTerms: [
        "nsfw", "not safe for work", "porn", "porno", "pornography",
        "pornographic", "hentai", "rule 34", "rule34", "xxx", "x rated",
        "x-rated", "adult content", "adult video", "adult videos",
        "adult entertainment", "adult film", "adult films", "adult material",
        "explicit content", "sexually explicit", "sexual content",
        "sexual activity", "sexual acts", "sex scene", "sex scenes",
        "sex tape", "sex video", "sex videos", "onlyfans", "pornhub",
        "xvideos", "xnxx", "redtube", "brazzers", "camgirl", "camsite",
        "webcam sex", "phone sex", "cybersex", "masturbation",
        "masturbate", "masturbating", "masturbated", "cumshot", "cum shots",
        "blowjob", "blow job", "handjob", "hand job", "anal sex",
        "gangbang", "gang bang", "threesome", "threeway", "orgy",
        "orgies", "bukkake", "deep throat", "deepthroat", "fisting",
        "fist fucking", "cunnilingus", "fellatio", "ejaculation",
        "ejaculating", "semen", "genital exposure", "genitalia exposed",
        "upskirt", "underage sexual", "child sexual abuse",
        "child pornography", "bestiality", "zoophilia"
    ]
    readonly property var contextualNsfwTerms: [
        "nude", "nudes", "nudity", "naked", "topless", "erotic",
        "erotica", "erotism", "fetish", "fetishes", "bdsm", "bondage",
        "dominatrix", "lingerie", "stripper", "stripping", "striptease",
        "voyeur", "voyeurism", "penis", "vagina", "vulva", "genitals",
        "genital", "nipples", "nipple", "breasts", "breast", "areola",
        "buttocks", "anus", "anal", "sex", "pubic", "pubes", "sexualised",
        "sexualized", "shemale", "futanari", "incest", "prostitute",
        "prostitution", "escort service"
    ]
    property var fediverseCooldownUntil: ({})
    property var fediverseNextCursors: ({})
    property var iaMetadataQueue: []
    property var mediaPreferences
    property var popularCandidates: []
    property var selectedMedia: null
    property var themeManager
    property var wikimediaResolvingUrls: ({})

    signal gifSelected(string url, string title, string attribution, string mediaKind, bool allowNsfw)
    signal dismissed()
    // The media viewer writes favourites while this picker is hidden. Reload
    // the shared Settings value whenever the picker returns to the foreground.
    onVisibleChanged: {
        if (visible) {
            loadFavouriteGifs()
            gifGrid.contentY = 0
        } else {
            closeVideoPreview()
        }
        if (visible && showingPopular && searchText.trim() === "")
            loadPopularGifs(false)
    }
    onApplicationActiveChanged: {
        if (!applicationActive && videoPlayerLoader.item)
            videoPlayerLoader.item.mediaPlayer.pause()
    }
    function openVideoPreview(video) {
        if (!video || !video.url) return
        viewerAnimationPaused = false
        videoPlaybackConfirmed = String(video.mediaKind || "") === "video"
        videoPlaybackError = ""
        selectedMedia = video
    }
    function pauseViewerAnimation() {
        viewerAnimationPaused = true
    }
    function closeVideoPreview() {
        pauseViewerAnimation()
        if (videoPlayerLoader.item && videoPlayerLoader.item.activePlayer)
            videoPlayerLoader.item.activePlayer.stop()
        videoPlaybackConfirmed = false
        videoPlaybackError = ""
        selectedMedia = null
    }
    onShowingFavouritesChanged: gifGrid.contentY = 0
    onShowingRecentChanged: gifGrid.contentY = 0

    // Keep the complete ranked result set separate from the small model bound
    // to GridView. Delegates (and their images/decoders) are created only for
    // the first page until the user scrolls to the end.
    function rebuildVisibleResults() {
        var previousContentY = gifGrid.contentY
        resultsModel.clear()
        var count = Math.min(allResultsModel.count, visibleResultLimit)
        for (var i = 0; i < count; ++i)
            resultsModel.append(allResultsModel.get(i))
        if (previousContentY > 0)
            gifGrid.contentY = previousContentY
    }

    function finishAdditionalResultsPage() {
        var nextLimit = Math.min(allResultsModel.count,
                                 visibleResultLimit + resultPageSize)
        if (nextLimit > visibleResultLimit) {
            visibleResultLimit = nextLimit
            rebuildVisibleResults()
        }
        loadingMoreResults = false
    }

    function finishPaginationProvider(providerName) {
        if (!loadingMoreResults)
            return
        paginationPendingProviders = Math.max(0, paginationPendingProviders - 1)
        console.log("[AstroGIF] Pagination provider finished:", providerName,
                    "remaining:", paginationPendingProviders)
        if (paginationPendingProviders === 0) {
            console.log("[AstroGIF] All provider pages merged:",
                        allResultsModel.count, "combined results")
            rankingAdditionalBatchActive = false
            finishAdditionalResultsPage()
        }
    }

    function maybeLoadMoreResults() {
        // Popular has its own independently ranked feed. Never let search
        // provider cursors append query-specific pages to the Popular model.
        if (showingPopular || showingRecent || loading || loadingMoreResults ||
                resultsModel.count === 0)
            return
        // Start pagination while several rows are still below the viewport.
        // This gives provider requests time to finish before the user reaches
        // the current end, avoiding a visible pause between result batches.
        var prefetchDistance = Math.max(gifGrid.cellHeight * 3,
                                        gifGrid.height * 0.5)
        if (gifGrid.contentY + gifGrid.height <
                gifGrid.contentHeight - prefetchDistance)
            return

        if (allResultsModel.count > resultsModel.count) {
            visibleResultLimit = Math.min(allResultsModel.count,
                                           visibleResultLimit + resultPageSize)
            rebuildVisibleResults()
            console.log("[AstroGIF] Revealed buffered results:",
                        resultsModel.count, "of", allResultsModel.count)
            return
        }

        var cursorKeys = []
        for (var cursorKey in fediverseNextCursors) {
            if (fediverseNextCursors[cursorKey])
                cursorKeys.push(cursorKey)
        }
        var loadOpenverse = openverseNextUrl !== ""
        var loadArchive = iaNextPage > 0
        var loadGifCities = gifCitiesNextOffset > 0
        var loadFediverse = cursorKeys.length > 0
        var providerCount = (loadOpenverse ? 1 : 0) +
                            (loadArchive ? 1 : 0) +
                            (loadGifCities ? 1 : 0) +
                            (loadFediverse ? 1 : 0)
        if (providerCount === 0)
            return

        loadingMoreResults = true
        rankingAdditionalBatchStart = allResultsModel.count
        rankingAdditionalBatchActive = true
        paginationPendingProviders = providerCount
        console.log("[AstroGIF] Loading next pages from", providerCount,
                    "providers in parallel")

        // Start all available providers without waiting for another scroll
        // event. Their normal result insertion path merges and re-ranks items.
        if (loadOpenverse)
            requestOpenverse(currentSearchQuery, requestSerial, openverseNextUrl)

        if (loadArchive) {
            iaPaginationActive = true
            requestInternetArchive(currentSearchQuery, requestSerial, iaNextPage)
        }

        if (loadGifCities) {
            gifCitiesPaginationActive = true
            requestGifCities(currentSearchQuery, requestSerial, gifCitiesNextOffset)
        }

        if (loadFediverse) {
            fediversePaginationActive = true
            fediversePendingRequests = cursorKeys.length
            fediverseTotalRequests = cursorKeys.length
            fediverseFailedRequests = 0
            for (var cursorIndex = 0; cursorIndex < cursorKeys.length; ++cursorIndex) {
                var cursorParts = cursorKeys[cursorIndex].split("|")
                if (cursorParts.length > 1 && cursorParts[1] === "threadiverse") {
                    requestThreadiverseInstance(currentSearchQuery, requestSerial,
                        cursorParts[0], Number(fediverseNextCursors[cursorKeys[cursorIndex]]))
                } else {
                    requestFediverseInstance(currentSearchQuery, requestSerial,
                        cursorParts[0], cursorParts[1], "",
                        fediverseNextCursors[cursorKeys[cursorIndex]])
                }
            }
        }
    }


    // Clear every cursor and counter owned by a keyword search before
    // entering the independent Popular feed. Otherwise scrolling Popular can
    // accidentally continue the previous query against its old provider pages.
    function resetSearchPaginationState() {
        currentSearchQuery = ""
        openverseNextUrl = ""
        fediverseNextCursors = ({})
        fediversePaginationActive = false
        fediversePendingRequests = 0
        fediverseTotalRequests = 0
        fediverseFailedRequests = 0
        iaNextPage = 0
        iaPaginationActive = false
        iaMetadataQueue = []
        iaMetadataInFlight = 0
        iaPendingMetadata = 0
        gifCitiesNextOffset = 0
        gifCitiesPaginationActive = false
        loadingMoreResults = false
        paginationPendingProviders = 0
        rankingAdditionalBatchActive = false
        rankingAdditionalBatchStart = 0
    }

    // Build the landing feed from public Mastodon-compatible timelines,
    // then rank GIF attachments by engagement where available.
    function loadPopularGifs(forceRefresh) {
        var now = Date.now()
        var refreshAgeMs = 5 * 60 * 1000
        if (popularLoading)
            return
        if (!forceRefresh && resultsModel.count > 0 &&
                now - lastPopularRefreshMs < refreshAgeMs)
            return
        // Popular is a live discovery feed, not a persistent top-20 cache.
        // Refresh it when reopened and periodically while visible.
        // Invalidate callbacks before aborting because Qt may deliver DONE
        // synchronously for an aborted request.
        var serial = ++requestSerial
        lastPopularRefreshMs = now
        resultsModel.clear()
        allResultsModel.clear()
        visibleResultLimit = resultPageSize
        for (var requestIndex = 0; requestIndex < activeXhrs.length; ++requestIndex) {
            try { activeXhrs[requestIndex].abort() } catch (abortError) {}
        }
        activeXhrs = []
        resetSearchPaginationState()
        popularLoading = true
        errorText = ""
        popularCandidates = []
        // Trending and general timelines often contain very few GIFs.
        // Add GIF-focused hashtag timelines so the landing grid has a larger
        // pool of actual media candidates before ranking and deduplication.
        var instances = mediaPreferences &&
                        mediaPreferences.gifFediverseEnabled === false
                        ? [] : picker.mastodonSearchInstances()
        var endpoints = [
            "trends/statuses?limit=40",
            "timelines/public?limit=40&local=true",
            "timelines/tag/gif?limit=40",
            "timelines/tag/reactiongif?limit=40",
            "timelines/tag/memes?limit=40",
            // Chronological discovery complements trending/hot feeds. The
            // ranking stage still requires meaningful engagement, so a new
            // post is never considered popular merely because it is recent.
            "timelines/public?limit=40&local=false"
        ]
        var communities = []
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseGifsEnabled !== false)
            communities.push("gifs")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseReactionGifsEnabled !== false)
            communities.push("reactiongifs")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseMemesEnabled !== false)
            communities.push("memes")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseMicroblogMemesEnabled !== false)
            communities.push("microblogmemes")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseFunnyEnabled !== false)
            communities.push("funny")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseProgrammerHumorEnabled !== false)
            communities.push("programmerhumor")
        if (!mediaPreferences ||
                mediaPreferences.gifFediversePeopleTwitterEnabled !== false)
            communities.push("peopletwitter")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverse196Enabled !== false)
            communities.push("196")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseMildlyInfuriatingEnabled !== false)
            communities.push("mildlyinfuriating")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseLinuxMemesEnabled !== false)
            communities.push("linuxmemes")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseTenforwardEnabled !== false)
            communities.push("tenforward")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseGreentextEnabled !== false)
            communities.push("greentext")
        var threadiverseInstances = mediaPreferences && mediaPreferences.gifFediverseEnabled === false
            ? [] : picker.allThreadiverseSearchInstances()
        // Fetch each instance's general feed, but distribute focused
        // community lookups across instances to keep request volume bounded.
        var threadiverseRequests = threadiverseInstances.length * 2 +
            (threadiverseInstances.length > 0 ? communities.length * 2 : 0)
        popularPendingRequests = instances.length * endpoints.length +
                                 threadiverseRequests
        for (var i = 0; i < instances.length; ++i) {
            for (var j = 0; j < endpoints.length; ++j)
                requestPopularInstance(instances[i], endpoints[j], serial)
        }
        for (var t = 0; t < threadiverseInstances.length; ++t) {
            var threadiverseHost = threadiverseInstances[t].host
            var threadiverseIsPieFed = threadiverseInstances[t].isPieFed
            requestPopularThreadiverse(threadiverseHost, "", serial,
                                       threadiverseIsPieFed, "Hot")
            requestPopularThreadiverse(threadiverseHost, "", serial,
                                       threadiverseIsPieFed, "New")
        }
        for (var communityIndex = 0;
             communityIndex < communities.length &&
             threadiverseInstances.length > 0; ++communityIndex) {
            var communityTarget = threadiverseInstances[
                communityIndex % threadiverseInstances.length]
            // PieFed uses the local community slug in community_name.
            requestPopularThreadiverse(communityTarget.host,
                                       communities[communityIndex], serial,
                                       communityTarget.isPieFed, "Hot")
            requestPopularThreadiverse(communityTarget.host,
                                       communities[communityIndex], serial,
                                       communityTarget.isPieFed, "New")
        }
    }

    // Apply one bounded timeout and one completion gate to each provider XHR.
    // Qt may emit DONE after timeout/error on some transports; the gate prevents
    // a provider counter being decremented twice and leaving the picker stuck.
    function watchGifRequest(xhr, serial, provider, callback) {
        var completed = false
        xhr.timeout = 20000
        function finish(reason) {
            if (completed)
                return
            completed = true
            if (serial !== picker.requestSerial)
                return
            if (reason !== "")
                console.warn("[AstroGIF] Provider request", reason + ":",
                             provider, "HTTP", xhr.status)
            callback()
        }
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE)
                finish("")
        }
        xhr.ontimeout = function() { finish("timed out") }
        xhr.onerror = function() { finish("network error") }
        xhr.onabort = function() { finish("aborted") }
    }

    function requestPopularThreadiverse(instance, communityName, serial, isPieFed, sort) {
        var xhr = new XMLHttpRequest()
        activeXhrs.push(xhr)
        isPieFed = isPieFed === true || picker.isPieFedThreadiverseInstance(instance)
        // Popular discovery must inspect the instance's hot/top feed, not
        // keyword-search for the word "gif". Most GIF posts do not mention
        // GIF in their title or body, so /search silently excludes them.
        // Filter the returned feed by the actual media URL below instead.
        var apiPath = isPieFed ? "/api/alpha/post/list" : "/api/v3/post/list"
        // Query both engagement-ranked and chronological feeds. The latter
        // finds emerging posts that have not yet entered a Hot feed.
        var url = "https://" + instance + apiPath +
                  "?type_=All&sort=" + encodeURIComponent(sort || "Hot") +
                  "&listing_type=All&limit=50&page=1"
        if (communityName !== "")
            url += "&community_name=" + encodeURIComponent(communityName)
        xhr.open("GET", url)
        xhr.setRequestHeader("Accept", "application/json")
        watchGifRequest(xhr, serial, (isPieFed ? "PieFed " : "Lemmy ") +
                        instance + " " + (sort || "Hot") + " " + communityName, function() {
            if (xhr.status >= 200 && xhr.status < 300) {
                try {
                    var payload = JSON.parse(xhr.responseText)
                    var entries = payload && payload.posts instanceof Array
                                  ? payload.posts : []
                    for (var i = 0; i < entries.length; ++i) {
                        var entry = entries[i]
                        if (!entry) continue
                        var post = entry.post || entry
                        var community = entry.community || {}
                        var creator = entry.creator || entry.person || {}
                        if (post.nsfw === true || community.nsfw === true) {
                            if (!mediaPreferences ||
                                    mediaPreferences.gifFediverseNsfwEnabled !== true)
                                continue
                        }
                        var embed = post.embed || post.embed_description || {}
                        var mediaUrl = normaliseMediaUrl(
                            post.url || embed.url || embed.video_url || "")
                        var mime = String(post.url_content_type ||
                                          post.content_type ||
                                          embed.content_type ||
                                          entry.url_content_type || "").toLowerCase()
                        if (mime.indexOf(";") >= 0)
                            mime = mime.split(";")[0].trim()
                        if (mediaUrl === "" ||
                                (!/\.gif(?:[?#].*)?$/i.test(mediaUrl) &&
                                 mime !== "image/gif"))
                            continue

                        // Lemmy/PieFed engagement lives in post_view.counts,
                        // not on the nested post object. Read both shapes so
                        // Threadiverse candidates compete fairly with Mastodon.
                        var counts = entry.counts || post.counts || {}
                        var upvotes = Number(counts.upvotes || post.upvotes || 0)
                        var comments = Number(counts.comments || post.comments ||
                                              post.comments_count || 0)
                        var engagement = Math.max(Number(counts.score || post.score || 0),
                                                   upvotes) + comments
                        // New-feed membership is not popularity. Require at
                        // least two engagement actions and give recency only
                        // a modest multiplier, never a replacement for reach.
                        if (engagement < 2)
                            continue
                        var published = Date.parse(post.published || post.updated || "")
                        var ageHours = isNaN(published) ? 24 :
                            Math.max(0, (Date.now() - published) / 3600000)
                        var score = engagement * (1 + 2 / (ageHours + 6))
                        var duplicate = false
                        for (var n = 0; n < popularCandidates.length; ++n) {
                            if (popularCandidates[n].url === mediaUrl) {
                                duplicate = true
                                if (score > popularCandidates[n].popularity) {
                                    popularCandidates[n].popularity = score
                                    popularCandidates[n].engagement = engagement
                                    popularCandidates[n].ageHours = ageHours
                                }
                                break
                            }
                        }
                        if (duplicate) continue
                        var communityLabel = String(community.name || "")
                        var author = String(creator.display_name ||
                                            creator.name || qsTranslate("GifSearchPicker", "Threadiverse user"))
                        var postId = String(post.id || "")
                        var pageUrl = postId !== ""
                            ? "https://" + instance + "/post/" + postId
                            : normaliseMediaUrl(post.ap_id || "")
                        var attribution = qsTranslate("GifSearchPicker", "Posted by %1").arg(author)
                        if (communityLabel !== "")
                            attribution += " " + qsTranslate("GifSearchPicker", "in !%1@%2").arg(communityLabel).arg(instance)
                        popularCandidates.push({
                            "url": mediaUrl,
                            "preview": normaliseMediaUrl(
                                post.thumbnail_url || post.thumbnail || ""),
                            "title": String(post.name || post.title ||
                                            "Popular GIF from " + (communityLabel || instance)),
                            "description": String(post.body || ""),
                            "tags": "gif " + communityLabel,
                            "attribution": attribution,
                            "license": "Licence not specified",
                            "licenseUrl": "",
                            "pageUrl": pageUrl,
                            "provider": picker.isPieFedThreadiverseInstance(instance)
                                        ? "PieFed" : "Lemmy",
                            "mediaKind": "gif",
                            "frameCount": 0,
                            "popularity": score,
                            "engagement": engagement,
                            "ageHours": ageHours
                        })
                    }
                } catch (e) {
                    console.warn("[AstroGIF] Popular Threadiverse response failed on",
                                 instance, communityName, String(e))
                }
            } else {
                console.warn("[AstroGIF] Popular Threadiverse request failed on",
                             instance, communityName, "HTTP", xhr.status)
            }
            popularPendingRequests--
            if (popularPendingRequests <= 0)
                finishPopularGifs()
        })
        xhr.send()
    }

    function requestPopularInstance(instance, endpoint, serial) {
        var xhr = new XMLHttpRequest()
        activeXhrs.push(xhr)
        var popularUrl = "https://" + instance + "/api/v1/" + endpoint
                xhr.open("GET", popularUrl)
        xhr.setRequestHeader("Accept", "application/json")
        watchGifRequest(xhr, serial, "Fediverse " + instance + " popular " + endpoint,
                        function() {
            if (xhr.status >= 200 && xhr.status < 300) {
                try {
                    var statuses = JSON.parse(xhr.responseText)
                    if (!(statuses instanceof Array))
                        statuses = []
                    for (var i = 0; i < statuses.length; ++i) {
                        var status = statuses[i]
                        if (!status)
                            continue
                        // Boosts wrap the original post; safety metadata and
                        // attachments belong to the embedded status.
                        var mediaStatus = status.reblog || status
                        if ((mediaStatus.visibility &&
                             mediaStatus.visibility !== "public") ||
                                (!nsfwResultsEnabled() &&
                                 fediverseStatusIsNsfw(mediaStatus)))
                            continue
                        var account = mediaStatus.account || {}
                        var handle = String(account.acct || account.username || "Fediverse user")
                        if (handle.indexOf("@") < 0)
                            handle += "@" + instance
                        var attachments = mediaStatus.media_attachments || []
                        for (var j = 0; j < attachments.length; ++j) {
                            var attachment = attachments[j]
                            if (!attachment)
                                continue
                            var candidates = [
                                normaliseMediaUrl(attachment.url || ""),
                                normaliseMediaUrl(attachment.remote_url || "")
                            ]
                            var mediaKind = "gif"
                            var mediaUrl = ""
                            var attachmentMime = String(attachment.mime_type || attachment.content_type ||
                                (attachment.meta && attachment.meta.original
                                 ? attachment.meta.original.mime : "") || "").toLowerCase()
                            for (var k = 0; k < candidates.length; ++k) {
                                if (/\.gif(?:[?#].*)?$/i.test(candidates[k]) ||
                                        attachmentMime.indexOf("image/gif") === 0) {
                                    mediaUrl = candidates[k]
                                    break
                                }
                                if (String(attachment.type || "").toLowerCase() === "gifv") {
                                    mediaUrl = candidates[k]
                                    mediaKind = "video"
                                    break
                                }
                            }
                            if (mediaUrl === "")
                                continue
                            var engagement = Number(mediaStatus.favourites_count || 0) +
                                             Number(mediaStatus.reblogs_count || 0) * 2
                            if (engagement < 2)
                                continue
                            var published = Date.parse(mediaStatus.created_at || "")
                            var ageHours = isNaN(published) ? 24 :
                                Math.max(0, (Date.now() - published) / 3600000)
                            // Recency helps surface rising posts, but a fresh
                            // item must still demonstrate real engagement.
                            var score = engagement * (1 + 2 / (ageHours + 6))
                            var exists = false
                            for (var n = 0; n < popularCandidates.length; ++n) {
                                if (popularCandidates[n].url === mediaUrl) {
                                    exists = true
                                    if (score > popularCandidates[n].popularity) {
                                        popularCandidates[n].popularity = score
                                        popularCandidates[n].engagement = engagement
                                        popularCandidates[n].ageHours = ageHours
                                    }
                                    break
                                }
                            }
                            if (!exists) {
                                var tags = []
                                var rawTags = mediaStatus.tags || []
                                for (var t = 0; t < rawTags.length; ++t)
                                    if (rawTags[t] && rawTags[t].name)
                                        tags.push(String(rawTags[t].name))
                                popularCandidates.push({
                                    "url": mediaUrl,
                                    "preview": normaliseMediaUrl(attachment.preview_url || ""),
                                    "title": qsTranslate("GifSearchPicker", "Popular GIF shared by @%1").arg(handle),
                                    "description": "",
                                    "tags": tags.join(" "),
                                    "attribution": qsTranslate("GifSearchPicker", "Posted by @%1").arg(handle),
                                    "license": "Licence not specified",
                                    "licenseUrl": "",
                                    "pageUrl": normaliseMediaUrl(mediaStatus.url || ""),
                                    "provider": "Fediverse",
                                    "mediaKind": mediaKind,
                                    "frameCount": 0,
                                    "popularity": score,
                                    "engagement": engagement,
                                    "ageHours": ageHours
                                })
                            }
                        }
                    }
                } catch (e) {
                    console.warn("[AstroGIF] Popular Fediverse response failed on",
                                 instance, String(e))
                }
            } else {
                console.warn("[AstroGIF] Popular Fediverse request failed on",
                             instance, "HTTP", xhr.status)
            }
            popularPendingRequests--
            if (popularPendingRequests <= 0)
                finishPopularGifs()
        })
        xhr.send()
    }

    function finishPopularGifs() {
        var ranked = popularCandidates.slice(0)
        ranked.sort(function(a, b) {
            return Number(b.popularity || 0) - Number(a.popularity || 0)
        })

        // Guarantee Threadiverse representation when usable Lemmy/PieFed
        // candidates exist. A Mastodon-heavy feed previously filled all ten
        // slots because Threadiverse scores were read from the wrong object.
        var selected = []
        var selectedUrls = ({})
        var preferredProviders = ["Lemmy", "PieFed"]
        for (var providerIndex = 0;
             providerIndex < preferredProviders.length; ++providerIndex) {
            var preferred = preferredProviders[providerIndex]
            for (var preferredIndex = 0;
                 preferredIndex < ranked.length; ++preferredIndex) {
                var preferredItem = ranked[preferredIndex]
                if (preferredItem.provider !== preferred ||
                        selectedUrls[preferredItem.url])
                    continue
                selected.push(preferredItem)
                selectedUrls[preferredItem.url] = true
                break
            }
        }
        for (var i = 0; i < ranked.length && selected.length < 20; ++i) {
            var candidate = ranked[i]
            if (selectedUrls[candidate.url])
                continue
            selected.push(candidate)
            selectedUrls[candidate.url] = true
        }

        resultsModel.clear()
        allResultsModel.clear()
        for (var j = 0; j < selected.length; ++j) {
            var item = selected[j]
            delete item.popularity
            delete item.engagement
            delete item.ageHours
            resultsModel.append(item)
            allResultsModel.append(item)
        }
        popularLoading = false
        loading = false
        if (ranked.length === 0)
            errorText = qsTranslate("GifSearchPicker", "No trending GIFs are available right now. Try searching instead.")
        console.log("[AstroGIF] Loaded", resultsModel.count,
                    "popular GIFs from", popularCandidates.length,
                    "unique candidates; Lemmy:",
                    preferredProviders.length > 0 &&
                    selected.some(function(entry) { return entry.provider === "Lemmy" }),
                    "PieFed:",
                    selected.some(function(entry) { return entry.provider === "PieFed" }))
    }

    function loadRecentGifs() {
        recentModel.clear()
        try {
            var saved = JSON.parse(gifHistorySettings.recentGifsJson || "[]")
            if (!saved || !saved.length)
                return
            for (var i = 0; i < Math.min(saved.length, 30); ++i)
                recentModel.append(saved[i])
        } catch (e) {
            console.warn("[AstroGIF] Could not read recent GIF history:", String(e))
            gifHistorySettings.recentGifsJson = "[]"
        }
    }

    function removeRecentGif(url) {
        var key = String(url || "")
        if (key === "")
            return

        var history = []
        for (var i = 0; i < recentModel.count; ++i) {
            var existing = recentModel.get(i)
            if (String(existing.url || "") === key)
                continue
            history.push({
                "url": existing.url,
                "preview": existing.preview,
                "title": existing.title,
                "attribution": existing.attribution,
                "license": existing.license,
                "licenseUrl": existing.licenseUrl,
                "pageUrl": existing.pageUrl,
                "provider": existing.provider,
                "mediaKind": existing.mediaKind || "gif",
                "frameCount": existing.frameCount
            })
        }

        recentModel.clear()
        for (var j = 0; j < history.length; ++j)
            recentModel.append(history[j])
        gifHistorySettings.recentGifsJson = JSON.stringify(history)
    }

    function saveRecentGif(item) {
        var entry = {
            "url": String(item.url || ""),
            "preview": String(item.preview || item.url || ""),
            "title": String(item.title || "Animated GIF"),
            "attribution": String(item.attribution || ""),
            "license": String(item.license || "Licence details"),
            "licenseUrl": String(item.licenseUrl || ""),
            "pageUrl": String(item.pageUrl || ""),
            "provider": String(item.provider || "GIF"),
            "mediaKind": String(item.mediaKind || "gif"),
            "frameCount": Number(item.frameCount || 0)
        }
        if (entry.url === "")
            return

        var history = [entry]
        for (var i = 0; i < recentModel.count; ++i) {
            var existing = recentModel.get(i)
            if (existing.url !== entry.url)
                history.push({
                    "url": existing.url,
                    "preview": existing.preview,
                    "title": existing.title,
                    "attribution": existing.attribution,
                    "license": existing.license,
                    "licenseUrl": existing.licenseUrl,
                    "pageUrl": existing.pageUrl,
                    "provider": existing.provider,
                    "mediaKind": existing.mediaKind || "gif",
                    "frameCount": existing.frameCount
                })
            if (history.length >= 30)
                break
        }

        recentModel.clear()
        for (var j = 0; j < history.length; ++j)
            recentModel.append(history[j])
        gifHistorySettings.recentGifsJson = JSON.stringify(history)
    }

    function loadFavouriteGifs() {
        favouriteModel.clear()
        try {
            var saved = JSON.parse(gifFavouriteSettings.favouriteGifsJson || "[]")
            if (!saved || !saved.length)
                return
            for (var i = 0; i < saved.length; ++i)
                favouriteModel.append(saved[i])
        } catch (e) {
            console.warn("[AstroGIF] Could not read favourite GIFs:", String(e))
            gifFavouriteSettings.favouriteGifsJson = "[]"
        }
    }

    function isFavouriteGif(url) {
        var key = String(url || "")
        if (key === "")
            return false
        for (var i = 0; i < favouriteModel.count; ++i) {
            if (String(favouriteModel.get(i).url || "") === key)
                return true
        }
        return false
    }

    function toggleFavouriteGif(item) {
        var entry = {
            "url": String(item.url || ""),
            "preview": String(item.preview || item.url || ""),
            "title": String(item.title || "Animated GIF"),
            "attribution": String(item.attribution || ""),
            "license": String(item.license || "Licence details"),
            "licenseUrl": String(item.licenseUrl || ""),
            "pageUrl": String(item.pageUrl || ""),
            "provider": String(item.provider || "GIF"),
            "mediaKind": String(item.mediaKind || "gif"),
            "frameCount": Number(item.frameCount || 0)
        }
        if (entry.url === "")
            return false

        var favourites = []
        var found = false
        for (var i = 0; i < favouriteModel.count; ++i) {
            var existing = favouriteModel.get(i)
            if (String(existing.url || "") === entry.url) {
                found = true
                continue
            }
            favourites.push({
                "url": existing.url,
                "preview": existing.preview,
                "title": existing.title,
                "attribution": existing.attribution,
                "license": existing.license,
                "licenseUrl": existing.licenseUrl,
                "pageUrl": existing.pageUrl,
                "provider": existing.provider,
                "mediaKind": existing.mediaKind || "gif",
                "frameCount": existing.frameCount
            })
        }
        if (!found)
            favourites.unshift(entry)

        favouriteModel.clear()
        for (var j = 0; j < favourites.length; ++j)
            favouriteModel.append(favourites[j])
        gifFavouriteSettings.favouriteGifsJson = JSON.stringify(favourites)
        return !found
    }

    function selectGif(item) {
        saveRecentGif(item)
        gifSelected(item.url, item.title, item.attribution, item.mediaKind || "gif",
                    nsfwResultsEnabled())
    }

    // The picker and its selected-media viewer should use most of the
    // available phone display instead of opening as a narrow, short panel.
    width: Math.min(units.gu(72), parent ? parent.width - units.gu(2) : units.gu(72))
    height: Math.min(units.gu(65), parent ? parent.height - units.gu(2) : units.gu(65))
    radius: units.gu(2)
    color: pickerColor("emoji.panel_background", "#1E303D")
    border.width: 1
    border.color: themeManager ? themeManager.values["emoji.panel_border"] : "#587184"
    clip: true

    // Theme files can omit optional picker colours. Always resolve a valid
    // fallback instead of assigning an undefined value to a QML QColor.
    function pickerColor(key, fallback) {
        var values = themeManager && themeManager.values
                     ? themeManager.values : null
        var value = values ? values[key] : undefined
        return value !== undefined && value !== null && String(value) !== ""
               ? value : fallback
    }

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

    // The MCP bridge may return a human-readable Markdown report inside
    // content[].text instead of structuredContent. Convert its numbered GIF
    // entries into the same result shape used by the other providers.
    function parseMcpTextResults(report) {
        var body = String(report || "").replace(/\r/g, "")
        var headings = []
        var headingPattern = /^\s*\d+\.\s+\*\*(.+?)\*\*\s*$/gm
        var match
        while ((match = headingPattern.exec(body)) !== null)
            headings.push({ "title": match[1].trim(), "start": match.index,
                            "end": headingPattern.lastIndex })

        var results = []
        for (var i = 0; i < headings.length; ++i) {
            var blockEnd = i + 1 < headings.length
                           ? headings[i + 1].start : body.length
            var block = body.substring(headings[i].end, blockEnd)
            function fieldValue(label) {
                var expression = new RegExp("^\\s*[-*]\\s*" + label +
                                             "\\s*:\\s*(.+?)\\s*$", "im")
                var found = expression.exec(block)
                return found && found[1] ? found[1].trim() : ""
            }

            var gifUrl = fieldValue("GIF")
            var previewUrl = fieldValue("Preview")
            var mediaMatch = /https?:\/\/[^\s)<>]+/i.exec(gifUrl)
            if (!mediaMatch)
                continue
            gifUrl = mediaMatch[0].replace(/[.,;]+$/, "")
            var previewMatch = /https?:\/\/[^\s)<>]+/i.exec(previewUrl)
            previewUrl = previewMatch ? previewMatch[0].replace(/[.,;]+$/, "") : ""

            var details = block.match(/^\s*[-*]\s*(\d+)\s*[×x]\s*(\d+).*?(\d+)\s*frames?/im)
            var licenseLine = fieldValue("License")
            var licenseUrlMatch = /\((https?:\/\/[^)]+)\)/i.exec(licenseLine)
            var licenseName = licenseLine.replace(/\s*\(https?:\/\/[^)]+\)/i, "")
                                         .replace(/\s*\([^)]*required[^)]*\)/i, "")
                                         .trim()
            var attribution = fieldValue("Attribution")
            var pageUrl = fieldValue("Page") || fieldValue("Source page") ||
                          fieldValue("Landing page")
            var sourceLine = fieldValue("Source")
            var sourceName = sourceLine || "GIF search"

            results.push({
                "url": gifUrl,
                "previewUrl": previewUrl,
                "title": headings[i].title || "Animated GIF",
                "description": "",
                "source": sourceName,
                "provider": sourceName,
                "license": licenseName || "Licence details",
                "licenseUrl": licenseUrlMatch ? licenseUrlMatch[1] : "",
                "attribution": attribution,
                "pageUrl": pageUrl,
                "frameCount": details ? Number(details[3]) : 0
            })
        }
        return results.length ? { "results": results } : null
    }

    function parseMcpPayload(payload) {
        if (!payload)
            throw new Error("Empty MCP response")
        if (payload.error) {
            var message = payload.error.message || "MCP request failed"
            throw new Error(String(message))
        }

        var result = payload.result || payload
        if (result.structuredContent && result.structuredContent.results)
            return result.structuredContent
        if (result.results)
            return result

        if (result.content) {
            for (var i = 0; i < result.content.length; ++i) {
                var part = result.content[i]
                if (part.type !== "text" || !part.text)
                    continue
                var text = String(part.text)
                var start = text.indexOf("{")
                var end = text.lastIndexOf("}")
                if (start >= 0 && end > start) {
                    try {
                        var parsed = JSON.parse(text.substring(start, end + 1))
                        if (parsed && parsed.results)
                            return parsed
                    } catch (jsonError) {
                        // This is often a Markdown report, not embedded JSON.
                    }
                }
                var textResults = parseMcpTextResults(text)
                if (textResults)
                    return textResults
            }
        }
        throw new Error("MCP response did not contain structured or readable GIF results")
    }

    // Streamable HTTP servers may answer with JSON or Server-Sent Events.
    // QML XMLHttpRequest exposes the full SSE body as text, so decode its
    // data records instead of passing the event framing to JSON.parse().
    function parseSearchResponse(raw) {
        var body = String(raw || "")
        try {
            return parseMcpPayload(JSON.parse(body))
        } catch (jsonError) {
            if (body.indexOf("data:") === -1)
                throw jsonError
        }

        var lines = body.split(/\r?\n/)
        var data = []
        for (var i = 0; i < lines.length; ++i) {
            var line = lines[i].trim()
            if (line.indexOf("data:") === 0) {
                var value = line.substring(5).trim()
                if (value !== "")
                    data.push(value)
            }
        }

        var lastError = null
        for (var j = 0; j < data.length; ++j) {
            try {
                return parseMcpPayload(JSON.parse(data[j]))
            } catch (e) {
                lastError = e
            }
        }
        throw lastError || new Error("Unrecognised MCP event-stream response")
    }

    // Normalise thumbnail values returned by the different MCP schemas.
    // Some providers return a URL string; others return an object containing
    // url/src/href. Only accept HTTP(S) URLs for image loading.
    function normaliseMediaUrl(value) {
        if (value && typeof value === "object")
            value = value.url || value.src || value.href || value.uri || ""
        var result = String(value || "").trim()
        if (result.indexOf("//") === 0)
            result = "https:" + result
        if (result.indexOf("http://") !== 0 &&
                result.indexOf("https://") !== 0)
            return ""
        return result
    }

    // Classify media before choosing a preview renderer. A number of GIF
    // search APIs return GIFV/MP4 or ordinary image assets alongside GIFs.
    // AnimatedImage only handles GIF reliably on the Ubuntu Touch Qt build.
    function detectMediaKind(url, item) {
        item = item || {}
        var mime = String(
            item.mime_type || item.mimeType || item.contentType ||
            item.content_type || item.mediaType || item.media_type || ""
        ).toLowerCase()
        if (mime.indexOf(";") >= 0)
            mime = mime.split(";")[0].trim()

        if (mime.indexOf("video/") === 0)
            return "video"
        if (mime.indexOf("image/gif") === 0)
            return "gif"
        if (mime.indexOf("image/") === 0)
            return "image"

        var cleanUrl = String(url || "").split("#")[0].split("?")[0].toLowerCase()
        if (/\.(mp4|m4v|webm|mov|mkv|avi|ogv)$/.test(cleanUrl))
            return "video"
        if (/\.(png|jpe?g|webp|avif|bmp|svg|tiff?)$/.test(cleanUrl))
            return "image"
        if (/\.gif$/.test(cleanUrl))
            return "gif"
        // GIF-focused provider endpoints sometimes omit extensions and MIME.
        return "gif"
    }

    function previewUrlFailed(url) {
        var key = String(url || "")
        return key !== "" && failedPreviewUrls[key] === true
    }

    // Keep Wikimedia's thumbnail host from receiving a burst of requests.
    // Allow up to four Wikimedia results in the active preview window; scrolling
    // naturally advances the window to later items.
    function wikimediaPreviewAllowed(index) {
        var model = showingFavourites ? favouriteModel
                   : (showingRecent ? recentModel : resultsModel)
        var start = previewWindowStart
        var preceding = 0
        for (var i = start; i < index && i < model.count; ++i) {
            if (String(model.get(i).provider || "") === "Wikimedia Commons")
                preceding++
        }
        return preceding < 4
    }

    function rememberFailedPreviewUrl(url, provider, reason) {
        var key = String(url || "")
        if (key === "" || failedPreviewUrls[key] === true)
            return
        var updated = {}
        var keys = Object.keys(failedPreviewUrls)
        var start = Math.max(0, keys.length - 199)
        for (var i = start; i < keys.length; ++i)
            updated[keys[i]] = true
        updated[key] = true
        failedPreviewUrls = updated
        console.warn("[AstroGIF] Suppressing failed preview URL:",
                     provider, reason, key)
    }

    function shouldTryOriginalPreview(provider) {
        // Wikimedia upload URLs are frequently rate-limited. Other sources
        // can use the original media as a static first-frame fallback.
        return provider !== "Wikimedia Commons"
    }

    // Openverse tags are objects ({name: ...}), not strings. Flatten them
    // before relevance scoring instead of accidentally using "[object Object]".
    function searchMetadataText(value) {
        if (value === null || value === undefined)
            return ""
        if (value instanceof Array) {
            var parts = []
            for (var i = 0; i < value.length; ++i) {
                var part = searchMetadataText(value[i])
                if (part !== "")
                    parts.push(part)
            }
            return parts.join(" ")
        }
        if (typeof value === "object") {
            if (value.name !== undefined) return searchMetadataText(value.name)
            if (value.title !== undefined) return searchMetadataText(value.title)
            if (value.label !== undefined) return searchMetadataText(value.label)
            return ""
        }
        return String(value)
    }

    function normaliseSearchText(value) {
        return String(value || "").toLowerCase()
                    .replace(/&/g, " and ")
                    .replace(/[^a-z0-9]+/g, " ")
                    .replace(/\s+/g, " ").trim()
    }

    function searchTerms(query) {
        var words = normaliseSearchText(query).split(" ")
        var terms = []
        // Ignore only grammatical filler. Words such as "animated",
        // "image", or "gif" can be intentional parts of a user's query.
        var ignored = ["a", "an", "the", "and", "or", "but", "for", "with",
                       "from", "that", "this", "are", "you", "in", "on",
                       "at", "of", "to", "by", "is", "it"]
        for (var i = 0; i < words.length; ++i) {
            var term = words[i]
            if ((term.length > 1 || /^[0-9]+$/.test(term)) &&
                    ignored.indexOf(term) < 0 && terms.indexOf(term) < 0)
                terms.push(term)
        }
        // Preserve a query made entirely from normally ignored words rather
        // than turning it into an empty search.
        if (terms.length === 0) {
            for (var j = 0; j < words.length; ++j) {
                if (words[j] !== "" && terms.indexOf(words[j]) < 0)
                    terms.push(words[j])
            }
        }
        return terms
    }

    // Keep exact phrase/title matches at the top, but allow useful partial
    // matches for longer searches. Lemmy/PieFed full-text search can be strict,
    // and GIF posts often have short titles with the relevant word only in the
    // body or community name.
    function relevanceScore(query, title, description, tags) {
        var phrase = normaliseSearchText(query)
        var titleText = normaliseSearchText(title)
        var metadataText = normaliseSearchText(
            String(description || "") + " " + String(tags || ""))
        var terms = searchTerms(query)
        var synonymMap = GifSearchSynonyms.synonyms || ({})
        if (phrase === "" || terms.length === 0)
            return 0

        var exactTitleHits = 0
        var exactMetadataHits = 0
        var synonymTitleHits = 0
        var synonymMetadataHits = 0
        for (var i = 0; i < terms.length; ++i) {
            var term = terms[i]
            var titleMatched = (" " + titleText + " ").indexOf(" " + term + " ") >= 0
            var metadataMatched = (" " + metadataText + " ").indexOf(" " + term + " ") >= 0
            var synonymTitleMatched = false
            var synonymMetadataMatched = false
            var alternatives = synonymMap[term] || []

            for (var synonymIndex = 0;
                 synonymIndex < alternatives.length &&
                 (!titleMatched || !metadataMatched);
                 ++synonymIndex) {
                var synonym = normaliseSearchText(alternatives[synonymIndex])
                if (synonym === "")
                    continue
                if (!titleMatched &&
                        (" " + titleText + " ").indexOf(" " + synonym + " ") >= 0)
                    synonymTitleMatched = true
                if (!metadataMatched &&
                        (" " + metadataText + " ").indexOf(" " + synonym + " ") >= 0)
                    synonymMetadataMatched = true
            }
            if (titleMatched)
                exactTitleHits++
            else if (synonymTitleMatched)
                synonymTitleHits++
            if (metadataMatched)
                exactMetadataHits++
            else if (synonymMetadataMatched)
                synonymMetadataHits++
        }

        if (titleText === phrase)
            return 12000
        if (titleText.indexOf(phrase) >= 0)
            return 11000
        if (exactTitleHits === terms.length)
            return 10000 + exactTitleHits * 100
        if (metadataText.indexOf(phrase) >= 0)
            return 9000
        if (exactMetadataHits === terms.length)
            return 8000 + exactMetadataHits * 100

        // Exact wording outranks synonym-only matches. Synonyms still help
        // discover differently captioned media without overwhelming precise hits.
        var requiredHits = Math.max(1, Math.ceil(terms.length * 0.5))
        if (exactTitleHits >= requiredHits)
            return 6000 + exactTitleHits * 200
        if (exactTitleHits + exactMetadataHits >= requiredHits)
            return 4000 + exactTitleHits * 200 + exactMetadataHits * 50

        var synonymTitleTotal = exactTitleHits + synonymTitleHits
        var synonymMetadataTotal = exactMetadataHits + synonymMetadataHits
        if (synonymTitleTotal >= requiredHits)
            return 3000 + exactTitleHits * 100 + synonymTitleHits * 60
        if (synonymTitleTotal + synonymMetadataTotal >= requiredHits)
            return 2000 + exactTitleHits * 100 + synonymTitleHits * 60 +
                   exactMetadataHits * 40 + synonymMetadataHits * 20
        return 0
    }

    // Search the original phrase first, then try a small number of
    // singular/plural alternatives. Change one word at a time so multi-word
    // searches stay precise and provider request counts remain bounded.
    function searchQueryVariants(query, maximum) {
        var original = String(query || "").trim()
        var words = original.split(/\s+/)
        var variants = [original]
        var limit = Math.max(1, Number(maximum || 3))
        var ignored = ["a", "an", "the", "and", "or", "but", "for",
                       "with", "from", "that", "this", "are", "you",
                       "in", "on", "at", "of", "to", "by", "is", "it"]
        for (var i = 0; i < words.length && variants.length < limit; ++i) {
            var word = normaliseSearchText(words[i])
            if (word.length < 3 || ignored.indexOf(word) >= 0 ||
                    !/^[a-z]+$/.test(word))
                continue
            var alternate = ""
            if (/ies$/.test(word) && word.length > 4)
                alternate = word.substring(0, word.length - 3) + "y"
            else if (/(ches|shes|xes|zes|sses)$/.test(word))
                alternate = word.substring(0, word.length - 2)
            else if (/[^aeiou]y$/.test(word))
                alternate = word.substring(0, word.length - 1) + "ies"
            else if (/[^s]s$/.test(word) && !/(us|is)$/.test(word))
                alternate = word.substring(0, word.length - 1)
            else if (!/(s|x|z|ch|sh)$/.test(word))
                alternate = word + "s"
            else
                alternate = word + "es"
            if (alternate === "" || alternate === word)
                continue
            var changed = words.slice(0)
            changed[i] = alternate
            var candidate = changed.join(" ")
            if (candidate !== original && variants.indexOf(candidate) < 0)
                variants.push(candidate)
        }
        return variants
    }

    // Lemmy and PieFed do not consistently stem words. Query a small set of
    // synonym and singular/plural alternatives independently while preserving
    // the original phrase first and keeping request fan-out tightly capped.
    function threadiverseQueryVariants(query) {
        var original = String(query || "").trim()
        var words = original.split(/\s+/)
        var terms = searchTerms(original)
        var variants = [original]
        var synonymMap = GifSearchSynonyms.synonyms || ({})
        for (var i = 0; i < words.length && variants.length < 4; ++i) {
            var word = normaliseSearchText(words[i])
            if (terms.indexOf(word) < 0 || word.length < 3)
                continue
            var alternatives = synonymMap[word] || []
            for (var j = 0; j < alternatives.length && variants.length < 4; ++j) {
                var synonym = String(alternatives[j] || "").trim()
                if (synonym === "" || synonym.length > 32 ||
                        synonym.split(/\s+/).length > 3)
                    continue
                var synonymWords = words.slice(0)
                synonymWords[i] = synonym
                var synonymQuery = synonymWords.join(" ")
                if (variants.indexOf(synonymQuery) < 0)
                    variants.push(synonymQuery)
            }
            if (variants.length >= 4)
                break
            var alternate = word
            if (/[^aeiou]y$/.test(word))
                alternate = word.substring(0, word.length - 1) + "ies"
            else if (/(x|ch|sh|ss)$/.test(word))
                alternate = word + "es"
            else if (/s$/.test(word) && !/ss$/.test(word))
                alternate = word.substring(0, word.length - 1)
            else
                alternate = word + "s"
            if (alternate !== word) {
                var changed = words.slice(0)
                changed[i] = alternate
                var candidate = changed.join(" ")
                if (variants.indexOf(candidate) < 0 && variants.length < 4)
                    variants.push(candidate)
            }
        }
        return variants
    }

    // Hybrid search ranking combines query match, engagement, source quality,
    // preview availability and recency after the relevance filter accepts a hit.
    // Convert provider engagement to a bounded logarithmic score. This keeps
    // large accounts and high-volume communities from overwhelming smaller
    // instances. Missing metrics receive a neutral value, not a penalty.
    function normalisedEngagement(item) {
        if (item.hasEngagement !== true)
            return 0.5
        var raw = Math.max(0, Math.min(10000, Number(item.engagementCount || 0)))
        return Math.log(1 + raw) / Math.log(10001)
    }

    function providerQuality(provider) {
        var name = String(provider || "")
        // Community posts tend to be more useful and context-rich for GIF
        // discovery than broad media indexes. Give Fediverse sources a clear
        // advantage, without bypassing the relevance filter or score.
        if (name === "Fediverse" || name === "Lemmy" || name === "PieFed")
            return 1.0
        if (name === "Openverse") return 0.72
        if (name === "Wikimedia Commons") return 0.72
        if (name === "GifCities") return 0.60
        return 0.65
    }

    function recencyQuality(publishedAt) {
        var timestamp = Date.parse(String(publishedAt || ""))
        if (!isFinite(timestamp) || timestamp <= 0)
            return 0.5
        var ageDays = Math.max(0, (Date.now() - timestamp) / 86400000)
        return Math.max(0, 1 - ageDays / 30)
    }

    function hybridSearchScore(item, relevance) {
        // Relevance remains the strongest signal; the other factors refine
        // ordering without allowing popularity to rescue an irrelevant result.
        var relevancePart = Math.max(0, Math.min(1, relevance / 12000))
        var engagementPart = normalisedEngagement(item)
        var providerPart = providerQuality(item.provider)
        var previewPart = String(item.preview || "") !== "" ? 1.0 : 0.35
        var recencyPart = recencyQuality(item.publishedAt)
        return relevancePart * 0.45 +
               engagementPart * 0.20 +
               providerPart * 0.20 +
               previewPart * 0.10 +
               recencyPart * 0.05
    }

    function addRankedResult(item) {
        // Enforce the same opt-in safety gate for every source and every page.
        // This catches Internet Archive metadata that lacks an NSFW flag.
        if (!nsfwResultsEnabled() && resultIsNsfw(item)) {
            console.log("[AstroGIF] Rejected likely NSFW result while opt-in is off:",
                        item.provider, item.title || item.rankTitle || "")
            return false
        }

        // ListModel roles must be defined consistently for every provider.
        item.rankTitle = String(item.rankTitle || item.title || "")
        var score = relevanceScore(currentSearchQuery,
                                   item.rankTitle || item.title,
                                   item.description || "", item.tags || "")
        // Keep synonym/inflection matches, but below original-query matches.
        if (score <= 0 && item.expandedSearch === true)
            score = 3000
        if (score <= 0) {
            console.log("[AstroGIF] Rejected weak search match:",
                        item.provider, item.title || "")
            return false
        }

        var hybridScore = hybridSearchScore(item, score)
        item.relevanceScore = score
        item.hybridRankScore = hybridScore
        console.log("[AstroGIF] Accepted search match:",
                    item.provider, item.title || "",
                    "relevance:", score,
                    "engagement:", normalisedEngagement(item),
                    "hybrid:", hybridScore)
        var batchStart = rankingAdditionalBatchActive
                        ? rankingAdditionalBatchStart : 0
        var position = allResultsModel.count
        // Keep earlier visible batches stable while ranking each new batch.
        for (var i = batchStart; i < allResultsModel.count; ++i) {
            var existing = allResultsModel.get(i)
            if (hybridScore > Number(existing.hybridRankScore || 0)) {
                position = i
                break
            }
        }
        allResultsModel.insert(position, item)
        if (position < visibleResultLimit)
            rebuildVisibleResults()
        return true
    }

    function resolveWikimediaFilePage(item, sourceName, pageUrl) {
        if (!item || !pageUrl || wikimediaResolvingUrls[pageUrl])
            return

        // The search provider can return a Commons description-page URL in
        // its generic "url" field. That page is HTML, not media bytes. Resolve
        // it through Commons imageinfo before previewing or downloading.
        var marker = "/wiki/"
        var markerIndex = pageUrl.indexOf(marker)
        if (markerIndex < 0)
            return
        var fileTitle = pageUrl.substring(markerIndex + marker.length)
        fileTitle = fileTitle.split("#")[0].split("?")[0]
        try {
            fileTitle = decodeURIComponent(fileTitle).replace(/_/g, " ")
        } catch (e) {
            fileTitle = fileTitle.replace(/_/g, " ")
        }
        if (fileTitle.indexOf("File:") !== 0 &&
                fileTitle.indexOf("Image:") !== 0)
            return

        var pending = {}
        for (var key in wikimediaResolvingUrls)
            pending[key] = wikimediaResolvingUrls[key]
        pending[pageUrl] = true
        wikimediaResolvingUrls = pending

        var xhr = new XMLHttpRequest()
        activeXhrs.push(xhr)
        var apiUrl = "https://commons.wikimedia.org/w/api.php?action=query" +
                     "&format=json&formatversion=2&prop=imageinfo" +
                     "&iiprop=url|mime|size&iiurlwidth=480&titles=" +
                     encodeURIComponent(fileTitle) + "&origin=*";
        xhr.open("GET", apiUrl)
        xhr.setRequestHeader("Accept", "application/json")
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return

            var updated = {}
            for (var key in wikimediaResolvingUrls) {
                if (key !== pageUrl)
                    updated[key] = wikimediaResolvingUrls[key]
            }
            wikimediaResolvingUrls = updated

            if (xhr.status < 200 || xhr.status >= 300) {
                console.warn("[AstroGIF] Wikimedia file metadata failed:",
                             xhr.status, pageUrl)
                return
            }

            try {
                var payload = JSON.parse(xhr.responseText)
                var pages = payload && payload.query ? payload.query.pages : []
                var info = null
                if (pages instanceof Array && pages.length > 0 &&
                        pages[0].imageinfo && pages[0].imageinfo.length > 0)
                    info = pages[0].imageinfo[0]
                if (!info || !info.url ||
                        String(info.mime || "").toLowerCase() !== "image/gif") {
                    console.warn("[AstroGIF] Wikimedia result is not a direct GIF:",
                                 pageUrl, info ? info.mime : "missing imageinfo")
                    return
                }

                var resolved = {}
                for (var field in item)
                    resolved[field] = item[field]
                resolved.url = info.url
                resolved.previewUrl = info.thumburl || ""
                resolved.pageUrl = pageUrl
                resolved.source = "Wikimedia Commons"
                console.log("[AstroGIF] Wikimedia preview metadata:",
                            "thumbnail", resolved.previewUrl !== "" ? "available" : "missing",
                            "mime", info.mime, "size", info.width, "x", info.height,
                            pageUrl)
                picker.appendResults({ "results": [resolved] }, sourceName)
                console.log("[AstroGIF] Resolved Wikimedia GIF:", pageUrl,
                            "->", info.url)
            } catch (e) {
                console.warn("[AstroGIF] Could not parse Wikimedia file metadata:",
                             pageUrl, String(e))
            }
        }
        xhr.send()
    }

    function appendResults(data, sourceName) {
        var items = data && data.results ? data.results : []
        for (var i = 0; i < items.length; ++i) {
            var item = items[i]
            if (!item)
                continue

            // The public MCP server's result schema uses url/previewUrl,
            // title/source and plain-string licence fields. Older responses
            // used Schema.org contentUrl/thumbnailUrl and nested objects.
            // Accept both so a server-side schema update cannot silently
            // remove every result from the picker.
            var rawSource = item.source || item.provider || sourceName
            if (rawSource && typeof rawSource === "object")
                rawSource = rawSource.name || sourceName
            var sourceKey = String(rawSource || sourceName).toLowerCase()
            var isWikimedia = sourceKey.indexOf("wikimedia") >= 0 ||
                             sourceKey.indexOf("commons") >= 0 ||
                             sourceName === "Wikimedia Commons"
            var candidateUrl = item.contentUrl || item.content_url ||
                               item.originalUrl || item.original_url || item.url
            var candidatePageUrl = item.pageUrl || item.acquireLicensePage ||
                                   (isWikimedia ? item.url : "")
            if (isWikimedia && candidateUrl &&
                    /commons\.wikimedia\.org\/wiki\/(File|Image):/i.test(candidateUrl)) {
                resolveWikimediaFilePage(item, sourceName, candidateUrl)
                continue
            }
            var gifUrl = normaliseMediaUrl(candidateUrl)
            // Prefer a real provider thumbnail. Do not substitute the original
            // GIF here: the AnimatedImage below handles animation separately.
            var previewUrl = normaliseMediaUrl(
                item.previewUrl || item.preview_url || item.preview ||
                item.thumbnailUrl || item.thumbnail_url ||
                item.thumbnail || item.smallThumbnail ||
                item.thumb || item.image)
            if (isWikimedia) {
                console.log("[AstroGIF] Wikimedia search result:",
                            "thumbnail", previewUrl !== "" ? "available" : "missing",
                            "media", gifUrl)
            }
            // Never synthesize an Openverse /thumb/ URL. Use the thumbnail
            // URL returned by the API; Wikimedia can use a bounded original-file
            // fallback only after its animated preview fails.
            if (gifUrl === "")
                continue
            // A direct media URL is a valid static first-frame fallback.
            // Keep it when the provider has no separate thumbnail.

            var provider = sourceKey.indexOf("openverse") >= 0
                           ? "Openverse"
                           : (isWikimedia ? "Wikimedia Commons" : sourceName)

            var rawLicense = item.license
            var licenseName = rawLicense && typeof rawLicense === "object"
                              ? String(rawLicense.name || "Licence details")
                              : String(rawLicense || "Licence details")
            var licenseUrl = rawLicense && typeof rawLicense === "object"
                             ? String(rawLicense.url || "")
                             : String(item.licenseUrl || "")
            var pageUrl = String(candidatePageUrl || item.pageUrl ||
                                 item.acquireLicensePage || item.url ||
                                 item.contentUrl || "")
            var attribution = String(item.attribution || "")
            if (attribution === "")
                attribution = buildAttribution(item)
            var title = String(item.title || item.name || "Animated GIF")
            var description = String(item.description || item.caption || "")
            var tags = searchMetadataText(item.tags || item.subject ||
                                          item.keywords || "")

            var exists = false
            for (var j = 0; j < allResultsModel.count; ++j) {
                if (allResultsModel.get(j).url === gifUrl) {
                    exists = true
                    break
                }
            }
            if (exists)
                continue

            addRankedResult({
                "url": gifUrl,
                "preview": previewUrl,
                "title": title,
                "description": description,
                "tags": archiveFieldText(tags),
                "nsfw": item.nsfw,
                "sensitive": item.sensitive,
                "is_sensitive": item.is_sensitive,
                "adult": item.adult,
                "explicit": item.explicit,
                "mature": item.mature,
                "content_warning": item.content_warning || item.spoiler_text ||
                                  item.contentWarning || item.warning || "",
                "nsfwMetadata": [
                    item.nsfwMetadata, item.safety, item.collection,
                    item.category, item.identifier, item.subject, item.keywords,
                    item.creator, item.source, item.mediatype
                ],
                "attribution": attribution,
                "license": licenseName,
                "licenseUrl": licenseUrl,
                "pageUrl": pageUrl,
                "provider": provider,
                "mediaKind": detectMediaKind(gifUrl, item),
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

            // GifCities returns a Wayback capture path. Request the raw
            // archived response (id_) rather than the replay page, otherwise
            // the archive can return its HTML toolbar instead of GIF bytes.
            var archivedPath = String(item.gif).trim()
            var gifUrl = archivedPath
            if (gifUrl.indexOf("https://") !== 0 && gifUrl.indexOf("http://") !== 0)
                gifUrl = "https://web.archive.org/web/" + gifUrl

            // Insert id_ after the capture timestamp for both absolute and
            // relative Wayback URLs. Preserve an existing replay modifier.
            var captureMarker = gifUrl.indexOf("/web/")
            if (captureMarker >= 0) {
                var timestampStart = captureMarker + 5
                var timestampEnd = timestampStart
                while (timestampEnd < gifUrl.length &&
                       gifUrl.charAt(timestampEnd) >= "0" &&
                       gifUrl.charAt(timestampEnd) <= "9" &&
                       timestampEnd - timestampStart < 14)
                    timestampEnd++
                var modifier = gifUrl.substring(timestampEnd, timestampEnd + 3)
                if (timestampEnd > timestampStart &&
                    modifier !== "id_" && modifier !== "im_" && modifier !== "if_" &&
                    gifUrl.charAt(timestampEnd) === "/") {
                    gifUrl = gifUrl.substring(0, timestampEnd) + "id_" +
                             gifUrl.substring(timestampEnd)
                }
            }

            var exists = false
            for (var j = 0; j < allResultsModel.count; ++j) {
                if (allResultsModel.get(j).url === gifUrl) {
                    exists = true
                    break
                }
            }
            if (exists)
                continue

            var sourcePage = String(item.page || "")
            addRankedResult({
                "url": gifUrl,
                "preview": "",
                "title": String(item.url_text || "GeoCities GIF"),
                "description": String(item.page || ""),
                "tags": "",
                "nsfwMetadata": [item.url_text, item.page, item.gif],
                "attribution": "GifCities / Internet Archive. Archived from GeoCities. Original page: " +
                               (sourcePage !== "" ? sourcePage : "not supplied") +
                               ". Copyright and reuse licence may vary.",
                "license": "Archived · licence varies",
                "licenseUrl": "",
                "pageUrl": sourcePage,
                "provider": "GifCities",
                "mediaKind": "gif",
                "frameCount": 0
            })
        }
    }

    // Internet Archive prototype: search item metadata, then inspect each
    // item's file list for actual GIF files. The Archive search index returns
    // items rather than individual files, so metadata requests are required.
    function finishInternetArchive(serial, failed, message) {
        if (serial !== requestSerial)
            return
        if (failed) {
            console.warn("[AstroGIF] Internet Archive search failed:", message)
            failedSources.push("Internet Archive")
        }
        if (iaPaginationActive) {
            iaPaginationActive = false
            finishPaginationProvider("Internet Archive")
            return
        }
        pendingSourceRequests--
        if (pendingSourceRequests <= 0) {
            loading = false
            if (allResultsModel.count === 0) {
                errorText = failedSources.length === requestedSourceCount
                        ? "All enabled GIF sources are unavailable right now. Please try again."
                        : "No GIFs found. Try different keywords."
            } else if (failedSources.length > 0) {
                errorText = qsTranslate("GifSearchPicker", "Some results could not be loaded; showing the available GIFs.")
            }
        }
    }

    function archiveFieldText(value) {
        return searchMetadataText(value)
    }

    // One opt-in safety gate for every provider, not just Fediverse posts.
    // Internet Archive often has no explicit NSFW boolean, so inspect its
    // descriptive metadata as well as provider-supplied safety flags.
    function nsfwResultsEnabled() {
        return mediaPreferences &&
               mediaPreferences.gifFediverseNsfwEnabled === true
    }

    function hasNsfwFlag(value) {
        if (value === true || value === 1)
            return true
        var flag = String(value === undefined || value === null ? "" : value)
                    .toLowerCase().trim()
        return flag === "true" || flag === "yes" || flag === "1" ||
               flag === "nsfw" || flag === "adult" || flag === "adult content" ||
               flag === "sensitive" || flag === "mature content" ||
               flag === "pornographic" || flag === "explicit"
    }

    // Curated adult-content vocabulary. The upstream community list is a
    // useful source of candidates, but also contains profanity, slurs and
    // ambiguous words; those are intentionally excluded from this filter.
    // Match normalised whole words/phrases, never arbitrary substrings.


    function metadataContainsTerm(text, term) {
        var haystack = " " + normaliseSearchText(text) + " "
        var needle = " " + normaliseSearchText(term) + " "
        return needle !== "  " && haystack.indexOf(needle) >= 0
    }

    function containsAnyNsfwTerm(text, terms) {
        for (var i = 0; i < terms.length; ++i) {
            if (metadataContainsTerm(text, terms[i]))
                return true
        }
        return false
    }

    function countContextualNsfwTerms(text) {
        var matches = 0
        for (var i = 0; i < contextualNsfwTerms.length; ++i) {
            if (metadataContainsTerm(text, contextualNsfwTerms[i]))
                matches++
        }
        return matches
    }

    function containsNsfwMetadata(value) {
        var text = normaliseSearchText(searchMetadataText(value))
        if (text === "")
            return false
        if (containsAnyNsfwTerm(text, explicitNsfwTerms))
            return true

        // Single ambiguous words (e.g. "breast", "nude" or "lingerie")
        // are not enough. Require multiple independent adult-context terms.
        return countContextualNsfwTerms(text) >= 2
    }

    function resultIsNsfw(item) {
        if (!item)
            return false

        // Explicit provider classifications always take precedence.
        if (hasNsfwFlag(item.nsfw) || hasNsfwFlag(item.is_nsfw) ||
                hasNsfwFlag(item.sensitive) || hasNsfwFlag(item.is_sensitive) ||
                hasNsfwFlag(item.adult) || hasNsfwFlag(item.is_adult) ||
                hasNsfwFlag(item.explicit) || hasNsfwFlag(item.mature))
            return true

        // A content warning is not inherently adult. Inspect its wording
        // instead of rejecting every spoiler, violence or general warning.
        var warning = [item.content_warning, item.spoiler_text,
                       item.contentWarning, item.warning]
        if (containsNsfwMetadata(warning))
            return true

        var metadata = [
            item.title, item.rankTitle, item.description, item.caption,
            item.tags, item.subject, item.keywords, item.collection,
            item.category, item.identifier, item.nsfwMetadata,
            item.source, item.creator, item.pageUrl, item.url
        ]
        return containsNsfwMetadata(metadata)
    }

    // Mastodon-compatible statuses expose safety signals in several places.
    // Inspect the original status (including boosts), its text/tags/account,
    // and every attachment description instead of trusting only `sensitive`.
    // A non-empty CW is treated conservatively as sensitive; when the user has
    // not opted in, it must never enter the Popular feed or search results.
    function fediverseStatusIsNsfw(status) {
        if (!status)
            return false
        if (hasNsfwFlag(status.sensitive) ||
                hasNsfwFlag(status.nsfw) ||
                hasNsfwFlag(status.is_sensitive) ||
                hasNsfwFlag(status.is_nsfw) ||
                String(status.spoiler_text || status.content_warning || "").trim() !== "")
            return true

        var account = status.account || {}
        var attachments = status.media_attachments || []
        var attachmentMetadata = []
        for (var i = 0; i < attachments.length; ++i) {
            var attachment = attachments[i]
            if (!attachment)
                continue
            if (hasNsfwFlag(attachment.sensitive) ||
                    hasNsfwFlag(attachment.nsfw) ||
                    hasNsfwFlag(attachment.is_sensitive))
                return true
            attachmentMetadata.push(attachment.description || "",
                                    attachment.name || "",
                                    attachment.alt_text || "")
        }

        return resultIsNsfw({
            "title": status.title || "",
            "description": status.content || status.text || "",
            "tags": status.tags || [],
            "subject": status.subject || "",
            "url": status.url || "",
            "content_warning": status.spoiler_text || status.content_warning || "",
            "nsfwMetadata": [
                status.sensitive, status.nsfw, status.visibility,
                account.acct, account.username, account.display_name,
                account.note, attachmentMetadata
            ]
        })
    }

    function archiveIsTextItem(doc, itemMeta) {
        var mediaType = archiveFieldText(
                    doc.mediatype || itemMeta.mediatype).toLowerCase()
        return mediaType === "texts" || mediaType === "text" ||
               mediaType === "book" || mediaType === "books"
    }

    function archiveIsDocumentFile(fileName, format, mimeType) {
        var name = String(fileName || "").toLowerCase()
        var archiveFormat = String(format || "").toLowerCase()
        var mime = String(mimeType || "").toLowerCase().split(";")[0].trim()

        // Require a real .gif filename; a format label alone is not enough.
        if (!/\.gif$/i.test(name))
            return true

        if (/\.(pdf|epub|djvu|mobi|azw|azw3|cbz|cbr|doc|docx|odt|rtf|txt|html?|xml|zip|7z|rar)$/i.test(name))
            return true

        // If Archive supplies MIME metadata, it must identify an actual GIF.
        if (mime !== "" && mime !== "image/gif")
            return true

        // Records without MIME metadata are allowed only with a .gif name;
        // explicit document format labels still take precedence.
        if (archiveFormat !== "" &&
                /(^|[^a-z])(pdf|epub|djvu|mobi|ebook|text|plain text|html|xml|zip|document)([^a-z]|$)/i.test(archiveFormat))
            return true

        return false
    }

    // Archive's full-text index is broad. Rank its metadata using the same
    // phrase-aware scorer as the other providers, with title matches dominant.
    function archiveItemRelevance(query, doc, itemMeta) {
        var title = archiveFieldText(doc.title || itemMeta.title)
        var description = archiveFieldText(doc.description || itemMeta.description)
        var subjects = archiveFieldText(doc.subject) + " " +
                       archiveFieldText(itemMeta.subject)
        return relevanceScore(query, title, description, subjects)
    }

    function archiveResponseContentType(xhr) {
        try {
            return String(xhr.getResponseHeader("Content-Type") || "").toLowerCase()
        } catch (e) {
            return ""
        }
    }

    function archiveResponseLooksHtml(xhr) {
        var contentType = archiveResponseContentType(xhr)
        var bodyStart = String(xhr.responseText || "").replace(/^\s+/, "").slice(0, 120).toLowerCase()
        return contentType.indexOf("text/html") >= 0 ||
               bodyStart.indexOf("<!doctype html") === 0 ||
               bodyStart.indexOf("<html") === 0
    }

    function completeInternetArchiveMetadata(serial) {
        if (serial !== requestSerial)
            return
        iaPendingMetadata = Math.max(0, iaPendingMetadata - 1)
        pumpInternetArchiveMetadata(serial)
        if (iaPendingMetadata <= 0 && iaMetadataInFlight <= 0 &&
                iaMetadataQueue.length === 0)
            finishInternetArchive(serial, false, "")
    }

    function finishInternetArchiveMetadata(serial, doc, xhr) {
        if (serial !== requestSerial)
            return
        iaMetadataInFlight = Math.max(0, iaMetadataInFlight - 1)
        try {
            var contentType = archiveResponseContentType(xhr)
            if (xhr.status < 200 || xhr.status >= 300)
                throw new Error("HTTP " + xhr.status +
                                " (Content-Type " + (contentType || "unknown") +
                                ", response bytes " + String(xhr.responseText || "").length + ")")
            if (archiveResponseLooksHtml(xhr))
                throw new Error("Expected JSON but received HTML (Content-Type " +
                                (contentType || "unknown") + ")")
            var metadata = JSON.parse(xhr.responseText)
            var files = metadata && metadata.files ? metadata.files : []
            var itemMeta = metadata && metadata.metadata ? metadata.metadata : {}
            if (archiveIsTextItem(doc, itemMeta)) {
                console.log("[AstroGIF] Internet Archive skipped text/book item:",
                            doc.identifier, doc.mediatype || itemMeta.mediatype || "")
                completeInternetArchiveMetadata(serial)
                return
            }
            var itemTitle = String(doc.title || itemMeta.title || "Internet Archive GIF")
            var itemDescription = archiveFieldText(doc.description || itemMeta.description)
            var itemSubjects = archiveFieldText(doc.subject) + " " +
                               archiveFieldText(itemMeta.subject)
            var itemRelevance = archiveItemRelevance(currentSearchQuery, doc, itemMeta)
            if (itemRelevance <= 0) {
                console.log("[AstroGIF] Internet Archive skipped weak match:",
                            doc.identifier, itemTitle, "score", itemRelevance)
                completeInternetArchiveMetadata(serial)
                return
            }
            var creator = String(doc.creator || itemMeta.creator || "")
            var rights = String(doc.rights || itemMeta.rights || "")
            var licenseUrl = String(doc.licenseurl || itemMeta.licenseurl || "")
            var itemPage = "https://archive.org/details/" + encodeURIComponent(doc.identifier)
            var added = 0

            for (var i = 0; i < files.length; ++i) {
                var file = files[i]
                if (!file || !file.name)
                    continue
                var fileName = String(file.name)
                var format = String(file.format || "")
                var mimeType = String(file.mimetype || file.mime_type ||
                                      file.mimeType || "")
                if (archiveIsDocumentFile(fileName, format, mimeType)) {
                    console.log("[AstroGIF] Internet Archive rejected non-GIF file:",
                                doc.identifier, fileName, "format", format,
                                "MIME", mimeType)
                    continue
                }
                if (fileName.indexOf("__") === 0)
                    continue
                var size = Number(file.size || 0)
                if (size > 10 * 1024 * 1024)
                    continue

                var encodedName = encodeURIComponent(fileName)
                var gifUrl = "https://archive.org/download/" +
                             encodeURIComponent(doc.identifier) + "/" + encodedName
                var exists = false
                for (var j = 0; j < allResultsModel.count; ++j) {
                    if (allResultsModel.get(j).url === gifUrl) {
                        exists = true
                        break
                    }
                }
                if (exists)
                    continue

                var attribution = itemTitle
                if (creator !== "")
                    attribution += " by " + creator
                attribution += ". Internet Archive item: " + itemPage
                if (rights !== "")
                    attribution += ". Rights statement: " + rights
                else if (licenseUrl !== "")
                    attribution += ". Licence information: " + licenseUrl
                else
                    attribution += ". Rights/licence not specified in item metadata."

                addRankedResult({
                    "url": gifUrl,
                    // Archive's item thumbnail service provides a lightweight
                    // poster without downloading the full GIF file. It is
                    // item-level (not file-level), but is preferable to
                    // fetching each original archive download just to paint
                    // the result grid.
                    "preview": "https://archive.org/services/img/" +
                               encodeURIComponent(doc.identifier),
                    "title": itemTitle + (files.length > 1 ? " · " + fileName : ""),
                    "rankTitle": itemTitle,
                    "description": itemDescription,
                    "tags": itemSubjects,
                    // Archive records frequently omit a dedicated NSFW flag.
                    // Include the full item-level taxonomy and file name so
                    // the central safety gate can identify adult collections.
                    "nsfwMetadata": [
                        doc.identifier, doc.title, doc.description, doc.subject,
                        doc.collection, doc.creator, doc.contributor, doc.mediatype,
                        doc.rights, itemMeta.identifier, itemMeta.title,
                        itemMeta.description, itemMeta.subject, itemMeta.collection,
                        itemMeta.keywords, itemMeta.category, itemMeta.creator,
                        itemMeta.contributor, itemMeta.mediatype, itemMeta.rights,
                        fileName, format, mimeType
                    ],
                    "nsfw": doc.nsfw || itemMeta.nsfw,
                    "is_nsfw": doc.is_nsfw || itemMeta.is_nsfw,
                    "sensitive": doc.sensitive || itemMeta.sensitive,
                    "is_sensitive": doc.is_sensitive || itemMeta.is_sensitive,
                    "adult": doc.adult || itemMeta.adult,
                    "is_adult": doc.is_adult || itemMeta.is_adult,
                    "explicit": doc.explicit || itemMeta.explicit,
                    "mature": doc.mature || itemMeta.mature,
                    "attribution": attribution,
                    "license": rights !== "" ? rights : "Rights unspecified",
                    "licenseUrl": licenseUrl,
                    "pageUrl": itemPage,
                    "provider": "Internet Archive",
                    "mediaKind": "gif",
                    "frameCount": 0
                })
                added++
            }
            if (added > 0)
                console.log("[AstroGIF] Internet Archive item", doc.identifier,
                            "added", added, "GIF file(s)")
        } catch (e) {
            console.warn("[AstroGIF] Internet Archive metadata skipped:",
                         doc.identifier, String(e))
        }

        completeInternetArchiveMetadata(serial)
    }

    function pumpInternetArchiveMetadata(serial) {
        if (serial !== requestSerial)
            return
        while (iaMetadataInFlight < iaMetadataMaxConcurrent &&
                iaMetadataQueue.length > 0) {
            var doc = iaMetadataQueue.shift()
            iaMetadataInFlight++
            requestInternetArchiveMetadata(doc, serial)
        }
    }

    function requestInternetArchiveMetadata(doc, serial) {
        var xhr = new XMLHttpRequest()
        activeXhrs.push(xhr)
        var completed = false
        function finishMetadata(reason) {
            if (completed)
                return
            completed = true
            if (reason !== "")
                console.warn("[AstroGIF] Internet Archive metadata",
                             reason + ":", doc.identifier)
            picker.finishInternetArchiveMetadata(serial, doc, xhr)
        }
        xhr.open("GET", "https://archive.org/metadata/" +
                       encodeURIComponent(doc.identifier))
        xhr.timeout = 15000
        xhr.setRequestHeader("Accept", "application/json")
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE)
                finishMetadata("")
        }
        xhr.ontimeout = function() { finishMetadata("timed out") }
        xhr.onerror = function() { finishMetadata("network error") }
        xhr.onabort = function() { finishMetadata("aborted") }
        xhr.send()
    }

    function requestInternetArchive(query, serial, page) {
        // Use fielded Lucene clauses instead of Archive's broad default
        // full-text search. Boost the exact title phrase, then require every
        // meaningful term in title, subject, or description. The same strict
        // scorer below validates the returned metadata before adding files.
        var phrase = normaliseSearchText(query)
        var terms = searchTerms(query)
        if (phrase === "" || terms.length === 0) {
            finishInternetArchive(serial, false, "")
            return
        }
        var allTerms = terms.join(" AND ")
        var searchQuery = '(title:"' + phrase + '"^8 OR ' +
                          'title:(' + allTerms + ')^4 OR ' +
                          'subject:(' + allTerms + ')^2 OR ' +
                          'description:(' + allTerms + ')) AND format:GIF'
        // Keep metadata fan-out small: Archive records can be large and their
        // JSON parsing happens on the UI thread in this Qt/QML client.
        var url = "https://archive.org/advancedsearch.php?q=" +
                  encodeURIComponent(searchQuery) +
                  "&fl[]=identifier&fl[]=title&fl[]=description&fl[]=subject" +
                  "&fl[]=creator&fl[]=rights&fl[]=licenseurl&fl[]=mediatype" +
                  "&rows=20&page=" + String(page || 1) + "&output=json"
        var xhr = new XMLHttpRequest()
        activeXhrs.push(xhr)
        xhr.open("GET", url)
        xhr.timeout = 20000
        xhr.setRequestHeader("Accept", "application/json")
        var requestFinished = false
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE || requestFinished)
                return
            requestFinished = true
            if (serial !== picker.requestSerial)
                return
            try {
                var contentType = picker.archiveResponseContentType(xhr)
                if (xhr.status < 200 || xhr.status >= 300)
                    throw new Error("HTTP " + xhr.status +
                                    " (Content-Type " + (contentType || "unknown") +
                                    ", response bytes " + String(xhr.responseText || "").length + ")")
                if (picker.archiveResponseLooksHtml(xhr))
                    throw new Error("Expected JSON but received HTML (Content-Type " +
                                    (contentType || "unknown") + ")")
                var payload = JSON.parse(xhr.responseText)
                var docs = payload && payload.response && payload.response.docs
                           ? payload.response.docs : []
                 var totalFound = Number(payload && payload.response ? payload.response.numFound : 0)
                 var currentPage = Number(page || 1)
                 iaNextPage = docs.length === 20 && currentPage * 20 < totalFound ? currentPage + 1 : 0
                console.log("[AstroGIF] Internet Archive found",
                            payload.response ? payload.response.numFound : 0,
                            "items; inspecting", docs.length)
                if (docs.length === 0) {
                    picker.finishInternetArchive(serial, false, "")
                    return
                }
                picker.iaPendingMetadata = docs.length
                picker.iaMetadataQueue = docs.slice(0)
                picker.iaMetadataInFlight = 0
                picker.pumpInternetArchiveMetadata(serial)
            } catch (e) {
                picker.finishInternetArchive(serial, true, String(e))
            }
        }
        xhr.ontimeout = function() {
            if (requestFinished || serial !== picker.requestSerial)
                return
            requestFinished = true
            picker.finishInternetArchive(serial, true, "request timed out after 20 seconds")
        }
        xhr.onerror = function() {
            if (serial === picker.requestSerial)
                console.warn("[AstroGIF] Internet Archive search network error; HTTP",
                             xhr.status, "response bytes",
                             String(xhr.responseText || "").length)
        }
        xhr.send()
    }

    // The current GifCities frontend uses a semantic HTML search endpoint.
    // Its result cards link to /detail/<checksum>, while the GIF bytes are
    // served from blob.gifcities.org. The legacy JSON endpoint is filename-
    // only and does not expose pagination.
    function appendGifCitiesSemanticResults(html) {
        var body = String(html || "")
        var checksumPattern = /href=["']\/detail\/([A-Fa-f0-9]{32})["']/g
        var match
        var seen = {}
        var checksums = []
        while ((match = checksumPattern.exec(body)) !== null) {
            var checksum = String(match[1]).toUpperCase()
            if (!seen[checksum]) {
                seen[checksum] = true
                checksums.push(checksum)
            }
        }

        for (var i = 0; i < checksums.length; ++i) {
            var checksum = checksums[i]
            var gifUrl = "https://blob.gifcities.org/gifcities/" + checksum
            var exists = false
            for (var j = 0; j < allResultsModel.count; ++j) {
                if (allResultsModel.get(j).url === gifUrl) {
                    exists = true
                    break
                }
            }
            if (exists)
                continue

            addRankedResult({
                "url": gifUrl,
                "preview": "",
                "title": "GifCities: " + currentSearchQuery,
                "rankTitle": currentSearchQuery,
                "description": "Semantic match from the Internet Archive's GeoCities GIF collection.",
                "tags": currentSearchQuery,
                "attribution": "GifCities / Internet Archive. Archived from GeoCities. Original creator and reuse licence may vary.",
                "license": "Archived · licence varies",
                "licenseUrl": "",
                "pageUrl": "https://gifcities.org/detail/" + checksum,
                "provider": "GifCities",
                "mediaKind": "gif",
                "frameCount": 0
            })
        }
        return checksums.length
    }

    function finishGifCitiesRequest(serial, xhr, offset) {
        if (serial !== requestSerial)
            return

        var isPagination = Number(offset || 0) > 0
        console.log("[AstroGIF] GifCities semantic HTTP", xhr.status,
                    "offset", offset, "response bytes",
                    String(xhr.responseText || "").length)
        if (xhr.status >= 200 && xhr.status < 300) {
            try {
                var html = String(xhr.responseText || "")
                var parsedCount = appendGifCitiesSemanticResults(html)
                var nextOffset = 0
                var nextPattern = /href=["']([^"']*offset=(\d+)[^"']*)["']/g
                var nextMatch
                while ((nextMatch = nextPattern.exec(html)) !== null) {
                    var candidateOffset = Number(nextMatch[2])
                    if (candidateOffset > Number(offset || 0) &&
                            (nextOffset === 0 || candidateOffset < nextOffset))
                        nextOffset = candidateOffset
                }
                gifCitiesNextOffset = nextOffset
                console.log("[AstroGIF] GifCities semantic results",
                            parsedCount, "checksums; next offset",
                            gifCitiesNextOffset)
            } catch (e) {
                console.error("[AstroGIF] GifCities HTML parsing failed:",
                              String(e), "body:",
                              String(xhr.responseText || "").slice(0, 400))
                if (!isPagination)
                    failedSources.push("GifCities")
                gifCitiesNextOffset = 0
            }
        } else {
            console.error("[AstroGIF] GifCities semantic request failed HTTP",
                          xhr.status, "body:",
                          String(xhr.responseText || "").slice(0, 400))
            gifCitiesNextOffset = 0
            if (!isPagination)
                failedSources.push("GifCities")
        }

        if (isPagination) {
            gifCitiesPaginationActive = false
            finishPaginationProvider("GifCities")
            return
        }

        pendingSourceRequests--
        if (pendingSourceRequests <= 0) {
            loading = false
            if (allResultsModel.count === 0) {
                errorText = failedSources.length === requestedSourceCount
                        ? "All enabled GIF sources are unavailable right now. Please try again."
                        : "No GIFs found. Try different keywords."
            } else if (failedSources.length > 0) {
                errorText = qsTranslate("GifSearchPicker", "Some results could not be loaded; showing the available GIFs.")
            }
        }
    }

    function requestGifCities(query, serial, offset) {
        var pageOffset = Number(offset || 0)
        var xhr = new XMLHttpRequest()
        activeXhrs.push(xhr)
        var url = "https://gifcities.org/search?q=" +
                  encodeURIComponent(query) +
                  "&offset=" + String(pageOffset) +
                  "&page_size=50&flavor=semantic&nsfw=moderate"
        xhr.open("GET", url)
        xhr.setRequestHeader("Accept", "text/html")
        watchGifRequest(xhr, serial, "GifCities search", function() {
            picker.finishGifCitiesRequest(serial, xhr, pageOffset)
        })
        xhr.send()
    }

    // Return built-in Mastodon servers plus user-added public
    // Mastodon-compatible instances.
    // User entries are domain names only.
    function mastodonSearchInstances() {
        var instances = ["mastodon.social", "mastodon.online", "fosstodon.org"]
        var configured = []
        try {
            configured = JSON.parse(
                mediaPreferences
                    ? String(mediaPreferences.gifFediverseCustomInstancesJson || "[]")
                    : "[]"
            )
        } catch (e) {
            console.warn("[AstroGIF] Ignoring invalid custom instance settings:",
                         String(e))
        }
        if (!(configured instanceof Array))
            configured = []
        for (var i = 0; i < configured.length && i < 8; ++i) {
            var host = String(configured[i] || "").trim().toLowerCase()
            if (!/^[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?$/.test(host) ||
                    host.indexOf(".") < 0 || host.indexOf("..") >= 0)
                continue
            if (instances.indexOf(host) < 0)
                instances.push(host)
        }
        return instances
    }

    // Built-in and user-configured Threadiverse instances. Keep the
    // platform type explicit: custom PieFed domains do not necessarily
    // contain "piefed" in their hostname.
    function threadiverseSearchInstances(isPieFed) {
        var instances = isPieFed
                ? ["piefed.social", "piefed.zip", "piefed.ca", "piefed.blahaj.zone", "piefed.world"]
                : ["lemmy.world", "sh.itjust.works", "programming.dev", "lemmy.zip", "feddit.org"]
        var settingKey = isPieFed
                ? "gifPieFedCustomInstancesJson"
                : "gifLemmyCustomInstancesJson"
        var configured = []
        try {
            configured = JSON.parse(mediaPreferences
                ? String(mediaPreferences[settingKey] || "[]") : "[]")
        } catch (e) {
            console.warn("[AstroGIF] Ignoring invalid Threadiverse instance settings:",
                         String(e))
        }
        if (!(configured instanceof Array))
            configured = []
        for (var i = 0; i < configured.length && i < 8; ++i) {
            var host = String(configured[i] || "").trim().toLowerCase()
            if (!/^[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?$/.test(host) ||
                    host.indexOf(".") < 0 || host.indexOf("..") >= 0)
                continue
            if (instances.indexOf(host) < 0)
                instances.push(host)
        }
        return instances
    }

    function isPieFedThreadiverseInstance(instance) {
        return threadiverseSearchInstances(true).indexOf(String(instance || "")) >= 0
    }

    function allThreadiverseSearchInstances() {
        var result = []
        var lemmy = threadiverseSearchInstances(false)
        var piefed = threadiverseSearchInstances(true)
        for (var i = 0; i < lemmy.length; ++i)
            result.push({ "host": lemmy[i], "isPieFed": false })
        for (var j = 0; j < piefed.length; ++j)
            result.push({ "host": piefed[j], "isPieFed": true })
        return result
    }

    // Search public hashtag feeds on a small set of Mastodon-compatible
    // servers. The first term is the primary hashtag; remaining terms are
    // supplied as required tags so multi-word searches stay reasonably precise.
    // Only direct .gif media URLs are offered: Mastodon's common GIFV format
    // is actually MP4 and cannot safely be sent through the image-only picker.
    function requestFediverse(query, serial) {
        var terms = searchTerms(query)
        if (terms.length === 0) {
            pendingSourceRequests--
            if (pendingSourceRequests <= 0)
                loading = false
            return
        }

        // Use several established public Mastodon servers instead of relying
        // on just the two largest defaults. Each server has its own hashtag
        // timeline, so this broadens the indexed/federated content we can see.
        // Keep the pool deliberately small to avoid flooding mobile networks.
        var instances = mediaPreferences &&
                        mediaPreferences.gifFediverseEnabled === false
                        ? [] : mastodonSearchInstances()
        // Anonymous status full-text search requires authentication on
        // Mastodon; public hashtag timelines are the supported no-login path.
        // Search original hashtags first, then singular/plural forms.
        // Keep the set small to avoid excessive requests to every instance.
        var tags = []
        var tagVariants = searchQueryVariants(query, 4)
        for (var tagVariantIndex = 0;
             tagVariantIndex < tagVariants.length; ++tagVariantIndex) {
            var variantTerms = searchTerms(tagVariants[tagVariantIndex])
            for (var variantTermIndex = 0;
                 variantTermIndex < variantTerms.length && tags.length < 4;
                 ++variantTermIndex) {
                if (tags.indexOf(variantTerms[variantTermIndex]) < 0)
                    tags.push(variantTerms[variantTermIndex])
            }
        }
        if (tags.length === 0)
            tags = terms.slice(0, 2)
        // Add focused searches for communities that regularly share memes,
        // reaction GIFs and short animated clips. PieFed can search federated
        // communities by their full name@instance address.
        var memeCommunities = []
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseReactionGifsEnabled !== false)
            memeCommunities.push("reactiongifs")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseGifsEnabled !== false)
            memeCommunities.push("gifs")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseMemesEnabled !== false)
            memeCommunities.push("memes")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseShitpostsEnabled !== false)
            memeCommunities.push("lemmyshitpost")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseMicroblogMemesEnabled !== false)
            memeCommunities.push("microblogmemes")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseFunnyEnabled !== false)
            memeCommunities.push("funny")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseProgrammerHumorEnabled !== false)
            memeCommunities.push("programmerhumor")
        if (!mediaPreferences ||
                mediaPreferences.gifFediversePeopleTwitterEnabled !== false)
            memeCommunities.push("peopletwitter")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverse196Enabled !== false)
            memeCommunities.push("196")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseMildlyInfuriatingEnabled !== false)
            memeCommunities.push("mildlyinfuriating")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseLinuxMemesEnabled !== false)
            memeCommunities.push("linuxmemes")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseTenforwardEnabled !== false)
            memeCommunities.push("tenforward")
        if (!mediaPreferences ||
                mediaPreferences.gifFediverseGreentextEnabled !== false)
            memeCommunities.push("greentext")
        var threadiverseInstances = mediaPreferences && mediaPreferences.gifFediverseEnabled === false
            ? [] : allThreadiverseSearchInstances()
        var threadiverseVariants = threadiverseQueryVariants(query)
        // Search every configured instance for the query and its variants,
        // then distribute community-focused lookups across those instances.
        // This keeps adding instances/communities from multiplying requests.
        fediversePendingRequests = instances.length * tags.length +
                                   threadiverseInstances.length * threadiverseVariants.length +
                                   memeCommunities.length
        fediverseTotalRequests = fediversePendingRequests
        fediverseFailedRequests = 0

        for (var i = 0; i < instances.length; ++i) {
            for (var j = 0; j < tags.length; ++j)
                requestFediverseInstance(query, serial, instances[i], tags[j], "")
        }
        for (var threadiverseIndex = 0;
             threadiverseIndex < threadiverseInstances.length; ++threadiverseIndex) {
            var target = threadiverseInstances[threadiverseIndex]
            requestThreadiverseInstance(query, serial, target.host, 1, "",
                                        true, target.isPieFed)
            for (var variantIndex = 1;
                 variantIndex < threadiverseVariants.length; ++variantIndex) {
                requestThreadiverseInstance(threadiverseVariants[variantIndex],
                                            serial, target.host, 1, "", false,
                                            target.isPieFed)
            }
        }
        for (var communityIndex = 0;
             communityIndex < memeCommunities.length &&
             threadiverseInstances.length > 0; ++communityIndex) {
            var communityTarget = threadiverseInstances[
                communityIndex % threadiverseInstances.length]
            var communityAddress = communityTarget.isPieFed
                ? memeCommunities[communityIndex] + "@lemmy.world"
                : memeCommunities[communityIndex]
            requestThreadiverseInstance(query, serial, communityTarget.host, 1,
                                        communityAddress, false,
                                        communityTarget.isPieFed)
        }
    }

    // Keep each request's instance and XHR in its own function scope; QML's
    // JavaScript engine otherwise shares loop variables between callbacks.
    function requestFediverseInstance(query, serial, instance, tag, extraTags, maxId) {
        var cooldownUntil = Number(fediverseCooldownUntil[instance] || 0)
        if (Date.now() < cooldownUntil) {
            console.log("[AstroGIF] Skipping Fediverse request to", instance,
                        "until rate-limit cooldown expires")
            fediverseFailedRequests++
            fediversePendingRequests--
            if (fediversePendingRequests <= 0)
                completeFediverseRequest()
            return
        }

        var xhr = new XMLHttpRequest()
        activeXhrs.push(xhr)
        var url = maxId && String(maxId).indexOf("https://" + instance + "/") === 0
                  ? String(maxId)
                  : "https://" + instance +
                    "/api/v1/timelines/tag/" + encodeURIComponent(tag) +
                    "?only_media=true&limit=40" +
                    extraTags +
                    (maxId ? "&max_id=" + encodeURIComponent(maxId) : "")
        console.log("[AstroGIF] Requesting Mastodon-compatible hashtag feed",
                    instance, tag, url)
        xhr.open("GET", url)
        xhr.setRequestHeader("Accept", "application/json")
        watchGifRequest(xhr, serial, "Fediverse " +
                        instance + " hashtag " + tag, function() {
            picker.finishFediverseRequest(serial, query, instance, tag, xhr)
        })
        xhr.send()
    }


    // Search public Lemmy/PieFed posts. Lemmy exposes /api/v3/search;
    // PieFed currently exposes its compatible search route under /api/alpha.
    // Only direct GIF media URLs (or URLs explicitly typed image/gif by the
    // instance) are accepted; ordinary linked articles and static images are
    // deliberately excluded.
    function requestThreadiverseInstance(query, serial, instance, page,
                                           communityName, trackPagination, isPieFedOverride) {
        communityName = String(communityName || "")
        trackPagination = trackPagination !== false
        var cooldownUntil = Number(fediverseCooldownUntil[instance] || 0)
        if (Date.now() < cooldownUntil) {
            console.log("[AstroGIF] Skipping Threadiverse request to", instance,
                        "until rate-limit cooldown expires")
            fediverseFailedRequests++
            fediversePendingRequests--
            if (fediversePendingRequests <= 0)
                completeFediverseRequest()
            return
        }

        var isPieFed = isPieFedOverride === true ||
                       (isPieFedOverride !== false &&
                        picker.isPieFedThreadiverseInstance(instance))
        var apiPath = isPieFed ? "/api/alpha/search" : "/api/v3/search"
        var sort = isPieFed ? "Relevance" : "TopAll"
        var url = "https://" + instance + apiPath +
                  "?q=" + encodeURIComponent(query) +
                  "&type_=Posts&sort=" + sort +
                  "&listing_type=All&limit=50&page=" + Math.max(1, page)
        if (communityName !== "")
            url += "&community_name=" + encodeURIComponent(communityName)
        var xhr = new XMLHttpRequest()
        activeXhrs.push(xhr)
        xhr.open("GET", url)
        xhr.setRequestHeader("Accept", "application/json")
        watchGifRequest(xhr, serial, (isPieFed ? "PieFed " : "Lemmy ") +
                        instance + " search", function() {
            picker.finishThreadiverseRequest(serial, query, instance, page,
                                                communityName, trackPagination, xhr)
        })
        xhr.send()
    }

    function finishThreadiverseRequest(serial, query, instance, page,
                                          communityName, trackPagination, xhr) {
        if (serial !== requestSerial)
            return

        updateFediverseRateLimit(instance, xhr)
        console.log("[AstroGIF] Threadiverse", instance, "page", page,
                    "HTTP", xhr.status,
                    "response bytes", String(xhr.responseText || "").length)

        if (xhr.status >= 200 && xhr.status < 300) {
            try {
                var payload = JSON.parse(xhr.responseText)
                var entries = payload && payload.posts instanceof Array
                              ? payload.posts : []
                var cursorMap = {}
                for (var oldKey in fediverseNextCursors)
                    cursorMap[oldKey] = fediverseNextCursors[oldKey]
                // Only the broad instance search is paginated. Focused
                // community requests are independent one-page discovery passes;
                // sharing one cursor between them would overwrite pagination.
                if (trackPagination) {
                    var cursorKey = instance + "|threadiverse"
                    if (entries.length >= 50)
                        cursorMap[cursorKey] = String(page + 1)
                    else
                        delete cursorMap[cursorKey]
                    fediverseNextCursors = cursorMap
                }

                var acceptedBefore = allResultsModel.count
                var skippedSensitive = 0
                var skippedNoGif = 0
                for (var i = 0; i < entries.length; ++i) {
                    var entry = entries[i]
                    if (!entry)
                        continue
                    var post = entry.post || entry
                    var community = entry.community || {}
                    var creator = entry.creator || entry.person || {}
                    if (post.nsfw === true || community.nsfw === true) {
                        if (!mediaPreferences ||
                                mediaPreferences.gifFediverseNsfwEnabled !== true) {
                            skippedSensitive++
                            continue
                        }
                    }

                    var mediaUrl = normaliseMediaUrl(post.url || "")
                    var mime = String(post.url_content_type ||
                                      post.content_type ||
                                      (post.embed && post.embed.content_type) ||
                                      (post.embed_description &&
                                       post.embed_description.content_type) || "").toLowerCase()
                    if (mediaUrl === "" ||
                            (!/\.gif(?:[?#].*)?$/i.test(mediaUrl) &&
                             mime.indexOf("image/gif") !== 0)) {
                        skippedNoGif++
                        continue
                    }

                    var postId = String(post.id || "")
                    var postPage = postId !== ""
                                   ? "https://" + instance + "/post/" + postId
                                   : normaliseMediaUrl(post.ap_id || "")
                    var author = String(creator.display_name ||
                                        creator.name || qsTranslate("GifSearchPicker", "Threadiverse user"))
                    var communityName = String(community.name || "")
                    var attribution = qsTranslate("GifSearchPicker", "Posted by %1").arg(author)
                    if (communityName !== "")
                        attribution += " " + qsTranslate("GifSearchPicker", "in !%1@%2").arg(communityName).arg(instance)
                    if (postPage !== "")
                        attribution += " · " + postPage

                    var duplicate = false
                    for (var j = 0; j < allResultsModel.count; ++j) {
                        if (allResultsModel.get(j).url === mediaUrl) {
                            duplicate = true
                            break
                        }
                    }
                    if (duplicate)
                        continue

                    var previewUrl = normaliseMediaUrl(
                        post.thumbnail_url || post.thumbnail || "")
                    var title = String(post.name || post.title || "GIF from " +
                                       (communityName !== "" ? "!" + communityName :
                                                                instance))
                    var description = String(post.body || "")
                    var tags = title + " " + description + " " + communityName
                    addRankedResult({
                        "url": mediaUrl,
                        "preview": previewUrl,
                        "title": title,
                        "description": description,
                        "tags": tags,
                        "expandedSearch": normaliseSearchText(query) !==
                                          normaliseSearchText(currentSearchQuery),
                        // Score against the actual post title and metadata.
                        // Using the variant query here makes synonym-discovered
                        // posts look like exact title matches and hides relevance.
                        "rankTitle": title,
                        "attribution": attribution,
                        "license": "Licence not specified",
                        "licenseUrl": "",
                        "pageUrl": postPage,
                        "provider": picker.isPieFedThreadiverseInstance(instance)
                                    ? "PieFed" : "Lemmy",
                        "mediaKind": "gif",
                        "frameCount": 0,
                        "engagementCount": Math.max(0, Number(
                            (entry.counts || post.counts || {}).score ||
                            (entry.counts || post.counts || {}).upvotes ||
                            post.score || post.upvotes || 0)) +
                            Number((entry.counts || post.counts || {}).comments ||
                                   post.comments || post.comments_count || 0) * 0.5,
                        "hasEngagement": true,
                        "publishedAt": post.published || post.published_at || ""
                    })
                }
                console.log("[AstroGIF] Threadiverse", instance,
                            communityName !== "" ? "community" : "instance",
                            communityName || "all communities",
                            "posts", entries.length,
                            "new GIFs", allResultsModel.count - acceptedBefore,
                            "skipped sensitive", skippedSensitive,
                            "without direct GIF media", skippedNoGif)
            } catch (e) {
                console.error("[AstroGIF] Threadiverse response failed for",
                              instance, String(e))
                fediverseFailedRequests++
            }
        } else {
            console.warn("[AstroGIF] Threadiverse request unavailable on",
                         instance, "HTTP", xhr.status)
            fediverseFailedRequests++
        }

        fediversePendingRequests--
        if (fediversePendingRequests <= 0)
            completeFediverseRequest()
    }

    function updateFediverseRateLimit(instance, xhr) {
        var now = Date.now()
        var cooldown = 0
        var retryAfter = ""
        var resetHeader = ""
        try {
            retryAfter = String(xhr.getResponseHeader("Retry-After") || "").trim()
            resetHeader = String(xhr.getResponseHeader("X-RateLimit-Reset") || "").trim()
        } catch (headerError) {}

        if (xhr.status === 429) {
            var retrySeconds = Number(retryAfter)
            if (retryAfter !== "" && isFinite(retrySeconds) && retrySeconds > 0) {
                cooldown = now + retrySeconds * 1000
            } else if (retryAfter !== "") {
                var retryDate = Date.parse(retryAfter)
                if (!isNaN(retryDate) && retryDate > now)
                    cooldown = retryDate
            }
            if (cooldown === 0 && resetHeader !== "") {
                var resetValue = Number(resetHeader)
                if (isFinite(resetValue) && resetValue > 0)
                    cooldown = resetValue > 100000000000 ? resetValue : resetValue * 1000
                else {
                    var resetDate = Date.parse(resetHeader)
                    if (!isNaN(resetDate))
                        cooldown = resetDate
                }
            }
            // If an instance omits reset information, back off for five minutes
            // rather than immediately repeating a request that it rejected.
            if (cooldown <= now)
                cooldown = now + 5 * 60 * 1000
        } else if (resetHeader !== "") {
            var remainingHeader = ""
            try { remainingHeader = String(xhr.getResponseHeader("X-RateLimit-Remaining") || "") }
            catch (remainingHeaderError) {}
            var remaining = Number(remainingHeader)
            if (remainingHeader !== "" && isFinite(remaining) && remaining <= 0) {
                var resetTimestamp = Number(resetHeader)
                if (isFinite(resetTimestamp) && resetTimestamp > 0)
                    cooldown = resetTimestamp > 100000000000
                               ? resetTimestamp : resetTimestamp * 1000
                else {
                    var parsedReset = Date.parse(resetHeader)
                    if (!isNaN(parsedReset))
                        cooldown = parsedReset
                }
            }
        }

        if (cooldown > now) {
            var updated = {}
            for (var key in fediverseCooldownUntil)
                updated[key] = fediverseCooldownUntil[key]
            updated[instance] = cooldown
            fediverseCooldownUntil = updated
            console.warn("[AstroGIF] Fediverse rate limit cooldown for",
                         instance, "until", new Date(cooldown).toISOString())
        }
    }

    function completeFediverseRequest() {
        if (fediversePendingRequests <= 0) {
            if (fediversePaginationActive) {
                fediversePaginationActive = false
                finishPaginationProvider("Fediverse")
                return
            }
            if (fediverseFailedRequests >= fediverseTotalRequests)
                failedSources.push("Fediverse")
            pendingSourceRequests--
            if (pendingSourceRequests <= 0) {
                loading = false
                if (allResultsModel.count === 0) {
                    errorText = failedSources.length === requestedSourceCount
                            ? "All enabled GIF sources are unavailable right now. Please try again."
                            : "No GIFs found. Try different keywords."
                } else if (failedSources.length > 0) {
                    errorText = qsTranslate("GifSearchPicker", "Some results could not be loaded; showing the available GIFs.")
                }
            }
        }
    }

    function finishFediverseRequest(serial, query, instance, tag, xhr) {
        if (serial !== requestSerial)
            return

        updateFediverseRateLimit(instance, xhr)
        console.log("[AstroGIF] Fediverse", instance, "tag", tag,
                    "HTTP", xhr.status,
                    "response bytes", String(xhr.responseText || "").length)

        if (xhr.status >= 200 && xhr.status < 300) {
            try {
                var payload = JSON.parse(xhr.responseText)
                var statuses = payload instanceof Array
                               ? payload : (payload && payload.statuses instanceof Array
                                            ? payload.statuses : [])
                var feedCursors = {}
                for (var oldCursorKey in fediverseNextCursors)
                    feedCursors[oldCursorKey] = fediverseNextCursors[oldCursorKey]
                var feedKey = instance + "|" + tag
                var nextPageUrl = ""
                try {
                    var linkHeader = String(xhr.getResponseHeader("Link") || "")
                    var nextLinkMatch = /<([^>]+)>;\s*rel="?next"?/i.exec(linkHeader)
                    if (nextLinkMatch &&
                            nextLinkMatch[1].indexOf("https://" + instance + "/") === 0)
                        nextPageUrl = nextLinkMatch[1]
                } catch (linkHeaderError) {}
                if (nextPageUrl !== "")
                    feedCursors[feedKey] = nextPageUrl
                else if (statuses.length >= 40 &&
                        statuses[statuses.length - 1] && statuses[statuses.length - 1].id)
                    feedCursors[feedKey] = String(statuses[statuses.length - 1].id)
                else
                    delete feedCursors[feedKey]
                fediverseNextCursors = feedCursors
                var acceptedBefore = allResultsModel.count
                var skippedPrivate = 0
                var skippedSensitive = 0
                var skippedNoMedia = 0

                for (var i = 0; i < statuses.length; ++i) {
                    var status = statuses[i]
                    if (!status)
                        continue
                    // Boosts wrap the original status; the media and author are
                    // on the embedded status rather than the wrapper.
                    var mediaStatus = status.reblog || status
                    if (mediaStatus.visibility && mediaStatus.visibility !== "public") {
                        skippedPrivate++
                        continue
                    }
                    var hasContentWarning = String(mediaStatus.spoiler_text || "").trim() !== ""
                    var isSensitive = fediverseStatusIsNsfw(mediaStatus)
                    if (isSensitive && !nsfwResultsEnabled()) {
                        skippedSensitive++
                        continue
                    }
                    var attachments = mediaStatus.media_attachments || []
                    var account = mediaStatus.account || {}
                    var handle = String(account.acct || account.username || "Fediverse user")
                    if (handle.indexOf("@") < 0)
                        handle += "@" + instance
                    var postUrl = normaliseMediaUrl(mediaStatus.url || "")
                    var postText = String(mediaStatus.content || "")
                                      .replace(/<[^>]*>/g, " ")
                                      .replace(/&amp;/g, "&")
                                      .replace(/&lt;/g, "<")
                                      .replace(/&gt;/g, ">")
                                      .replace(/&quot;/g, "\"")
                                      .replace(/&#39;/g, "'")
                                      .replace(/\s+/g, " ").trim()
                    var statusTags = []
                    var rawTags = mediaStatus.tags || []
                    for (var tagIndex = 0; tagIndex < rawTags.length; ++tagIndex) {
                        if (rawTags[tagIndex] && rawTags[tagIndex].name)
                            statusTags.push(String(rawTags[tagIndex].name))
                    }
                    var tagText = statusTags.join(" ")

                    for (var j = 0; j < attachments.length; ++j) {
                        var attachment = attachments[j]
                        if (!attachment)
                            continue
                        // Prefer the URL served by the instance being queried.
                        // remote_url can point at an origin host that serves a web
                        // page or blocks hotlinking; url is Mastodon's local media
                        // proxy and is normally the reliable downloadable asset.
                        var candidates = [
                            normaliseMediaUrl(attachment.url || ""),
                            normaliseMediaUrl(attachment.remote_url || "")
                        ]
                        var attachmentType = String(attachment.type || "").toLowerCase()
                        var attachmentMime = String(
                            attachment.mime_type || attachment.content_type ||
                            (attachment.meta && attachment.meta.original
                             ? (attachment.meta.original.mime ||
                                attachment.meta.original.content_type) : "") ||
                            (attachment.meta && attachment.meta.small
                             ? (attachment.meta.small.mime ||
                                attachment.meta.small.content_type) : "") || ""
                        ).toLowerCase()
                        if (attachmentMime.indexOf(";") >= 0)
                            attachmentMime = attachmentMime.split(";")[0].trim()
                        var gifUrl = ""
                        var mediaKind = "gif"
                        for (var k = 0; k < candidates.length; ++k) {
                            if (/\.gif(?:[?#].*)?$/i.test(candidates[k]) ||
                                    attachmentMime.indexOf("image/gif") === 0) {
                                gifUrl = candidates[k]
                                mediaKind = "gif"
                                break
                            }
                            // Mastodon represents many animated GIFs as MP4/GIFV.
                            // Require video attachment metadata plus MP4 evidence;
                            // ordinary video posts are not silently treated as GIFs.
                            if (attachmentType === "gifv") {
                                gifUrl = candidates[k]
                                mediaKind = "video"
                                break
                            }
                        }
                        if (gifUrl === "") {
                            skippedNoMedia++
                            continue
                        }

                        var previewUrl = normaliseMediaUrl(attachment.preview_url || "")
                        var title = mediaKind === "video"
                            ? qsTranslate("GifSearchPicker", "Animated GIF (MP4) shared by @%1").arg(handle)
                            : qsTranslate("GifSearchPicker", "GIF shared by @%1").arg(handle)
                        var description = postText
                        if (hasContentWarning)
                            description = qsTranslate("GifSearchPicker", "Content warning: %1").arg(String(mediaStatus.spoiler_text).trim()) +
                                          (description !== "" ? qsTranslate("GifSearchPicker", " — %1").arg(description) : "")
                        else if (isSensitive)
                            description = qsTranslate("GifSearchPicker", "Marked sensitive") +
                                          (description !== "" ? qsTranslate("GifSearchPicker", " — %1").arg(description) : "")
                        if (attachment.description)
                            description += " " + String(attachment.description)
                        var attribution = qsTranslate("GifSearchPicker", "Posted by @%1").arg(handle)
                        if (postUrl !== "")
                            attribution += " " + qsTranslate("GifSearchPicker", "on %1").arg(postUrl)

                        var exists = false
                        for (var n = 0; n < allResultsModel.count; ++n) {
                            if (resultsModel.get(n).url === gifUrl) {
                                exists = true
                                break
                            }
                        }
                        if (exists)
                            continue

                        addRankedResult({
                            "url": gifUrl,
                            "preview": previewUrl,
                            "title": title,
                            "description": description,
                            "tags": tagText,
                            // A status is returned because it matched this
                            // hashtag. Rank against the user's full query so
                            // multi-word searches don't discard valid hashtag hits.
                            "rankTitle": query,
                            "attribution": attribution,
                            "license": "Licence not specified",
                            "licenseUrl": "",
                            "pageUrl": postUrl,
                            "provider": "Fediverse",
                            "mediaKind": mediaKind,
                            "frameCount": 0,
                            "engagementCount":
                                Number(mediaStatus.favourites_count || 0) +
                                Number(mediaStatus.reblogs_count || 0) * 2 +
                                Number(mediaStatus.replies_count || 0) * 0.5,
                            "hasEngagement": true,
                            "publishedAt": mediaStatus.created_at || ""
                        })
                    }
                }
                console.log("[AstroGIF] Mastodon/Fediverse instance", instance,
                            "tag", tag,
                            "statuses", statuses.length,
                            "new media results", allResultsModel.count - acceptedBefore,
                            "skipped private", skippedPrivate,
                            "skipped sensitive", skippedSensitive,
                            "without GIF/GIFV media", skippedNoMedia,
                            "next page", fediverseNextCursors[feedKey]
                                ? "available" : "none")
            } catch (e) {
                console.error("[AstroGIF] Fediverse response failed for",
                              instance, String(e))
                fediverseFailedRequests++
            }
        } else {
            console.warn("[AstroGIF] Fediverse request unavailable on",
                         instance, "HTTP", xhr.status)
            fediverseFailedRequests++
        }

        fediversePendingRequests--
        if (fediversePendingRequests <= 0)
            completeFediverseRequest()
    }

    function finishSourceRequest(serial, sourceName, xhr) {
        if (serial !== requestSerial)
            return

        var contentType = ""
        try {
            contentType = xhr.getResponseHeader("Content-Type") || ""
        } catch (headerError) {}
        console.log("[AstroGIF]", sourceName, "HTTP", xhr.status,
                    "content type", contentType,
                    "response bytes", String(xhr.responseText || "").length)
        if (xhr.status >= 200 && xhr.status < 300) {
            try {
                var data = parseSearchResponse(xhr.responseText)
                appendResults(data, sourceName)
                console.log("[AstroGIF]", sourceName, "returned",
                            data.results ? data.results.length : 0,
                            "usable total", allResultsModel.count)
            } catch (e) {
                console.error("[AstroGIF]", sourceName,
                              "response parsing failed:", String(e),
                              "body:", String(xhr.responseText || "").slice(0, 600))
                failedSources.push(sourceName)
            }
        } else {
            console.error("[AstroGIF]", sourceName, "request failed HTTP",
                          xhr.status, "body:",
                          String(xhr.responseText || "").slice(0, 600))
            failedSources.push(sourceName)
        }

        pendingSourceRequests--
        if (pendingSourceRequests <= 0) {
            loading = false
            if (allResultsModel.count === 0) {
                errorText = failedSources.length === requestedSourceCount
                        ? "All enabled GIF sources are unavailable right now. Please try again."
                        : "No GIFs found. Try different keywords."
            } else if (failedSources.length > 0) {
                errorText = qsTranslate("GifSearchPicker", "Some results could not be loaded; showing the available GIFs.")
            }
        }
    }

    // Query Openverse directly rather than through the shared MCP bridge.
    // Its native API supplies separate direct-media and thumbnail URLs; the
    // bridge has occasionally mapped landing-page URLs into the media field.
    function finishOpenverseRequest(serial, xhr, isPagination) {
        if (serial !== requestSerial)
            return
        // Pagination completion is coordinated across every provider below.

        var contentType = ""
        try {
            contentType = xhr.getResponseHeader("Content-Type") || ""
        } catch (headerError) {}
        console.log("[AstroGIF] Openverse HTTP", xhr.status,
                    "content type", contentType,
                    "response bytes", String(xhr.responseText || "").length)

        if (xhr.status >= 200 && xhr.status < 300) {
            try {
                var payload = JSON.parse(xhr.responseText)
                var sourceItems = payload && payload.results ? payload.results : []
                openverseNextUrl = payload && payload.next ? String(payload.next) : ""
                var mappedItems = []
                for (var i = 0; i < sourceItems.length; ++i) {
                    var item = sourceItems[i]
                    if (!item)
                        continue

                    var mediaUrl = normaliseMediaUrl(item.url)
                    if (mediaUrl === "")
                        continue

                    // Openverse's search API returns the actual media URL in
                    // url, a static image URL in thumbnail, and the source
                    // page separately in foreign_landing_url.
                    var creator = String(item.creator || "")
                    mappedItems.push({
                        "id": item.id || "",
                        "url": mediaUrl,
                        // Use the API-provided thumbnail; never construct a
                        // /thumb/ URL or substitute the full-size GIF here.
                        "thumbnail": normaliseMediaUrl(item.thumbnail),
                        "title": item.title || "Animated GIF",
                        "name": item.title || "Animated GIF",
                        "description": item.description || "",
                        "tags": item.tags || [],
                        "nsfw": item.nsfw,
                        "sensitive": item.sensitive,
                        "is_sensitive": item.is_sensitive,
                        "adult": item.adult,
                        "explicit": item.explicit,
                        "mature": item.mature,
                        "content_warning": item.content_warning || item.spoiler_text || "",
                        "source": "Openverse",
                        "provider": "Openverse",
                        "creator": creator !== "" ? { "name": creator } : null,
                        "license": {
                            "name": item.license || "Licence details",
                            "url": item.license_url || ""
                        },
                        "licenseUrl": item.license_url || "",
                        "acquireLicensePage": item.foreign_landing_url || "",
                        "pageUrl": item.foreign_landing_url || "",
                        "attribution": item.attribution || ""
                    })
                }
                appendResults({ "results": mappedItems }, "Openverse")
                console.log("[AstroGIF] Openverse returned",
                            sourceItems.length, "API results;",
                            mappedItems.length, "usable media;",
                            allResultsModel.count, "combined results")
            } catch (e) {
                console.error("[AstroGIF] Openverse response parsing failed:",
                              String(e), "body:",
                              String(xhr.responseText || "").slice(0, 500))
                failedSources.push("Openverse")
            }
        } else if (xhr.status === 403) {
            openverseNextUrl = ""
            if (isPagination) {
                console.warn("[AstroGIF] Openverse pagination blocked (HTTP 403)")
            } else {
                // Openverse's API is behind Cloudflare on some networks. Try the
                // existing MCP provider as a fallback rather than treating the
                // challenge HTML as a JSON API response.
                console.warn("[AstroGIF] Openverse direct API blocked (HTTP 403); trying MCP fallback")
                requestSource(currentSearchQuery, "Openverse", serial)
                return
            }
        } else {
            openverseNextUrl = ""
            console.error("[AstroGIF] Openverse request failed HTTP",
                          xhr.status, "content type", contentType,
                          "response bytes", String(xhr.responseText || "").length)
            failedSources.push("Openverse")
        }

        if (!isPagination) {
            pendingSourceRequests--
            if (pendingSourceRequests <= 0) {
                loading = false
                if (allResultsModel.count === 0) {
                    errorText = failedSources.length === requestedSourceCount
                            ? "All enabled GIF sources are unavailable right now. Please try again."
                            : "No GIFs found. Try different keywords."
                } else if (failedSources.length > 0) {
                    errorText = qsTranslate("GifSearchPicker", "Some results could not be loaded; showing the available GIFs.")
                }
            }
        } else {
            finishPaginationProvider("Openverse")
        }
    }

    function requestOpenverse(query, serial, nextUrl) {
        var xhr = new XMLHttpRequest()
        activeXhrs.push(xhr)
        var url = nextUrl || ("https://api.openverse.org/v1/images/?q=" +
                  encodeURIComponent(query) +
                  "&extension=gif&page_size=50")
        xhr.open("GET", url)
        xhr.setRequestHeader("Accept", "application/json")
        watchGifRequest(xhr, serial, "Openverse search", function() {
            picker.finishOpenverseRequest(serial, xhr, !!nextUrl)
        })
        xhr.send()
    }

    function requestSource(query, sourceName, serial) {
        var xhr = new XMLHttpRequest()
        activeXhrs.push(xhr)
        xhr.open("POST", "https://gifs.vikram-gorla.com/mcp")
        xhr.setRequestHeader("Content-Type", "application/json")
        xhr.setRequestHeader("Accept", "application/json, text/event-stream")
        watchGifRequest(xhr, serial, sourceName, function() {
            picker.finishSourceRequest(serial, sourceName, xhr)
        })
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
        if (!mediaPreferences || mediaPreferences.gifFediverseEnabled !== false)
            names.push("Fediverse (Mastodon, Lemmy, PieFed)")
        if (!mediaPreferences || mediaPreferences.gifCitiesEnabled !== false)
            names.push("GifCities")
        if (!mediaPreferences || mediaPreferences.gifWikimediaEnabled !== false)
            names.push("Wikimedia Commons")
        if (!mediaPreferences || mediaPreferences.gifOpenverseEnabled !== false)
            names.push("Openverse")
        names.push("Internet Archive (prototype)")
        return names.join(" · ")
    }

    function requestGifs(query) {
        var q = String(query || "").trim()
        showingPopular = false
        showingRecent = false
        showingFavourites = false

        // This function is also called by the live-search debounce. Do not
        // hide the on-screen keyboard here: doing so interrupts typing when
        // a word is committed (for example by entering a space).
        if (q.length === 0) {
            showingPopular = true
            showingRecent = false
            showingFavourites = false
            errorText = ""
            loadPopularGifs()
            return
        }
        if (q.length < 2) {
            errorText = "Enter at least two characters to search."
            return
        }

        // A non-empty query supersedes any in-flight popular-feed requests.
        // Their callbacks are invalidated below when requestSerial advances.
        popularLoading = false

        // Dispatch the preferred providers first. Result ordering is enforced
        // independently by addRankedResult(), so network response timing cannot
        // let a lower-priority source overtake Fediverse or GifCities.
        var sources = []
        if (!mediaPreferences || mediaPreferences.gifFediverseEnabled !== false)
            sources.push("Fediverse")
        if (!mediaPreferences || mediaPreferences.gifCitiesEnabled !== false)
            sources.push("GifCities")
        if (!mediaPreferences || mediaPreferences.gifWikimediaEnabled !== false)
            sources.push("Wikimedia Commons")
        if (!mediaPreferences || mediaPreferences.gifOpenverseEnabled !== false)
            sources.push("Openverse")
        sources.push("Internet Archive")

        if (sources.length === 0) {
            loading = false
            errorText = "No GIF sources are enabled. Choose at least one in Settings → Media & Storage."
            return
        }

        // Cancel the previous search before starting another. Without this,
        // rapid typing can leave several provider requests and dozens of
        // Internet Archive metadata downloads running in the background.
        // Invalidate callbacks before abort(): Qt may deliver DONE
        // synchronously for an aborted request.
        requestSerial++
        for (var requestIndex = 0; requestIndex < activeXhrs.length; ++requestIndex) {
            try { activeXhrs[requestIndex].abort() } catch (abortError) {}
        }
        activeXhrs = []

        currentSearchQuery = q
        var serial = requestSerial
        loading = true
        var queryVariants = searchQueryVariants(q, 4)
        var variantSourceCount = 0
        for (var sourceCountIndex = 0;
             sourceCountIndex < sources.length; ++sourceCountIndex) {
            // Fediverse and Internet Archive each manage their own query
            // expansion; other providers receive bounded alternate searches.
            if (sources[sourceCountIndex] === "Fediverse" ||
                    sources[sourceCountIndex] === "Internet Archive")
                variantSourceCount++
            else
                variantSourceCount += queryVariants.length
        }
        pendingSourceRequests = variantSourceCount
        requestedSourceCount = variantSourceCount
        failedSources = []
        errorText = ""
        allResultsModel.clear()
        resultsModel.clear()
        visibleResultLimit = resultPageSize
        rankingAdditionalBatchActive = false
        rankingAdditionalBatchStart = 0
        openverseNextUrl = ""
        loadingMoreResults = false
        paginationPendingProviders = 0
        fediverseNextCursors = ({})
        fediversePaginationActive = false
        iaNextPage = 0
        iaPaginationActive = false
        iaMetadataQueue = []
        iaMetadataInFlight = 0
        iaPendingMetadata = 0
        gifCitiesNextOffset = 0
        gifCitiesPaginationActive = false

        // Ask only the sources enabled in Media & Storage, plus the
        // Internet Archive prototype. The MCP server is called with explicit
        // Wikimedia/Openverse source names so KLIPY is never included implicitly.
        for (var i = 0; i < sources.length; ++i) {
            if (sources[i] === "Fediverse") {
                requestFediverse(q, serial)
                continue
            }
            if (sources[i] === "Internet Archive") {
                requestInternetArchive(q, serial)
                continue
            }
            for (var variantIndex = 0;
                 variantIndex < queryVariants.length; ++variantIndex) {
                var variantQuery = queryVariants[variantIndex]
                if (sources[i] === "GifCities")
                    requestGifCities(variantQuery, serial)
                else if (sources[i] === "Openverse")
                    requestOpenverse(variantQuery, serial)
                else
                    requestSource(variantQuery, sources[i], serial)
            }
        }
    }

    ListModel { id: allResultsModel }
    ListModel { id: resultsModel }
    ListModel { id: recentModel }
    ListModel { id: favouriteModel }

    // Persist picker history and share favourites with the full-screen media viewer.
    Settings {
        id: gifHistorySettings
        property string recentGifsJson: "[]"
    }

    Settings {
        id: gifFavouriteSettings
        category: "AstroGIFs"
        property string favouriteGifsJson: "[]"
    }

    Component.onCompleted: {
        loadRecentGifs()
        loadFavouriteGifs()
        loadPopularGifs()
    }

    // A short debounce avoids firing a network request for every keystroke,
    // while still making GIF search feel live as the user types.
    Timer {
        id: popularRefreshTimer
        interval: 5 * 60 * 1000
        repeat: true
        running: picker.visible && picker.showingPopular &&
                 picker.applicationActive
        onTriggered: picker.loadPopularGifs(true)
    }

    Timer {
        id: gifSearchTimer
        interval: 350
        repeat: false
        // Include the input method's pre-edit text. On Ubuntu Touch keyboards,
        // letters may remain in preedit until a separator is entered; searching
        // only TextInput.text makes it look as though a trailing space is needed.
        onTriggered: picker.requestGifs(searchInput.text + searchInput.preeditText)
    }

    function updateLiveSearch(value) {
        searchText = value
        errorText = ""
        if (value.trim().length >= 2) {
            gifSearchTimer.restart()
            return
        }

        gifSearchTimer.stop()
        // Invalidate older requests and clear stale results when the query
        // is shortened or erased, including while text is still pre-edit.
        requestSerial++
        for (var requestIndex = 0;
             requestIndex < activeXhrs.length;
             ++requestIndex) {
            try { activeXhrs[requestIndex].abort() }
            catch (abortError) {}
        }
        activeXhrs = []
        loading = false
        popularLoading = false
        pendingSourceRequests = 0
        showingPopular = value.trim().length === 0
        showingRecent = false
        showingFavourites = false
        if (showingPopular)
            resetSearchPaginationState()
        allResultsModel.clear()
        resultsModel.clear()
        visibleResultLimit = resultPageSize
        openverseNextUrl = ""
        loadingMoreResults = false
        if (value.trim().length === 0)
            loadPopularGifs()
    }

    Column {
        anchors.fill: parent
        anchors.margins: units.gu(1)
        spacing: units.gu(0.8)

        Row {
            // Keep the three navigation tabs in a fixed order and fixed
            // positions. Only their selected styling changes with the view.
            width: parent.width - units.gu(0.5)
            height: units.gu(4)
            spacing: units.gu(0.25)

            Text {
                id: searchTab
                width: (parent.width - closeButton.width - parent.spacing * 3) / 3
                height: parent.height
                text: qsTranslate("GifSearchPicker", "Search")
                color: !picker.showingRecent && !picker.showingFavourites
                       ? picker.pickerColor("emoji.accent", "#F0A45D")
                       : picker.pickerColor("emoji.secondary_text", "#A9BAC6")
                font.family: picker.themeManager ? picker.themeManager.values["text.font_family"] : "Ubuntu"
                font.pixelSize: units.gu(1.4)
                font.bold: !picker.showingRecent && !picker.showingFavourites
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        picker.showingRecent = false
                        picker.showingFavourites = false
                        picker.showingPopular = searchInput.text.trim().length === 0
                        gifGrid.contentY = 0
                        if (picker.showingPopular)
                            picker.loadPopularGifs()
                    }
                }
            }
            Text {
                id: favouriteTab
                width: (parent.width - closeButton.width - parent.spacing * 3) / 3
                height: parent.height
                text: qsTranslate("GifSearchPicker", "Favourites")
                color: picker.showingFavourites
                       ? picker.pickerColor("emoji.accent", "#F0A45D")
                       : picker.pickerColor("emoji.secondary_text", "#A9BAC6")
                font.family: picker.themeManager ? picker.themeManager.values["text.font_family"] : "Ubuntu"
                font.pixelSize: units.gu(1.4)
                font.bold: picker.showingFavourites
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        picker.showingRecent = false
                        picker.showingPopular = false
                        picker.showingFavourites = true
                        gifGrid.contentY = 0
                        picker.loadFavouriteGifs()
                    }
                }
            }
            Text {
                id: recentTab
                width: (parent.width - closeButton.width - parent.spacing * 3) / 3
                height: parent.height
                text: qsTranslate("GifSearchPicker", "Recent")
                color: picker.showingRecent
                       ? picker.pickerColor("emoji.accent", "#F0A45D")
                       : picker.pickerColor("emoji.secondary_text", "#A9BAC6")
                font.family: picker.themeManager ? picker.themeManager.values["text.font_family"] : "Ubuntu"
                font.pixelSize: units.gu(1.4)
                font.bold: picker.showingRecent
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        picker.showingRecent = true
                        picker.showingFavourites = false
                        picker.showingPopular = false
                        gifGrid.contentY = 0
                        picker.loadRecentGifs()
                    }
                }
            }
            Text {
                id: closeButton
                width: units.gu(4)
                height: parent.height
                text: "×"
                color: picker.pickerColor("emoji.secondary_text", "#A9BAC6")
                font.pixelSize: units.gu(3)
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                MouseArea { anchors.fill: parent; onClicked: picker.dismissed() }
            }
        }

        Rectangle {
            width: parent.width
            height: units.gu(4)
            visible: !picker.showingRecent && !picker.showingFavourites
            radius: units.gu(1)
            color: picker.pickerColor("emoji.surface", "#263744")
            Row {
                anchors.fill: parent
                anchors.margins: units.gu(0.7)
                spacing: units.gu(0.5)
                TextInput {
                    id: searchInput
                    width: parent.width - searchButton.width - units.gu(0.5)
                    height: parent.height
                    color: picker.pickerColor("emoji.primary_text", "white")
                    font.pixelSize: units.gu(1.6)
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    onTextChanged: picker.updateLiveSearch(text + preeditText)
                    onPreeditTextChanged: picker.updateLiveSearch(text + preeditText)
                    Keys.onReturnPressed: {
                        gifSearchTimer.stop()
                        picker.requestGifs(text)
                        Qt.inputMethod.hide()
                    }
                    Keys.onEnterPressed: {
                        gifSearchTimer.stop()
                        picker.requestGifs(text)
                        Qt.inputMethod.hide()
                    }
                    Text {
                        anchors.fill: parent
                        text: qsTranslate("GifSearchPicker", "Search GIFs")
                        color: picker.pickerColor("emoji.muted_text", "#91A5B3")
                        font.pixelSize: units.gu(1.5)
                        verticalAlignment: Text.AlignVCenter
                        visible: searchInput.text.length === 0 && !searchInput.inputMethodComposing
                    }
                }
                Rectangle {
                    id: searchButton
                    width: units.gu(5)
                    height: parent.height
                    radius: units.gu(0.8)
                    color: picker.pickerColor("emoji.selected_background", "#315F78")
                    Text {
                        anchors.centerIn: parent
                        text: "⌕"
                        color: "white"
                        font.pixelSize: units.gu(2.5)
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            gifSearchTimer.stop()
                            picker.requestGifs(searchInput.text)
                            Qt.inputMethod.hide()
                        }
                    }
                }
            }
        }

        Text {
            width: parent.width
            height: units.gu(2.5)
            text: picker.showingRecent
                  ? (recentModel.count > 0 ? "Your 30 most recently selected GIFs." :
                     "GIFs you select will appear here.")
                  : (picker.loading ? "Searching " + picker.requestedSourceCount +
                     (picker.requestedSourceCount === 1 ? " GIF source…" : " GIF sources…") :
                     (picker.errorText !== "" ? picker.errorText :
                      "Results from your enabled GIF sources appear together."))
            color: picker.errorText !== ""
                   ? (picker.pickerColor("components.warning", "#E7B45A"))
                   : (picker.pickerColor("emoji.secondary_text", "#A9BAC6"))
            font.pixelSize: units.gu(1.25)
            wrapMode: Text.WordWrap
            elide: Text.ElideRight
        }

        GridView {
            id: gifGrid
            width: parent.width
            height: parent.height - units.gu(12)
            clip: true
            // Keep one row of delegates ready beyond the viewport so the
            // bounded preview window can warm thumbnails/decoders before scroll.
            // This is a small fixed buffer, not an unbounded off-screen cache.
            cacheBuffer: cellHeight * 2
            cellWidth: width / 2
            cellHeight: units.gu(15)
            model: picker.showingFavourites ? favouriteModel
                   : (picker.showingRecent ? recentModel : resultsModel)
            onContentYChanged: {
                if (!picker.showingFavourites && !picker.showingRecent)
                    picker.maybeLoadMoreResults()
            }
            onContentHeightChanged: picker.maybeLoadMoreResults()
            onMovementEnded: picker.maybeLoadMoreResults()
            delegate: Rectangle {
                id: gifResult
                property bool animatedPreviewFailed: false
                property bool thumbnailFailed: false
                property bool wikimediaOriginalFallback: false
                property string mediaUrlForTile: String(url || "")
                property string previewProvider: String(provider || "")
                // Prefer provider-supplied posters for every source, including
                // Openverse. Loading an original file directly can fail when
                // its host blocks hotlinking or serves a format the image
                // plugin cannot decode. The Image.Error handler below retries
                // the original media URL when a supplied poster fails.
                // Wikimedia deliberately has no original-file fallback because
                // its upload host is frequently rate-limited.
                property string previewUrlForTile:
                    String(mediaKind || "") === "video"
                    ? String(preview || "")
                    : String(preview ||
                        (previewProvider === "Wikimedia Commons"
                         ? (wikimediaOriginalFallback ? mediaUrlForTile : "")
                         : mediaUrlForTile))
                // Reset fallback state if a delegate is reused for another item.
                onPreviewUrlForTileChanged: thumbnailFailed = false
                onMediaUrlForTileChanged: {
                    thumbnailFailed = false
                    animatedPreviewFailed = false
                    wikimediaOriginalFallback = false
                }
                // Keep a rolling window of eight preview tiles (four rows
                // in this two-column grid). It starts one row before the first
                // visible row when possible, so previews are ready ahead of a
                // downward swipe. The GridView cacheBuffer keeps nearby delegates
                // alive, while this window bounds simultaneous animated decoders.
                // All preview work stops when the picker is hidden.
                property bool previewEligible: picker.visible &&
                    picker.applicationActive &&
                    index >= picker.previewWindowStart && index < picker.previewWindowStart + 8 &&
                    (previewProvider !== "Wikimedia Commons" ||
                     picker.wikimediaPreviewAllowed(index))
                property bool previewActive: previewEligible
                width: gifGrid.cellWidth - units.gu(0.5)
                height: gifGrid.cellHeight - units.gu(0.5)
                radius: units.gu(1)
                color: picker.pickerColor("emoji.surface", "#263744")
                clip: true
                Column {
                    anchors.fill: parent
                    spacing: units.gu(0.3)
                    // All preview renderers share one fixed-height area.
                    // Hidden renderers no longer consume extra Column space.
                    Item {
                        width: parent.width
                        height: units.gu(10.5)
                        Image {
                            id: stillPreview
                            property string loadedSource: ""
                            anchors.fill: parent
                            // Load a lightweight provider thumbnail first.
                            // Providers without one use the original media URL as
                            // a static first-frame fallback (except Wikimedia,
                            // whose original upload host is rate-limited).
                            property string requestedPreviewUrl:
                                gifResult.mediaKind === "video"
                                ? gifResult.previewUrlForTile
                                : (gifResult.thumbnailFailed
                                   ? gifResult.mediaUrlForTile
                                   : gifResult.previewUrlForTile)
                            source: !gifResult.previewEligible ||
                                    picker.previewUrlFailed(requestedPreviewUrl)
                                    ? "" : requestedPreviewUrl
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            cache: true
                            visible: gifResult.previewEligible && source !== "" &&
                                     !(gifPreview.previewReady && gifPreview.visible)
                            onSourceChanged: loadedSource = source
                            onStatusChanged: {
                                if (status === Image.Error) {
                                    picker.rememberFailedPreviewUrl(
                                        loadedSource, gifResult.previewProvider,
                                        "static image load failed")
                                    if (mediaKind !== "video" &&
                                            loadedSource !== gifResult.mediaUrlForTile &&
                                            gifResult.mediaUrlForTile !== "" &&
                                            picker.shouldTryOriginalPreview(gifResult.previewProvider) &&
                                            !picker.previewUrlFailed(gifResult.mediaUrlForTile)) {
                                        console.warn("[AstroGIF] Thumbnail failed; trying original media:",
                                                     gifResult.previewProvider, loadedSource)
                                        gifResult.thumbnailFailed = true
                                    } else {
                                        console.warn("[AstroGIF] Static preview unavailable:",
                                                     gifResult.previewProvider, loadedSource,
                                                     "image status", status)
                                    }
                                } else if (status === Image.Ready) {
                                    console.log("[AstroGIF] Static preview ready:",
                                                provider, loadedSource)
                                }
                            }
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            z: 3
                            visible: String(mediaKind || "") === "video"
                            width: units.gu(8.5); height: units.gu(3.2)
                            radius: units.gu(0.8); color: "#D9000000"
                            border.color: "#BFFFFFFF"; border.width: units.dp(1)
                            Row {
                                anchors.centerIn: parent; spacing: units.gu(0.5)
                                Text { text: "▶"; color: "white"; font.pixelSize: units.gu(1.5) }
                                Text { text: "VIDEO"; color: "white"; font.bold: true; font.pixelSize: units.gu(1.2) }
                            }
                        }
                        AnimatedImage {
                            id: gifPreview
                            property bool previewReady: false
                            anchors.fill: parent
                            // Load the original GIF as soon as its tile enters
                            // the bounded preview window. Do not wait for the
                            // provider thumbnail: some website thumbnail endpoints
                            // remain in Loading state indefinitely, which otherwise
                            // prevents the actual animation from ever starting.
                            // The static poster remains visible until this renderer
                            // is ready. GIFV/MP4-backed posts stay static here to
                            // avoid creating MediaHub sessions.
                            source: gifResult.previewActive &&
                                    mediaKind === "gif" &&
                                    !gifResult.animatedPreviewFailed &&
                                    !picker.previewUrlFailed(gifResult.mediaUrlForTile)
                                    ? gifResult.mediaUrlForTile : ""
                            onSourceChanged: {
                                previewReady = false
                                gifResult.animatedPreviewFailed = false
                            }
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            // Remote GIF streams need frame caching to loop.
                            // The preview window bounds concurrent decoders.
                            cache: true
                            playing: gifResult.previewActive && status === AnimatedImage.Ready
                            visible: gifResult.previewActive && previewReady
                            // AnimatedImage on the Ubuntu Touch Qt build does
                            // not expose the loops property. Restart at the last
                            // decoded frame so previews repeat without relying
                            // on that unsupported property.
                            onCurrentFrameChanged: {
                                // Some Internet Archive GIFs contain finite
                                // Netscape loop metadata. AnimatedImage can stop
                                // at the final frame even though the preview is
                                // still eligible. Restart any loaded multi-frame
                                // GIF explicitly rather than relying on the
                                // playing flag, which may already be false at
                                // the end of a finite animation.
                                if (status === AnimatedImage.Ready &&
                                        frameCount > 1 &&
                                        currentFrame >= frameCount - 1) {
                                    currentFrame = 0
                                }
                            }
                            onStatusChanged: {
                                if (status === AnimatedImage.Ready) {
                                    previewReady = true
                                    console.log("[AstroGIF] Animated preview ready:", provider, url)
                                } else if (status === AnimatedImage.Error) {
                                    previewReady = false
                                    gifResult.animatedPreviewFailed = true
                                    // Commons thumbnails are sometimes absent or
                                    // unavailable. Only after the animated load
                                    // fails, allow this already window-limited tile
                                    // one static attempt using the original file.
                                    if (gifResult.previewProvider === "Wikimedia Commons" &&
                                            !gifResult.wikimediaOriginalFallback &&
                                            !picker.previewUrlFailed(gifResult.mediaUrlForTile)) {
                                        gifResult.wikimediaOriginalFallback = true
                                        console.warn("[AstroGIF] Wikimedia animated preview failed; trying one bounded original-file poster:",
                                                     gifResult.mediaUrlForTile)
                                    }
                                    // Do not poison the static-preview URL
                                    // cache: Image may already have loaded and
                                    // should remain visible as the fallback.
                                    console.warn("[AstroGIF] Animated preview unavailable:",
                                                 gifResult.previewProvider,
                                                 gifResult.mediaUrlForTile)
                                }
                            }
                        }
                    }
                    Text {
                        width: parent.width - units.gu(1)
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: title
                        color: picker.pickerColor("emoji.primary_text", "white")
                        font.pixelSize: units.gu(1.2)
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width - units.gu(1)
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: provider + " · " + license
                        color: picker.pickerColor("emoji.secondary_text", "#A9BAC6")
                        font.pixelSize: units.gu(1)
                        elide: Text.ElideRight
                    }
                }
                Rectangle {
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: units.gu(0.5)
                    width: units.gu(3.5)
                    height: units.gu(3.5)
                    radius: width / 2
                    color: picker.pickerColor("overlay.control_surface", "#BB263744")
                    z: 4
                    Text {
                        anchors.centerIn: parent
                        text: picker.isFavouriteGif(url) ? "★" : "☆"
                        color: "#FFD76A"
                        font.pixelSize: units.gu(2.5)
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: picker.toggleFavouriteGif({
                            "url": url, "preview": preview, "title": title,
                            "attribution": attribution, "license": license,
                            "licenseUrl": licenseUrl, "pageUrl": pageUrl,
                            "provider": provider, "mediaKind": mediaKind || "gif",
                            "frameCount": frameCount
                        })
                    }
                }
                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.margins: units.gu(0.5)
                    width: units.gu(3.5)
                    height: units.gu(3.5)
                    radius: width / 2
                    color: picker.pickerColor("overlay.control_surface", "#BB263744")
                    visible: picker.showingRecent
                    z: 5
                    Text {
                        anchors.centerIn: parent
                        text: "×"
                        color: picker.pickerColor("overlay.control_text", "#FFFFFF")
                        font.pixelSize: units.gu(2.7)
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: picker.removeRecentGif(url)
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        var selectedMedia = {
                            "url": url, "preview": preview, "title": title,
                            "attribution": attribution, "license": license,
                            "licenseUrl": licenseUrl, "pageUrl": pageUrl,
                            "provider": provider, "mediaKind": mediaKind || "gif",
                            "frameCount": frameCount
                        }
                        picker.openVideoPreview(selectedMedia)
                    }
                }
            }
        }

        Text {
            width: parent.width
            height: units.gu(2)
            visible: !picker.showingRecent && !picker.showingFavourites
            text: qsTranslate("GifSearchPicker", "Sources: ") + picker.enabledSourceNames() +
                  "\nFediverse posts are public; Astro is independent of Mastodon. No reuse licence is implied."
            color: picker.pickerColor("emoji.secondary_text", "#A9BAC6")
            font.pixelSize: units.gu(0.95)
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
        }
    }
    Rectangle {
        id: videoViewerOverlay
        anchors.fill: parent
        z: 1000
        visible: picker.selectedMedia !== null
        color: "#CC000000"
        MouseArea {
            anchors.fill: parent
            z: -1
            onClicked: picker.closeVideoPreview()
        }
        Rectangle {
            anchors.centerIn: parent
            width: Math.max(units.gu(1), parent.width - units.gu(2))
            height: Math.max(units.gu(1), parent.height - units.gu(2))
            radius: units.gu(1.5)
            color: picker.pickerColor("background.surface_raised", "#182631")
            border.color: picker.pickerColor("border.subtle", "#52616B")
            border.width: units.dp(1)
            MouseArea {
                anchors.fill: parent
                z: -1
                onClicked: mouse.accepted = true
            }
            Column {
                z: 1
                anchors.fill: parent
                anchors.margins: units.gu(1.5)
                spacing: units.gu(1)
                Row {
                    width: parent.width; height: units.gu(4)
                    Text {
                        width: parent.width - closeVideoButton.width
                        anchors.verticalCenter: parent.verticalCenter
                        text: picker.selectedMedia ? String(picker.selectedMedia.title || "Video") : "Video"
                        color: picker.pickerColor("text.primary", "white")
                        font.bold: true; font.pixelSize: units.gu(1.8); elide: Text.ElideRight
                    }
                    Text {
                        id: closeVideoButton
                        width: units.gu(4); height: parent.height
                        text: "×"; color: "white"; font.pixelSize: units.gu(3)
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        MouseArea {
                            anchors.fill: parent
                            z: 10
                            onClicked: {
                                picker.pauseViewerAnimation()
                                picker.closeVideoPreview()
                            }
                        }
                    }
                }
                Item {
                    width: parent.width
                    // Reserve enough room for the title, action buttons and
                    // provider label while giving the media a large display.
                    // Never let the media preview's minimum height push
                    // the Cancel/Send row outside the available viewer.
                    height: Math.max(units.gu(1), parent.height - units.gu(20))
                    AnimatedImage {
                        property bool previewReady: false
                        anchors.fill: parent
                        source: picker.selectedMedia &&
                                String(picker.selectedMedia.mediaKind || "gif") !== "video"
                                ? String(picker.selectedMedia.url || "") : ""
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        // Match the grid renderer: cached frames are important
                        // for reliable playback of remote GIF streams on UT.
                        cache: true
                        playing: visible && previewReady &&
                                 !picker.viewerAnimationPaused &&
                                 status === AnimatedImage.Ready
                        visible: picker.selectedMedia !== null &&
                                 String(picker.selectedMedia.mediaKind || "gif") !== "video" &&
                                 previewReady
                        onSourceChanged: previewReady = false
                        // Match the grid's explicit restart because some GIFs
                        // carry finite loop metadata and stop at their last frame.
                        onCurrentFrameChanged: {
                            if (status === AnimatedImage.Ready &&
                                    frameCount > 1 &&
                                    currentFrame >= frameCount - 1) {
                                currentFrame = 0
                            }
                        }
                        onStatusChanged: {
                            if (status === AnimatedImage.Ready) {
                                previewReady = true
                                console.log("[AstroGIF] Viewer animation ready:",
                                            picker.selectedMedia
                                            ? picker.selectedMedia.url : "")
                            } else if (status === AnimatedImage.Error) {
                                previewReady = false
                                console.warn("[AstroGIF] Viewer animation unavailable:",
                                             picker.selectedMedia
                                             ? picker.selectedMedia.url : "")
                            }
                        }
                    }
                    Image {
                        anchors.fill: parent
                        source: picker.selectedMedia ? String(picker.selectedMedia.preview || "") : ""
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        visible: picker.selectedMedia !== null &&
                                 String(picker.selectedMedia.mediaKind || "gif") === "video" &&
                                 !picker.videoPlaybackConfirmed
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: picker.selectedMedia !== null &&
                                 String(picker.selectedMedia.mediaKind || "gif") === "video" &&
                                 !picker.videoPlaybackConfirmed &&
                                 (!picker.selectedMedia || !picker.selectedMedia.preview)
                        text: "▶"; color: "#DFFFFFFF"; font.pixelSize: units.gu(7)
                    }
                    Loader {
                        id: videoPlayerLoader
                        anchors.fill: parent
                        active: picker.videoPlaybackConfirmed && picker.selectedMedia !== null &&
                                String(picker.selectedMedia.mediaKind || "") === "video"
                        sourceComponent: Component {
                            Item {
                                id: videoPlayerHost
                                property var activePlayer: null
                                property var pendingLoopPlayer: null
                                property string pendingLoopUrl: ""

                                // Keep one VideoOutput alive for the entire preview.
                                // On Ubuntu Touch, media-hub tears down the video
                                // sink at EndOfMedia. Replacing only the MediaPlayer
                                // (rather than seeking/restarting it) avoids the
                                // repeated decoder/sink reset that caused heavy flicker.
                                Component {
                                    id: gifPickerVideoPlayerComponent
                                    MediaPlayer {
                                        autoPlay: false
                                        muted: false
                                        volume: 1.0

                                        onStatusChanged: {
                                            if (status === MediaPlayer.LoadedMedia) {
                                                picker.videoPlaybackError = ""
                                                videoPlayerHost.handlePlayerLoaded(this)
                                            } else if (status === MediaPlayer.EndOfMedia) {
                                                videoPlayerHost.scheduleVideoLoop(this)
                                            } else if (status === MediaPlayer.InvalidMedia) {
                                                picker.videoPlaybackError = "This video could not be opened."
                                                videoPlayerHost.handlePlayerInvalid(this)
                                            }
                                        }

                                        onError: {
                                            if (error !== MediaPlayer.NoError) {
                                                picker.videoPlaybackError = errorString || "Video playback failed."
                                                console.warn("[AstroGIFVideo] Playback failed:",
                                                             error, errorString, source)
                                            }
                                        }
                                    }
                                }

                                function scheduleVideoLoop(player) {
                                    if (!player || player !== activePlayer)
                                        return
                                    pendingLoopUrl = String(player.source || "")
                                    videoLoopTimer.stop()
                                    videoLoopTimer.start()
                                }

                                function handlePlayerLoaded(player) {
                                    if (!player || player !== pendingLoopPlayer)
                                        return

                                    // Do not detach the finished player until its
                                    // replacement has loaded. Swapping VideoOutput
                                    // while the decoder is still preparing caused
                                    // a visible resize/jump and sometimes stopped
                                    // the loop before the first replacement frame.
                                    var oldPlayer = activePlayer
                                    pendingLoopPlayer = null
                                    activePlayer = player
                                    videoOutput.source = player
                                    player.play()
                                    if (oldPlayer && oldPlayer !== player) {
                                        oldPlayer.stop()
                                        oldPlayer.destroy()
                                    }
                                }

                                function handlePlayerInvalid(player) {
                                    if (player && player === pendingLoopPlayer) {
                                        pendingLoopPlayer = null
                                        player.destroy()
                                    }
                                }

                                function startVideo(url) {
                                    if (!url)
                                        return
                                    var player = gifPickerVideoPlayerComponent.createObject(videoPlayerHost)
                                    if (!player) {
                                        picker.videoPlaybackError = "Could not start video playback."
                                        return
                                    }
                                    activePlayer = player
                                    videoOutput.source = player
                                    player.source = url
                                    player.play()
                                }

                                Timer {
                                    id: videoLoopTimer
                                    interval: 120
                                    repeat: false
                                    onTriggered: {
                                        var url = videoPlayerHost.pendingLoopUrl
                                        videoPlayerHost.pendingLoopUrl = ""
                                        if (!url || !picker.videoPlaybackConfirmed ||
                                                !picker.selectedMedia ||
                                                String(picker.selectedMedia.url || "") !== url ||
                                                String(picker.selectedMedia.mediaKind || "") !== "video")
                                            return

                                        // Prepare a fresh media-hub session, but
                                        // keep the finished player attached to the
                                        // VideoOutput until the replacement reports
                                        // LoadedMedia. This avoids swapping to an
                                        // uninitialised renderer at the loop boundary.
                                        var newPlayer = gifPickerVideoPlayerComponent.createObject(videoPlayerHost)
                                        if (!newPlayer) {
                                            picker.videoPlaybackError = "Could not restart video playback."
                                            return
                                        }
                                        videoPlayerHost.pendingLoopPlayer = newPlayer
                                        newPlayer.source = url
                                    }
                                }

                                VideoOutput {
                                    id: videoOutput
                                    anchors.fill: parent
                                    source: videoPlayerHost.activePlayer
                                    fillMode: VideoOutput.PreserveAspectFit
                                }

                                Component.onCompleted: {
                                    startVideo(picker.selectedMedia
                                               ? String(picker.selectedMedia.url || "") : "")
                                }
                                Component.onDestruction: {
                                    videoLoopTimer.stop()
                                    videoOutput.source = null
                                    if (pendingLoopPlayer) {
                                        pendingLoopPlayer.stop()
                                        pendingLoopPlayer.destroy()
                                        pendingLoopPlayer = null
                                    }
                                    if (activePlayer) {
                                        activePlayer.stop()
                                        activePlayer.destroy()
                                        activePlayer = null
                                    }
                                }
                            }
                        }
                        // Video starts automatically when its preview opens.
                        // GIFs use AnimatedImage in this same viewer surface.
                    }
                }
                Text {
                    width: parent.width
                    height: visible ? units.gu(2.5) : 0
                    visible: picker.videoPlaybackError !== ""
                    text: picker.videoPlaybackError
                    color: picker.pickerColor("components.warning", "#E7B45A")
                    wrapMode: Text.WordWrap; font.pixelSize: units.gu(1.2)
                }
                Row {
                    width: parent.width
                    height: units.gu(5)
                    spacing: units.gu(1)
                    Rectangle {
                        width: (parent.width - parent.spacing) / 2
                        height: parent.height
                        radius: units.gu(1)
                        color: picker.pickerColor("overlay.control_surface", "#394D5B")
                        Text { anchors.centerIn: parent; text: "Cancel"; color: "white"; font.pixelSize: units.gu(1.5) }
                        MouseArea {
                            anchors.fill: parent
                            z: 10
                            onClicked: {
                                picker.pauseViewerAnimation()
                                picker.closeVideoPreview()
                            }
                        }
                    }
                    Rectangle {
                        width: (parent.width - parent.spacing) / 2
                        height: parent.height
                        radius: units.gu(1)
                        color: picker.pickerColor("emoji.selected_background", "#315F78")
                        Text { anchors.centerIn: parent; text: "Send"; color: "white"; font.bold: true; font.pixelSize: units.gu(1.5) }
                        MouseArea {
                            anchors.fill: parent
                            z: 10
                            onClicked: {
                                picker.pauseViewerAnimation()
                                if (picker.selectedMedia) {
                                    var itemToSend = picker.selectedMedia
                                    picker.selectGif(itemToSend)
                                    picker.closeVideoPreview()
                                }
                            }
                        }
                    }
                }
                Text {
                    width: parent.width
                    visible: picker.selectedMedia !== null
                    text: picker.selectedMedia ? String(picker.selectedMedia.provider || "") : ""
                    color: picker.pickerColor("emoji.secondary_text", "#A9BAC6")
                    font.pixelSize: units.gu(1); elide: Text.ElideRight
                }
            }
        }
    }

}

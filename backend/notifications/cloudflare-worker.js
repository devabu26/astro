const MATRIX_PATH = "/_matrix/push/v1/notify";
const UBUNTU_PUSH_URL = "https://push.ubports.com/notify";
const ASTRO_APP_ID = "astro.madabu_astro";
const DEFAULT_MESSAGE_TTL_SECONDS = 10 * 60;
const CALL_DEDUP_TTL_SECONDS = 10 * 60;
const RTC_MEMBERSHIP_DEDUP_TTL_SECONDS = 90;

function jsonResponse(value, status = 200) {
    return new Response(JSON.stringify(value), {
        status,
        headers: { "content-type": "application/json; charset=utf-8" }
    });
}

function safeString(value, fallback = "") {
    return typeof value === "string" && value.length > 0 ? value : fallback;
}

function encodeQuery(values) {
    return Object.keys(values)
        .filter((key) => values[key] !== undefined && values[key] !== null && values[key] !== "")
        .map((key) => encodeURIComponent(key) + "=" + encodeURIComponent(String(values[key])))
        .join("&");
}

export function getCallDetails(notification) {
    // Only the supported MSC4075 ring event is eligible for call-specific
    // push presentation. A content marker on an unrelated event is not
    // sufficient evidence that this is a call.
    const event = notification.event || {};
    const content = notification.content || event.content || {};
    const type = notification.type || notification.event_type || event.type || "";
    if (type !== "org.matrix.msc4075.rtc.notification"
        && type !== "m.rtc.notification") {
        return null;
    }
    // notification_type was used by early MSC4075 drafts and is
    // deprecated by newer clients. If present, it must still identify a ring.
    if (content.notification_type !== undefined
        && content.notification_type !== "ring") {
        return null;
    }
    // A ring must reference the MatrixRTC membership event it announces.
    // The push itself is only a wake-up hint; Astro validates the actual
    // event and membership after syncing from the homeserver.
    const relation = content["m.relates_to"];
    if (!relation || relation.rel_type !== "m.reference"
        || !validMatrixId(relation.event_id, "$")) {
        return null;
    }

    const lifetime = Number(content.lifetime);
    const senderTs = Number(content.sender_ts);
    const now = Date.now();
    if (!Number.isFinite(lifetime) || lifetime <= 0
        || !Number.isFinite(senderTs) || senderTs <= 0) {
        return null;
    }
    if (Math.abs(senderTs - now) > 20000) {
        return null;
    }
    const lifetimeMs = Math.min(lifetime, 120000);
    const expiresAtMs = senderTs + lifetimeMs;
    if (expiresAtMs <= now) {
        return null;
    }

    return {
        callIntent: content["m.call.intent"] === "audio"
            || content["m.call.intent"] === "video"
            ? content["m.call.intent"] : "unknown",
        expiresAtMs
    };
}

export function getRtcMembershipDetails(notification) {
    const event = notification.event || {};
    const content = notification.content || event.content || {};
    const type = notification.type || notification.event_type || event.type || "";
    if (type !== "org.matrix.msc3401.call.member") return null;

    const sender = safeString(notification.sender, safeString(event.sender));
    const stateKey = safeString(notification.state_key, safeString(event.state_key));
    const deviceId = safeString(content.device_id);
    const suppliedTimestamp = event.origin_server_ts ?? notification.origin_server_ts;
    // Matrix push-gateway Notification objects do not carry state_key or
    // origin_server_ts. Validate them when present, but do not require fields
    // that the push protocol normally omits. Astro verifies the full event
    // and live membership against the homeserver after waking.
    const timestamp = suppliedTimestamp === undefined || suppliedTimestamp === null
        ? Date.now() : Number(suppliedTimestamp);
    const expires = Number(content.expires);
    const now = Date.now();
    const expectedStateKey = "_" + sender + "_" + deviceId + "_m.call";

    if (!validMatrixId(sender, "@")
        || !deviceId || deviceId.length > 255
        || (stateKey && stateKey !== expectedStateKey
            && stateKey !== sender + "_" + deviceId + "_m.call")
        || content.application !== "m.call"
        || content.scope !== "m.room"
        || !Number.isSafeInteger(timestamp)
        || timestamp > now + 20000
        || !Number.isSafeInteger(expires)
        || expires <= 0 || expires > 24 * 60 * 60 * 1000
        || timestamp + expires <= now) {
        return null;
    }

    return {
        callIntent: content["m.call.intent"] === "video" ? "video"
            : content["m.call.intent"] === "audio" ? "audio" : "unknown",
        expiresAtMs: timestamp + expires
    };
}

function isCallLifecycleMessage(notification) {
    const event = notification.event || {};
    const content = notification.content || event.content || {};
    const type = safeString(notification.type, safeString(notification.event_type, safeString(event.type)));
    if (type !== "m.room.message") return false;
    let body = safeString(content.body).trim().toLowerCase();
    if (body.startsWith("[") && body.endsWith("]")) body = body.slice(1, -1).trim();
    return new Set([
        "call started", "call ended", "call joined", "call left",
        "call ringing", "call missed", "call has started", "call has ended",
        "voice call started", "voice call ended",
        "video call started", "video call ended",
        "started a call", "ended a call", "joined the call", "left the call",
        "call was started", "call was ended"
    ]).has(body);
}

export function isSupportedUserNotification(notification) {
    if (isCallLifecycleNotification(notification)) return false;
    if (getCallDetails(notification) || getRtcMembershipDetails(notification)) return true;

    const event = notification.event || {};
    const type = safeString(notification.type,
        safeString(notification.event_type, safeString(event.type)));

    // Matrix push gateways can send room state events as well as messages.
    // Unknown/state events must not fall through to the generic "check Astro"
    // message card. Keep actual chat messages, encrypted messages and stickers.
    return type === "m.room.message"
        || type === "m.room.encrypted"
        || type === "m.sticker";
}

export function isCallLifecycleNotification(notification) {
    const event = notification.event || {};
    const type = safeString(notification.type,
        safeString(notification.event_type, safeString(event.type)));
    if (isCallLifecycleMessage(notification)) return true;
    // Legacy VoIP signalling events (invite, answer, candidates, hangup,
    // reject, etc.) are timeline/control events, not user-facing messages.
    if (type.startsWith("m.call.")) return true;

    // Modern RTC ring notifications are only meaningful when they pass the
    // same validation used to construct an incoming-call notification.
    if (type === "org.matrix.msc4075.rtc.notification"
        || type === "m.rtc.notification") {
        return !getCallDetails(notification);
    }

    // Active MatrixRTC membership is the fallback incoming-call hint for
    // clients that do not emit MSC4075 ring events. Invalid, expired and
    // leave-state updates remain suppressed.
    if (type === "org.matrix.msc3401.call.member") {
        return !getRtcMembershipDetails(notification);
    }

    return type === "org.matrix.msc4075.call.notify";
}

export function buildCallJoinActionUrls(roomId, eventId, tag) {
    // Lomiri Push Service on current Ubuntu Touch releases accepts one
    // application action. Opening Astro lets the authenticated Matrix sync
    // surface the incoming-call banner, where the user can Join or Decline.
    return ["astro://open?" + encodeQuery({
        kind: "call",
        room_id: roomId,
        event_id: eventId,
        notification_tag: tag
    })];
}

export function stableRtcCallTag(notification) {
    const event = notification.event || {};
    const content = notification.content || event.content || {};
    const roomId = safeString(notification.room_id, safeString(event.room_id));
    const sender = safeString(notification.sender, safeString(event.sender));
    const deviceId = safeString(content.device_id);
    if (!roomId || !sender || !deviceId) return null;

    // MatrixRTC membership state is periodically renewed. Use a stable
    // per-room/sender/device tag so those renewals update the same Lomiri
    // notification rather than creating a new card for every state event.
    const input = roomId + "|" + sender + "|" + deviceId;
    let hash = 14695981039346656037n;
    for (let i = 0; i < input.length; i += 1) {
        hash ^= BigInt(input.charCodeAt(i));
        hash = BigInt.asUintN(64, hash * 1099511628211n);
    }
    return "astro-rtc-" + hash.toString(16).padStart(16, "0");
}

export function buildPushData(notification, isCall, call, rtcCall, privacyLevel, callerAvatar = null) {
    const eventId = safeString(notification.event_id);
    const roomId = safeString(notification.room_id);
    const actualSender = safeString(
        notification.sender_display_name,
        safeString(notification.sender, "Someone")
    );
    const sender = privacyLevel === "private" ? "Someone" : actualSender;
    const roomName = safeString(notification.room_name);
    const event = notification.event || {};
    // Matrix push-gateway notifications carry the partial event (including
    // message content and event type) under `event`. Keep top-level fallbacks
    // for homeservers and test fixtures that flatten those fields.
    const content = notification.content || event.content || {};
    const eventType = safeString(
        notification.type,
        safeString(notification.event_type, safeString(event.type))
    );
    const isEncryptedEvent = eventType === "m.room.encrypted";
    const isRtcMembership = eventType === "org.matrix.msc3401.call.member";
    const tag = isRtcMembership
        ? (stableRtcCallTag(notification) || "astro-rtc-" + eventId)
        : (isCall ? "astro-call-" : isEncryptedEvent ? "astro-activity-" : "astro-message-") + eventId;

    let summary;
    let body;
    let message;

    if (isCall) {
        const intent = call.callIntent === "video" ? "video"
            : call.callIntent === "audio" ? "voice" : "";
        summary = "Incoming " + (intent ? intent + " call" : "call");
        body = privacyLevel === "private"
            ? "Someone is calling you"
            : (intent ? intent.charAt(0).toUpperCase() + intent.slice(1) + " call from " + sender
                : "Call from " + sender);
        message = {
            kind: "incoming_call",
            room_id: roomId,
            event_id: eventId,
            sender,
            ...(privacyLevel === "private" ? {} : { sender_user_id: safeString(notification.sender, safeString(event.sender)) }),
            room_name: roomName,
            call_intent: call.callIntent,
            expires_at_ms: call.expiresAtMs,
            tag
        };
    } else if (rtcCall) {
        const intent = rtcCall.callIntent === "video" ? "video"
            : rtcCall.callIntent === "audio" ? "voice" : "";
        summary = privacyLevel === "private" ? "Incoming call" : "Incoming call from " + sender;
        body = privacyLevel === "private"
            ? "Someone is calling you"
            : (intent ? intent.charAt(0).toUpperCase() + intent.slice(1) + " call from " + sender
                : sender + " is calling you");
        message = {
            kind: "rtc_membership",
            room_id: roomId,
            event_id: eventId,
            sender,
            ...(privacyLevel === "private" ? {} : { sender_user_id: safeString(notification.sender, safeString(event.sender)) }),
            room_name: roomName,
            call_intent: rtcCall.callIntent,
            expires_at_ms: rtcCall.expiresAtMs,
            tag
        };
    } else if (isEncryptedEvent) {
        // The homeserver exposes only the m.room.encrypted envelope to the
        // push gateway. Respect the selected privacy level without pretending
        // that encrypted message contents are available to the gateway.
        summary = privacyLevel === "private"
            ? "Astro"
            : (roomName ? sender + " · " + roomName : sender);
        body = privacyLevel === "private"
            ? "You have a new message"
            : roomName || "New message";
        message = {
            kind: "encrypted_activity",
            room_id: roomId,
            event_id: eventId,
            ...(privacyLevel === "private" ? {} : {
                sender,
                sender_user_id: safeString(notification.sender, safeString(event.sender)),
                room_name: roomName
            }),
            body
        };
    } else {
        const fullBody = safeString(content.body, "");
        summary = privacyLevel === "private"
            ? "Astro"
            : (roomName ? sender + " · " + roomName : sender);
        body = privacyLevel === "full_message"
            ? fullBody || "New message"
            : privacyLevel === "sender_room"
                ? roomName || "New message"
                : "You have a new message";
        message = {
            kind: "message",
            room_id: roomId,
            event_id: eventId,
            ...(privacyLevel === "private" ? {} : {
                sender,
                sender_user_id: safeString(notification.sender, safeString(event.sender)),
                room_name: roomName
            }),
            body
        };
    }

    const url = "astro://open?" + encodeQuery(isCall || rtcCall ? {
        kind: "call",
        room_id: roomId,
        event_id: eventId,
        sender,
        call_intent: isCall ? call.callIntent : rtcCall.callIntent,
        expires_at_ms: isCall ? call.expiresAtMs : rtcCall.expiresAtMs
    } : {
        room_id: roomId,
        event_id: eventId
    });
    const actions = isCall || rtcCall
        ? buildCallJoinActionUrls(roomId, eventId, tag)
        : [url];

    return {
        tag,
        message,
        notification: {
            tag,
            sound: true,
            card: {
                summary,
                body,
                popup: true,
                // Keep message cards in Lomiri's notification centre too;
                // popup controls only the transient banner presentation.
                persist: true,
                timestamp: Math.floor(Date.now() / 1000),
                actions,
                ...(privacyLevel !== "private" && callerAvatar
                    && typeof callerAvatar.base64 === "string"
                    && typeof callerAvatar.mimeType === "string"
                    ? {
                        avatar_base64: callerAvatar.base64,
                        avatar_mime_type: callerAvatar.mimeType
                    } : {})
            }
        }
    };
}

async function pushDedupKey(pushToken, eventId) {
    const digest = await crypto.subtle.digest(
        "SHA-256",
        new TextEncoder().encode(pushToken + "|" + eventId)
    );
    return "push:" + Array.from(new Uint8Array(digest))
        .map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

async function isDuplicate(env, key) {
    if (env.ASTRO_PUSH_DEDUP) {
        return (await env.ASTRO_PUSH_DEDUP.get(key)) !== null;
    }

    // Fallback only for deployments where the KV binding has not yet been
    // configured. Configure ASTRO_PUSH_DEDUP for durable retry suppression.
    return false;
}

async function rememberDelivery(env, key, ttlSeconds = CALL_DEDUP_TTL_SECONDS) {
    if (env.ASTRO_PUSH_DEDUP) {
        await env.ASTRO_PUSH_DEDUP.put(key, "1", {
            expirationTtl: ttlSeconds
        });
    }
}

async function forwardToUbuntu(device, data, expiresAt) {
    const payload = {
        appid: device.app_id,
        token: device.pushkey,
        expire_on: new Date(expiresAt).toISOString(),
        replace_tag: data.notification.tag,
        data
    };

    const response = await fetch(UBUNTU_PUSH_URL, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify(payload)
    });

    const responseText = await response.text();
    if (!response.ok) {
        // Keep only a short upstream diagnostic. Never log or return the
        // request payload, push token, or notification content.
        const detail = responseText.replace(/[\\r\\n\\t]+/g, " ").slice(0, 240);
        throw new Error("Ubuntu Push HTTP " + response.status
            + (detail ? ": " + detail : ""));
    }
    return response.status;
}



const CALL_REGISTRATION_PREFIX = "call-device:";
const CALL_REGISTRATION_TTL_SECONDS = 30 * 24 * 60 * 60;
const MAX_CALL_RECIPIENTS = 32;
const MAX_CALL_DEVICES_PER_USER = 12;
const MAX_CALL_DELIVERIES = 64;
const MATRIX_REQUEST_TIMEOUT_MS = 5000;

function validMatrixId(value, sigil) {
    return typeof value === "string"
        && value.length <= 255
        && value.startsWith(sigil)
        && !/[\s\u0000-\u001f]/.test(value);
}

export function validateHomeserverUrl(value) {
    if (typeof value !== "string" || value.length > 512) return null;
    let url;
    try { url = new URL(value); } catch (_) { return null; }
    const host = url.hostname.toLowerCase();
    if (url.protocol !== "https:" || url.username || url.password
        || url.search || url.hash || (url.port && url.port !== "443")
        || !host || host === "localhost" || host.endsWith(".localhost")
        || host.endsWith(".local") || host.endsWith(".internal")
        || host.endsWith(".test") || host.endsWith(".invalid")
        || host.endsWith(".example") || host.startsWith("[")
        || /^\d{1,3}(?:\.\d{1,3}){3}$/.test(host)) {
        return null;
    }
    if (!host.includes(".") || !/^[a-z0-9.-]+$/.test(host)
        || host.startsWith(".") || host.endsWith(".") || host.includes("..")) {
        return null;
    }
    // Preserve legitimate reverse-proxy base paths, but reject traversal.
    if (url.pathname.split("/").some((part) => part === "." || part === "..")) return null;
    url.pathname = url.pathname.replace(/\/+$/, "");
    return url;
}

async function readBoundedText(response, limit) {
    if (!response.body) return "";
    const reader = response.body.getReader();
    const chunks = [];
    let total = 0;
    while (true) {
        const part = await reader.read();
        if (part.done) break;
        total += part.value.byteLength;
        if (total > limit) {
            await reader.cancel();
            throw new Error("Response exceeded size limit");
        }
        chunks.push(part.value);
    }
    const bytes = new Uint8Array(total);
    let offset = 0;
    for (const chunk of chunks) {
        bytes.set(chunk, offset);
        offset += chunk.byteLength;
    }
    return new TextDecoder().decode(bytes);
}

async function readJsonBody(request, limit = 16384) {
    const declared = Number(request.headers.get("content-length") || "0");
    if (declared > limit) throw new Error("Request body exceeded size limit");
    const text = await readBoundedText(request, limit);
    try { return JSON.parse(text); } catch (_) { throw new Error("Invalid JSON body"); }
}

export function parseMxcUri(value) {
    if (typeof value !== "string" || value.length > 2048) return null;
    try {
        const uri = new URL(value);
        if (uri.protocol !== "mxc:" || !uri.host || uri.username || uri.password
            || uri.search || uri.hash || !/^\/[^/]+$/.test(uri.pathname)) return null;
        const serverName = uri.host;
        const mediaId = decodeURIComponent(uri.pathname.slice(1));
        if (!mediaId || mediaId.length > 1024
            || !validateHomeserverUrl("https://" + serverName)) return null;
        return { serverName, mediaId };
    } catch (_) {
        return null;
    }
}

async function readBoundedBytes(response, limit) {
    if (!response.body) return null;
    const reader = response.body.getReader();
    const chunks = [];
    let total = 0;
    while (true) {
        const part = await reader.read();
        if (part.done) break;
        total += part.value.byteLength;
        if (total > limit) {
            await reader.cancel();
            return null;
        }
        chunks.push(part.value);
    }
    const bytes = new Uint8Array(total);
    let offset = 0;
    for (const chunk of chunks) {
        bytes.set(chunk, offset);
        offset += chunk.byteLength;
    }
    return bytes;
}

function bytesToBase64(bytes) {
    let binary = "";
    for (let offset = 0; offset < bytes.length; offset += 0x8000) {
        binary += String.fromCharCode(...bytes.subarray(offset, offset + 0x8000));
    }
    return btoa(binary);
}

async function fetchMxcAvatarThumbnail(avatarUrl, homeserver = null, accessToken = null) {
    const mxc = parseMxcUri(avatarUrl);
    if (!mxc) {
        console.info("ASTRO PUSH: avatar media attempt", { result: "invalid_mxc_uri" });
        return null;
    }
    const mediaPath = "/_matrix/client/v1/media/thumbnail/"
        + encodeURIComponent(mxc.serverName) + "/"
        + encodeURIComponent(mxc.mediaId)
        + "?width=96&height=96&method=crop";
    const legacyPath = "/_matrix/media/v3/thumbnail/"
        + encodeURIComponent(mxc.serverName) + "/"
        + encodeURIComponent(mxc.mediaId)
        + "?width=96&height=96&method=crop";
    const origins = [{ label: "mxc_origin", url: "https://" + mxc.serverName }];
    // Some deployments use a delegated client API host that differs from
    // the MXC server name. Try the discovered homeserver media proxy too.
    if (homeserver && homeserver.origin && !origins.some((item) => item.url === homeserver.origin)) {
        origins.push({ label: "homeserver_origin", url: homeserver.origin });
    }
    for (const origin of origins) {
        for (const endpoint of [
            { label: "client_v1", path: mediaPath },
            { label: "legacy_v3", path: legacyPath }
        ]) {
            const details = { origin: origin.label, endpoint: endpoint.label };
            try {
                const headers = { accept: "image/jpeg,image/png,image/webp" };
                // Matrix credentials may only be sent to the authenticated homeserver API,
                // never to an MXC media host that happens to be named in the URI.
                if (accessToken && homeserver && origin.url === homeserver.origin) {
                    headers.authorization = "Bearer " + accessToken;
                }
                const response = await fetch(origin.url + endpoint.path, {
                    method: "GET",
                    headers,
                    redirect: "manual",
                    signal: AbortSignal.timeout(MATRIX_REQUEST_TIMEOUT_MS)
                });
                if (response.status >= 300 && response.status < 400) {
                    console.info("ASTRO PUSH: avatar media attempt", {
                        ...details, result: "redirect", status: response.status
                    });
                    continue;
                }
                if (!response.ok) {
                    console.info("ASTRO PUSH: avatar media attempt", {
                        ...details, result: "http_error", status: response.status
                    });
                    continue;
                }
                const mimeType = (response.headers.get("content-type") || "")
                    .split(";")[0].trim().toLowerCase();
                if (!["image/jpeg", "image/png", "image/webp"].includes(mimeType)) {
                    console.info("ASTRO PUSH: avatar media attempt", {
                        ...details, result: "unsupported_mime", status: response.status,
                        mimeType: mimeType || null
                    });
                    continue;
                }
                const declaredLengthHeader = response.headers.get("content-length");
                const declaredLength = declaredLengthHeader === null
                    ? null : Number(declaredLengthHeader);
                if (declaredLength !== null && Number.isFinite(declaredLength)
                    && declaredLength > 24 * 1024) {
                    console.info("ASTRO PUSH: avatar media attempt", {
                        ...details, result: "declared_too_large", mimeType,
                        byteCount: declaredLength
                    });
                    continue;
                }
                const bytes = await readBoundedBytes(response, 24 * 1024);
                if (!bytes) {
                    console.info("ASTRO PUSH: avatar media attempt", {
                        ...details, result: "body_too_large_or_unavailable", mimeType
                    });
                    continue;
                }
                if (bytes.length === 0) {
                    console.info("ASTRO PUSH: avatar media attempt", {
                        ...details, result: "empty_body", mimeType
                    });
                    continue;
                }
                console.info("ASTRO PUSH: avatar media attempt", {
                    ...details, result: "success", mimeType, byteCount: bytes.length
                });
                return { base64: bytesToBase64(bytes), mimeType };
            } catch (error) {
                console.info("ASTRO PUSH: avatar media attempt", {
                    ...details, result: "request_error",
                    reason: error instanceof Error ? error.name : "unknown"
                });
            }
        }
    }
    return null;
}

async function fetchCallerProfile(session) {
    let profile = {};
    try {
        profile = await matrixGet(session.homeserver, session.token,
            "profile/" + encodeURIComponent(session.userId));
    } catch (_) {
        try {
            const display = await matrixGet(session.homeserver, session.token,
                "profile/" + encodeURIComponent(session.userId) + "/displayname");
            profile.displayname = display.displayname;
        } catch (_) {}
    }
    const displayName = normalizeCallerDisplayName(profile.displayname, session.userId);
    const avatar = await fetchMxcAvatarThumbnail(profile.avatar_url, session.homeserver, session.token);
    return { displayName, avatar };
}

async function resolvePublicHomeserver(serverName) {
    const fallback = validateHomeserverUrl("https://" + serverName);
    if (!fallback) return null;
    try {
        const response = await fetch(new URL("/.well-known/matrix/client", fallback), {
            method: "GET",
            headers: { accept: "application/json" },
            redirect: "manual",
            signal: AbortSignal.timeout(MATRIX_REQUEST_TIMEOUT_MS)
        });
        if (response.ok && !(response.status >= 300 && response.status < 400)) {
            const data = JSON.parse(await readBoundedText(response, 64 * 1024));
            const delegated = data?.["m.homeserver"]?.base_url;
            const resolved = typeof delegated === "string"
                ? validateHomeserverUrl(delegated) : null;
            if (resolved) return resolved;
        }
    } catch (_) {}
    return fallback;
}

async function fetchPublicCallerAvatar(userId) {
    if (!validMatrixId(userId, "@")) {
        console.info("ASTRO PUSH: avatar profile lookup", { result: "invalid_user_id" });
        return null;
    }
    const separator = userId.lastIndexOf(":");
    if (separator < 2 || separator === userId.length - 1) {
        console.info("ASTRO PUSH: avatar profile lookup", { result: "invalid_server_name" });
        return null;
    }
    const serverName = userId.slice(separator + 1);
    const homeserver = await resolvePublicHomeserver(serverName);
    if (!homeserver) {
        console.info("ASTRO PUSH: avatar profile lookup", { result: "homeserver_unavailable" });
        return null;
    }
    try {
        const response = await fetch(new URL(
            "/_matrix/client/v3/profile/" + encodeURIComponent(userId),
            homeserver
        ), {
            method: "GET",
            headers: { accept: "application/json" },
            redirect: "manual",
            signal: AbortSignal.timeout(MATRIX_REQUEST_TIMEOUT_MS)
        });
        if (!response.ok || (response.status >= 300 && response.status < 400)) {
            console.info("ASTRO PUSH: avatar profile lookup", {
                result: "http_error", status: response.status
            });
            return null;
        }
        const text = await readBoundedText(response, 64 * 1024);
        const profile = JSON.parse(text);
        if (typeof profile.avatar_url !== "string" || !profile.avatar_url) {
            console.info("ASTRO PUSH: avatar profile lookup", { result: "no_avatar_uri" });
            return null;
        }
        const avatar = await fetchMxcAvatarThumbnail(profile.avatar_url, homeserver);
        console.info("ASTRO PUSH: avatar profile lookup", {
            result: avatar ? "thumbnail_ready" : "thumbnail_unavailable"
        });
        return avatar;
    } catch (error) {
        console.info("ASTRO PUSH: avatar profile lookup", {
            result: "request_error",
            reason: error instanceof Error ? error.name : "unknown"
        });
        return null;
    }
}

async function matrixGet(homeserver, accessToken, path) {
    const base = homeserver.toString().replace(/\/+$/, "");
    const response = await fetch(base + "/_matrix/client/v3/" + path, {
        method: "GET",
        headers: { authorization: "Bearer " + accessToken, accept: "application/json" },
        redirect: "manual",
        signal: AbortSignal.timeout(MATRIX_REQUEST_TIMEOUT_MS)
    });
    if (response.status >= 300 && response.status < 400) {
        throw new Error("Matrix homeserver redirects are not accepted");
    }
    if (!response.ok) throw new Error("Matrix homeserver rejected verification");
    const text = await readBoundedText(response, 1024 * 1024);
    try { return JSON.parse(text); } catch (_) { throw new Error("Invalid Matrix response"); }
}

function bearerToken(request) {
    const header = request.headers.get("authorization") || "";
    const match = /^Bearer ([^\s]{1,4096})$/.exec(header);
    return match ? match[1] : null;
}

async function authenticatedMatrixSession(request, body) {
    const token = bearerToken(request);
    const homeserver = validateHomeserverUrl(body && body.homeserver);
    if (!token || !homeserver) return null;
    const whoami = await matrixGet(homeserver, token, "account/whoami");
    if (!validMatrixId(whoami.user_id, "@")
        || typeof whoami.device_id !== "string"
        || !/^[A-Za-z0-9._=-]{1,255}$/.test(whoami.device_id)) {
        return null;
    }
    return { token, homeserver, userId: whoami.user_id, deviceId: whoami.device_id };
}

async function registrationKey(env) {
    if (!env.CALL_REGISTRATION_SECRET || env.CALL_REGISTRATION_SECRET.length < 32) {
        throw new Error("Call registration encryption is not configured");
    }
    const digest = await crypto.subtle.digest(
        "SHA-256", new TextEncoder().encode(env.CALL_REGISTRATION_SECRET)
    );
    return crypto.subtle.importKey("raw", digest, "AES-GCM", false, ["encrypt", "decrypt"]);
}

async function encryptRegistration(env, value) {
    const key = await registrationKey(env);
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const encrypted = await crypto.subtle.encrypt(
        { name: "AES-GCM", iv }, key, new TextEncoder().encode(JSON.stringify(value))
    );
    return JSON.stringify({
        iv: Array.from(iv),
        data: Array.from(new Uint8Array(encrypted))
    });
}

async function decryptRegistration(env, value) {
    const key = await registrationKey(env);
    const stored = JSON.parse(value);
    const plain = await crypto.subtle.decrypt(
        { name: "AES-GCM", iv: new Uint8Array(stored.iv) },
        key, new Uint8Array(stored.data)
    );
    return JSON.parse(new TextDecoder().decode(plain));
}

export function normalizeCallerDisplayName(value, userId) {
    const cleaned = typeof value === "string"
        ? value.replace(/[\x00-\x1f\x7f]/g, " ").replace(/\s+/g, " ").trim().slice(0, 80)
        : "";
    return cleaned || userId;
}

async function fetchCallerDisplayName(session) {
    const profile = await fetchCallerProfile(session);
    return profile.displayName;
}

function registrationPrefix(userId) {
    return CALL_REGISTRATION_PREFIX + encodeURIComponent(userId) + ":";
}

function registrationId(userId, deviceId) {
    return registrationPrefix(userId) + encodeURIComponent(deviceId);
}

async function pushTokenLookupKey(pushToken) {
    const digest = await crypto.subtle.digest(
        "SHA-256", new TextEncoder().encode(pushToken)
    );
    const hex = Array.from(new Uint8Array(digest),
        (byte) => byte.toString(16).padStart(2, "0")).join("");
    return "call-push-token:" + hex;
}

// Resolve a standard Matrix push-gateway device to the authenticated Astro
// registration created by /v1/call/register. The raw push token is never used
// as a KV key; the mapping is encrypted and expires with the registration.
async function resolveRegisteredPushDevice(env, pushToken) {
    if (typeof pushToken !== "string" || !pushToken) return null;
    const key = await pushTokenLookupKey(pushToken);
    const ciphertext = await env.ASTRO_PUSH_DEDUP.get(key);
    if (!ciphertext) return null;
    try {
        const mapping = await decryptRegistration(env, ciphertext);
        if (typeof mapping.registration_id !== "string"
            || typeof mapping.user_id !== "string"
            || typeof mapping.device_id !== "string"
            || mapping.push_token !== pushToken
            || mapping.app_id !== ASTRO_APP_ID) return null;
        return mapping;
    } catch (_) {
        await env.ASTRO_PUSH_DEDUP.delete(key);
        return null;
    }
}

function roomAvatarKey(registrationId, roomId) {
    return "room-avatar:" + encodeURIComponent(registrationId)
        + ":" + encodeURIComponent(roomId);
}

async function verifyRingEvent(session, body) {
    const roomId = body.room_id;
    const eventId = body.event_id;
    const membershipEventId = body.membership_event_id;
    if (!validMatrixId(roomId, "!") || !validMatrixId(eventId, "$")
        || !validMatrixId(membershipEventId, "$")) return null;

    const [ring, membership, joined] = await Promise.all([
        matrixGet(session.homeserver, session.token,
            "rooms/" + encodeURIComponent(roomId) + "/event/" + encodeURIComponent(eventId)),
        matrixGet(session.homeserver, session.token,
            "rooms/" + encodeURIComponent(roomId) + "/event/" + encodeURIComponent(membershipEventId)),
        matrixGet(session.homeserver, session.token,
            "rooms/" + encodeURIComponent(roomId) + "/joined_members")
    ]);

    const content = ring.content || {};
    const now = Date.now();
    const senderTsOffset = Number.isSafeInteger(content.sender_ts)
        && Number.isSafeInteger(ring.origin_server_ts)
        ? Math.abs(content.sender_ts - ring.origin_server_ts) : Number.POSITIVE_INFINITY;
    const ringStartTs = senderTsOffset > 20000
        ? ring.origin_server_ts : content.sender_ts;
    const ringExpiresAtMs = ringStartTs + content.lifetime;

    if (ring.event_id !== eventId
        || ring.type !== "org.matrix.msc4075.rtc.notification"
        || ring.sender !== session.userId
        || content.notification_type !== "ring"
        || !Number.isSafeInteger(content.sender_ts)
        || !Number.isSafeInteger(ring.origin_server_ts)
        || ring.origin_server_ts > now + 20000
        || (ring.room_id && ring.room_id !== roomId)
        || !Number.isSafeInteger(content.lifetime)
        || content.lifetime <= 0
        || content.lifetime > 120000
        || ringExpiresAtMs <= now
        || !content["m.relates_to"]
        || content["m.relates_to"].rel_type !== "m.reference"
        || content["m.relates_to"].event_id !== membershipEventId
        || !Array.isArray(content["m.mentions"]?.user_ids)
        || content["m.mentions"].user_ids.length > MAX_CALL_RECIPIENTS) {
        return null;
    }

    const memberContent = membership.content || {};
    const stateKey = membership.state_key;
    if (membership.event_id !== membershipEventId
        || membership.type !== "org.matrix.msc3401.call.member"
        || membership.sender !== session.userId
        || typeof stateKey !== "string"
        || memberContent.device_id !== session.deviceId
        || (stateKey !== "_" + session.userId + "_" + session.deviceId + "_m.call"
            && stateKey !== session.userId + "_" + session.deviceId + "_m.call")
        || memberContent.application !== "m.call"
        || memberContent.scope !== "m.room"
        || !Number.isSafeInteger(membership.origin_server_ts)
        || !Number.isSafeInteger(memberContent.expires)
        || memberContent.expires <= 0
        || membership.origin_server_ts + memberContent.expires <= Date.now()) {
        return null;
    }

    // A historical membership event is insufficient: ensure it is still the
    // current state event for this caller/device membership key.
    const currentMembership = await matrixGet(
        session.homeserver,
        session.token,
        "rooms/" + encodeURIComponent(roomId) + "/state/"
            + encodeURIComponent("org.matrix.msc3401.call.member") + "/"
            + encodeURIComponent(stateKey)
    );
    if (currentMembership.event_id !== membershipEventId
        || currentMembership.type !== "org.matrix.msc3401.call.member"
        || currentMembership.sender !== session.userId) {
        return null;
    }

    const joinedIds = new Set(Object.keys(joined.joined || {}));
    if (!joinedIds.has(session.userId)) return null;
    const recipients = [...new Set(content["m.mentions"].user_ids)]
        .filter((userId) => validMatrixId(userId, "@")
            && userId !== session.userId && joinedIds.has(userId));
    if (recipients.length === 0) return null;

    return {
        roomId,
        eventId,
        sender: session.userId,
        recipients,
        callIntent: content["m.call.intent"] === "video" ? "video" : "audio",
        expiresAtMs: ringExpiresAtMs
    };
}

async function claimCall(env, userId, eventId, roomId) {
    if (!env.CALL_GUARD) throw new Error("Call rate limiter is not configured");
    const id = env.CALL_GUARD.idFromName(userId);
    const stub = env.CALL_GUARD.get(id);
    const response = await stub.fetch("https://call-guard/claim", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ event_id: eventId, room_id: roomId, now: Date.now() })
    });
    if (!response.ok) throw new Error("Call rate limiter unavailable");
    return response.json();
}

async function claimRegistration(env, userId) {
    if (!env.CALL_GUARD) throw new Error("Call rate limiter is not configured");
    const stub = env.CALL_GUARD.get(env.CALL_GUARD.idFromName(userId));
    const response = await stub.fetch("https://call-guard/register", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ registration: true })
    });
    return response.status !== 429 && response.ok;
}

async function registerCallDevice(request, env, body) {
    const session = await authenticatedMatrixSession(request, body);
    if (!session || typeof body.push_token !== "string"
        || body.push_token.length < 8 || body.push_token.length > 4096) {
        return jsonResponse({ error: "Invalid authenticated registration" }, 401);
    }
    if (!await claimRegistration(env, session.userId)) {
        return jsonResponse({ error: "Registration rate limit exceeded" }, 429);
    }
    const privacy = ["private", "sender_room", "full_message"].includes(body.privacy_level)
        ? body.privacy_level : "sender_room";
    const prefix = registrationPrefix(session.userId);
    const id = registrationId(session.userId, session.deviceId);
    const existing = await env.ASTRO_PUSH_DEDUP.list({ prefix });
    if (!existing.keys.some((key) => key.name === id)
        && existing.keys.length >= MAX_CALL_DEVICES_PER_USER) {
        return jsonResponse({ error: "Device registration limit reached" }, 429);
    }
    const encrypted = await encryptRegistration(env, {
        user_id: session.userId,
        device_id: session.deviceId,
        push_token: body.push_token,
        privacy_level: privacy,
        show_caller_name: body.show_caller_name !== false,
        app_id: ASTRO_APP_ID
    });
    await env.ASTRO_PUSH_DEDUP.put(id, encrypted, {
        expirationTtl: CALL_REGISTRATION_TTL_SECONDS
    });
    const pushLookup = await encryptRegistration(env, {
        registration_id: id,
        user_id: session.userId,
        device_id: session.deviceId,
        push_token: body.push_token,
        app_id: ASTRO_APP_ID
    });
    await env.ASTRO_PUSH_DEDUP.put(await pushTokenLookupKey(body.push_token), pushLookup, {
        expirationTtl: CALL_REGISTRATION_TTL_SECONDS
    });
    return jsonResponse({ registered: true });
}

async function unregisterCallDevice(request, env, body) {
    const session = await authenticatedMatrixSession(request, body);
    if (!session) return jsonResponse({ error: "Authentication failed" }, 401);
    const id = registrationId(session.userId, session.deviceId);
    const ciphertext = await env.ASTRO_PUSH_DEDUP.get(id);
    if (ciphertext) {
        try {
            const registration = await decryptRegistration(env, ciphertext);
            if (typeof registration.push_token === "string") {
                await env.ASTRO_PUSH_DEDUP.delete(
                    await pushTokenLookupKey(registration.push_token)
                );
            }
        } catch (_) {}
    }
    await env.ASTRO_PUSH_DEDUP.delete(id);
    return jsonResponse({ unregistered: true });
}

async function notifyCallDevices(request, env, body) {
    const session = await authenticatedMatrixSession(request, body);
    if (!session) return jsonResponse({ error: "Authentication failed" }, 401);
    const ring = await verifyRingEvent(session, body);
    if (!ring) return jsonResponse({ error: "Ring event verification failed" }, 403);
    const claim = await claimCall(env, session.userId, ring.eventId, ring.roomId);
    if (!claim.allowed) {
        return jsonResponse({ accepted: true, duplicate: Boolean(claim.duplicate) });
    }

    let forwarded = 0;
    let callerProfilePromise = null;
    for (const userId of ring.recipients) {
        if (forwarded >= MAX_CALL_DELIVERIES) break;
        const listed = await env.ASTRO_PUSH_DEDUP.list({
            prefix: registrationPrefix(userId),
            limit: MAX_CALL_DEVICES_PER_USER
        });
        for (const entry of listed.keys) {
            if (forwarded >= MAX_CALL_DELIVERIES) break;
            const ciphertext = await env.ASTRO_PUSH_DEDUP.get(entry.name);
            if (!ciphertext) continue;
            let device;
            try { device = await decryptRegistration(env, ciphertext); }
            catch (_) {
                await env.ASTRO_PUSH_DEDUP.delete(entry.name);
                continue;
            }
            if (device.user_id !== userId || device.app_id !== ASTRO_APP_ID
                || typeof device.push_token !== "string" || !device.push_token) continue;

            const dedupKey = await pushDedupKey(device.push_token, ring.eventId);
            if (await isDuplicate(env, dedupKey)) continue;

            const showCallerName = device.show_caller_name !== false;
            const callerProfile = showCallerName
                ? await (callerProfilePromise || (callerProfilePromise = fetchCallerProfile(session)))
                : null;
            const callerName = callerProfile ? callerProfile.displayName : "";
            console.info("ASTRO CALL: caller avatar lookup", {
                attempted: showCallerName,
                available: Boolean(callerProfile && callerProfile.avatar),
                byteCount: callerProfile && callerProfile.avatar
                    ? Math.floor(callerProfile.avatar.base64.length * 3 / 4) : 0,
                mimeType: callerProfile && callerProfile.avatar
                    ? callerProfile.avatar.mimeType : null
            });
            const showCallerAvatar = showCallerName && device.privacy_level !== "private";
            const intent = ring.callIntent === "video" ? "video" : "voice";
            const tag = "astro-call-" + ring.eventId;
            const data = {
                kind: "incoming_call",
                room_id: ring.roomId,
                event_id: ring.eventId,
                expires_at_ms: ring.expiresAtMs,
                ...(showCallerName ? { caller_name: callerName } : {}),
                tag
            };
            const payload = {
                appid: ASTRO_APP_ID,
                token: device.push_token,
                expire_on: new Date(ring.expiresAtMs).toISOString(),
                replace_tag: tag,
                data: {
                    tag,
                    message: data,
                    notification: {
                        tag,
                        sound: true,
                        card: {
                            summary: showCallerName ? callerName + " is calling"
                                : "Incoming " + intent + " call",
                            body: showCallerName
                                ? (intent.charAt(0).toUpperCase() + intent.slice(1) + " call from " + callerName)
                                : "Someone is calling you",
                            popup: true,
                            persist: true,
                            timestamp: Math.floor(Date.now() / 1000),
                            actions: buildCallJoinActionUrls(ring.roomId, ring.eventId, tag),
                            ...(showCallerAvatar && callerProfile && callerProfile.avatar ? {
                                avatar_base64: callerProfile.avatar.base64,
                                avatar_mime_type: callerProfile.avatar.mimeType
                            } : {})
                        }
                    }
                }
            };
            const response = await fetch(UBUNTU_PUSH_URL, {
                method: "POST",
                headers: { "content-type": "application/json" },
                body: JSON.stringify(payload),
                signal: AbortSignal.timeout(MATRIX_REQUEST_TIMEOUT_MS)
            });
            if (!response.ok) throw new Error("Ubuntu Push delivery failed");
            await rememberDelivery(env, dedupKey);
            forwarded += 1;
        }
    }
    return jsonResponse({ accepted: true, forwarded });
}

export class CallGuard {
    constructor(state) { this.state = state; }
    async fetch(request) {
        const path = new URL(request.url).pathname;
        if (request.method !== "POST" || (path !== "/claim" && path !== "/register")) {
            return jsonResponse({ error: "Not found" }, 404);
        }
        let body;
        try { body = await request.json(); } catch (_) { return jsonResponse({ error: "Bad JSON" }, 400); }
        if (path === "/register" && body.registration === true) {
            return this.state.storage.transaction(async (txn) => {
                const now = Date.now();
                const state = await txn.get("guard") || {
                    events: [], requests: [], roomRequests: [], registrationRequests: []
                };
                state.registrationRequests = (state.registrationRequests || [])
                    .filter((time) => time > now - 600000);
                if (state.registrationRequests.length >= 5) {
                    await txn.put("guard", state);
                    return jsonResponse({ rate_limited: true }, 429);
                }
                state.registrationRequests.push(now);
                await txn.put("guard", state);
                return jsonResponse({ allowed: true });
            });
        }
        if (path !== "/claim"
            || typeof body.event_id !== "string" || body.event_id.length > 255
            || typeof body.room_id !== "string" || body.room_id.length > 255) {
            return jsonResponse({ error: "Bad event or room ID" }, 400);
        }
        return this.state.storage.transaction(async (txn) => {
            const now = Date.now();
            const state = await txn.get("guard") || {
                events: [], requests: [], roomRequests: [], registrationRequests: []
            };
            state.events = state.events.filter((entry) => entry.expires > now);
            state.requests = state.requests.filter((time) => time > now - 60000);
            state.roomRequests = state.roomRequests.filter((entry) => entry.time > now - 60000);
            if (state.events.some((entry) => entry.id === body.event_id)) {
                await txn.put("guard", state);
                return jsonResponse({ allowed: false, duplicate: true });
            }
            const roomRequestCount = state.roomRequests
                .filter((entry) => entry.room_id === body.room_id).length;
            if (state.requests.length >= 8 || roomRequestCount >= 4) {
                await txn.put("guard", state);
                return jsonResponse({ allowed: false, duplicate: false, rate_limited: true }, 429);
            }
            state.requests.push(now);
            state.roomRequests.push({ room_id: body.room_id, time: now });
            state.events.push({ id: body.event_id, expires: now + 120000 });
            await txn.put("guard", state);
            return jsonResponse({ allowed: true, duplicate: false });
        });
    }
}

export default {
    async fetch(request, env) {
        const url = new URL(request.url);

        if (request.method === "GET" && url.pathname === "/__diagnostics") {
            return jsonResponse({
                status: "logging_only",
                message: "Detailed diagnostics are available in Cloudflare Worker logs. KV stores push deduplication keys and encrypted call-device registrations; Durable Objects enforce call rate limits."
            });
        }

        if (request.method === "GET" && url.pathname === "/") {
            return jsonResponse({
                service: "Astro Push Gateway",
                status: "online",
                matrix_endpoint: MATRIX_PATH,
                ubuntu_push_endpoint: UBUNTU_PUSH_URL
            });
        }

        if (url.pathname === "/v1/call/register" && request.method === "POST") {
            let body;
            try { body = await readJsonBody(request); } catch (_) {
                return jsonResponse({ error: "Invalid or oversized JSON body" }, 400);
            }
            try { return await registerCallDevice(request, env, body); }
            catch (error) {
                console.error("ASTRO CALL: registration failed", { reason: String(error).slice(0, 160) });
                return jsonResponse({ error: "Registration failed" }, 502);
            }
        }

        if (url.pathname === "/v1/call/register" && request.method === "DELETE") {
            let body;
            try { body = await readJsonBody(request); } catch (_) {
                return jsonResponse({ error: "Invalid or oversized JSON body" }, 400);
            }
            try { return await unregisterCallDevice(request, env, body); }
            catch (error) {
                console.error("ASTRO CALL: unregistration failed", { reason: String(error).slice(0, 160) });
                return jsonResponse({ error: "Unregistration failed" }, 502);
            }
        }

        if (url.pathname === "/v1/room/avatar" && request.method === "PUT") {
            let body;
            try { body = await readJsonBody(request, 8192); } catch (_) {
                return jsonResponse({ error: "Invalid or oversized JSON body" }, 400);
            }
            try {
                const session = await authenticatedMatrixSession(request, body);
                if (!session || !validMatrixId(body.room_id, "!")
                    || (body.avatar_url !== null && body.avatar_url !== undefined
                        && (typeof body.avatar_url !== "string" || !parseMxcUri(body.avatar_url)))) {
                    return jsonResponse({ error: "Invalid authenticated room avatar request" }, 400);
                }
                const id = registrationId(session.userId, session.deviceId);
                const registrationValue = await env.ASTRO_PUSH_DEDUP.get(id);
                if (!registrationValue) return jsonResponse({ error: "Push device is not registered" }, 404);
                const registration = await decryptRegistration(env, registrationValue);
                if (registration.app_id !== ASTRO_APP_ID) {
                    return jsonResponse({ error: "Invalid push registration" }, 403);
                }
                const avatarKey = roomAvatarKey(id, body.room_id);
                if (!body.avatar_url) {
                    await env.ASTRO_PUSH_DEDUP.delete(avatarKey);
                    return jsonResponse({ synced: true, removed: true });
                }
                const joined = await matrixGet(session.homeserver, session.token,
                    "rooms/" + encodeURIComponent(body.room_id) + "/joined_members");
                if (!joined.joined || !joined.joined[session.userId]) {
                    return jsonResponse({ error: "Device is not joined to this room" }, 403);
                }
                const avatar = await fetchMxcAvatarThumbnail(
                    body.avatar_url, session.homeserver, session.token
                );
                if (!avatar || typeof avatar.base64 !== "string"
                    || avatar.base64.length > 90000
                    || !/^image\\/(png|jpeg|webp)$/.test(avatar.mimeType)) {
                    return jsonResponse({ error: "Could not retrieve a supported room thumbnail" }, 502);
                }
                await env.ASTRO_PUSH_DEDUP.put(avatarKey, JSON.stringify(avatar), {
                    expirationTtl: CALL_REGISTRATION_TTL_SECONDS
                });
                return jsonResponse({ synced: true });
            } catch (error) {
                console.error("ASTRO PUSH: room avatar sync failed", { reason: String(error).slice(0, 160) });
                return jsonResponse({ error: "Room avatar sync failed" }, 502);
            }
        }

        if (url.pathname === "/v1/call/notify" && request.method === "POST") {
            let body;
            try { body = await readJsonBody(request); } catch (_) {
                return jsonResponse({ error: "Invalid or oversized JSON body" }, 400);
            }
            try { return await notifyCallDevices(request, env, body); }
            catch (error) {
                console.error("ASTRO CALL: notification relay failed", { reason: String(error).slice(0, 160) });
                return jsonResponse({ error: "Call notification relay failed" }, 502);
            }
        }

        if (request.method !== "POST" || url.pathname !== MATRIX_PATH) {
            return jsonResponse({ errcode: "M_UNRECOGNIZED", error: "Unknown endpoint" }, 404);
        }

        let body;
        try {
            body = await request.json();
        } catch (_) {
            return jsonResponse({ errcode: "M_BAD_JSON", error: "Invalid JSON body" }, 400);
        }

        const notification = body && body.notification;
        if (!notification || !Array.isArray(notification.devices)) {
            return jsonResponse({ errcode: "M_BAD_JSON", error: "Missing notification.devices array" }, 400);
        }

        const eventId = safeString(notification.event_id);
        const roomId = safeString(notification.room_id);
        const eventType = safeString(notification.type,
            safeString(notification.event_type, safeString(notification.event?.type)));
        const eventContent = notification.content || {};
        // Only user-facing message events and validated call hints may reach
        // Ubuntu Push. Matrix room state/unknown events otherwise become
        // misleading generic "[room] check Astro" notifications.
        if (!isSupportedUserNotification(notification)) {
            console.info("ASTRO PUSH: skipped non-message room event", { eventType });
            return jsonResponse({ rejected: [] });
        }
        // Call signalling and lifecycle events belong in the timeline, not
        // in the notification shade. Only validated incoming rings and active
        // MatrixRTC memberships are eligible for call notifications.
        if (isCallLifecycleNotification(notification)) {
            if (eventType === "org.matrix.msc3401.call.member") {
                const rtcEvent = notification.event || {};
                const rtcContent = notification.content || rtcEvent.content || {};
                const rtcSender = safeString(notification.sender, safeString(rtcEvent.sender));
                const rtcDeviceId = safeString(rtcContent.device_id);
                const rtcStateKey = safeString(notification.state_key, safeString(rtcEvent.state_key));
                const suppliedTimestamp = rtcEvent.origin_server_ts ?? notification.origin_server_ts;
                const rtcTimestamp = suppliedTimestamp === undefined || suppliedTimestamp === null
                    ? Date.now() : Number(suppliedTimestamp);
                const rtcExpires = Number(rtcContent.expires);
                const expectedStateKey = "_" + rtcSender + "_" + rtcDeviceId + "_m.call";
                console.info("ASTRO PUSH: rejected MatrixRTC membership validation", {
                    hasValidSender: validMatrixId(rtcSender, "@"),
                    hasDeviceId: Boolean(rtcDeviceId),
                    hasApplication: rtcContent.application === "m.call",
                    hasScope: rtcContent.scope === "m.room",
                    hasValidExpiry: Number.isSafeInteger(rtcExpires)
                        && rtcExpires > 0 && rtcExpires <= 24 * 60 * 60 * 1000,
                    hasValidTimestamp: Number.isSafeInteger(rtcTimestamp),
                    timestampInFuture: rtcTimestamp > Date.now() + 20000,
                    isNotExpired: Number.isSafeInteger(rtcTimestamp)
                        && Number.isSafeInteger(rtcExpires)
                        && rtcTimestamp + rtcExpires > Date.now(),
                    stateKeyProvided: Boolean(rtcStateKey),
                    stateKeyValid: !rtcStateKey || (Boolean(rtcDeviceId)
                        && (rtcStateKey === expectedStateKey
                            || rtcStateKey === rtcSender + "_" + rtcDeviceId + "_m.call")),
                    notificationContentKeys: Object.keys(notification.content || {}),
                    eventContentKeys: Object.keys(rtcEvent.content || {})
                });
            } else {
                console.info("ASTRO PUSH: skipped call lifecycle notification", { eventType });
            }
            return jsonResponse({ rejected: [] });
        }
        const call = getCallDetails(notification);
        const isCall = Boolean(call);
        const rtcCall = isCall ? null : getRtcMembershipDetails(notification);
        const isRtcMembershipEvent = eventType === "org.matrix.msc3401.call.member";
        const rtcContent = notification.content || notification.event?.content || {};
        const rtcStateKey = safeString(notification.state_key, safeString(notification.event?.state_key));
        const rtcSender = safeString(notification.sender, safeString(notification.event?.sender));
        const rtcTimestampValue = notification.event?.origin_server_ts ?? notification.origin_server_ts;
        const rtcTimestamp = rtcTimestampValue === undefined || rtcTimestampValue === null
            ? Date.now() : Number(rtcTimestampValue);
        const rtcExpires = Number(rtcContent.expires);
        const rtcHasStateKey = Boolean(rtcStateKey);
        const rtcHasTimestamp = rtcTimestampValue !== undefined && rtcTimestampValue !== null;
        const rtcValidation = isRtcMembershipEvent ? {
            accepted: Boolean(rtcCall),
            hasValidSender: validMatrixId(rtcSender, "@"),
            hasDeviceId: Boolean(safeString(rtcContent.device_id)),
            stateKeyProvided: rtcHasStateKey,
            stateKeyValid: !rtcHasStateKey || Boolean(rtcSender && rtcContent.device_id
                && (rtcStateKey === "_" + rtcSender + "_" + rtcContent.device_id + "_m.call"
                    || rtcStateKey === rtcSender + "_" + rtcContent.device_id + "_m.call")),
            hasApplication: rtcContent.application === "m.call",
            hasScope: rtcContent.scope === "m.room",
            timestampProvided: rtcHasTimestamp,
            hasValidTimestamp: Number.isSafeInteger(rtcTimestamp),
            hasValidExpiry: Number.isSafeInteger(rtcExpires) && rtcExpires > 0
                && rtcExpires <= 24 * 60 * 60 * 1000,
            isNotExpired: Number.isSafeInteger(rtcTimestamp) && Number.isSafeInteger(rtcExpires)
                && rtcTimestamp + rtcExpires > Date.now()
        } : undefined;
        const matchingDevices = notification.devices.filter((device) => device
            && device.app_id === ASTRO_APP_ID
            && safeString(device.pushkey));

        console.info("ASTRO PUSH: request received", {
            deviceCount: notification.devices.length,
            matchingDeviceCount: matchingDevices.length,
            notificationKind: isCall ? "call"
                : rtcCall ? "rtc_call"
                : isRtcMembershipEvent ? "rtc_membership_unverified"
                : eventType === "m.room.encrypted" ? "encrypted_activity" : "message",
            eventType: safeString(notification.type, "unknown"),
            hasNotificationType: Boolean(notification.content && notification.content.notification_type),
            hasEventId: Boolean(eventId),
            hasRoomId: Boolean(roomId),
            avatarEligibleDeviceCount: matchingDevices.filter((device) =>
                safeString(device.data && device.data.privacy_level, "sender_room") !== "private").length,
            avatarPrivacyLevels: matchingDevices.map((device) =>
                safeString(device.data && device.data.privacy_level, "sender_room")),
            ...(rtcValidation ? { rtcValidation } : {})
        });

        if (!eventId || !roomId) {
            console.warn("ASTRO PUSH: skipped request because event or room ID is missing");
            return jsonResponse({ rejected: [] });
        }

        if (isCall && call.expiresAtMs <= Date.now()) {
            console.info("ASTRO PUSH: skipped expired call notification");
            return jsonResponse({ rejected: [] });
        }

        if (matchingDevices.length === 0) {
            console.warn("ASTRO PUSH: no devices matched app ID " + ASTRO_APP_ID);
        }

        let duplicateCount = 0;
        let forwardedCount = 0;
        const upstreamStatuses = [];
        const rejected = [];
        let callerAvatar = null;
        const avatarEligibleDevices = matchingDevices.filter((device) =>
            safeString(device.data && device.data.privacy_level, "sender_room") !== "private");
        console.info("ASTRO PUSH: avatar eligibility", {
            notificationKind: isCall ? "call" : rtcCall ? "rtc_call" : "other",
            matchingDeviceCount: matchingDevices.length,
            eligibleDeviceCount: avatarEligibleDevices.length,
            privacyLevels: matchingDevices.map((device) =>
                safeString(device.data && device.data.privacy_level, "sender_room"))
        });
        // Standard push-gateway requests do not carry a Matrix access token.
        // The device-side helper resolves a previously cached 32x32 avatar instead.

        const deliveries = matchingDevices.map(async (device) => {
                const privacyLevel = safeString(
                    device.data && device.data.privacy_level,
                    "sender_room"
                );
                const data = buildPushData(notification, isCall, call, rtcCall, privacyLevel, callerAvatar);
                // Resolve this pushkey to the device authenticated during
                // registration. This is the device-scoped namespace used by
                // room-avatar synchronisation and delivery lookup.
                const registeredDevice = await resolveRegisteredPushDevice(env, device.pushkey);
                if (registeredDevice && !isCall && !rtcCall && privacyLevel !== "private") {
                    const avatarKey = roomAvatarKey(registeredDevice.registration_id, roomId);
                    const roomAvatarValue = await env.ASTRO_PUSH_DEDUP.get(avatarKey);
                    if (roomAvatarValue) {
                        try {
                            const roomAvatar = JSON.parse(roomAvatarValue);
                            if (typeof roomAvatar.base64 === "string"
                                && roomAvatar.base64.length <= 90000
                                && typeof roomAvatar.mimeType === "string"
                                && /^image\\/(png|jpeg|webp)$/.test(roomAvatar.mimeType)) {
                                data.notification.card.avatar_base64 = roomAvatar.base64;
                                data.notification.card.avatar_mime_type = roomAvatar.mimeType;
                            }
                        } catch (_) {
                            // A malformed cached image must not block a push.
                        }
                    }
                }
                // Membership state is periodically renewed with a new event
                // ID. Deduplicate by stable room/sender/device identity so
                // renewals update the call card without repeatedly popping it.
                const dedupEventId = rtcCall
                    ? (stableRtcCallTag(notification) || eventId)
                    : eventId;
                const key = await pushDedupKey(device.pushkey, dedupEventId);

                if (await isDuplicate(env, key)) {
                    duplicateCount += 1;
                    console.info("ASTRO PUSH: skipped duplicate delivery");
                    return;
                }

                const expiresAt = isCall
                    ? call.expiresAtMs
                    : rtcCall
                        ? rtcCall.expiresAtMs
                        : Date.now() + DEFAULT_MESSAGE_TTL_SECONDS * 1000;

                let stage = "ubuntu_push";
                try {
                    const upstreamStatus = await forwardToUbuntu(device, data, expiresAt);
                    stage = "dedup_kv";
                    await rememberDelivery(env, key, rtcCall
                        ? RTC_MEMBERSHIP_DEDUP_TTL_SECONDS : CALL_DEDUP_TTL_SECONDS);
                    forwardedCount += 1;
                    upstreamStatuses.push(upstreamStatus);
                    console.info("ASTRO PUSH: forwarded notification to Ubuntu Push", {
                        upstreamStatus
                    });
                } catch (error) {
                    const reason = error instanceof Error ? error.message : "Unknown error";
                    console.error("ASTRO PUSH: delivery failed", {
                        stage,
                        reason: reason.slice(0, 320)
                    });
                    // A transient upstream/KV error must be retried by the
                    // homeserver; do not incorrectly reject a valid token.
                    throw new Error(stage + ": " + reason.slice(0, 320));
                }
            });

        try {
            await Promise.all(deliveries);
        } catch (error) {
            const reason = error instanceof Error ? error.message : "Unknown delivery error";
            const diagnostic = {
                status: "failed",
                notificationKind: isCall ? "call" : rtcCall ? "rtc_call" : (eventType === "org.matrix.msc3401.call.member" ? "rtc_membership" : eventType === "m.room.encrypted" ? "encrypted_activity" : "message"),
                eventType: safeString(notification.type, "unknown"),
                stage: reason.split(":")[0],
                matchingDeviceCount: matchingDevices.length,
                forwardedCount,
                duplicateCount,
                reason: reason.slice(0, 360),
                timestamp: new Date().toISOString()
            };
            console.error("ASTRO PUSH: request failed", diagnostic);
            return jsonResponse({
                errcode: "M_PUSH_GATEWAY_ERROR",
                error: "Push delivery failed",
                diagnostic: reason.slice(0, 360)
            }, 502);
        }

        const diagnostic = {
            status: "success",
            notificationKind: isCall ? "call" : rtcCall ? "rtc_call" : (eventType === "org.matrix.msc3401.call.member" ? "rtc_membership" : eventType === "m.room.encrypted" ? "encrypted_activity" : "message"),
            eventType: safeString(notification.type, "unknown"),
            matchingDeviceCount: matchingDevices.length,
            forwardedCount,
            duplicateCount,
            upstreamStatuses,
            timestamp: new Date().toISOString()
        };
        console.info("ASTRO PUSH: request completed", diagnostic);
        return jsonResponse({ rejected });
    }
};

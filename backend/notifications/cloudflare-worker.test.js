import test from "node:test";
import assert from "node:assert/strict";
import { buildCallJoinActionUrls, buildPushData, getCallDetails, getRtcMembershipDetails, isCallLifecycleNotification, isSupportedUserNotification, normalizeCallerDisplayName, parseMxcUri, stableRtcCallTag, validateHomeserverUrl } from "./cloudflare-worker.js";

const now = Date.now();

function rtcMembership(overrides = {}) {
    const sender = "@alice:example.org";
    const deviceId = "DEVICE123";
    return {
        type: "org.matrix.msc3401.call.member",
        sender,
        state_key: "_" + sender + "_" + deviceId + "_m.call",
        event: {
            type: "org.matrix.msc3401.call.member",
            sender,
            state_key: "_" + sender + "_" + deviceId + "_m.call",
            origin_server_ts: now,
            content: {
                application: "m.call",
                scope: "m.room",
                device_id: deviceId,
                expires: 60000,
                "m.call.intent": "video",
                ...overrides
            }
        }
    };
}

test("parses safe Matrix avatar MXC URIs and rejects unsafe media hosts", () => {
    assert.deepEqual(parseMxcUri("mxc://matrix.example.org/AbC123"), {
        serverName: "matrix.example.org",
        mediaId: "AbC123"
    });
    assert.equal(parseMxcUri("https://matrix.example.org/avatar.png"), null);
    assert.equal(parseMxcUri("mxc://127.0.0.1/private"), null);
    assert.equal(parseMxcUri("mxc://matrix.example.org/a/b"), null);
});

test("call notification avatars are included only when privacy permits", () => {
    const notification = {
        type: "org.matrix.msc4075.rtc.notification",
        event_id: "$ring:example.org",
        room_id: "!room:example.org",
        sender: "@alice:example.org",
        content: {}
    };
    const call = { callIntent: "audio", expiresAtMs: Date.now() + 30000 };
    const avatar = { base64: "aGVsbG8=", mimeType: "image/jpeg" };
    const visible = buildPushData(notification, true, call, null, "sender_room", avatar);
    assert.equal(visible.notification.card.avatar_base64, "aGVsbG8=");
    assert.equal(visible.notification.card.avatar_mime_type, "image/jpeg");
    const hidden = buildPushData(notification, true, call, null, "private", avatar);
    assert.equal("avatar_base64" in hidden.notification.card, false);

    const membership = rtcMembership();
    membership.room_id = "!room:example.org";
    membership.event_id = "$membership:example.org";
    const rtcDetails = getRtcMembershipDetails(membership);
    const rtcVisible = buildPushData(
        membership, false, null, rtcDetails, "sender_room", avatar
    );
    assert.equal(rtcVisible.notification.card.avatar_base64, "aGVsbG8=");
    assert.equal(rtcVisible.message.sender_user_id, "@alice:example.org");
});

test("ordinary message push data honours all privacy levels", () => {
    const notification = {
        type: "m.room.message",
        event_id: "$message:example.org",
        room_id: "!room:example.org",
        sender: "@alice:example.org",
        sender_display_name: "Alice",
        room_name: "Private room",
        content: { body: "Secret message text" }
    };

    const privateData = buildPushData(notification, false, null, null, "private");
    assert.equal(privateData.notification.card.summary, "Astro");
    assert.equal(privateData.notification.card.body, "You have a new message");
    assert.equal("sender" in privateData.message, false);
    assert.equal("sender_user_id" in privateData.message, false);
    assert.equal("room_name" in privateData.message, false);
    assert.equal(privateData.message.body, "You have a new message");

    const senderRoomData = buildPushData(notification, false, null, null, "sender_room");
    assert.equal(senderRoomData.notification.card.summary, "Alice · Private room");
    assert.equal(senderRoomData.notification.card.body, "Private room");
    assert.equal(senderRoomData.message.sender, "Alice");
    assert.equal(senderRoomData.message.sender_user_id, "@alice:example.org");
    assert.equal(senderRoomData.message.room_name, "Private room");

    const fullMessageData = buildPushData(notification, false, null, null, "full_message");
    assert.equal(fullMessageData.notification.card.summary, "Alice · Private room");
    assert.equal(fullMessageData.notification.card.body, "Secret message text");

    const avatar = { base64: "aGVsbG8=", mimeType: "image/jpeg" };
    const avatarData = buildPushData(
        notification, false, null, null, "sender_room", avatar
    );
    assert.equal(avatarData.notification.card.avatar_base64, "aGVsbG8=");
    assert.equal(avatarData.notification.card.avatar_mime_type, "image/jpeg");
    const privateAvatarData = buildPushData(
        notification, false, null, null, "private", avatar
    );
    assert.equal("avatar_base64" in privateAvatarData.notification.card, false);
});

test("reads full message previews from the Matrix event envelope and persists the card", () => {
    const notification = {
        event_id: "$nested-message:example.org",
        room_id: "!room:example.org",
        sender: "@alice:example.org",
        sender_display_name: "Alice",
        room_name: "Private room",
        event: {
            type: "m.room.message",
            content: { msgtype: "m.text", body: "Text from nested Matrix event" }
        }
    };

    const fullMessageData = buildPushData(notification, false, null, null, "full_message");
    assert.equal(fullMessageData.notification.card.summary, "Alice · Private room");
    assert.equal(fullMessageData.notification.card.body, "Text from nested Matrix event");
    assert.equal(fullMessageData.message.body, "Text from nested Matrix event");
    assert.equal(fullMessageData.notification.card.persist, true);

    const senderRoomData = buildPushData(notification, false, null, null, "sender_room");
    assert.equal(senderRoomData.notification.card.body, "Private room");
    assert.equal(senderRoomData.notification.card.persist, true);

    const privateData = buildPushData(notification, false, null, null, "private");
    assert.equal(privateData.notification.card.body, "You have a new message");
    assert.equal(privateData.notification.card.persist, true);
});

test("encrypted activity push data does not leak metadata in private mode", () => {
    const notification = {
        type: "m.room.encrypted",
        event_id: "$encrypted:example.org",
        room_id: "!room:example.org",
        sender: "@alice:example.org",
        sender_display_name: "Alice",
        room_name: "Private room",
        content: {}
    };

    const privateData = buildPushData(notification, false, null, null, "private");
    assert.equal(privateData.notification.card.summary, "Astro");
    assert.equal(privateData.notification.card.body, "You have a new message");
    assert.equal("sender" in privateData.message, false);
    assert.equal("room_name" in privateData.message, false);

    const senderRoomData = buildPushData(notification, false, null, null, "sender_room");
    assert.equal(senderRoomData.notification.card.summary, "Alice · Private room");
    assert.equal(senderRoomData.notification.card.body, "Private room");
    assert.equal(senderRoomData.message.sender, "Alice");
    assert.equal(senderRoomData.message.room_name, "Private room");

    const unnamedRoom = {
        ...notification,
        room_name: ""
    };
    const fullMessageFallback = buildPushData(
        unnamedRoom, false, null, null, "full_message"
    );
    assert.equal(fullMessageFallback.notification.card.body, "New message");
    assert.equal(fullMessageFallback.message.body, "New message");

    const senderRoomFallback = buildPushData(
        unnamedRoom, false, null, null, "sender_room"
    );
    assert.equal(senderRoomFallback.notification.card.body, "New message");
    assert.equal(senderRoomFallback.message.body, "New message");

    assert.equal(privateData.notification.card.persist, true);
    assert.equal(senderRoomData.notification.card.persist, true);

    const avatar = { base64: "aGVsbG8=", mimeType: "image/jpeg" };
    const encryptedWithAvatar = buildPushData(
        notification, false, null, null, "sender_room", avatar
    );
    assert.equal(encryptedWithAvatar.notification.card.avatar_base64, "aGVsbG8=");
    const encryptedPrivate = buildPushData(
        notification, false, null, null, "private", avatar
    );
    assert.equal("avatar_base64" in encryptedPrivate.notification.card, false);
});

test("creates one call-opening action for the in-app Join or Decline banner", () => {
    const actions = buildCallJoinActionUrls("!room:example.org", "$call:example.org", "astro-rtc-test");
    assert.equal(actions.length, 1);
    assert.match(actions[0], /kind=call/);
    assert.match(actions[0], /room_id=!room%3Aexample.org/);
    assert.match(actions[0], /event_id=%24call%3Aexample.org/);
    assert.doesNotMatch(actions[0], /call_action=/);
    assert.ok(actions[0].includes("notification_tag=astro-rtc-test"));
});

test("uses one stable push replacement tag for renewed membership events", () => {
    const first = {
        ...rtcMembership(),
        room_id: "!room:example.org",
        event_id: "$membership-one:example.org"
    };
    const renewed = {
        ...rtcMembership(),
        room_id: "!room:example.org",
        event_id: "$membership-two:example.org"
    };
    const otherRoom = {
        ...rtcMembership(),
        room_id: "!other:example.org",
        event_id: "$membership-three:example.org"
    };

    assert.equal(stableRtcCallTag(first), stableRtcCallTag(renewed));
    assert.notEqual(stableRtcCallTag(first), stableRtcCallTag(otherRoom));
});

test("accepts a fresh MatrixRTC membership as an incoming-call hint", () => {
    const result = getRtcMembershipDetails(rtcMembership());
    assert.equal(result.callIntent, "video");
    assert.ok(result.expiresAtMs > Date.now());
});

test("rejects MatrixRTC membership with an invalid state key", () => {
    const event = rtcMembership();
    event.state_key = "not-the-sender-device";
    assert.equal(getRtcMembershipDetails(event), null);
});


test("accepts Matrix push-gateway membership envelopes without state_key or origin_server_ts", () => {
    const full = rtcMembership();
    const content = full.event.content;
    const result = getRtcMembershipDetails({
        type: "org.matrix.msc3401.call.member",
        sender: full.sender,
        content,
        event_id: "$membership:example.org",
        room_id: "!room:example.org",
        devices: []
    });
    assert.equal(result.callIntent, "video");
    assert.ok(result.expiresAtMs > Date.now());
});

test("still rejects a supplied mismatching state key", () => {
    const event = rtcMembership();
    event.state_key = "not-the-sender-device";
    assert.equal(getRtcMembershipDetails(event), null);
});

test("rejects expired or unrelated MatrixRTC memberships", () => {
    assert.equal(getRtcMembershipDetails(rtcMembership({ expires: 0 })), null);
    assert.equal(getRtcMembershipDetails({
        type: "m.room.message",
        sender: "@alice:example.org",
        state_key: "_@alice:example.org_DEVICE123_m.call",
        event: { origin_server_ts: now, content: { application: "m.call", scope: "m.room", device_id: "DEVICE123", expires: 60000 } }
    }), null);
});


function ring(overrides = {}) {
    return {
        type: "org.matrix.msc4075.rtc.notification",
        content: {
            notification_type: "ring",
            sender_ts: now,
            lifetime: 30000,
            "m.call.intent": "audio",
            "m.relates_to": { rel_type: "m.reference", event_id: "$membership:example.org" },
            ...overrides
        }
    };
}

test("suppresses call-state notice messages from push notifications", () => {
    for (const body of [
        "[call started]", "[call ended]", "[call joined]", "[call left]",
        "Call ringing", "Call missed", "[video call started]",
        "joined the call"
    ]) {
        assert.equal(isCallLifecycleNotification({
            type: "m.room.message",
            content: { msgtype: "m.notice", body }
        }), true, body);
    }
    assert.equal(isCallLifecycleNotification({
        type: "m.room.message",
        content: { msgtype: "m.text", body: "Are you joining the call?" }
    }), false, "ordinary conversation mentioning a call remains eligible");
    for (const body of ["[$USER] started a call", "Alice ended a call", "Bob joined the video call"]) {
        const notice = { type: "m.room.message", content: { msgtype: "m.notice", body } };
        assert.equal(isCallLifecycleNotification(notice), false,
            "sender-prefixed notices are left untouched until their source is confirmed");
        assert.equal(isSupportedUserNotification(notice), true);
    }
    assert.equal(isCallLifecycleNotification({
        type: "m.room.message",
        content: { msgtype: "m.text", body: "Alice started a call" }
    }), false, "sender-prefixed text messages are not mistaken for lifecycle notices");
    assert.equal(isSupportedUserNotification({
        type: "m.room.message",
        content: { msgtype: "m.text", body: "Alice started a call" }
    }), true, "ordinary text notification delivery remains enabled");
});

test("does not treat room state and unknown events as generic message notifications", () => {
    for (const type of [
        "m.room.member",
        "m.room.name",
        "m.room.topic",
        "m.room.power_levels",
        "org.matrix.msc3401.call.member.unknown",
        "com.example.custom_state"
    ]) {
        assert.equal(isSupportedUserNotification({ type }), false, type);
    }

    for (const type of ["m.room.message", "m.room.encrypted", "m.sticker"]) {
        assert.equal(isSupportedUserNotification({ type }), true, type);
    }

    assert.equal(isSupportedUserNotification(ring()), true,
        "a validated incoming ring remains eligible");
    assert.equal(isSupportedUserNotification(rtcMembership()), true,
        "a validated active RTC membership remains eligible");
});

test("suppresses call signalling and lifecycle events from push notifications", () => {
    for (const type of [
        "m.call.invite",
        "m.call.answer",
        "m.call.candidates",
        "m.call.hangup",
        "m.call.reject",
        "m.call.select_answer",
        "m.call.negotiate"
    ]) {
        assert.equal(isCallLifecycleNotification({ type }), true, type);
    }
    assert.equal(isCallLifecycleNotification({
        type: "org.matrix.msc3401.call.member",
        content: { application: "m.call", scope: "m.room", device_id: "DEVICE123", expires: 0 }
    }), true, "expired/ended membership is suppressed");
    assert.equal(isCallLifecycleNotification({
        type: "org.matrix.msc3401.call.member",
        content: { application: "m.call", scope: "m.room", device_id: "DEVICE123", expires: 0 },
        sender: "@alice:example.org",
        state_key: "_@alice:example.org_DEVICE123_m.call",
        origin_server_ts: Date.now()
    }), true, "expired/leave membership state is suppressed");
    assert.equal(isCallLifecycleNotification(rtcMembership()), false,
        "a valid active membership remains eligible as an incoming-call fallback");
    assert.equal(isCallLifecycleNotification(ring()), false, "a valid incoming ring remains eligible");
    assert.equal(isCallLifecycleNotification({
        type: "org.matrix.msc4075.rtc.notification",
        content: { notification_type: "notify" }
    }), true, "invalid/non-ring RTC notifications are suppressed");
});

test("accepts a current MSC4075 audio ring", () => {
    const result = getCallDetails(ring());
    assert.equal(result.callIntent, "audio");
    assert.ok(result.expiresAtMs > Date.now());
});

test("accepts stable MatrixRTC ring notifications without the deprecated marker", () => {
    const result = getCallDetails({
        type: "m.rtc.notification",
        content: {
            sender_ts: Date.now(),
            lifetime: 30000,
            "m.call.intent": "video",
            "m.relates_to": { rel_type: "m.reference", event_id: "$membership:example.org" }
        }
    });
    assert.equal(result.callIntent, "video");
    assert.ok(result.expiresAtMs > Date.now());
});

test("rejects MatrixRTC notifications without a membership reference", () => {
    assert.equal(getCallDetails(ring({ "m.relates_to": undefined })), null);
    assert.equal(getCallDetails(ring({
        "m.relates_to": { rel_type: "m.replace", event_id: "$membership:example.org" }
    })), null);
});

test("rejects a ring marker on an unrelated event type", () => {
    assert.equal(getCallDetails({
        type: "m.room.message",
        content: { notification_type: "ring", sender_ts: now, lifetime: 30000 }
    }), null);
});

test("rejects legacy call notification events", () => {
    assert.equal(getCallDetails({
        type: "org.matrix.msc4075.call.notify",
        content: { notify_type: "ring", application: "m.call" }
    }), null);
});

test("rejects missing, zero and non-numeric lifetimes", () => {
    assert.equal(getCallDetails(ring({ lifetime: undefined })), null);
    assert.equal(getCallDetails(ring({ lifetime: 0 })), null);
    assert.equal(getCallDetails(ring({ lifetime: "invalid" })), null);
});

test("rejects missing or implausibly skewed sender timestamps", () => {
    assert.equal(getCallDetails(ring({ sender_ts: undefined })), null);
    assert.equal(getCallDetails(ring({ sender_ts: now - 60000 })), null);
});

test("rejects expired rings", () => {
    assert.equal(getCallDetails(ring({ sender_ts: now - 10000, lifetime: 1000 })), null);
});

test("caps an otherwise valid ring lifetime at two minutes", () => {
    const result = getCallDetails(ring({ lifetime: 600000 }));
    assert.equal(result.expiresAtMs, now + 120000);
});

test("does not trust an unsupported call intent", () => {
    const result = getCallDetails(ring({ "m.call.intent": "screen-share" }));
    assert.equal(result.callIntent, "unknown");
});

test("normalizes caller display names and falls back to authenticated Matrix ID", () => {
    assert.equal(normalizeCallerDisplayName("  Alice  Example  ", "@alice:example.org"), "Alice Example");
    assert.equal(normalizeCallerDisplayName("Alice\nExample", "@alice:example.org"), "Alice Example");
    assert.equal(normalizeCallerDisplayName("", "@alice:example.org"), "@alice:example.org");
    assert.equal(normalizeCallerDisplayName(null, "@alice:example.org"), "@alice:example.org");
});

test("accepts an HTTPS homeserver with a reverse-proxy base path", () => {
    const url = validateHomeserverUrl("https://matrix.example.org/matrix");
    assert.equal(url.origin, "https://matrix.example.org");
    assert.equal(url.pathname, "/matrix");
});

test("rejects non-HTTPS homeservers and local or literal IP destinations", () => {
    for (const value of [
        "http://matrix.example.org",
        "https://localhost",
        "https://homeserver.local",
        "https://127.0.0.1",
        "https://192.168.1.10",
        "https://[::1]",
        "https://user:pass@matrix.example.org",
        "https://matrix.example.org:8448"
    ]) {
        assert.equal(validateHomeserverUrl(value), null, value);
    }
});


test("requests the system notification sound for incoming calls and messages", () => {
    const callNotification = {
        ...ring(),
        event_id: "$ring:example.org",
        room_id: "!room:example.org",
        sender: "@alice:example.org",
        sender_display_name: "Alice"
    };
    const call = getCallDetails(callNotification);
    const callData = buildPushData(callNotification, true, call, null, "sender_room");
    assert.equal(callData.notification.sound, true);

    const membershipNotification = {
        ...rtcMembership(),
        event_id: "$membership:example.org",
        room_id: "!room:example.org",
        sender_display_name: "Alice"
    };
    const rtcCall = getRtcMembershipDetails(membershipNotification);
    const membershipData = buildPushData(
        membershipNotification, false, null, rtcCall, "sender_room"
    );
    assert.equal(membershipData.notification.sound, true);

    const messageData = buildPushData({
        type: "m.room.message",
        event_id: "$message:example.org",
        room_id: "!room:example.org",
        sender: "@alice:example.org",
        content: { body: "Hello" }
    }, false, null, null, "sender_room");
    assert.equal(messageData.notification.sound, true);
});;


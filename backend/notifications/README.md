# Astro push gateway

`cloudflare-worker.js` is the Cloudflare Worker source for Astro's Matrix HTTP pusher. It forwards Matrix push-gateway requests to the Ubuntu Touch push service.

## Deployment and configuration

The Worker is named `astro-push-gateway`. Its Wrangler configuration is in `wrangler.jsonc` and defines `cloudflare-worker.js` as the entry point, plus the `ASTRO_PUSH_DEDUP` Workers KV binding. Keep the KV namespace ID in this file aligned with the namespace configured in Cloudflare.

To connect the existing Worker to GitHub using Cloudflare Workers Builds:

- Repository: `devabu26/Astro`
- Production branch: `devel`
- Root directory: `backend/notifications`
- Build command: leave blank
- Deploy command: `npx wrangler deploy`
- Optional build watch path: `backend/notifications/**` (to avoid builds for unrelated repository changes)

The Worker name in Cloudflare must remain `astro-push-gateway`. Connecting the GitHub repository and configuring these Build settings is a one-time step in the Cloudflare dashboard; it is not performed by this repository commit.

The Worker forwards notifications to `https://push.ubports.com/notify`. It uses the app ID `astro.madabu_astro`, which must match `PushClient.appId` and the Matrix pusher app ID in Astro.

The Worker uses the Workers KV namespace bound as `ASTRO_PUSH_DEDUP` for ordinary push deduplication and encrypted per-device call registrations. Call registration values are AES-GCM encrypted with the Worker secret `CALL_REGISTRATION_SECRET`; the secret is never stored in KV. A Durable Object named `CallGuard` provides atomic event replay suppression, limits callers to 8 alerts per minute and 4 per room per minute, and limits device-registration refreshes to 5 per 10 minutes. The relay caps each ring at 32 recipients and 64 device deliveries.

## Call relay deployment setup

The call relay requires one Cloudflare secret. Generate a random value locally (at least 32 characters) and set it without sharing it in chat:

```sh
openssl rand -hex 32 | npx wrangler secret put CALL_REGISTRATION_SECRET
```

Deploy with `npx wrangler deploy` from this directory. Wrangler creates the `CallGuard` Durable Object migration declared in `wrangler.jsonc`. Keep the existing `ASTRO_PUSH_DEDUP` KV binding configured; it stores encrypted device registrations as well as ordinary push deduplication records.

The Worker must be deployed before the updated Astro client is used. If the secret or Durable Object is unavailable, call relay requests fail closed; normal Matrix calling and the existing generic message push route continue to operate. Device registrations expire after 30 days and are refreshed on pusher registration. Disabling push notifications attempts immediate revocation.

## What it sends

- Call notifications can arrive through either the authenticated Astro call relay or the standard Matrix push-gateway request. The standard pusher path recognises unstable and stable MatrixRTC ring event types, validates the ring lifetime and its reference to a MatrixRTC membership event, and forwards a short-lived wake-up notification to the devices selected by the homeserver. This supports calls initiated by Cinny, Element and other MatrixRTC clients; those clients do not need to know about Astro's private relay. The standard pusher request is not independently authenticated by the Worker, so its payload is never treated as proof of a call: Astro must sync and validate the actual ring and membership events before showing Answer/Decline. The authenticated Astro relay retains its stronger checks (whoami, exact event, membership, joined members and mentions). Both paths share per-device/event KV deduplication. Legacy call-notify events remain unsupported. Homeserver requests from the authenticated path require HTTPS, reject redirects and local/IP-literal destinations, and use bounded timeouts and response sizes. Registration tokens are encrypted at rest.
- Each device registration stores a separate `show_caller_name` preference. When enabled (the Astro default), the Worker retrieves the authenticated caller's Matrix profile display name only after verifying the ring and includes it in the push card. When disabled, the card says someone is calling. Missing or invalid display names fall back to the authenticated Matrix user ID. Room names and message contents are never included in call notifications.
- Other cleartext Matrix push events become ordinary, non-persistent message notifications. Encrypted `m.room.encrypted` envelopes become generic, non-persistent “New activity” notifications: the gateway cannot inspect the decrypted event type or content, so it cannot safely label an encrypted ring as a call. Astro can recognise the ring only after syncing and decrypting the event.
- The Matrix pusher's `privacy_level` setting controls whether message bodies are included in ordinary message notification cards.
- Calls use the verified Matrix ring's `sender_ts` and `lifetime` to set the upstream push expiry, falling back to the homeserver `origin_server_ts` when the sender timestamp differs by more than the MSC4075 clock-skew allowance. Push payloads and click-through URLs remain untrusted wake-up hints; Astro must independently sync, decrypt and validate the Matrix event before presenting an actionable call banner. Caller display names are optional per-device metadata; room names, message content and encryption material are never sent.
- KV deduplication suppresses duplicate Matrix push-gateway requests for the same event and pushkey.

## Test

Run the Worker tests from this directory with `node --experimental-default-type=module --test cloudflare-worker.test.js`. These cover unstable/stable MatrixRTC ring classification, optional deprecated `notification_type`, required membership references, expiry and lifetime validation, legacy-event rejection, and homeserver URL validation.

After the first Git-based deployment, register or refresh Astro's pusher by launching Astro and signing into Matrix. Check the app logs for:

- `ASTRO PUSH: installed astro_rtc_ring_msc4075_v3 push rule` (or `already enabled`)
- `ASTRO PUSH: installed astro_rtc_ring_stable_v3 push rule` (or `already enabled`)
- `ASTRO: Matrix push pusher registered`

Then place a call to the Astro account while Astro is backgrounded or closed. The Worker should forward the incoming ring to Ubuntu Push and the device should display a persistent notification. Tapping it launches Astro and opens the incoming-call banner; it does not auto-accept the call. Answer and Decline are handled by the in-app banner.

## Call action and lifecycle limitations

Ubuntu Touch's documented push-card API supports a clickable URL in `card.actions`; it does not define separate labelled Answer and Decline buttons. Astro therefore opens its in-app incoming-call banner from the notification, where the user can Answer or Decline. Do not add multiple URLs expecting them to become separate native action buttons.

Ubuntu Push supports persistent notification cards and the app can clear them using `PushClient.clearPersistent()`. Astro clears the call card when the app processes the ring, when the user dismisses/answers/declines, or when an expired queued push is processed. If Astro remains completely closed after the remote caller hangs up, the already displayed persistent notification cannot currently be removed remotely by this Worker; it is cleared the next time Astro processes its push queue.

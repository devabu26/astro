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

The Worker uses the Workers KV namespace bound as `ASTRO_PUSH_DEDUP` to suppress duplicate deliveries. If the binding is removed, delivery still works but duplicate suppression is disabled.

## What it sends

- Only supported MSC4075 RTC ring events (`org.matrix.msc4075.rtc.notification` and `m.rtc.notification`) with a valid ring marker, timestamp and lifetime are eligible for call-specific notifications. Legacy call-notify events are intentionally not classified as calls. Push payloads and click-through URLs are untrusted wake-up hints; Astro must independently sync and validate the Matrix event before presenting an actionable call banner. Push rules cover explicit user mentions and MSC room mentions.
- Other cleartext Matrix push events become ordinary, non-persistent message notifications. Encrypted `m.room.encrypted` envelopes become generic, non-persistent “New activity” notifications: the gateway cannot inspect the decrypted event type or content, so it cannot safely label an encrypted ring as a call. Astro can recognise the ring only after syncing and decrypting the event.
- The Matrix pusher's `privacy_level` setting controls whether message bodies are included in ordinary message notification cards.
- Calls use the Matrix ring's `sender_ts` and `lifetime` to set the upstream push expiry and to let Astro reject stale call alerts.
- KV deduplication suppresses duplicate Matrix push-gateway requests for the same event and pushkey.

## Test

Run the Worker classifier tests from this directory with `node --experimental-default-type=module --test cloudflare-worker.test.js`. These cover strict MSC4075 event-type matching, ring marker, timestamp and lifetime validation, and legacy-event rejection.

After the first Git-based deployment, register or refresh Astro's pusher by launching Astro and signing into Matrix. Check the app logs for:

- `ASTRO PUSH: installed astro_rtc_ring_msc4075_v3 push rule` (or `already enabled`)
- `ASTRO PUSH: installed astro_rtc_ring_stable_v3 push rule` (or `already enabled`)
- `ASTRO: Matrix push pusher registered`

Then place a call to the Astro account while Astro is backgrounded or closed. The Worker should forward the incoming ring to Ubuntu Push and the device should display a persistent notification. Tapping it launches Astro and opens the incoming-call banner; it does not auto-accept the call. Answer and Decline are handled by the in-app banner.

## Call action and lifecycle limitations

Ubuntu Touch's documented push-card API supports a clickable URL in `card.actions`; it does not define separate labelled Answer and Decline buttons. Astro therefore opens its in-app incoming-call banner from the notification, where the user can Answer or Decline. Do not add multiple URLs expecting them to become separate native action buttons.

Ubuntu Push supports persistent notification cards and the app can clear them using `PushClient.clearPersistent()`. Astro clears the call card when the app processes the ring, when the user dismisses/answers/declines, or when an expired queued push is processed. If Astro remains completely closed after the remote caller hangs up, the already displayed persistent notification cannot currently be removed remotely by this Worker; it is cleared the next time Astro processes its push queue.

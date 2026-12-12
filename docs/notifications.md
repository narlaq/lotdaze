# Push notifications (036)

When someone messages you, your phone or computer shows a notification, even with LotDaze closed.
Built on **Web Push**, the browser standard. There's no paid service and nothing to sign up for:
the browser makers (Apple, Google, Mozilla, Microsoft) run the delivery side for free.

## What riders see

| Setting (Me → Notifications) | Default | What it does |
|---|---|---|
| Turn on notifications | off until the rider taps it | asks the browser for permission and registers this device |
| Direct messages | on | including message requests from riders you don't know yet |
| Event chats | on | chats for events you're going to or hosting |
| Crew chats | on | your crews' group chats |
| Show the chat and the message (lock screen) | **off** | off: "New message from @bree". On: "Sunday stoppie session — @bree: meet at the plaza at 9" |

- **Muted chats** never notify. Mute is per chat, from inside the chat.
- **A shared spot** (a location message) always shows as "Shared a location", never the coordinates.
- **The app icon** shows the unread count where the device supports it: installed apps on Android, Windows, macOS and iOS 16.4+.
- **One notification per chat:** a new message replaces the last one rather than stacking.
- **Tapping a notification** opens that chat.
- **Messages tab prompt:** a card asks "Know when riders message you" until the rider turns notifications on or taps Not now.

### Where it works

| Device | Works? |
|---|---|
| Android (Chrome, Edge, Firefox, Samsung Internet) | yes, in the browser or the installed app |
| Windows / Mac / Linux (Chrome, Edge, Firefox, Safari 16+) | yes |
| iPhone / iPad (iOS 16.4 or later) | **only from the installed app**: Share → Add to Home Screen, open it from the icon, then turn notifications on. The app explains this. |

On Android in Chrome, delivery goes through Google's push service (Firebase Cloud Messaging). That's built
into Chrome: no Google account, key or setup on our side, and it only ever sees encrypted messages.

## How a notification travels

```mermaid
flowchart LR
    phone["Rider's phone<br/>Me → Notifications"] -- "1 push address + keys<br/>fn_push_subscribe" --> db[("Supabase<br/>push_subscription")]
    sender["Someone sends<br/>a message"] --> db
    db -- "2 trigger on message → pg_net<br/>one HTTPS call, async" --> worker["Cloudflare Worker<br/>/api/push/send"]
    worker -- "3 encrypted per device<br/>(RFC 8291 + VAPID)" --> push["Push service<br/>Apple / Google / Mozilla / Microsoft"]
    push --> phone
    worker -. "replies: delivered / gone" .-> db
    db -. "4 every 5 min fn_push_collect<br/>drops devices that are gone" .-> db
```

1. **Turning it on:** the browser gives us a push address for the device (an `endpoint` URL plus two keys). `fn_push_subscribe` stores it.
   - Only real push-service hosts are accepted, so nobody can point our Worker at another site.
   - At most 10 devices per rider.
   - A device that was signed in as someone else moves to whoever is signed in now.
2. **A message is sent:** the trigger `tr_message_push` (`private.fn_tr_message_push`) works out who should hear about it and hands the whole list to the Worker in one `net.http_post`.
   - **Who:** chat members except the sender, still in the chat, chat not muted, account active, not blocked either way, chat not closed or declined, that kind of chat switched on, at least one device.
   - **Never slows sending:** pg_net queues the call, and if anything about notifications fails, the message still goes through.
   - **System notes** never notify.
3. **The Worker sends it** (`apps/web/worker/push.ts`):
   - checks the shared secret;
   - encrypts each notification for its device (only that device can read it);
   - signs a VAPID token, which tells the push service it's from us;
   - posts it to the device's push service.
   - It uses WebCrypto only, no packages, and is tested against the standard's own example (`worker/push.test.ts`).
4. **Clean-up:** every 5 minutes, `private.fn_push_collect` (pg_cron) reads the Worker's replies.
   - **Gone (404/410):** the device is forgotten.
   - **Delivered:** marked with a timestamp.
   - **Failed 10 times in a row:** dropped. The app adds a device back when it next opens.

Nothing in the log table (`push_send`) holds message text, only counts and outcomes.

## Setting it up (once per environment)

Until these steps are done, everything else works as before. No notifications are sent, and the app says
"Notifications aren't switched on for the app yet".

1. **Make the keys.** Open `scripts/push/new-push-keys.html` from your copy of the repo by double-clicking it.
   - It makes three values in your browser: `VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY` and `PUSH_HOOK_SECRET`.
   - Nothing leaves your computer. Keep the tab open for the next two steps.
2. **Cloudflare:** Workers & Pages → **lotdaze** → Settings → **Variables and Secrets** → Add.
   - Add all three values, each as type **Secret**, including the public key.
   - Plain-text variables added in the dashboard are wiped by the next deploy; secrets stay.
   - `VAPID_SUBJECT` is already in `wrangler.jsonc`.
3. **Supabase** → SQL Editor → run, with the `PUSH_HOOK_SECRET` value pasted in:
   ```sql
   SELECT vault.create_secret('<PUSH_HOOK_SECRET value>', 'push_hook_secret');
   ```
   It must match the Worker's value exactly. Vault keeps it encrypted, and only the database's own functions read it.
4. **Deploy.** Merging into `uat` applies migration 036 (it enables `pg_net` and schedules the clean-up job) and rebuilds the app.
5. **Try it.** In the installed app, go to Me → Notifications → **Turn on notifications** → **Send me a test**.

`app_setting.push_hook_url` says where the database sends notifications. For UAT it's
`https://lotdaze.recd-it.app/api/push/send`. Production will need its own value, keys and secret.

**Making new keys later** (e.g. if the private key leaks): repeat steps 1–3, and use `vault.update_secret`
for the hook secret. Push addresses are tied to the key they were made with, so each device needs a new one.
- **Most browsers:** the app does this by itself the next time it opens.
- **Where the browser insists on a tap (Safari):** the old address is dropped, and Me → Notifications offers Turn on again.

## Checking on it (SQL Editor)

```sql
-- The last 20 hand-offs to the Worker and what came back
SELECT
    push_send.created_at
    , push_send.kind
    , push_send.recipients
    , push_send.devices
    , push_send.ok_count
    , push_send.gone_count
    , push_send.fail_count
    , push_send.processed_at
FROM public.push_send
ORDER BY
    push_send.created_at DESC
LIMIT 20;

-- What the Worker answered (pg_net keeps replies for a few hours)
SELECT
    http_response.id
    , http_response.status_code
    , http_response.content
    , http_response.error_msg
FROM net._http_response http_response
ORDER BY
    http_response.created DESC
LIMIT 20;

-- How many devices each rider has on (no addresses shown)
SELECT
    CAST ( rider.handle AS TEXT ) AS handle
    , COUNT(*) AS devices
    , MAX(push_subscription.last_success_at) AS last_delivered
FROM
    public.push_subscription
    INNER JOIN public.rider ON rider.rider_id = push_subscription.rider_id
GROUP BY
    rider.handle
ORDER BY
    devices DESC;
```

| Symptom | Likely cause |
|---|---|
| `push_send` stays empty when messages are sent | Vault secret `push_hook_secret` missing, or nobody in that chat has a device on |
| `_http_response` shows 403 | the Vault secret and the Worker's `PUSH_HOOK_SECRET` don't match |
| `_http_response` shows 503 | the Worker is missing `VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY` or `PUSH_HOOK_SECRET` |
| results say 403 for a device | keys were changed; that device needs to turn notifications on again |
| iPhone never asks for permission | the app isn't opened from the Home Screen icon, or iOS is older than 16.4 |
| "Registration failed – push service error" in **Brave on a computer** | Brave ships with web push switched off on desktop: brave://settings/privacy → turn on **Use Google services for push messaging** → restart Brave. (Brave on Android works without it.) The app now says this itself. |
| Same error after that, or in Chrome/Edge | something is blocking the browser's push service: a hosts file, Pi-hole or firewall. Chromium browsers (Chrome, Brave, Edge on its own service) need Google's push hosts reachable: `fcm.googleapis.com`, `android.clients.google.com`, `mtalk.google.com` (port 5228, falls back to 443). |

## Files

| Where | What |
|---|---|
| `supabase/migrations/…036_push_notifications.sql` | tables, trigger, functions, clean-up job |
| `apps/web/worker/push.ts` (+ `push.test.ts`) | `/api/push/key`, `/api/push/send`: encryption and VAPID |
| `apps/web/public/push-sw.js` | the service worker: shows notifications, opens the chat when tapped |
| `apps/web/src/lib/push.ts` | turning a device on/off from the app |
| `apps/web/src/pages/Notifications.tsx` | Me → Notifications |
| `scripts/push/new-push-keys.html` | makes the keys and the hook secret, in your browser |
| `supabase/tests/ci_bootstrap.sql` | CI stand-ins for `pg_net` and Vault (records what would be sent) |

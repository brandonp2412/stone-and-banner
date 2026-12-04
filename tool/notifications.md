# Multiplayer push notifications

Notifications are an optional, separate Cloudflare Worker and Firebase Spark project. No Nox hosting, no signalling bindings, no polling. Uses the existing Cloudflare account with a separate Worker and a conservative global cap of 2,000 admitted notification operations per UTC day. Inbound requests, including rejected ones, still count toward the account-wide limits; this is not quota isolation or a DDoS guarantee. Per-identity and per-IP edge rate limiting and client cooldown reduce waste. The deployment script refuses to overwrite signalling. The original signalling deployment is unchanged.

## Setup
1. Provision a dedicated free Firebase project and Android app with package `nz.stone_and_banner`. Enable FCM HTTP v1 and create a least-privilege service account with permission to send FCM messages. Do not commit its credentials.
2. Use the existing Cloudflare account. Copy `wrangler.notifications.example.jsonc` to `wrangler.notifications.local.jsonc`, retain the existing account ID, and initially leave PUSH_ENABLED false. Run `python3 tool/deploy_notifications.py`. Add the service-account JSON through Wrangler's secret input, not the repo, using the notification config: `npx wrangler secret put FCM_SERVICE_ACCOUNT --config wrangler.notifications.local.jsonc`. Set PUSH_ENABLED true and redeploy.
3. Run `python3 tool/configure_push_android.py /path/to/google-services.json https://notification-worker-host`. Release builds use the checked-in public Firebase client settings in `config/push-public.json` and Android resources; local builds may use `--dart-define-from-file=config/push-public.json`. Never commit service-account credentials. Linux/web can send lobby events with STONE_PUSH_URL only; Android is the currently implemented notification receiver.
4. Opt in through Settings > Multiplayer notifications. Test permission, offline friend invite, guest lobby join, lobby start, notification tap, opt-out, Worker outages and Firebase delivery failures on two devices before publishing.

## Behaviour
- A failed live friend invitation (offline response only) can fall back to an authenticated push.
- Only the host can announce lobby start. A guest subscribes after joining a room; the room key is an unguessable capability. The host receives join notifications.
- Friend invitations require recipient allowlisting; recipients are limited to 12 notifications per hour, with duplicate events suppressed. Tokens expire after 30 days without registration.
- No gameplay code waits for notifications. Without compile-time configuration no notification requests are made. Delivery is best effort; missed or reordered events can suppress a notification without interrupting gameplay.
- Firebase Installation ID registration is used. Notification registrations and room membership are independent from signalling. The global budget bounds admitted work; a rejected request still consumes an inbound Worker invocation and may consume a budget-object request. Keep the feature disabled until live Firebase provisioning succeeds.

## Verification
`node --test tool/push_worker_test.mjs`. This tests the Worker in process with mocked Durable Object storage and mocked FCM, not live delivery.

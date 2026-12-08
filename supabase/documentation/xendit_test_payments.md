# Xendit v3 test payments

## Implementation and review status

Uses the existing `payments`, `subscriptions`, `subscription_plans`, and
`anotara_payment_settings` tables. No new tables. The forward migration replaces
the existing reservation/status/settlement RPCs and adds one service-only provider
recording RPC. Plus is PHP 199 for one calendar month; Trip Pass is PHP 99 for
30 days. These are one-off purchases, not automatic recurring debits.

The Flutter `PaymentService` calls the authenticated `payments` Edge Function;
no Flutter UI files were changed for this integration. Earlier UI edits remain
in the working tree. Legacy direct SQL simulation is revoked. The existing
"simulate failure" UI action is unsupported by Xendit's success simulation API;
the service rejects that action rather than fabricating a provider failure.

The actual payment and quota migrations are exercised in PGlite against the
relevant baseline billing tables and real entitlement helper. Full Supabase
runtime, gateway deployment, and provider end-to-end delivery are separate checks.
Remote schema compatibility was verified on 2026-12-07. The transport error was
resolved by setting `NODE_USE_SYSTEM_CA=1`, which lets the CLI use the Windows
trusted certificate store without disabling TLS verification.

## Secrets and webhook setup

Keep the already configured `XENDIT_SECRET_KEY` and `XENDIT_MODE=test`.
Both functions refuse to run unless the key has the `xnd_development` prefix (with or without an underscore separator).
They use the standard Supabase URL, anon key, and service-role key inside Edge
Functions. Never put the service role or Xendit secrets in Flutter assets.

1. Review and approve `20261208000000_xendit_test_payments.sql`, verify the
   prerequisite QR payment migration exists remotely, then apply the forward
   migration. It disables the old simulation path and sets the two catalog prices.
2. Set `XENDIT_WEBHOOK_TOKEN` in Supabase secrets to the **webhook verification
   token from the Xendit test dashboard**. This is distinct from the API key and
   the previous `PAYMENT_WEBHOOK_SECRET`.
3. Deploy `payments` and `payment-webhook` after approval. `verify_jwt=false` is
   intentional: `payments` validates the caller with `auth.getUser`, while the
   webhook validates `x-callback-token` and then retrieves canonical provider data.
4. In the **test** Xendit Dashboard → Settings → Webhooks, configure both
   **Payment Requests v3 – Payment Status** and
   **Payment Requests v3 – Payment Request Status** to:
   `https://<project-ref>.supabase.co/functions/v1/payment-webhook`.
   Handle `payment.capture`, `payment.failure`, `payment_request.expiry`.
   Run Test & Save, then test a genuine test Payment Request; synthetic dashboard
   payloads without an existing provider/local request cannot activate a plan.
5. Ensure the development key has the required Payments write/read permissions
   and QRPH is available to the test account. Rebuild the app with the changed
   service once the backend is deployed.

Deployment completed on 2026-12-07 with user authorization. Migration
`20261208000000` was applied and recorded atomically; `payments` and
`payment-webhook` were deployed as ACTIVE version 1. Existing prerequisite billing
objects were present but not recorded in migration history, so no broad migration
push was used and no older migrations were replayed. No database reset, live-mode
change, Flutter UI edit, or financial transaction was performed.

The required Xendit secret names were confirmed, and the stored mode digest
matches `test`. Secret values were not retrieved. Steps 1-3 above are complete;
steps 4-5 and a genuine Xendit end-to-end test remain.

Exact deployed webhook URL:
`https://mfeoezkjndigezqrcehh.supabase.co/functions/v1/payment-webhook`

External probes confirmed:
- GET webhook without Supabase JWT reaches the handler and returns 405.
- POST webhook without a callback token or with an invalid token returns 401
  `Unauthorized` from the handler.
- POST payments with a missing or invalid Bearer JWT returns 401
  `Sign-in required`.
- Both deployed functions have gateway `verify_jwt=false`; user authentication
  for every payment action is enforced by `auth.getUser` in `payments`.
- Remote privileges allow authenticated reservation/status, but prohibit client
  provider recording, settlement, direct payment writes and local simulation.
  The provider recording RPC is executable by service_role only.

For future CLI operations in this Windows environment:
```powershell
$env:NODE_USE_SYSTEM_CA = '1'
```
This setting uses trusted system certificates; do not disable TLS verification.

## Endpoint contract

POST `/functions/v1/payments` with the user's Bearer JWT:

```json
{"action":"create","plan_id":"plus"}
```

Or `plan_id: "trip_pass"`. No client amount is used. The database authorizes the
organizer, snapshots price, serializes requests per user, and reserves a unique
reference. An existing pending request is reused. Xendit receives `type: PAY`,
`channel_code: QRPH`, country PH, currency PHP. The returned `QR_STRING` action is
stored in the existing `qr_payload` field.

```json
{"action":"status","payment_id":"<local payment UUID>"}
```

```json
{"action":"simulate","payment_id":"<local payment UUID>"}
```

Simulation calls POST `/v3/payment_requests/{id}/simulate` with the stored amount.
Its PENDING response does not activate anything. A webhook or subsequent status
lookup must confirm SUCCEEDED. Status and simulation check ownership through the
existing authenticated RPC. No API key is returned to the client.

Webhook tokens use a constant-work comparison. The verified callback's request
ID is retrieved from Xendit; channel, country, currency, type, reference, stored
request ID, amount and provider are checked before recording. Database locks and
the paid terminal state prevent repeated activation. Success can recover an
earlier failure/expiry notification. Late success from an older transaction
cannot overwrite a newer paid subscription and is marked for manual review.

## Expiry and recovery

QRPH does **not** support merchant-set expiry. No custom expiry is sent to Xendit.
Xendit's EXPIRED status is authoritative; local polling must never expire a
provider request based on the local clock. `expires_at` remains in the existing
response for model compatibility and uses the reservation's 15-minute value
unless Xendit returns an expiry. That provisional timestamp must not be treated
as provider expiry; the current UI expiry wording needs a later UI update.

Creation is dispatched once per reservation. If the function crashes, times out,
or a provider error leaves creation ambiguous, it does not blindly POST another
request. It returns 409 on retries without a stored provider ID. An operator must
find the unique `ANOTARA-...` reference in the test dashboard. If created, obtain
the request ID and reconcile with a provider GET through the trusted backend
(`anotara_record_xendit` with verified values). If the provider definitively did
not create it, mark that reservation failed as an administrator before retrying.
Do not mark an ambiguous request expired merely to unblock checkout.

Webhook verification/recording failures return 503 so delivery can be retried.
Status polling also reconciles canonical provider state if a webhook is missed.
Monitor unresolved reservations and late-confirmation review markers.

## Local checks

```powershell
npm run test:payments
```

Implementation verification: 16 backend tests passed (mocked Xendit HTTP plus
actual payment migrations in embedded PostgreSQL); all 17 existing Flutter
subscription regression tests passed. No real Xendit API requests were made.

### Webhook dashboard sample correction (2026-12-07)

Version 2 of `payment-webhook` is ACTIVE with gateway `verify_jwt=false`.
The regression suite now contains 22 passing tests. Deployment probes still
reject missing/invalid callback tokens with handler HTTP 401.

Invocation logs showed two HTTP 503 responses at 14:23:25 UTC (22:23:25
Singapore time), on version 1. Runtime logs contained only boot/shutdown events:
the old catch block suppressed the exception. Thus the historical upstream HTTP
status or exact thrown exception cannot be recovered from those logs.

The identified handling defect was that every supported event triggered a
canonical provider GET and attempted recording, even for dashboard samples with
no local Anotara transaction. A synthetic ID could fail provider retrieval; an
unrelated retrieved request would fail the PH/PHP/QRPH checks or local recording.
All those paths were incorrectly surfaced as the same retryable 503.

After token verification, the handler now correlates the provider request ID to
an existing `xendit_test` payment, falling back to the reserved `ANOTARA-...`
reference for callbacks racing with creation. Successful lookup with no match
returns HTTP 200 `{received:true,ignored:true,reason:"unrelated_payment"}` without
calling Xendit or writing any records. A known local identity always takes the
canonical verification path, regardless of country/currency/channel claimed in
the event body. Lookup failures, provider failures, identity mismatches and
recording failures retain HTTP 503. Logging now includes only fixed failure
stage names and provider HTTP status, never secrets or raw payloads.

No migration or Flutter UI change was needed. Re-run Test & Save in the Xendit
test dashboard to verify an authenticated sample end to end; the configured
callback token is not readable through the secrets-list API, so local regression
tests use a fixture token.

Before accepting the deployment, test each paid plan with an organizer JWT,
simulate via Xendit, verify its webhook activates exactly one subscription,
redeliver the webhook, verify another user's JWT cannot inspect/simulate it,
and verify expired/failed requests never activate without a later confirmed
capture. Unauthenticated endpoint checks and schema/privilege checks passed remotely.
The authenticated Xendit test purchase and callback redelivery checks still need
to be run after the dashboard webhook URLs are configured.

## Official references

- [Create Payment Request v3](https://docs.xendit.co/apidocs/create-payment-request)
- [Test payment simulation](https://docs.xendit.co/apidocs/simulate-payment-test-mode)
- [QRPH channel constraints](https://docs.xendit.co/docs/qrph)
- [Webhook events](https://docs.xendit.co/docs/payments-api-webhooks)
- [Webhook token verification](https://docs.xendit.co/docs/integration-security)
- [Dashboard webhook setup](https://docs.xendit.co/docs/payments-integration-setup)


### Confirmed configuration root cause and authenticated replay (2026-12-07)

The earlier version-2 handling explanation was incomplete. Runtime logs for
version 2 at 14:31:33, 14:32:02, and 14:32:10 UTC explicitly reported
`stage: configuration`, before any database lookup or provider GET.

An approved temporary service-role-only diagnostic independently reproduced both
503 responses against version 2 using the configured webhook token exclusively
inside Supabase. Safe configuration flags confirmed mode was exactly `test`, the
key was present, had no edge whitespace, and started with `xnd_development` but
not `xnd_development_`. The overly strict underscore requirement in `requireTest`
was the exact cause. The schema and service-role lookup permissions were valid;
a nonexistent payment ID returned zero rows.

The shared development-key check now accepts both development key formats,
requires exact test mode, and rejects production keys. The webhook constructs
the provider client only after it finds a local payment. Known Anotara payments
still fail closed on invalid configuration, provider errors, lookup errors,
identity mismatches, or recording errors; they never use the ignore path based
solely on payload country/channel.

Final deployment: `payment-webhook` ACTIVE version 3, `payments` ACTIVE version 2.
All 25 backend tests passed. Both ID/IDR dashboard sample event shapes were
replayed against the deployed webhook using the real configured callback token:

| Event | Channel | HTTP | Result |
| --- | --- | --- | --- |
| payment_request.expiry | BRI_VIRTUAL_ACCOUNT | 200 | unrelated_payment, ignored |
| payment.capture | CARDS | 200 | unrelated_payment, ignored |

Replays used the supplied sample event/channel/status fields and webhook IDs
with a verified nonexistent synthetic payment-request ID; the complete original
JSON payloads were not supplied. Payment and subscription counts before and
after replay were identical (1 and 1). Local tests assert there are no provider
calls or recording RPCs for ignored samples. The real webhook token was never
printed or returned.

The approved temporary diagnostic was deleted from hosting and its local source
was removed. Its public URL returns 404. Deployed checks also confirmed missing
and invalid webhook tokens return 401, and unauthenticated payment actions return
401. No live mode, Flutter UI, or database schema changes were made in this fix.
